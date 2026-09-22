# Build & Release

## Commands
- `swift build` / `swift test` — debug build + `TalkRemindCore` unit tests (95+ tests, only pure-logic target has coverage).
- `./Scripts/install.sh` — release build, ad-hoc signed, installed to `/Applications/TalkRemind.app`. Fast local iteration; NOT for distribution.
- `./Scripts/sign-and-notarize.sh` — Developer ID signing + `xcrun notarytool` submission + staple. Required before any build leaves this Mac.
- `./Scripts/build-dmg.sh` — packages the already-installed, already-notarized `/Applications/TalkRemind.app` into a signed+notarized+stapled `.dmg` for direct download (not what Sparkle serves — see below).

## Known toolchain quirk (not a code defect)
On this machine's Swift toolchain, `swift build`/`swift test` route through an xcodebuild-based system writing to `.build/out/`. Periodically fails with `resource fork, Finder information, or similar detritus not allowed` (or, relatedly, `unsealed contents present in the bundle root` from a stray duplicate `TalkRemind_TalkRemind.bundle` at the app root) during codesign. Fix: `xattr -d com.apple.FinderInfo "$APP"` and/or `rm -rf "$APP/TalkRemind_TalkRemind.bundle"`, then retry the `codesign` call — occasionally needs a full `rm -rf .build/out` + rebuild if it keeps recurring. Confirmed via clean rebuilds with identical source — always retry with this fix before treating a codesign failure as real. `Scripts/install.sh`'s own build path (via `swift build -c release`, not raw `xcodebuild`) has NOT hit this — the quirk is specific to ad-hoc manual rebuild/resign loops during UI iteration, not the standard release script.

## TCC / Accessibility permission gotcha
Every ad-hoc rebuild changes the code signature → macOS treats it as a new app for Accessibility permission purposes → old grant silently stops working (`trusted:false` in logs) even though the app is still listed as "enabled" in System Settings. If toggling the checkbox doesn't fix it, run `tccutil reset Accessibility com.talkremind.app`, remove the stale entry from System Settings, relaunch, and grant fresh.

## Two-repo release setup
- `TalkRemind` (this repo) — private, source only.
- `TalkRemind-releases` — public sibling repo, holds `appcast.xml` + release binaries only. This IS the "public repo for hosting updates" — already exists, already wired, do not create a second one.
- Sparkle feed: `Scripts/Info.plist` → `SUFeedURL` = `https://github.com/4IngoJ/TalkRemind-releases/releases/latest/download/appcast.xml`, `SUPublicEDKey` set for EdDSA signature verification.
- Licensing: Lemon Squeezy, via `LicenseManager.swift` / `LicenseGateWindowController.swift` / `LicenseSectionView.swift` in `Sources/TalkRemind`.

## Full public release checklist (established shipping v0.8.0, 2026-09-22)
1. Bump `CFBundleShortVersionString` + `CFBundleVersion` in `Scripts/Info.plist`.
2. `./Scripts/install.sh` then `./Scripts/sign-and-notarize.sh` (signs + notarizes + staples `/Applications/TalkRemind.app`).
3. `./Scripts/build-dmg.sh` for the direct-download `.dmg` (also notarized+stapled).
4. Sparkle's enclosure is a separate plain `.zip` of the *already-notarized* app (`ditto -c -k --keepParent /Applications/TalkRemind.app TalkRemind-X.Y.Z.zip`) — no separate notarization submission needed for the zip itself, but it must be EdDSA-signed: run Sparkle's `sign_update` binary (find via `find .build -path "*/artifacts/sparkle/Sparkle/bin/sign_update"`) against the zip — it auto-discovers the private key from the login keychain (labeled "Private key for signing Sparkle updates", created once via Sparkle's `generate_keys`). Copy the resulting `sparkle:edSignature` + `length` into the appcast entry.
5. Update `TalkRemind-releases/appcast.xml` (one `<item>` per version; this project's convention has been to keep only the current version's entry, not a full history, per explicit "delete old versions" instructions — confirm with the user before dropping history on a project that wants it kept).
6. `gh release delete vX.Y.Z --repo 4IngoJ/TalkRemind-releases --yes --cleanup-tag` for any version being retired, then `gh release create vX.Y.Z <dmg> <zip> <appcast.xml> --repo 4IngoJ/TalkRemind-releases --latest`.
7. Verify the three `.../releases/latest/download/{appcast.xml,*.dmg,*.zip}` URLs actually resolve (curl -o /dev/null -w '%{http_code}') before telling the user it's live.
8. `*.dmg` and `*.zip` are gitignored in this repo (release artifacts, not source) — don't try to commit them.

## Code intelligence tooling for this repo
- Serena memories (this file and siblings) — durable project knowledge, read `mem:core` first.
- CodeGraphContext (`cgc`) — call graph indexed via `cgc index .` from repo root; re-run `cgc index .` (or `cgc update`) after structural changes (new files, renamed symbols, changed call graph) so the graph doesn't drift from source. Do this before relying on it and again before any push that changes Swift structure.
  - **2026-09-22: broken.** `cgc index .` / `cgc doctor` fail with `Cannot open file .../global/db/ladybugdb.shadow: No such file or directory` — the embedded FalkorDB Lite database (shared across ALL projects on this Mac, not just TalkRemind) has a crashed/incomplete checkpoint (stale 0-byte `.lock` files alongside a non-empty `.wal`). User declined a full `cgc config reset` (would lose every other project's indexed graph too) — check `cgc doctor` again before assuming this is still broken; if still broken, ask before resetting rather than guessing at a binary-DB repair.
