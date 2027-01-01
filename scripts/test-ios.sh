#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
DEVICE_ID="$(xcrun simctl list devices available -j | python3 -c 'import json,sys
devices=json.load(sys.stdin)["devices"]
candidates=[d for runtime,group in sorted(devices.items(),reverse=True) if "iOS" in runtime for d in group if d["isAvailable"] and d["name"].startswith("iPhone")]
if not candidates: sys.exit("No installed iPhone simulator.")
print(candidates[0]["udid"])')"
xcodebuild -project Refuel.xcodeproj -scheme Refuel -destination "platform=iOS Simulator,id=$DEVICE_ID" -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO "ARCHS=$(uname -m)" ONLY_ACTIVE_ARCH=YES test
