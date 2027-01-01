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

This repository does not sign, upload or submit builds automatically. The first internal beta deliberately uses local signing and an owner-controlled upload. A future CI upload workflow can be designed with narrowly scoped credentials and explicit approval after the team/app record is configured. An unsigned CI archive cannot be installed and is not evidence of a successful App Store Connect upload.

References:
- [Apple: Distributing your app for beta testing and releases](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases)
- [Apple: TestFlight internal testers](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers)
