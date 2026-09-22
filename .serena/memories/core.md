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

## UI layer conventions (as of the v0.8.0 redesign)
- `SettingsWindowController` is a single scrolling page of cards (no sidebar since v0.8.0). Each card's height is *measured*, not guessed: `buildCard(for:y:)` lays out the pane against a tall nominal canvas (3000pt), reads the resulting `minY` across the pane's top-level subviews, then shifts everything down and trims the frame to that. Any new pane builder just needs to add subviews top-down like the existing seven `build*Pane()` functions — the sizing is automatic. `LicenseSectionView.refresh()` uses the same measure-then-shift pattern independently (self-trims against its own `maxHeight` budget) since it's shared with `LicenseGateWindowController` too.
- `StatsPopoverController`: `.transient` popover behavior alone does NOT reliably close on outside clicks for this app (menu-bar-only, `LSUIElement`) — it's backed by explicit `NSEvent.addGlobalMonitorForEvents`/`addLocalMonitorForEvents`, torn down in `popoverDidClose`. Any future popover in this app needs the same pair of monitors, not just `.transient`.
- `Preferences.menuBarIconStyle` (`MenuBarIconStyle`: `.donut`/`.appIcon`) — user-facing choice between the default thick donut+mic menu bar icon and an app-icon "liquid fill" alternate, set from Settings → Allgemein, applied live via `StatusItemController.refreshIconStyle()`.

## More
- `mem:build_and_release` — build/install/sign/notarize commands, the `.build/out` codesign quirk, and how the two repos (private source vs public releases) relate for Sparkle.
