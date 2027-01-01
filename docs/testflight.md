# Refuel internal beta release

## Readiness gates

1. Review the stacked changes in dependency order. Ensure simulator checks pass on the full tip and each PR.
2. Run the unsigned Release archive check using `bash scripts/archive-ios.sh` on macOS/Xcode. The GitHub Actions workflow also verifies the generic iOS Release build for relevant PRs without credentials. This confirms archive structure, bundle identity, both HealthKit purpose strings and presence of the privacy manifest, not signing or App Store acceptance.
3. Confirm the registered bundle identifier (`app.therefuel.Refuel`), minimum OS (17), version and increasing build number. Use the Apple team associated with the app. Check Apple's current Xcode/SDK upload requirements before distributing.
4. Run on a physical iPhone/iPad with HealthKit capability enabled before expanding beta testing. The first internal TestFlight installation enables this device acceptance step when a Mac is unavailable.

## Device acceptance

- Launch offline and verify that no Refuel account or backend is required.
- Test in light/dark appearance, large accessibility text and VoiceOver; verify all accessible labels, target sizes and chart navigation on iPhone and iPad.
- Start with synthetic/manual entries. Check edit/delete, previous-day navigation, source separation, duration and timezone boundaries, empty data and explicit zero.
- Grant selected Apple Health reads; test partial or denied access, repeated foreground sync, deletion propagation, and local disconnect. Compare observed source labels to Apple Health. Confirm with actual apps whether Stelo, Oura, Hume and Cronometer provide the supported samples; Refuel does not guarantee vendor interoperability.
- Test Cronometer daily CSV against a real export *locally*, check import previews and repeat imports/updates; never commit personal exports or attach them to public PRs.
- Exercise JSON export/restore/duplicate detection. Check that backups are excluded, raw exported files are explicitly user-directed, and local deletion does not delete the upstream Health record.
- Reinstall/update only with synthetic data or after preserving a verified backup; validate the v1/v2 migrations on a test copy. Refuel cannot observe whether a sensor is live or whether a HealthKit read was denied simply from no samples.
- Review data protection and privacy disclosures, including dependencies, against the finished app. Never include actual health measurements, medication notes or identifying screenshots in GitHub or beta feedback.

## Prepare the Apple account (owner action)

An active Apple Developer Program membership is needed for TestFlight. Confirm the signing team in Xcode, register the App ID with HealthKit enabled, and create a matching App Store Connect app record (or use the Organizer flow when prompted). Do not put your certificate, provisioning profile, App Store Connect API private key, or credentials into Git. Do not automatically accept legal agreements or create external testing groups.

## First internal TestFlight build from Xcode

1. Check out the final approved stack tip or merged main in your local clone, open `Refuel.xcodeproj`.
2. Select the Refuel scheme, set the correct developer team in Signing & Capabilities, and verify the app bundle ID, HealthKit capability and unique build number.
3. Select a generic iOS device destination and choose **Product → Archive** to make a properly signed Release archive.
4. In Xcode Organizer, validate the archive and use **Distribute App → TestFlight Internal Only**. This restricts that build to internal testing groups. If external beta testing or App Store submission is later wanted, upload a separate build using the appropriate App Store Connect distribution option.
5. In App Store Connect, wait for processing; review encryption/privacy answers based on the actual build, add the build to an internal test group, and install it from TestFlight on the device.

The local Xcode route above is available if needed. The separate phone-only workflow below signs and uploads only after the owner configures a restricted environment and approves the dedicated release-branch deployment. An unsigned CI archive cannot be installed and is not evidence of a successful App Store Connect upload. It never submits a build for public release.

References:
- [Apple: Distributing your app for beta testing and releases](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases)
- [Apple: TestFlight internal testers](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers)

## Phone-only first beta via GitHub Actions

This optional path avoids a personal Mac. The new workflow verifies the project with an iOS 26+ SDK on a GitHub-hosted Mac, then signs and uploads **internal testing only** from the dedicated `beta/internal` branch. It does not publish to the App Store, invite external testers, deploy a web backend, or access any health data. The unsigned workflow above remains useful for reviews. This automated signing path requires the first actual credentialed run to validate Apple's team permissions.

### 1. Register Refuel and create the app record

From Safari, open [Apple Developer identifiers](https://developer.apple.com/account/resources/identifiers/list). Register an explicit App ID, description `Refuel`, bundle ID `app.therefuel.Refuel`, with HealthKit enabled. Do not enable unrelated capabilities. Find the 10-character Team ID under [Membership details](https://developer.apple.com/account/).

In [App Store Connect Apps](https://appstoreconnect.apple.com/apps), add an iOS app with:

- Name: Refuel (if unavailable, choose an available variation before proceeding).
- Primary language: English (U.S.).
- Bundle ID: app.therefuel.Refuel.
- SKU: REFUEL-IOS.
- User access: restrict to intended team members if applicable.

The account holder should review any agreements Apple requires, rather than delegating acceptance. The record is not a public App Store listing.

### 2. Protect the deployment environment BEFORE adding credentials

In [GitHub repository environments](https://github.com/therefuel/therefuel.app/settings/environments), create `internal-testflight`. Require yourself (or a trusted teammate) as a deployment reviewer, require approval, and disable admin bypass where available. If you are the sole reviewer, do not enable prevention of self-review or you will be unable to approve your own requested deployment.

Under deployment branches and tags, select **Selected branches and tags** and add an exact **branch** rule for `beta/internal`. Do not allow all branches, tags, forks or PR refs. Review the full stack tip and deployment code before creating/updating that release branch. No PR event is eligible for the credentialed job. A team API key is not scoped to this one app; use a dedicated minimally privileged key, rotate/revoke it when no longer needed, and do not give repository-wide access to it. If the environment protections are unavailable, pause rather than use repository-wide secrets.

### 3. Configure an Apple team API key

In [App Store Connect → Users and Access → Integrations](https://appstoreconnect.apple.com/access/integrations/api), use **Team Keys**, not an Individual Key (the latter cannot access provisioning endpoints). The account holder must already have API access or request it and review the terms. For upload-only automation, use a dedicated minimally privileged Team Key. In the initial Refuel rollout a Developer key authenticated and produced a signed archive, but distribution failed with `Cloud signing permission error` and missing distribution profiles. For temporary automatic cloud signing, the owner approved a separate **Refuel TestFlight Signing** Team Key with the Admin role; this key subsequently passed the Linux credential preflight. The Admin key later produced a signed archive and reached Apple's server-side validation; successful TestFlight upload must still be verified. Admin has broad team-wide access, not just access to Refuel; use it only in the restricted environment, revoke it when no longer needed, and prefer a dedicated distribution certificate/profile with a lower-privilege upload key for ongoing CI. Apple does not allow editing Team Key access level after creation; a role change requires a new key and matching private file.

Download the private `.p8` file once to a trusted location. Record the Issuer ID and Key ID. Add these four **environment secrets** to the protected GitHub environment (not organization or repository-level secrets):

| Secret | Value |
| --- | --- |
| APPLE_TEAM_ID | 10-character Apple developer Team ID |
| ASC_KEY_ID | App Store Connect Team API key ID |
| ASC_ISSUER_ID | Team key Issuer ID (UUID) |
| ASC_PRIVATE_KEY | Entire contents of the downloaded .p8 file, including BEGIN/END PRIVATE KEY lines, or Base64 of the entire file |

Never put the private key, passwords or credentials in chat, source code, issues, public files, screenshots, CI logs or repository secrets available to PR workflows. On iPhone, if a text conversion Shortcut copies the filename, use **Select File → Base64 Encode (the File output, not Name) → Copy to Clipboard**. Base64 of a PEM file starts with `LS0tLS1CRUdJTi`; paste the whole encoded value into the same ASC_PRIVATE_KEY environment secret. Base64 is encoding, not encryption. The publishing script decodes it in a temporary protected file and rejects filename-only input. Alternatively use a trusted local text editor; never use an online converter. Store the backup securely, clear the clipboard when finished, and delete unnecessary copies.

### 4. Launch the first build only when ready

Once the environment is protected, the app record exists and the credentials are set, create `beta/internal` at the reviewed deployment PR's head commit. This starts the workflow on that branch even though the other PRs are unmerged. Pull requests run verification without Apple credentials. For a release, a Linux job performs read-only credential checks using the protected environment first. After it passes, one macOS job runs exact-revision verification, simulator tests, unsigned archive validation and script tests, then signs and uploads only if every preceding step succeeds. Apple secrets are mapped into the signing step only. Review deployment requests on [Actions](https://github.com/therefuel/therefuel.app/actions) and approve only the reviewed beta/internal revision if requested. The two environment jobs may each require approval. Both write secrets only to temporary protected key files and clean them up after the job. No signed binary, credential or account metadata is published as an Actions artifact.

`workflow_dispatch` is also available once the same workflow exists on the default branch. Select `beta/internal` to deploy; other branches run verification only. Future selected releases can advance `beta/internal` to reviewed commits. Do not rewrite it casually: each push requests a new release. Build numbers use the workflow's run number and attempt; avoid uploading overlapping manually assigned build numbers for the same version.

### 5. Install on the device

Wait for Apple to process the build, complete any required compliance questions based on the actual app, and choose the processed build in an internal TestFlight group containing your account. Install via [TestFlight](https://apps.apple.com/us/app/testflight/id899247664). The internal-only flag means this build cannot be distributed externally or submitted as an App Store release. Each build still requires successful signing and processing before installation.

Official references:
- [Apple: Register an App ID](https://developer.apple.com/help/account/identifiers/register-an-app-id/)
- [Apple: Add a new app](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/)
- [Apple: Creating API keys](https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api)
- [Apple: Cloud-managed certificates](https://developer.apple.com/help/account/certificates/cloud-managed-certificates/)
- [Apple: Cloud signing from xcodebuild](https://developer.apple.com/videos/play/wwdc2021/10204/)
- [GitHub: Deployments and environments](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments)

### Signing diagnostics

If Xcode reports "No Account for Team" or a missing provisioning profile, verify that APPLE_TEAM_ID is the actual Team ID under Apple Developer Membership and all ASC identifiers/key come from the same active team key. The publishing script performs read-only authenticated checks for the registered App Store Connect record, explicit bundle identifier, and certificate-list permission before archiving. A successful read does not establish permission to create certificates or sign. HTTP 401 suggests an invalid or mismatched credential; HTTP 403 indicates a permission/access problem. No tokens, response bodies or actual certificate assets are printed. If provisioning still fails despite successful checks, review Apple cloud-signing permissions or use a dedicated distribution signing asset; do not blindly increase key permissions.


If a signing job is cancelled with no assigned runner or step logs, that job has not reached the Apple API. The Linux preflight still provides independent diagnostics. After repeated macOS allocation cancellations, the release uses one macOS 15 runner with Xcode 26.3 explicitly selected for verification and signing (PR-only checks still use macOS 26). All verification steps must pass before the signing step receives mapped signing credentials. The publish script rejects an iOS SDK older than 26 and retains the environment and branch restrictions; a successful preflight does not prove that Apple permits distribution signing. Queue availability is not guaranteed.


## Repeatable credential setup and recovery runbook

### Known-good credential preflight (2027-01-01)

The first successful check with the new Admin Team Key is [workflow run 53180978730, Linux job 164694089273](https://github.com/therefuel/therefuel.app/actions/runs/53180978730/job/164694089273). After correcting the stored PEM header/footer, the job reported:

- Private key format accepted.
- Private key passed OpenSSL validation.
- Matching App Store Connect app record and registered bundle ID found.
- Signing certificate read permission confirmed.
- Apple credential preflight passed.

This proves the submitted key is valid and can authenticate to the intended app; it does not prove distribution signing permission or prove that a build has reached TestFlight. Complete those checks and record the installable build before declaring the initial release successful.

### HealthKit privacy validation (2027-01-01)

In [workflow run 53180978730, signing job 164696963164](https://github.com/therefuel/therefuel.app/actions/runs/53180978730/job/164696963164), Apple authentication and the signed archive succeeded, but export/upload was rejected because the generated app Info.plist lacked `NSHealthUpdateUsageDescription` (exit code 70). This is an app metadata validation error, not a credentials or runner problem.

Both Debug and Release app configurations now provide:

- `NSHealthShareUsageDescription`: Refuel reads the selected health measurements to help you explore your data privately on this device.
- `NSHealthUpdateUsageDescription`: Refuel uses Apple Health for reading selected measurements for your private dashboard. Refuel does not write data to Apple Health.

The HealthKit importer remains read-only (`requestAuthorization(toShare: [], read: types)`). Adding the purpose string does not grant write permissions or request access to write health data. Both `scripts/archive-ios.sh` and `scripts/publish-testflight.sh` now check that the built archive contains nonempty values for both purpose strings before attempting upload.

The corrected deployment is [workflow run 53186320921](https://github.com/therefuel/therefuel.app/actions/runs/53186320921). Final export and device installation are not yet confirmed.

### Owner checklist (one-time, or when rotating keys)

- [ ] Active Apple Developer membership; correct team selected in both Apple portals.
- [ ] Explicit App ID `app.therefuel.Refuel` with HealthKit enabled and matching App Store Connect iOS record.
- [ ] Team Key (not Individual Key) generated with intended role; original .p8 securely stored.
- [ ] `internal-testflight` environment restricted to `beta/internal`; review/approval controls enabled where supported (verify actual settings, not just the workflow declaration).
- [ ] All four environment secrets set; Team ID is the developer team identifier, Key ID belongs to the exact downloaded .p8, Issuer ID belongs to the same team.
- [ ] Credential check green before retrying distribution; check matching commit and build number.
- [ ] Both HealthKit purpose strings exist in the generated archive and accurately describe actual data access; no write authorization requested unless a future feature explicitly requires it.
- [ ] Signed archive and export/upload green, Apple processing complete, internal group assigned, app installed on device.

### Portable setup tool (any iOS app and GitHub repository)

The standalone Node utility lives in [tools/asc-setup](../tools/asc-setup/README.md). Copy that folder anywhere; no Python, external OpenSSL, npm dependencies, or Refuel checkout is required. Node 22+ is required (GitHub CLI only for optional secret writes). Run `node setup.mjs --help` from that folder. The utility defaults to read-only Apple credential checks, accepts the bundle ID, developer Team ID, key ID, issuer ID and key path as explicit parameters, and can optionally write the four standard secrets to a protected GitHub environment with `--apply` and explicit repository/environment/release-branch parameters. See its README for full usage, protections and tests.

### Preferred Mac/CLI method: no copy/paste of the private key

Use an authenticated GitHub CLI with permission to manage the restricted environment. Use the original .p8 file—not a screenshot, filename or URL. Run these commands locally from a trusted terminal; do not run with shell tracing enabled.

```bash
# Replace this example path with the actual downloaded key file.
key="$HOME/Downloads/AuthKey_EXAMPLE.p8"
openssl pkey -in "$key" -noout &&
gh secret set ASC_PRIVATE_KEY --app actions --env internal-testflight \
  --repo therefuel/therefuel.app < "$key"
```

The direct stdin method avoids exposing the secret in shell history or corrupting PEM with clipboard formatting. Do not pass the private key in a command argument. See [GitHub CLI secret set](https://cli.github.com/manual/gh_secret_set). For a key rotation, also update `ASC_KEY_ID` to match the new file; the issuer and team IDs stay unchanged only if the team is unchanged. Verify/review the environment before storing an Admin key.

### iPhone-only procedure

1. In Files, duplicate your original .p8 if required to open it in a trusted text viewer, then rename the duplicate to .txt. Renaming does not change the contents.
2. Copy the complete raw PEM, including both delimiters. In the secret editor, confirm the first and last lines are exactly `-----BEGIN PRIVATE KEY-----` and `-----END PRIVATE KEY-----` (five ASCII hyphens on each side; no quotes, smart punctuation or other text). The body between them must be the complete original Base64 payload. Do not type or alter the body.
3. Save only to the `ASC_PRIVATE_KEY` environment secret. Do not paste the key into chat, a web converter, an issue, Notes synced to an untrusted account, or a screenshot. Clear the clipboard and remove unnecessary copies.
4. An alternative is Base64 of the entire .p8 file, only if the Shortcut actually receives the selected **File** and not its Name. The encoded PEM starts with `LS0tLS1CRUdJTi`. The prefix check alone is not cryptographic validation.
5. On rotation, update the matching Key ID as well. If the Linux preflight says the raw PEM or outer Base64 is invalid, check exact ASCII boundaries first instead of regenerating the key.

### How to retry without guesswork

Open [GitHub Actions](https://github.com/therefuel/therefuel.app/actions), select the latest reviewed `beta/internal` run, and inspect the job **Check Apple credentials on Linux**. After correcting a secret, rerun the failed job, or rerun failed jobs if verification also failed or was canceled. GitHub environment secrets are read when a job starts; the rerun can pick up updates without a new code commit. Do not re-run an old run if the release branch has advanced: the workflow checks the exact event SHA and rejects a moved branch. Do not rerun a queued/in-progress job.

| Error or state | Meaning | Action |
| --- | --- | --- |
| Missing required environment secret | Secret unavailable to the job | Check environment name, secret name and branch access. |
| Invalid signing identifiers | Team ID, Key ID or Issuer ID has the wrong shape | Compare against the corresponding Apple portal values; never print secret values. |
| Input is neither raw PEM nor valid outer Base64 | Exact opening delimiter not recognized and outer Base64 decoding failed | Re-copy original file; correct literal ASCII header/footer; remove wrappers/quotes. |
| PEM header/footer not detected | Decoded file is not complete PEM | Confirm entire file rather than filename or partial selection. |
| PEM payload is not valid Base64 | Payload corrupted or incomplete | Re-copy original contents; do not manually repair key body. |
| OpenSSL validation failed | PEM syntax was accepted but cryptographic key is invalid | Verify original downloaded key locally; do not disable validation. |
| Apple HTTP 401 | Apple rejected authentication | Confirm Key ID, issuer, active key and matching .p8. |
| Apple HTTP 403 | Key lacks endpoint authorization | Review Team Key role and account permissions; don't blindly escalate. |
| No Account for Team | Wrong team or provisioning authorization | Compare Apple Membership Team ID to the correct team and ensure the app is registered on it. |
| Cloud signing permission error / missing distribution profile after archive success | Distribution authorization or provisioning issue | Review cloud signing permissions or use dedicated distribution assets. A successful certificate read is not proof of signing permission. |
| Job queued, canceled with no steps/logs | Runner allocation or deployment gating; no evidence of failure in the key | Check pending approvals and runner availability. Use Linux diagnostic job independently; don't rotate keys or repeatedly restart queued jobs. |
| Missing purpose string in Info.plist (NSHealthUpdateUsageDescription) | Apple's server-side validation requires both HealthKit purpose descriptions even for the read-only importer | Check the generated app Info.plist in Debug and Release; include accurate descriptions that do not claim write access. The archive scripts now require both strings before upload. |
| Upload succeeds | Build sent to Apple, not necessarily installable yet | Confirm processing, compliance answers and internal test group assignment in App Store Connect. |

### Existing automation and guardrails

- `scripts/materialize-asc-key.py` normalizes whitespace, validates Base64 and writes a mode-0600 temporary PEM. Diagnostic messages are fixed labels, never key material.
- `scripts/check-asc-access.py` creates a short-lived JWT and reads only the matching Apple app record, registered bundle ID and certificate-list permission; it does not print tokens or response bodies.
- `scripts/test-materialize-asc-key.py` and `scripts/test-check-asc-access.py` test synthetic inputs, no production credentials required.
- `.github/workflows/testflight.yml` runs the Linux check first, then one macOS release job that must pass verification before signing; only the exact beta release branch can use the environment. `scripts/publish-testflight.sh` repeats validation, verifies HealthKit entitlement and requires internal-only export. No signing assets are exported as artifacts.
- For future CI changes, run `bash -n scripts/publish-testflight.sh`, `python3 scripts/test-materialize-asc-key.py` and `python3 scripts/test-check-asc-access.py` before pushing a reviewed release. Keep signing secrets out of PR checks and never remove the internal-only export guard to work around an error.

### After the first successful installation

Record the successful workflow run, build number, Apple processing state and iPhone/iPad smoke-test results without including any health data. Revoke temporary broad-access credentials once they are no longer required, and plan a least-privilege distribution certificate/profile workflow for routine releases.


## Export compliance and automatic internal distribution

Refuel's current app uses iOS file protection, Apple's built-in CryptoKit SHA-256 hashing for import identifiers, and ordinary GRDB/SQLite storage. It does not implement custom encryption or link a separate encryption library. Based on this configuration, the app declares `ITSAppUsesNonExemptEncryption = false` (Boolean) in `Refuel/Info.plist`, merged into both Debug and Release builds by Xcode. Apple explains the declaration in [Complying with Encryption Export Regulations](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations).

Both archive scripts inspect the packaged Info.plist and fail before upload if this Boolean is missing or not false. This is a Refuel-specific declaration, not a safe default for unrelated apps; reassess it and update the checks if encryption or dependencies change. The declaration addresses Apple's export documentation prompt and does not replace any other applicable legal reporting or App Store review obligations.

For already-uploaded builds missing the key, complete export compliance in App Store Connect manually. For fresh builds with the key, enable Automatic Distribution on the Internal Testing group and Automatic Updates for Refuel in the TestFlight app. The new metadata should remove the recurring encryption-question blocker for eligible future builds, but Apple processing and any other required steps still apply.
