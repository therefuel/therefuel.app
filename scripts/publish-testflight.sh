#!/usr/bin/env bash
# Upload an internal-only TestFlight build from the dedicated protected beta branch.
# Never run on a PR or with a personal login/password; no .ipa/key is uploaded as a CI artifact.
set -euo pipefail
set +x
cd "$(dirname "$0")/.."

# Defense in depth: reject accidental local/PR invocation.
if [[ "${GITHUB_REPOSITORY:-}" != "therefuel/therefuel.app" || "${GITHUB_REF:-}" != "refs/heads/beta/internal" ||
      ( "${GITHUB_EVENT_NAME:-}" != "push" && "${GITHUB_EVENT_NAME:-}" != "workflow_dispatch" ) ||
      "${GITHUB_ACTIONS:-}" != "true" ]]; then
  echo "Publishing is restricted to the reviewed beta/internal release branch in GitHub Actions." >&2
  exit 1
fi
for name in APPLE_TEAM_ID ASC_KEY_ID ASC_ISSUER_ID ASC_PRIVATE_KEY REFUEL_BUILD_NUMBER RUNNER_TEMP; do
  if [[ -z "${!name:-}" ]]; then
    echo "Missing required value: $name. Configure the protected internal-testflight environment." >&2
    exit 1
  fi
done
if ! [[ "$APPLE_TEAM_ID" =~ ^[A-Z0-9]{10}$ && "$ASC_KEY_ID" =~ ^[A-Z0-9]{10}$ &&
        "$ASC_ISSUER_ID" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ &&
        "$REFUEL_BUILD_NUMBER" =~ ^[1-9][0-9]{0,3}\.[1-9][0-9]?$ ]]; then
  echo "Invalid signing identifiers or build number. Verify the values without printing secrets." >&2
  exit 1
fi
if ! command -v xcodebuild >/dev/null; then
  echo "Xcode is required." >&2
  exit 1
fi
sdk="$(xcrun --sdk iphoneos --show-sdk-version)"
[[ "${sdk%%.*}" -ge 26 ]] || { echo "An iOS 26 or newer SDK is required." >&2; exit 1; }
xcodebuild -version
umask 077
work="$(mktemp -d "$RUNNER_TEMP/refuel-testflight.XXXXXX")"
cleanup() { rm -rf "$work"; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

key="$work/AuthKey.p8"
python3 scripts/materialize-asc-key.py "$key"
unset ASC_PRIVATE_KEY
chmod 600 "$key"
# Verify structure without printing private key material.
if ! openssl pkey -in "$key" -noout >/dev/null 2>&1; then
  echo "ASC_PRIVATE_KEY must contain a valid downloaded .p8 file (PEM text or Base64 of the complete file)." >&2
  exit 1
fi

# Verify read-only API access before trying to create a signed archive.
python3 scripts/check-asc-access.py "$key"

options="$work/ExportOptions.plist"
python3 - "$options" "$APPLE_TEAM_ID" <<'PY'
import plistlib
import sys

with open(sys.argv[1], "wb") as f:
    plistlib.dump({
        "method": "app-store-connect",
        "destination": "upload",
        "signingStyle": "automatic",
        "teamID": sys.argv[2],
        "testFlightInternalTestingOnly": True,
        "manageAppVersionAndBuildNumber": False,
        "uploadSymbols": True,
    }, f)
PY

# Fail closed if the selected Xcode no longer recognizes internal-only export.
xcodebuild -help > "$work/xcodebuild-help.txt" 2>&1 || true
if ! grep -q 'testFlightInternalTestingOnly' "$work/xcodebuild-help.txt"; then
  echo "This Xcode does not advertise the internal-only TestFlight export option. No upload attempted." >&2
  exit 1
fi
auth=(-allowProvisioningUpdates -authenticationKeyPath "$key"
      -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
archive="$work/Refuel.xcarchive"

# Allow Xcode to manage provisioning and use cloud-managed distribution signing.
# Credentials must have permission for the app, the signing assets and upload.
xcodebuild -project Refuel.xcodeproj -scheme Refuel \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$archive" \
  "DEVELOPMENT_TEAM=$APPLE_TEAM_ID" CODE_SIGN_STYLE=Automatic \
  "CURRENT_PROJECT_VERSION=$REFUEL_BUILD_NUMBER" \
  "${auth[@]}" archive

app="$archive/Products/Applications/Refuel.app"
test -d "$app"
test -f "$app/PrivacyInfo.xcprivacy"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")" == 'app.therefuel.Refuel' ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Info.plist")" == "$REFUEL_BUILD_NUMBER" ]]
for purpose in NSHealthShareUsageDescription NSHealthUpdateUsageDescription; do
  value=$(/usr/libexec/PlistBuddy -c "Print :$purpose" "$app/Info.plist")
  [[ -n "$value" ]] || { echo "Missing $purpose in signed app." >&2; exit 1; }
done
# Verify the actual packaged Boolean, not just a build setting or string.
# Reassess this declaration if the app or its dependencies introduce non-exempt encryption.
python3 - "$app/Info.plist" <<'PY'
import plistlib
import sys

with open(sys.argv[1], "rb") as f:
    info = plistlib.load(f)
if info.get("ITSAppUsesNonExemptEncryption") is not False:
    sys.exit("Expected Boolean false for ITSAppUsesNonExemptEncryption in Refuel archive; review export compliance before release.")
PY
codesign -d --entitlements :- "$app" > "$work/signed-entitlements.plist" 2>/dev/null
[[ "$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.healthkit' "$work/signed-entitlements.plist")" == 'true' ]] || {
  echo "The signed archive lacks the HealthKit entitlement. No upload attempted." >&2
  exit 1
}
# The options require Apple's INTERNAL-ONLY distribution, not external testing
# or App Store submission. The export command performs the upload.
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$work/export" \
  -exportOptionsPlist "$options" "${auth[@]}"

echo "Upload command completed for build $REFUEL_BUILD_NUMBER. Check App Store Connect for processing and internal group assignment."
