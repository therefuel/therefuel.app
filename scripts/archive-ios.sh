#!/usr/bin/env bash
# Verify a Release build for a physical iOS device without signing credentials.
# The result is NOT installable and is NOT a TestFlight upload.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v xcodebuild >/dev/null; then
  echo "Run this script on macOS with Xcode installed." >&2
  exit 1
fi
archive="$PWD/.build/archives/Refuel-$(date -u +%Y%m%dT%H%M%SZ).xcarchive"
mkdir -p "$PWD/.build/archives"
if [[ -e "$archive" ]]; then
  echo "Archive already exists; retry with a new timestamp." >&2
  exit 1
fi
xcodebuild -version
xcodebuild -project Refuel.xcodeproj -scheme Refuel \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$archive" CODE_SIGNING_ALLOWED=NO archive
app="$archive/Products/Applications/Refuel.app"
test -d "$app"
test -f "$app/Info.plist"
test -f "$app/PrivacyInfo.xcprivacy"
test -x "$app/Refuel"
bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
[[ "$bundle_id" == "app.therefuel.Refuel" ]]
for purpose in NSHealthShareUsageDescription NSHealthUpdateUsageDescription; do
  value=$(/usr/libexec/PlistBuddy -c "Print :$purpose" "$app/Info.plist")
  [[ -n "$value" ]] || { echo "Missing $purpose in archived app." >&2; exit 1; }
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
echo "Unsigned device Release archive verified: $archive"
echo "For an installable build, use your Apple developer team and a signed archive."
