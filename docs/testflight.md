# Refuel internal beta release

## Readiness gates

1. Review the stacked changes in dependency order. Ensure simulator checks pass on the full tip and each PR.
2. Run the unsigned Release archive check using `bash scripts/archive-ios.sh` on macOS/Xcode. The GitHub Actions workflow also verifies the generic iOS Release build for relevant PRs without credentials. This confirms archive structure, bundle identity, HealthKit read-purpose text and presence of the privacy manifest, not signing or App Store acceptance.
3. Confirm the final bundle identifier (proposed `app.therefuel.Refuel`), minimum OS (17), version and increasing build number. Use the Apple team associated with the app. Check Apple's current Xcode/SDK upload requirements before distributing.
4. Run on a physical iPhone/iPad with HealthKit capability enabled before a beta upload.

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

In [App Store Connect → Users and Access → Integrations](https://appstoreconnect.apple.com/access/integrations/api), use **Team Keys**, not an Individual Key (the latter cannot access provisioning endpoints). The account holder must already have API access or request it and review the terms. Generate a dedicated **Refuel CI** key with the Developer role initially, which can upload builds. Provisioning and cloud signing permissions may require an approved additional role or signing setup; investigate an actual authorization error instead of blindly granting Admin access. Team keys are usable across the apps on the team within their role, so this requires owner approval.

Download the private `.p8` file once to a trusted location. Record the Issuer ID and Key ID. Add these four **environment secrets** to the protected GitHub environment (not organization or repository-level secrets):

| Secret | Value |
| --- | --- |
| APPLE_TEAM_ID | 10-character Apple developer Team ID |
| ASC_KEY_ID | App Store Connect Team API key ID |
| ASC_ISSUER_ID | Team key Issuer ID (UUID) |
| ASC_PRIVATE_KEY | Entire contents of the downloaded .p8 file, including BEGIN/END PRIVATE KEY lines, or Base64 of the entire file |

Never put the private key, passwords or credentials in chat, source code, issues, public files, screenshots, CI logs or repository secrets available to PR workflows. On iPhone, if a text conversion Shortcut copies the filename, use **Select File → Base64 Encode (the File output, not Name) → Copy to Clipboard**. Base64 of a PEM file starts with `LS0tLS1CRUdJTi`; paste the whole encoded value into the same ASC_PRIVATE_KEY environment secret. Base64 is encoding, not encryption. The publishing script decodes it in a temporary protected file and rejects filename-only input. Alternatively use a trusted local text editor; never use an online converter. Store the backup securely, clear the clipboard when finished, and delete unnecessary copies.

### 4. Launch the first build only when ready

Once the environment is protected, the app record exists and the credentials are set, create `beta/internal` at the reviewed deployment PR's head commit. This starts the workflow on that branch even though the other PRs are unmerged. The verification job runs without Apple credentials. A parallel Linux job performs read-only credential checks using the protected environment. Review the deployment requests on [Actions](https://github.com/therefuel/therefuel.app/actions) and approve only the reviewed beta/internal revision if an approval is requested. Both verification and credential preflight must succeed before the protected publishing job can begin. The two credentialed jobs may each require environment approval. Both write secrets only to temporary protected key files and clean them up after the job. No signed binary, credential or account metadata is published as an Actions artifact.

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


If a signing job is cancelled with no assigned runner or step logs, that job has not reached the Apple API. The Linux preflight still provides independent diagnostics. Both verification and signing use the standard macOS 26 hosted image. The publish script rejects an iOS SDK older than 26 and retains the environment and branch restrictions; a successful preflight does not prove that Apple permits distribution signing. Queue availability is not guaranteed.
