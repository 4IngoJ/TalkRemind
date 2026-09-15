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
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BIN_PATH/TalkRemind" "$CONTENTS/MacOS/TalkRemind"
cp "$(dirname "$0")/Info.plist" "$CONTENTS/Info.plist"

if [ -f "$(dirname "$0")/AppIcon.icns" ]; then
  cp "$(dirname "$0")/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
else
  echo "warning: Scripts/AppIcon.icns missing — run Scripts/generate-icon.sh first, or the app will show a generic icon" >&2
fi

# SwiftPM's generated resource_bundle_accessor.swift looks for the
# resource bundle at Bundle.main.bundleURL + "TalkRemind_TalkRemind.bundle"
# — that's the .app's own root, NOT Contents/Resources (verified by
# reading the actual generated accessor rather than assuming). Get this
# wrong and every DictationAppsCatalog.load() call fails at runtime with
# "dictation-apps.json not found in bundle" — silent from the Finder,
# obvious in the log.
if [ -d "$BIN_PATH/TalkRemind_TalkRemind.bundle" ]; then
  cp -R "$BIN_PATH/TalkRemind_TalkRemind.bundle" "$APP_DIR/TalkRemind_TalkRemind.bundle"
else
  echo "warning: TalkRemind_TalkRemind.bundle not found at $BIN_PATH — dictation-apps.json will fail to load" >&2
fi

echo "Built $APP_DIR"
