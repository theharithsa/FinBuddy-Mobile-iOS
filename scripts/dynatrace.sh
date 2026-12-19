#!/bin/bash
# Use the same pinned Dynatrace SwiftUI instrumentor for Xcode, CI and the simulator.
set -euo pipefail
root="${SRCROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
version=8.351.1.1004
checksum=9c24e2b93b301c4c59242d7eebbe1aa9d123751a8d8710f9f841c2b3d64fe369
cache="${FB_DYNATRACE_CACHE:-$HOME/Library/Caches/app.myfinbuddy.ios}/$version"
tool="$cache/DTSwiftInstrumentor"
case "$1" in
  prepare|instrument)
    if [ ! -x "$tool" ]; then
      mkdir -p "$cache"
      stage=$(mktemp -d "$cache/download.XXXXX")
      trap 'rm -rf "$stage"' EXIT
      curl -fsSL --retry 2 --proto '=https' --proto-redir '=https' \
        "https://mobileagent.downloads.dynatrace.com/ios/$version/dynatrace-mobile-agent-ios-$version-swift-instrumentor.zip" \
        -o "$stage/tool.zip"
      echo "$checksum  $stage/tool.zip" | shasum -a 256 -c -
      ditto -xk "$stage/tool.zip" "$stage"
      chmod +x "$stage/DTSwiftInstrumentor"
      mv -f "$stage/DTSwiftInstrumentor" "$tool"
    fi
    if [ "$1" = instrument ]; then
      "$tool" instrument "$root" --skip-updater
    fi
    ;;
  check)
    # Scheme pre-actions cannot fail the Xcode build. Fail here if the
    # instrumentor failed or this target was built without the shared scheme.
    "$tool" get-forward-messages "$root"
    if ! grep -q 'dtMask(' "$root/FinBuddy/Balance.swift"; then
      echo 'error: Dynatrace SwiftUI masking missing. Build the shared FinBuddy scheme on a local volume.'
      exit 1
    fi
    ;;
  *) exit 2 ;;
esac
