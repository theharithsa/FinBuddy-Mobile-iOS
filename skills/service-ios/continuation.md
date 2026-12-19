# FinBuddy iOS handoff

Use [the service skill](SKILL.md) for current procedures. Evidence paths refer to the private local archive. The observations below are dated. Recheck the target build, connected phone and provisioning profile before another deployment.

## 18 December 2026 · Version 1.0.0 build 9

A signed Release build updated the iPhone Air from 8 to 9 in place. The installer read back build 9 and the process stayed running after launch. The signing team matched the previous IPA. The reported development profile expiry was **20 December 2026 at 14:57 IST**. Check for renewed provisioning before reuse and preserve the existing installation and its private ledger. Build 9 is the last recorded installation. CoreDevice found no connected iPhone Air during the 19 December review.

The build used an explicit `CURRENT_PROJECT_VERSION=9` override. The checked-in settings still default to 8. The 19 December review read the saved `Builds/FinBuddy-iPhone-Air.ipa` as version 1.0.0 build 8, with iOS 26.0 as its minimum and an embedded profile expiring at 14:57 IST on 20 December. Verify the built Info.plist and device for the next candidate. [Project specification](../../project.yml) · [Xcode project](../../FinBuddy.xcodeproj/project.pbxproj)

- The build 9 handoff recorded all ten Android-derived category vectors in the signed asset catalog. Nine are standard categories and Groceries is available as a custom choice. Existing Housing and Health & Medical labels remain supported. On 19 December the current Swift sources passed a syntax parse with Xcode 27.3, and all ten iOS imagesets matched the Android vector paths, stroke widths and opacity.
- The light (`Evidence/Categories/light.png`) and dark (`Evidence/Categories/dark.png`) captures used the Categories view in an isolated iOS 26 simulator harness. The instrumented Release build needed a SwiftUI view return type for the category artwork. Keep that fix when updating [CategoryIcons.swift](../../FinBuddy/CategoryIcons.swift).
- Build 9 has packaging and launch evidence. Its full test suite, on-phone category editing, cross-device sync of icon choices and telemetry still need verification. For a category change check both artwork tests, picker selection, custom color persistence and legacy identifiers after reopening a disposable ledger.

## Earlier evidence and remaining checks

| Scope | Evidence and limits |
| --- | --- |
| Build 8 navigation | Simulator comparisons (`Evidence/Glass.md`) cover tint, accessibility and appearance. Physical Air results (`Evidence/AirGlass.md`) cover touch and drag on all four tabs and 12 ordered actions. Savings had a uniform background, so its scrolling translucency was inconclusive. External pointer hover was untested. |
| Builds 6–7 accounts | Device checks (`Evidence/iPhoneAir.md`) cover Google sign-in, portrait display, switching shared and Personal profiles, server refresh and restoration. Live reads and disposable emulator writes were separate. Replay ingestion and simulator masking were observed. Confirm actual masked tenant playback separately. |
| Build 6 launch and icons | Verification (`Evidence/Build6.md`) includes the walkthrough and simulator results. During alternate icon changes use the cached selection in the app-switcher shield until iOS finishes the request. |
| Builds 3–5 privacy | Google sync (`Evidence/GoogleSync.md`) supersedes the older Private Mode experiment (`Evidence/PrivateMode.md`). Build 4 used a token flow and suspended private telemetry. Since build 5 the app uses Google sign-in and Private Mode follows the reporting and replay preferences. Monitoring evidence (`Evidence/Monitoring.md`) includes earlier queries and limitations. |
| Builds 1–2 design | Original verification (`Evidence/Verification.md`) covers the approved design evolution and early checks. Keep Design and Original outside the app target. |

Before distribution, revisit SDK Main Thread Checker warnings, physical camera and lock behavior, VoiceOver, crash symbolication, privacy disclosures and distribution signing. TestFlight acceptance remains open.

## Project tracking · 19 December 2026

The public FinBuddy iOS project was created on 15 December with App Launchpad 1.18.0. Its initial six drafts covered intake and the 1.0.0 TestFlight pilot. Sprint 1 was planned for 14–27 December. The 19 December check confirmed the public board and its owner, `theharithsa`. [FinBuddy iOS Project](https://github.com/users/theharithsa/projects/8)

[All work](https://github.com/users/theharithsa/projects/8/views/1) · [Kanban](https://github.com/users/theharithsa/projects/8/views/2) · [Milestones](https://github.com/users/theharithsa/projects/8/views/6) · [Sprint planning](https://github.com/users/theharithsa/projects/8/views/7) · [Roadmap](https://github.com/users/theharithsa/projects/8/views/5)

GitHub showed closed-item and merged-PR workflows enabled, automatic issue closure disabled, and zero linked repositories. The reopened-item workflow still needs enabling with Backlog as its status. The Roadmap's Sprint date settings and planned items need a view check. Check the current board settings before changing repository linkage, issue auto-add or milestones. [Project workflows](https://github.com/users/theharithsa/projects/8/workflows) · [Roadmap](https://github.com/users/theharithsa/projects/8/views/5)

The App Launchpad simulator verification candidate adds offline ledger and workspace checks to the required FinBuddy iOS source job. TestFlight, physical device and tenant evidence still use the separately authorized paths.
