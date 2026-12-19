#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
base="$PWD"
export FB_WORK="${FB_WORK:-$(mktemp -d)}"
FB_DESTINATION='generic/platform=iOS' bash scripts/test.sh build -configuration Release CODE_SIGNING_ALLOWED=NO
bash scripts/test.sh build -configuration Release ONLY_ACTIVE_ARCH=YES
out="$FB_WORK/Derived/Build/Products"
stage=$(mktemp -d)
mkdir -p "$stage/Payload" "$base/Builds"
ditto "$out/Release-iphoneos/FinBuddy.app" "$stage/Payload/FinBuddy.app"
ditto -c -k --norsrc --keepParent "$stage/Payload" "$base/Builds/FinBuddy-unsigned.ipa"
ditto -c -k --norsrc --keepParent "$out/Release-iphonesimulator/FinBuddy.app" "$base/Builds/FinBuddy-Simulator.zip"
