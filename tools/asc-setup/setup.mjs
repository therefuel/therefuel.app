#!/usr/bin/env node
// Standalone Apple Team Key preflight and optional GitHub environment setup.
import { createPrivateKey, sign } from 'node:crypto';
import { open } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';
import { parseArgs } from 'node:util';
import { pathToFileURL } from 'node:url';

const HEADER = '-----BEGIN PRIVATE KEY-----';
const FOOTER = '-----END PRIVATE KEY-----';
const APPLE = 'https://api.appstoreconnect.apple.com';
const MAX_KEY_BYTES = 16_384;

export class SetupError extends Error {}

function decodeBase64(value) {
  const compact = value.replace(/\s/g, '');
  if (!compact || !/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/.test(compact)) {
    throw new SetupError('Invalid Base64.');
  }
  const bytes = Buffer.from(compact, 'base64');
  if (bytes.toString('base64') !== compact) throw new SetupError('Invalid Base64.');
  return bytes;
}

export function normalizeKey(raw) {
  if (!raw.length || raw.length > MAX_KEY_BYTES) throw new SetupError('Empty or oversized key file.');
  let text = raw.toString('utf8').trim();
  if (!text.startsWith(HEADER)) {
    try {
      text = decodeBase64(text).toString('utf8').trim();
    } catch {
      throw new SetupError('Input is neither raw PEM nor valid outer Base64.');
    }
  }
  if (!text.startsWith(HEADER) || !text.endsWith(FOOTER)) {
    throw new SetupError('Complete PEM header and footer required.');
  }
  let payload;
  try {
    payload = decodeBase64(text.slice(HEADER.length, -FOOTER.length));
  } catch {
    throw new SetupError('PEM payload is empty or invalid Base64.');
  }
  let key;
  try {
    key = createPrivateKey({ key: payload, format: 'der', type: 'pkcs8' });
  } catch {
    throw new SetupError('Private key failed cryptographic validation.');
  }
  if (key.asymmetricKeyType !== 'ec' || key.asymmetricKeyDetails?.namedCurve !== 'prime256v1') {
    throw new SetupError('Expected an EC P-256 App Store Connect Team Key.');
  }
  return { key, pem: Buffer.from(key.export({ format: 'pem', type: 'pkcs8' })) };
}

export function makeToken(key, keyId, issuerId, now = Math.floor(Date.now() / 1000)) {
  const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url');
  const message = encode({ alg: 'ES256', kid: keyId, typ: 'JWT' }) + '.' +
    encode({ iss: issuerId, iat: now, exp: now + 120, aud: 'appstoreconnect-v1' });
  const signature = sign('sha256', Buffer.from(message), { key, dsaEncoding: 'ieee-p1363' });
  return message + '.' + signature.toString('base64url');
}

export async function appleGet(path, query, bearer, label) {
  const url = new URL(path, APPLE);
  url.search = new URLSearchParams(query).toString();
  // Never follow redirects with a bearer token.
  let response;
  try {
    response = await fetch(url, {
      headers: { Authorization: 'Bearer ' + bearer, Accept: 'application/json' },
      redirect: 'error', signal: AbortSignal.timeout(30_000),
    });
  } catch {
    throw new SetupError('Apple ' + label + ': request failed.');
  }
  if (!response.ok) {
    const hint = response.status === 401 ? 'Verify the matching active key, issuer and private file.'
      : response.status === 403 ? 'Review Team Key permissions.' : 'Review Apple API availability.';
    throw new SetupError('Apple ' + label + ': HTTP ' + response.status + '. ' + hint);
  }
  try {
    const data = (await response.json()).data;
    if (!Array.isArray(data)) throw Error();
    return data;
  } catch {
    throw new SetupError('Apple ' + label + ': unexpected response.');
  }
}

export async function preflight(args, key, get = appleGet, log = console.log) {
  const bearer = makeToken(key, args['key-id'], args['issuer-id']);
  for (const [path, field, label] of [
    ['/v1/apps', 'bundleId', 'app record'],
    ['/v1/bundleIds', 'identifier', 'registered bundle ID'],
  ]) {
    const rows = await get(path, { ['filter[' + field + ']']: args['bundle-id'], limit: '1' }, bearer, label);
    if (!rows.some(row => row?.attributes?.[field] === args['bundle-id'])) {
      throw new SetupError('Apple ' + label + ': matching bundle ID not found.');
    }
    log('Apple ' + label + ': matching record found.');
  }
  await get('/v1/certificates', { 'fields[certificates]': 'certificateType', limit: '1' }, bearer, 'certificate read permission');
  log('Apple certificate read permission confirmed.');
  log('Read-only checks passed. Team ID association and distribution signing still require Xcode verification.');
}

function runGh(args, input, label) {
  const result = spawnSync('gh', args, {
    input, timeout: 60_000, maxBuffer: 1_000_000, encoding: 'utf8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  if (result.error || result.status !== 0) throw new SetupError(label + ' failed.');
  return result.stdout;
}

export function githubGet(path) {
  try {
    const value = JSON.parse(runGh(['api', '--hostname', 'github.com', path], undefined, 'GitHub environment inspection'));
    if (!value || Array.isArray(value) || typeof value !== 'object') throw Error();
    return value;
  } catch {
    throw new SetupError('GitHub environment inspection failed or returned an unexpected response.');
  }
}

export function checkEnvironment(args, get = githubGet) {
  const path = 'repos/' + args.repo + '/environments/' + encodeURIComponent(args.environment);
  const env = get(path);
  const policy = env.deployment_branch_policy;
  if (!policy?.custom_branch_policies || policy.protected_branches) {
    throw new SetupError('Environment must restrict deployments to an explicitly selected release branch.');
  }
  const rules = get(path + '/deployment-branch-policies?per_page=100');
  const branches = rules.branch_policies;
  if (rules.total_count !== 1 || branches?.length !== 1 ||
      branches[0].name !== args['release-branch'] || branches[0].type !== 'branch') {
    throw new SetupError('Environment must allow exactly the specified branch, without tags or wildcard rules.');
  }
  if (!env.protection_rules?.some(rule => rule.type === 'required_reviewers' && rule.reviewers?.length)) {
    throw new SetupError('Required environment reviewers are not configured. Do not store this key until protected.');
  }
}

export function applySecrets(args, pem, { get = githubGet, run = runGh, log = console.log } = {}) {
  checkEnvironment(args, get);
  log('GitHub environment branch and reviewer checks passed.');
  for (const [name, data] of [
    ['APPLE_TEAM_ID', Buffer.from(args['team-id'])],
    ['ASC_KEY_ID', Buffer.from(args['key-id'])],
    ['ASC_ISSUER_ID', Buffer.from(args['issuer-id'])],
    ['ASC_PRIVATE_KEY', pem],
  ]) {
    try {
      run(['secret', 'set', name, '--app', 'actions', '--repo', 'github.com/' + args.repo, '--env', args.environment],
        data, 'Setting ' + name);
    } catch {
      throw new SetupError('Setting ' + name + ' failed. Earlier secrets may have been updated. Do not deploy; correct and rerun all four.');
    }
    log('Updated environment secret: ' + name);
  }
  log('Four environment secrets configured. No workflow was triggered by this tool.');
}

const usage = `Usage: node setup.mjs --bundle-id ID --team-id ID --key-id ID
  --issuer-id UUID --key-file PATH
  [--repo OWNER/REPO --environment NAME --release-branch BRANCH --apply]

By default, checks Apple credentials and app registration without modifying GitHub.
--apply explicitly writes the four secrets only after checking environment protection.
Node 22+ required; GitHub CLI required only for --apply.
`;

export function parseOptions(argv) {
  let values;
  try {
    ({ values } = parseArgs({ args: argv, options: {
      'bundle-id': { type: 'string' }, 'team-id': { type: 'string' },
      'key-id': { type: 'string' }, 'issuer-id': { type: 'string' },
      'key-file': { type: 'string' }, repo: { type: 'string' },
      environment: { type: 'string' }, 'release-branch': { type: 'string' },
      apply: { type: 'boolean', default: false }, help: { type: 'boolean', short: 'h' },
    }, strict: true, allowPositionals: false }));
  } catch {
    throw new SetupError('Invalid options. Run with --help.');
  }
  if (values.help) return values;
  if (!/^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$/.test(values['bundle-id'] ?? '')) {
    throw new SetupError('Provide a valid explicit --bundle-id.');
  }
  if (!['team-id', 'key-id'].every(k => /^[A-Z0-9]{10}$/.test(values[k] ?? ''))) {
    throw new SetupError('Team ID and Key ID must each be 10 uppercase letters/digits.');
  }
  if (!/^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$/.test(values['issuer-id'] ?? '')) {
    throw new SetupError('Issuer ID must be a UUID.');
  }
  if (!values['key-file']) throw new SetupError('Provide --key-file with the path to the local key.');
  if (values.apply) {
    if (!/^[A-Za-z0-9-]+\/[A-Za-z0-9_.-]+$/.test(values.repo ?? '')) {
      throw new SetupError('--apply requires --repo owner/repository.');
    }
    if (!values.environment || values.environment.startsWith('-') || !values['release-branch'] ||
        /[*?\[\]]/.test(values['release-branch'])) {
      throw new SetupError('--apply requires an existing --environment and exact --release-branch.');
    }
  }
  return values;
}

export async function main(argv, { get = appleGet, apply = applySecrets, log = console.log } = {}) {
  const args = parseOptions(argv);
  if (args.help) { log(usage); return; }
  let raw;
  try {
    const file = await open(args['key-file'], 'r');
    try {
      if (!(await file.stat()).isFile()) throw Error();
      const buffer = Buffer.alloc(MAX_KEY_BYTES + 1);
      let offset = 0;
      while (offset < buffer.length) {
        const { bytesRead } = await file.read(buffer, offset, buffer.length - offset, offset);
        if (!bytesRead) break;
        offset += bytesRead;
      }
      raw = buffer.subarray(0, offset);
    } finally { await file.close(); }
  } catch {
    throw new SetupError('Unable to read local key file.');
  }
  const { key, pem } = normalizeKey(raw);
  log('Private key format and P-256 cryptographic validation passed.');
  await preflight(args, key, get, log);
  if (args.apply) apply(args, pem);
  else log('Check-only mode: no GitHub secrets or settings changed.');
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    await main(process.argv.slice(2));
  } catch (error) {
    // Only emit our fixed diagnostics, never raw errors from crypto, file, or network APIs.
    console.error(error instanceof SetupError ? error.message : 'Unable to complete setup.');
    process.exitCode = 1;
  }
}
