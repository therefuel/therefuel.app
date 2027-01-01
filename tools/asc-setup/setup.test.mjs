import { test } from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync, verify } from 'node:crypto';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { normalizeKey, makeToken, parseOptions, main, applySecrets, SetupError } from './setup.mjs';

const { privateKey, publicKey } = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
const pem = Buffer.from(privateKey.export({ format: 'pem', type: 'pkcs8' }));
const flags = ['--bundle-id', 'com.example.app', '--team-id', 'SYNTHETIC1', '--key-id', 'SYNTHETIC2',
  '--issuer-id', '00000000-0000-4000-8000-000000000000'];
const applyFlags = ['--repo', 'example/mobile', '--environment', 'internal', '--release-branch', 'release/internal', '--apply'];

test('normalizes raw, flattened, BOM-prefixed and nested Base64 PEM', () => {
  for (const input of [pem, Buffer.from(pem.toString().replace(/\n/g, ' ')),
    Buffer.concat([Buffer.from([0xef, 0xbb, 0xbf]), pem]), Buffer.from(pem.toString('base64'))]) {
    assert.deepEqual(normalizeKey(input).pem, pem);
  }
});

test('rejects names, corrupt data, non-keys and wrong curves', () => {
  const other = generateKeyPairSync('ec', { namedCurve: 'secp384r1' }).privateKey.export({ format: 'pem', type: 'pkcs8' });
  for (const input of ['', 'AuthKey_EXAMPLE.p8', '-----BEGIN PRIVATE KEY-----\ninvalid!\n-----END PRIVATE KEY-----',
    '-----BEGIN PRIVATE KEY-----\nYWJj\n-----END PRIVATE KEY-----', other]) {
    assert.throws(() => normalizeKey(Buffer.from(input)), SetupError);
  }
});

test('ES256 JWT is a valid 64-byte raw signature', () => {
  const [head, claims, signature] = makeToken(privateKey, 'SYNTHETIC2', 'synthetic-issuer', 123).split('.');
  assert.equal(JSON.parse(Buffer.from(head, 'base64url')).kid, 'SYNTHETIC2');
  assert.equal(JSON.parse(Buffer.from(claims, 'base64url')).exp, 243);
  assert.equal(Buffer.from(signature, 'base64url').length, 64);
  assert.equal(verify('sha256', Buffer.from(head + '.' + claims),
    { key: publicKey, dsaEncoding: 'ieee-p1363' }, Buffer.from(signature, 'base64url')), true);
});

test('default preflight selects supplied bundle and never mutates GitHub', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'asc-test-'));
  try {
    const path = join(dir, 'key.p8');
    await writeFile(path, pem, { mode: 0o600 });
    const seen = [], output = [];
    await main([...flags, '--key-file', path], {
      get: async (endpoint, query) => {
        seen.push(endpoint);
        if (endpoint === '/v1/apps') return [{ attributes: { bundleId: query['filter[bundleId]'] } }];
        if (endpoint === '/v1/bundleIds') return [{ attributes: { identifier: query['filter[identifier]'] } }];
        return [];
      },
      apply: () => assert.fail('Must not mutate GitHub'),
      log: value => output.push(value),
    });
    assert.deepEqual(seen, ['/v1/apps', '/v1/bundleIds', '/v1/certificates']);
    assert.ok(output.some(v => v.includes('Check-only')));
    assert.ok(!output.join('\n').includes(pem.toString()));
  } finally { await rm(dir, { recursive: true, force: true }); }
});

const env = { deployment_branch_policy: { custom_branch_policies: true, protected_branches: false },
  protection_rules: [{ type: 'required_reviewers', reviewers: [{ type: 'User' }] }] };
const policies = { total_count: 1, branch_policies: [{ name: 'release/internal', type: 'branch' }] };
const options = parseOptions([...flags, '--key-file', 'fake.p8', ...applyFlags]);

test('requires explicit parameters for apply', () => {
  assert.throws(() => parseOptions([...flags, '--key-file', 'fake.p8', '--apply']), SetupError);
});

test('apply checks exact protection and uses stdin only', () => {
  const calls = [];
  applySecrets(options, pem, {
    get: path => path.includes('branch-policies') ? policies : env,
    run: (argv, input) => calls.push([argv, input]),
    log: () => {},
  });
  assert.deepEqual(calls.map(call => call[0][2]), ['APPLE_TEAM_ID', 'ASC_KEY_ID', 'ASC_ISSUER_ID', 'ASC_PRIVATE_KEY']);
  assert.deepEqual(calls[3][1], pem);
  assert.ok(!calls[3][0].join(' ').includes(pem.toString()));
  assert.ok(calls.every(([argv]) => argv.includes('github.com/example/mobile')));
});

test('refuses unprotected environments without writing anything', () => {
  const noWrite = () => assert.fail('Must not write');
  for (const bad of [
    { ...env, protection_rules: [] },
    { ...env, deployment_branch_policy: { custom_branch_policies: false } },
  ]) {
    assert.throws(() => applySecrets(options, pem, { get: p => p.includes('branch-policies') ? policies : bad, run: noWrite, log: () => {} }), SetupError);
  }
  assert.throws(() => applySecrets(options, pem, { get: p => p.includes('branch-policies') ? { ...policies, total_count: 2 } : env, run: noWrite, log: () => {} }), SetupError);
});
