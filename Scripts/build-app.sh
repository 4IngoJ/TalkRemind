#!/bin/bash
# Builds the SPM executable and wraps it into a minimal TalkRemind.app
# bundle so macOS treats it as a real application: a real bundle
# identifier (needed for UNUserNotificationCenter and SMAppService — see
# WeeklySummaryScheduler.swift and LaunchAtLogin.swift, both of which
# refuse to do anything under `swift run`'s unbundled executable),
# LSUIElement accessory behavior, and a real icon in the Dock/Finder.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-debug}"

# Universal (arm64 + x86_64) only for release — see the equivalent comment
# in sideschedule's build-app.sh: a single-arch release would silently
# fail to launch on the other architecture with no useful error.
if [ "$CONFIG" = "release" ]; then
  ARCH_FLAGS=(--arch arm64 --arch x86_64)
else
  ARCH_FLAGS=()
fi

# macOS's shipped /bin/bash is 3.2, where "${ARCH_FLAGS[@]}" on a truly
# empty array trips "set -u" under bash 3.2's older array-expansion rules;
# the "+" form is the 3.2-safe way to say "expand only if set".
swift build -c "$CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}

BIN_PATH=$(swift build -c "$CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)
APP_DIR="$BIN_PATH/TalkRemind.app"
CONTENTS="$APP_DIR/Contents"

rm -rf "$APP_DIR"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Frameworks" "$CONTENTS/Resources"
cp "$BIN_PATH/TalkRemind" "$CONTENTS/MacOS/TalkRemind"
cp "$(dirname "$0")/Info.plist" "$CONTENTS/Info.plist"

# Sparkle ships as a dynamic framework (with a bundled XPC installer
# helper) rather than something SPM statically links — it has to be
# physically present in the bundle, at the standard Contents/Frameworks
# location the added rpath below points at. Mirrors sideschedule's
# build-app.sh, which established this pattern first.
cp -R "$BIN_PATH/Sparkle.framework" "$CONTENTS/Frameworks/Sparkle.framework"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$CONTENTS/MacOS/TalkRemind" 2>/dev/null || true

if [ -f "$(dirname "$0")/AppIcon.icns" ]; then
  cp "$(dirname "$0")/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
else
  echo "warning: Scripts/AppIcon.icns missing — run Scripts/generate-icon.sh first, or the app will show a generic icon" >&2
fi

# Two different resource_bundle_accessor.swift shapes get generated
# depending on which build system actually ran (verified by reading both
# generated accessors rather than assuming one applies to both):
#  - plain `swift build` (single-arch debug): looks for the bundle at
#    Bundle.main.bundleURL + "TalkRemind_TalkRemind.bundle" — the .app's
#    own ROOT, not Contents/Resources.
#  - xcodebuild/XCBuild (universal release, triggered by --arch twice):
#    looks at Bundle.main.resourceURL first — Contents/Resources — falling
#    back to the bundle root only if that's missing.
# Contents/Resources is also the only one of the two that `codesign`
# accepts without complaint ("unsealed contents present in the bundle
# root" otherwise) — so that's the canonical copy for every config, with
# the root copy added only for debug, which is never signed/distributed.
if [ -d "$BIN_PATH/TalkRemind_TalkRemind.bundle" ]; then
  cp -R "$BIN_PATH/TalkRemind_TalkRemind.bundle" "$CONTENTS/Resources/TalkRemind_TalkRemind.bundle"
  if [ "$CONFIG" != "release" ]; then
    cp -R "$BIN_PATH/TalkRemind_TalkRemind.bundle" "$APP_DIR/TalkRemind_TalkRemind.bundle"
  fi
else
  echo "warning: TalkRemind_TalkRemind.bundle not found at $BIN_PATH — dictation-apps.json will fail to load" >&2
fi

echo "Built $APP_DIR"
