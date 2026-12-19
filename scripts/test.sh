#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="${FB_WORK:-$(mktemp -d)}"
mkdir -p "$work/src"
# Stage sources off the network volume so the compiler sees consistent timestamps.
for item in FinBuddy FinBuddy.xcodeproj FinBuddyTests FinBuddyUITests; do
  mkdir -p "$work/src/$item"
  rsync -rt --exclude='._*' --exclude='xcuserdata' "$item/" "$work/src/$item/"
done
mkdir -p "$work/src/scripts"
cp scripts/dynatrace.sh "$work/src/scripts/"
bash scripts/dynatrace.sh prepare
cd "$work/src"
destination="${FB_DESTINATION:-}"
if [ -z "$destination" ]; then
  device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys
runtimes=json.load(sys.stdin)["devices"]
print(next((d["udid"] for name,devices in runtimes.items() for d in devices if d["name"]=="FinBuddy iOS 26" and name.endswith("iOS-26-0")), ""))')
  if [ -z "$device" ]; then
    device=$(xcrun simctl create "FinBuddy iOS 26" com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro com.apple.CoreSimulator.SimRuntime.iOS-26-0)
  fi
  destination="platform=iOS Simulator,id=$device"
fi
action="${1:-test}"
if [ "$#" -gt 0 ]; then shift; fi
echo "Build directory $work"
xcodebuild -project FinBuddy.xcodeproj -scheme FinBuddy -derivedDataPath "$work/Derived" \
  -destination "$destination" -parallel-testing-enabled NO "$action" "$@"
