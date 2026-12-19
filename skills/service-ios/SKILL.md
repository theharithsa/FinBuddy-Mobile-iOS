---
name: service-ios
description: Maintain, test, and package FinBuddy for iPhone, including SwiftUI, Google sign-in, Firebase sync, Private Mode, and Dynatrace monitoring.
---

# FinBuddy for iPhone

Run commands from the iOS project root. The app targets iOS 26 and later. Start in `FinBuddy/App.swift` for navigation and `FinBuddy/Store.swift` for workspace transitions. Use the source map for feature ownership and the handoff for build evidence and open work. [Source map](../../README.md#source-map) · [Handoff](continuation.md)

The service contact is `theharithsa`, the GitHub Project owner. [FinBuddy iOS Project](https://github.com/users/theharithsa/projects/8)

## Preserve workspace boundaries

- **Personal and shared profiles.** Use Google Sign-In and Firebase Auth. Keep the matching `FinBuddy/GoogleService-Info.plist` for `finbuddy-2025` and `app.myfinbuddy.ios` local and ignored. Check the reversed URL scheme in `FinBuddy/Info.plist`. Never ask users for developer tokens. Personal data uses owner-scoped Firestore and Storage in `PersonalLedger.swift`. Shared access and plan revisions use the authenticated API in `API.swift` and `Wire.swift`. Preserve per-tool permissions and read-only behavior.
- **Switching.** Scope remembered profiles to the signed-in account. In `Store.switchProfile`, complete the measured load before activating the new workspace so the next action cannot interrupt the switch. Keep the launch screen visible during restoration. Use initials when a Google portrait is unavailable and clear the portrait on exit or access loss.
- **Private Mode.** The `.device` workspace opens and saves offline. Keep its AES-GCM ledger and attachments isolated from cloud and sample data, excluded from backups and protected by the device-only Keychain key. Switching from cloud signs out. A cold private start skips Firebase account services. Reporting still follows the user's privacy switches.
- **Ledger.** Keep integer paise and India calendar days for finance. Use the device clock for greetings. Preserve review before saving receipt suggestions. Exercise mutations with fictional sample data or isolated emulators. Keep customer records, photos, invitation addresses, credentials and receipts out of logs and evidence.

## UI and artwork

Keep the native `UITabBar` stable across page changes. Commit selections through `Store.toggleTab` once per change, on release for a drag. Preserve spoken labels on icon-only tabs and the separate permission-gated Add Expense button. Check Dynamic Type, light and dark appearances, contrast, Reduce Motion and Reduce Transparency for affected views. Simulator checks (`Evidence/Glass.md`) · iPhone Air checks (`Evidence/AirGlass.md`)

Use `CategoryMark` and `CategoryPicker` for category presentation. Resolve expenses, templates and budgets by category. Preserve saved custom colors, web identifiers, aliases, legacy emoji and the fallback for unknown labels. For Android parity compare the sibling project's `CategoryIcons.kt`, `Library.kt` and `res/drawable/category_*.xml`. Check paths, stroke widths and opacity for the ten shared vectors. Keep the launch icon choices Ruby, Midnight and Classic separate from category artwork. [Category source](../../FinBuddy/CategoryIcons.swift)

## Privacy and observability

Use fixed action names and the `BusinessEvent` allowlist in [Monitoring.swift](../../FinBuddy/Monitoring.swift). The four fields are `finbuddy.workspace`, `finbuddy.operation`, `finbuddy.outcome` and `finbuddy.build`. Keep raw labels, identifiers, amounts and URLs out of events. Preserve request filtering, locked safest masking and financial view masks. Disabling reports also disables replay. Replay can be disabled independently.

The shared FinBuddy scheme runs the SwiftUI instrumentor. Its wrappers can change an image expression's return type. For wrapped icons apply image-specific modifiers first and return `@ViewBuilder var image: some View`. Verify the instrumented target after changing views. Keep [the masking check](../../scripts/dynatrace.sh) enabled.

## Pull requests

For every change to main, update this skill or its handoff with the behavior or verification. Keep metadata synchronized with the catalog. The read-only Skills updated workflow runs the validator from the base commit against the proposed merge tree. A catalog-only edit, formatting or an HTML comment will fail. For a local check after updating from main, run `python3 -I scripts/check-skills.py origin/main HEAD` on a branch that includes the current main commit.

GitHub requires Skills updated, iOS source checks and GitGuardian Security Checks. The iOS job parses Swift, lints project and plist files, checks shell syntax and runs the standalone ledger tests. Use the simulator for app integration checks. When adding a CI job, update the [ruleset definition](../../.github/main-ruleset.json) and the live main ruleset with its exact check name and producer. Confirm enforcement on GitHub. Editing the JSON alone does not apply a rule. Keep both service plists local and follow [the setup instructions](../../README.md#local-configuration). Evidence paths refer to the private local archive.

## Choose verification by change

Use a fresh local `FB_WORK` per concurrent build because instrumentation temporarily rewrites staged sources. [The test script](../../scripts/test.sh) stages off network volumes and defaults to the dedicated iOS 26.0 simulator. Set `FB_DESTINATION` to an available simulator destination if needed. Regenerate the checked-in project with XcodeGen after changing `project.yml` or target membership. Preserve pinned dependencies and the shared scheme.

| Scope | Command |
| --- | --- |
| Ordinary suite with reporting suppressed | `bash scripts/test.sh` |
| Category artwork and compatibility | `bash scripts/test.sh test -only-testing:FinBuddyTests/LedgerTests/testCategoryArtwork -only-testing:FinBuddyTests/LedgerTests/testCustomCategoryArtwork` |
| Tab gestures | `bash scripts/test.sh test -only-testing:FinBuddyUITests/FlowTests/testLiquidGlassTabs` |
| Offline persistence and sample isolation | `bash scripts/test.sh test -only-testing:FinBuddyUITests/FlowTests/testDevicePersistenceAndSampleIsolation` |

Start the `demo-finbuddy` backend in a disposable web checkout with a dedicated temporary directory. Its Auth, Firestore, Storage and Functions emulators use ports 9099, 8080, 9199 and 5001 respectively. Run `bash scripts/emulator.sh` for owner writes and viewer write denial. For profile switching and restoration, run `TEST_RUNNER_FB_FIREBASE_EMULATORS=1 bash scripts/test.sh test -only-testing:FinBuddyUITests/FlowTests/testProfileSwitchAndRestore`. Record any tests skipped by the emulator gate. [Isolated API checks](../../README.md#isolated-api-checks)

For supervised telemetry checks, `TEST_RUNNER_FB_VERIFY_RUM=1 bash scripts/test.sh` sends synthetic events to the configured tenant. Use fictional data. Add `TEST_RUNNER_FB_MASK_DEBUG=1` for visual mask diagnostics. Check action completion in `user.events`, outcomes in `bizevents`, and ingestion in `user.replays`. Inspect playback in the tenant to verify the actual masks. For the recorded data, join business-event `dt.rum.session.id` to `user.events.dt.rum.session_id_classic` and filter by build, device and test window. Device evidence (`Evidence/iPhoneAir.md`) · Saved queries (`Evidence/iPhoneAir/Checks.dql`)

## Package or update a phone

[Packaging](../../scripts/package.sh) writes a simulator ZIP and unsigned phone IPA to `Builds/`. For an authorized phone update, check Xcode setup, the physical device, installed build, team, bundle ID and provisioning expiry. Use a fresh local staging directory and the shared scheme. With the appropriate team and build number set, use the staged build command below.

```sh
FB_WORK="$(mktemp -d)"
export FB_WORK
FB_DESTINATION='generic/platform=iOS' bash scripts/test.sh build -configuration Release \
  DEVELOPMENT_TEAM="${TEAM_ID:?Set the matching team}" CURRENT_PROJECT_VERSION="${BUILD_NUMBER:?Set the intended build}"
```

Verify the signature, embedded profile, bundle version, configuration and compiled assets in `$FB_WORK/Derived/Build/Products/Release-iphoneos/FinBuddy.app`. To preserve private records, install in place with the existing bundle identifier and signing team. Use `xcrun devicectl device install app` with the selected physical device and signed app. Read back the installed version, launch and confirm the process stays running. Record the exact build and exercised flows in the handoff. [Handoff](continuation.md)

## Pull request simulator verification

The required iOS source checks job also runs selected ledger and private workspace journeys on an iOS 26 or later simulator. CI uses the staged app, the example Dynatrace plist and no Firebase or distribution credential. A passing simulator receipt covers the tests listed in the workflow. Use the separate authorized device, store and tenant checks for release evidence.

For the simulator CI command, exclude GoogleService-Info.plist and disable Xcode’s debug preview dylib. This runs the offline source path with the existing example plist.

The hosted simulator uses ad hoc signing for the private ledger and its Keychain boundary. The persistence test backgrounds the app and cold-launches it again before checking the saved balance.
