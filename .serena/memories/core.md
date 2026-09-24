/**
 * TalkRemind — macOS menu-bar app nudging the user to dictate instead of type.
 */

# Core

## Source map
- `Sources/TalkRemindCore` — pure logic, no AppKit/system calls, unit-tested (`swift test`). `TriggerEvaluator` (decision fn), `Models.swift` (Settings/SensitivitySettings, Codable), run-machine state.
- `Sources/TalkRemindSensing` — CGEventTap, Accessibility (AX), CoreAudio. No unit tests (needs real OS permissions) — verify live via `swift run`.
- `Sources/TalkRemind` — AppKit app layer: menu bar, nudge panels, Settings/Onboarding/Diagnostics windows, Sparkle updater, Lemon Squeezy licensing. No unit tests, same live-verify rule.
- `TalkRemind-releases` (sibling repo, public, separate from this private repo) — hosts `appcast.xml` + release binaries. Sparkle's `SUFeedURL` in `Scripts/Info.plist` points at its GitHub releases.

## Critical invariant: main-thread boundary
`KeystrokeTap` (Sensing) delivers `onKeystroke` on its own internal serial dispatch queue, NOT the tap thread and NOT main — see doc comment at `KeystrokeTap.onKeystroke`. Everything downstream (`RunCoordinator.handleKeystroke` → `evaluateTrigger` → `fireNudge` → `NudgePresenter.present`) inherits that background thread. Any AppKit object (NSPanel/NSWindow) must not be touched off-main — `NudgePresenter.present` now guards with `Thread.isMainThread` + `DispatchQueue.main.async` as the single choke point all 4 nudge styles route through. Any NEW consumer of `onKeystroke` (directly or transitively) must assume background thread and hop to main itself before touching AppKit.

## Detection model (see `erkennungsdynamik.md` if present)
Two-tier dictation detection (Tier 1/char-count-jump was removed — false-positived on focus switches, text-expansion snippets, and manual pastes, all producing an identical "characters appear without matching keystrokes" signal):
- Tier 2: synthetic paste from a known dictation app (`dictation-apps.json` catalog).
- Tier 3: CoreAudio mic-occupancy onset/offset (`AudioProbe`/`ConferenceContextProbe`), cached on RunCoordinator's 2s `pollAudio()` cadence rather than queried per-keystroke.

## Trigger decision logic
`TriggerEvaluator.evaluate` — pure function, F-BLK block reasons checked in strict fixed order (first match wins), then F-TRG positive triggers. This exact order is replayed unchanged by the Rückspiel-Simulator over stored `typing_runs` rows — never reorder or the simulator drifts from live behavior.

## Settings schema evolution
`SensitivitySettings` (Codable) — when adding a field, always give it a default via `decodeIfPresent(...) ?? default` in a custom `init(from decoder:)`, never a plain `Decodable` default — existing users' `~/Library/Application Support/TalkRemind/settings.json` must decode across app versions without crashing/resetting.

## Persistence
GRDB SQLite at `~/Library/Application Support/TalkRemind/talkremind.sqlite`. Tables: `typing_runs`, `nudges`, `dictation_events`, `speed_samples`. `minute_stats` exists in schema but has zero writers (confirmed dead, not yet dropped).
- `nudges` mixes shown reminders (`suppressed_by IS NULL`) and suppression diagnostics (`suppressed_by` = reason). Any user-facing count must filter `suppressed_by IS NULL` (`nudgeCountsByApp` does).
- Suppression rows are deduped: block reasons log only on a reason *transition* (`lastLoggedSuppressionReason`), calibration logs once per typing run (`calibrationLoggedRunStart`). New suppression paths need the same dedup or they write one row per keystroke.
- Retention periods in the `Database.swift` header are documented but NOT implemented — nothing is ever deleted.
- Live inspection: `observeRecentRows(of:)` (GRDB `ValueObservation`, token-scoped) only accepts names in `inspectableTables` — the name is interpolated into SQL.

## iCloud sync (opt-in, see docs/icloud-sync.md)
- Settings → iCloud KVS (`settings.v1`, newer `settingsModifiedAt` wins, equal = no push — else two Macs echo forever). Stats → CloudKit `CKSyncEngine` (`CloudDataSync` actor), zone `TalkRemindData`, record name `<table>:<uuid>`.
- Synced tables/columns are defined once in `SyncSchema.columns` (Core); `Scripts/cloudkit-schema.ckdb` must match and be deployed to Production before a release writes new fields.
- Rows carry `uuid` + `origin` (`local`/`remote`); only `local` rows upload. Every local insert goes through `insertLocal` (fires the sync observer) — new tables/inserts must too.
- Never touch `CKContainer`/KVS unless `CloudSyncCoordinator.isSupportedByBuild` (entitlements present); builds without `Scripts/TalkRemind.provisionprofile` are signed without iCloud entitlements by `sign.sh`.

## UI layer conventions
- Onboarding (`OnboardingView`) and the stats popover (`StatsPopoverView`) are SwiftUI hosted in AppKit windows/popovers. Pattern: controller owns all behavior + an `ObservableObject` model with injected closures; the view only renders. Both are monochrome (`Color.primary`, inverted fills via `.foregroundStyle(.background)` for dark mode) — brand direction, don't reintroduce accent colors.
- Onboarding: didact brand intro (`hasStarted == false`) in front of 4 setup pages; page index logic (`page == 1` = permission) is unaffected by the intro.
- Language: `L10n.current` resolves "System" from `Locale.preferredLanguages` (device language list), NOT `Locale.current` (region format). Unsupported → `.en`.
- Developer mode: `Preferences.isDeveloperModeEnabled` (`defaults write com.talkremind.app developerMode -bool true`, never set by the app) shows Settings › Entwickler (restart onboarding, live DB window).
- Testing builds on this Mac: ad-hoc signed copies are a different TCC identity than the installed Developer-ID app → Accessibility shows "granted" in Settings but `AXIsProcessTrusted()` is false. Sign test copies with `Scripts/sign.sh <app> --no-timestamp` instead. `swift test` inside `~/Documents` fails codesign on xattrs — use `--scratch-path` outside `~/Documents`.
- `SettingsWindowController` is a single scrolling page of cards (no sidebar since v0.8.0). Each card's height is *measured*, not guessed: `buildCard(for:y:)` lays out the pane against a tall nominal canvas (3000pt), measures min/max Y of the pane's *visible* top-level subviews, then shifts everything down and trims the frame to that. Any new pane builder just needs to add subviews top-down like the existing seven `build*Pane()` functions — the sizing is automatic. `LicenseSectionView.refresh()` uses the same measure-then-shift pattern independently (self-trims against its own `maxHeight` budget) since it's shared with `LicenseGateWindowController` too.
- `StatsPopoverController`: `.transient` popover behavior alone does NOT reliably close on outside clicks for this app (menu-bar-only, `LSUIElement`) — it's backed by explicit `NSEvent.addGlobalMonitorForEvents`/`addLocalMonitorForEvents`, torn down in `popoverDidClose`. Any future popover in this app needs the same pair of monitors, not just `.transient`.
- `Preferences.menuBarIconStyle` (`MenuBarIconStyle`: `.donut` default, `.symbol`, `.symbolPercent`, `.logo`, `.logoPercent`, `.appIcon`) — set from Settings → Allgemein (popup with previews via `StatusItemController.preview(of:)`), applied live via `refreshIconStyle()`. Symbol/logo styles are template images (tinted by macOS like system icons); only the red alert blink is non-template. `*Percent` styles use `variableLength` + button title. The "TR" mark is `TalkRemindLogo.path(in:)`, transcribed from the brand SVG.

## More
- `mem:build_and_release` — build/install/sign/notarize commands, the `.build/out` codesign quirk, and how the two repos (private source vs public releases) relate for Sparkle.
