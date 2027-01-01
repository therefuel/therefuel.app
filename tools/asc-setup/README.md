# App Store Connect Team Key setup

A portable, dependency-free Node CLI that validates App Store Connect credentials and optionally installs them into a protected GitHub Actions environment. Use it with any iOS app or GitHub.com repository. It does not build, sign, or submit an app, create a repository, or change environment permissions.

## Requirements

- Node.js 22 or newer. No npm dependencies, Python, or separate OpenSSL installation.
- An Apple Developer Program team, an explicit app identifier with the required capabilities, and a matching App Store Connect app record.
- An active **Team API Key**, its original downloaded .p8 file, Key ID, Team ID, and Issuer ID. An individual API key is not supported for this provisioning flow.
- For the optional write mode: GitHub CLI (`gh`) authenticated to GitHub.com, with permission to inspect the target environment and manage its Action secrets. The environment must already restrict deployment to one exact release branch and require reviewers.

For automatic cloud signing, the key needs suitable distribution permissions. Prefer least privilege; an Admin Team Key has broad team-wide access. Successful read-only preflight does not establish distribution authorization or ownership of the supplied Team ID.

## 1. Check only (default)

Copy the folder anywhere, then run from the folder containing `setup.mjs`:

```bash
node setup.mjs \
  --bundle-id com.example.app \
  --team-id YOURTEAMID \
  --key-id KEYID12345 \
  --issuer-id 00000000-0000-4000-8000-000000000000 \
  --key-file /secure/path/AuthKey.p8
```

Replace all example values. The utility reads the key from the file, normalizes PEM whitespace (or accepts outer Base64 of the file), validates the EC P-256 key using Node crypto, generates an ES256 JWT, and makes read-only Apple API requests for the matching app, explicit bundle identifier, and certificate-list permission. It never prints a key, bearer token, or response body.

### 2. Configure GitHub (explicit opt-in)

Append the following flags to the preceding command:

```bash
--repo owner/repository --environment internal-testflight \
--release-branch release/internal --apply
```

Before writing anything, the tool checks that the environment exists, permits only the given exact branch (no tags or wildcard rules), and has required reviewers. Independently review self-review, administrator bypass, repository permissions, and workflow code before storing a key. If the necessary protection controls are unavailable, use check-only mode rather than bypassing protections.

The tool writes these environment secrets using GitHub CLI stdin:

| Secret | Source |
| --- | --- |
| APPLE_TEAM_ID | Developer membership Team ID |
| ASC_KEY_ID | Team Key ID |
| ASC_ISSUER_ID | Team Issuer ID |
| ASC_PRIVATE_KEY | Canonical PKCS#8 PEM from the local file |

Secret writes are sequential, not transactional. If one fails, earlier values may already have changed; stop deployment and rerun the complete command after correcting the issue. No workflow is started.

## Parameters

| Flag | Required | Description |
| --- | --- | --- |
| `--bundle-id` | Yes | Exact app identifier |
| `--team-id` | Yes | Ten-character Apple Developer Team ID |
| `--key-id` | Yes | Ten-character Team Key ID |
| `--issuer-id` | Yes | Issuer UUID for the team |
| `--key-file` | Yes | Path to the original local key file, never the key value |
| `--repo` | With apply | GitHub.com owner/repository |
| `--environment` | With apply | Existing protected environment |
| `--release-branch` | With apply | Exact selected release branch |
| `--apply` | No | Explicitly enable GitHub secret writes |
| `--help` | No | Print help |

## Testing

```bash
node --test setup.test.mjs
# or: npm test
```

The tests generate a disposable EC key, verify the JWT signature, and mock remote Apple and GitHub operations. No real credentials or network calls are needed. Real distribution signing and optional GitHub secret writes must be verified separately.

## Troubleshooting

- **Invalid PEM/Base64:** use the original Apple download rather than a copied filename or an online converter. Raw PEM must include the exact five-hyphen BEGIN/END delimiters.
- **HTTP 401:** check that the Key ID, Issuer ID and private file belong to the same active Team Key.
- **HTTP 403:** review permissions. Do not blindly escalate privileges.
- **Missing app:** check the bundle ID and team selected in the Apple portals.
- **Environment protection error:** configure the exact branch and required reviewers before using `--apply`.
- **Cloud signing failure after a successful check:** this tool validates credential access, not distribution provisioning or signing rights. Check Xcode signing output and Apple's distribution authorization.
- Use the protected CI preflight before allocating a signing runner. A queued or canceled runner with no executed steps is not evidence that credentials are wrong.

Keep the .p8 file in secure storage, outside Git and any shared project folder. Never paste it into chat, screenshots, logs or command-line arguments. Revoke temporary broad-access keys when no longer needed.

References: [Apple Team Keys](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/), [Apple cloud-managed certificates](https://developer.apple.com/help/account/certificates/cloud-managed-certificates/), [GitHub CLI secret set](https://cli.github.com/manual/gh_secret_set), [GitHub deployment branch policies](https://docs.github.com/en/rest/deployments/branch-policies).
