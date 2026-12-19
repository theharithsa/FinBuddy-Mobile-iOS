# FinBuddy for iPhone

A native SwiftUI app for iOS 26 and later. Use Google to sync with FinBuddy or keep an encrypted ledger on this iPhone without an account.

## Contributing

Every pull request to `main` must update the [iOS skill](skills/service-ios/SKILL.md) or [handoff](skills/service-ios/continuation.md) with the changed behavior, rationale or verification. Formatting, HTML comments and catalog-only edits do not count. Keep the skill description in sync with the catalog. Bring the branch up to date and pass **Skills updated** and **iOS source checks**. The latter parses Swift, validates project and configuration files, checks shell syntax and runs standalone ledger tests. Run the applicable simulator tests separately.

## Local configuration

Supply the ignored `FinBuddy/GoogleService-Info.plist` for the registered Apple app. Copy [the Dynatrace template](Config/Dynatrace.example.plist) to `FinBuddy/Dynatrace.plist` and set the application ID and beacon URL for your authorized environment. The template uses an invalid endpoint. Keep both local files out of commits. The local evidence archive and signed builds are excluded from the public source tree.

## Version 1.0.0 · Navigation and categories

Category badges use shared vector artwork, with custom colors and icons for personal categories.

The bottom bar uses native iOS tabs. Touch and hold any icon, then slide to another and release to open it. The glass follows the iPhone’s appearance and Reduce Transparency settings. The plus button opens Add Expense. Watch the gesture (`Evidence/Glass/Navigation.mp4`) or compare display settings (`Evidence/Glass.md`).

### Build 7 account checks

The iPhone Air passed live Google sign-in, portrait display, shared profile switching and Personal refresh. The in-place update restored the account. Dynatrace now records the completed switch before the new workspace opens. The device report (`Evidence/iPhoneAir.md`) separates live reads from disposable Firebase writes, and replay ingestion from the simulator masking checks.

The selected squirrel icon appears during launch. When FinBuddy is restoring an account it keeps that screen visible until the ledger opens. A small indicator appears over existing records during slower background refreshes. Reduce Motion removes the animated entrance and orbit.

Home uses the phone’s local time for greetings. Morning starts at 5 am, afternoon at noon and evening at 5 pm. Ledger days still use India time. A Google profile photo appears beside the active profile when available, with initials as a fallback. The profile image is loaded separately from the ledger. Sign-out, switching to Private Mode and loss of access clear the in-memory portrait.

Choose **More → Settings → App icon** to change between Ruby, Midnight and Classic. Ruby is the default. iOS manages the Home Screen selection separately from the appearance and accent preferences.

The balance sits directly on the page. The dial shows how much of this month’s income is left after spending and unpaid bills. Tap Income, Spent or Bills due to inspect the corresponding records. Scroll past the summary to reveal the small balance above the icon-only tabs. Tap it to return to the top or tap the eye to hide the amounts.

The app follows iPhone appearance and accessibility settings by default. Rose highlights selected controls, dates, charts and primary actions. Choose Graphite under **More → Settings → Accent colour** for a monochrome look. The app keeps an accent you picked previously. **Reset appearance** restores Rose and the system font and appearance.

## Start here

Open **FinBuddy.xcodeproj**, select **FinBuddy** and an iPhone running iOS 26 or later, and press Run. The first build resolves the pinned packages and downloads the Dynatrace SwiftUI instrumentor. On a network volume, use the staged test script below.

| Choice on Welcome | Where the records live |
| --- | --- |
| Continue with Google | Select the same Google account used on the web. The last active profile reopens when access is still available. Tap the profile beside the greeting to switch. |
| Use Private Mode | Only on this iPhone, without an account. Works offline. |
| Explore the sample household | Fictional household in the current month. Changes disappear on exit or restart. |

## Private Mode

Choose **Use Private Mode** on Welcome or **More → Settings → Private Mode → Open Private Mode**. Switching from a Google account signs out of the synced profile. A lock replaces the profile photo. Private Mode hides the app switcher preview. Tap that lock or go to the same Settings page to leave. Your private ledger reopens in place when you return. It is never imported into a synced profile.

Track income, expenses, bills, budgets, savings and goals offline. Camera scans and recognition run on the device. Use photos or files already on the phone. iCloud-only originals may need to download. The ledger and attachments use AES-GCM with a device-only Keychain key. The ledger directory is excluded from backups. **Deleting the app removes these records.** Install updates over the existing app with the same signing team and bundle ID.

Private Mode keeps financial records local. Usage reports, business events, crash reporting and masked replay follow the same settings as the other workspaces. See **More → Settings → Privacy** to change them. A fresh private launch skips Firebase account services. FinBuddy does not wait for a network response to open or save a private ledger.

## Google sign-in and Firebase

The Apple registration in [Firebase Console](https://console.firebase.google.com/project/finbuddy-2025/settings/general/ios:app.myfinbuddy.ios) is **FinBuddy iOS** in project `finbuddy-2025`, bundle `app.myfinbuddy.ios`. To build a clean checkout, download it for this registration and put it at that path. The target Info.plist declares the corresponding OAuth client and reversed URL scheme.

Google Sign-In 10.1.0 presents the account picker and Firebase Auth 13.3.0 maintains the signed-in session. Tap the profile beside the greeting or use **More → Settings → Switch profiles**. Personal is always available. Choose an existing profile or add a household or business with its own name and colour. Invitations are listed for the verified recipient. Owners can select **Invite someone** in the active shared profile and specify viewer or editor access to individual tools. Archived profiles can be restored privately. The web and iPhone share a limit of five active profiles including Personal. Pull down to refresh records or tap the circular arrow in Profiles to reload membership. Shared profile access follows the server-supplied role and tool grants. Sign-out stops listeners and removes the session. A build 4 developer credential is discarded during migration.

Personal records use the owner’s Firestore collections under `prod/data/users/{uid}`. The app fetches server data, keeps the Firestore cache in memory and listens for changes to the active personal ledger. Receipts use authenticated Firebase Storage references under `prod/receipts/{uid}/`. Firestore transactions protect against stale edits, and payments use one key per bill and month. FinVision and shared profiles use the existing [FinBuddy API](https://myfinbuddy.app/api/v1/docs) with a Firebase session refreshed by the SDK. They reload on foregrounding, manual refresh and successful writes. A failed plan request can temporarily hide FinVision without discarding personal transactions.

## Try the sample household

1. Explore the sample household. Home starts at ₹45,560 left after bills.
2. Tap **+**, enter **360**, choose **Food & Dining**, type **Lunch at Udupi**, then tap the checkmark to save. Home now shows ₹45,200.
3. Tap **Two-wheeler EMI**, then **Record payment**. Spending becomes ₹16,300, bills due become ₹22,500 and the balance stays ₹45,200. You can also link an existing expense.
4. Open Savings and tap **FinVision**. FinVision projects the savings linked to the goal separately from the money in your ledger.

## What is included

- Home with month selection, income, spending, unpaid bills, recent expenses, hidden totals and dated savings.
- Expense search and filters, editor, people labels, payment methods, templates, category budgets and spending overview.
- Camera, Photos and Files import with on-device Vision and PDFKit suggestions. Review every scan. PDFs use up to five pages. The file limit is 5 MB. Personal and writable shared profiles support receipts. Private Mode encrypts attachments with its ledger.
- One-time, monthly and yearly bills, overdue carry-forward, month-end clamping, payment links and payment history.
- Holdings, savings allocations, goal deadlines, RD and SIP schedules, deposit estimates and projected shortfalls. Returns are estimates.
- Native glass navigation with accessibility labels, system appearance, Dynamic Type, contrast, transparency and motion preferences. More → Settings includes colour, font, app switcher privacy and amount visibility.

Use the web workspace to archive or rename a profile, change existing member access, manage public labels and enrol in FinVision.

## Performance and privacy

**More → Settings → Privacy** has separate switches for **Usage and crash reports** and **Masked session replay**. Both default to enabled for all workspaces, including Private Mode. Turning off reports disables both. Restoring reports lets you enable replay separately. The existing FinBuddy iOS frontend samples 100% of eligible sessions with crash replay.

The app reports named actions and business events such as `finbuddy.ios.expense.create` and `finbuddy.ios.bill.pay`. The business payload contains four allowlisted fields for workspace, operation, outcome and build. It has no amounts, financial records, labels, receipt contents, account identifiers or credentials. OneAgent adds its own technical metadata. The app discards raw touch labels, drops requests outside the FinBuddy API from event reporting and reduces API paths to route names. SDK delivery while offline depends on connectivity and buffering. Replay uses the locked safest policy, SwiftUI instrumentation and additional masks over financial content. See observed results and limits (`Evidence/iPhoneAir.md`).

The shared FinBuddy scheme resolves DynatraceSessionReplay 8.351.1 with OneAgent. Its build pre-action runs scripts/dynatrace.sh, which downloads DTSwiftInstrumentor 8.351.1.1004 from Dynatrace on first use and verifies the archive SHA-256. The cache defaults to ~/Library/Caches/app.myfinbuddy.ios. The build checks for SwiftUI masking before compilation. Use a local staging directory for concurrent builds since instrumentation temporarily rewrites Swift sources.

## Build and test

Tested with Xcode 27.2 on Apple Silicon. The bundle identifier `app.myfinbuddy.ios` matches the Firebase Apple app and the local development profile. To run on physical hardware, select your development team in Signing & Capabilities and run the target on the device.

```sh
bash scripts/test.sh
bash scripts/package.sh
```

The scripts stage the application and test folders in a temporary directory for reliable local compilation. The default simulator is a dedicated iPhone 16 Pro named FinBuddy iOS 26. Set `FB_DESTINATION` to a different Xcode simulator destination or `FB_WORK` to a local build directory. The UI tests isolate their files and preferences. Normal tests suppress monitoring. For a supervised simulator check with fictional data, run `TEST_RUNNER_FB_VERIFY_RUM=1 bash scripts/test.sh`. This sends test events to the configured FinBuddy iOS frontend. Add `TEST_RUNNER_FB_MASK_DEBUG=1` to see the mask during a test recording. Regenerate the project with XcodeGen 2.44.1 after changing project.yml or adding source files.

The release script produces an Apple Silicon simulator archive and an unsigned iPhone IPA. The IPA requires signing and provisioning before installation. To install the simulator package with only the desired simulator booted, unzip the archive and run the following from the extracted directory.

```sh
xcrun simctl install booted FinBuddy.app
xcrun simctl launch booted app.myfinbuddy.ios
```

## Isolated API checks

The separate backend is maintained in the FinBuddy web repository. From a disposable checkout of that repository, install and build its API and start the Auth, Firestore, Storage and Functions emulators. Use the demo project only.

```sh
npm --prefix api ci --ignore-scripts
npm --prefix api run build
firebase emulators:start --config firebase.api.json --project demo-finbuddy --only auth,firestore,storage,functions
```

From the iOS project run `bash scripts/emulator.sh`. It checks all four local services and runs FirebaseSyncTests against a named demo Firebase app on a simulator. It creates disposable identities and verifies owner data, receipts, duplicate payments, stale edits, profile creation, verified invitations, read-only access, archive restoration and sign-out. Run the simulator profile test with the same emulators via `TEST_RUNNER_FB_FIREBASE_EMULATORS=1 bash scripts/test.sh test -only-testing:FinBuddyUITests/FlowTests/testProfileSwitchAndRestore`. The test never uses a real account.

## Source map

| Path | Responsibility |
| --- | --- |
| FinBuddy/Ledger.swift and Planning.swift | Indian civil dates, paise, recurring bills, plans and sample data |
| FinBuddy/PrivateMode.swift | Private Mode controls and account service initialization |
| FinBuddy/Account.swift and PersonalLedger.swift | Google sign-in, Firebase Auth, Firestore synchronization and Storage |
| FinBuddy/Store.swift | Workspace lifecycle, encrypted saves, Keychain and refresh state |
| FinBuddy/API.swift and Wire.swift | Session-authenticated requests for shared workspaces and planning |
| FinBuddy/App.swift and view files | SwiftUI screens and settings |
| FinBuddy/Monitoring.swift and Dynatrace.plist | Agent startup, privacy choices, actions, business events, views and filtering |
| FinBuddy/ReceiptScan.swift | Camera, files, recognition, review and preview |
| Evidence | Before and after screenshots, native recording and verification |

FinBuddy artwork and the ported FinVision calculations retain their license notices under FinBuddy/.

Run the ledger checks locally with `xcrun swiftc FinBuddy/Ledger.swift FinBuddy/Planning.swift scripts/LedgerChecks.swift -o /tmp/finbuddy-ledger-checks && /tmp/finbuddy-ledger-checks`.
