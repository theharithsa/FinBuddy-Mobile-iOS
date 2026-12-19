#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# The emulator test creates a named Firebase app with a fixed demo project.
for service in 9099 8080 9199 5001; do
  if ! nc -z 127.0.0.1 "$service"; then
    echo "Missing local emulator on port $service. See README.md for the demo-finbuddy command." >&2
    exit 1
  fi
done
export TEST_RUNNER_FB_FIREBASE_EMULATORS=1
bash scripts/test.sh test -only-testing:FinBuddyTests/FirebaseSyncTests "$@"
