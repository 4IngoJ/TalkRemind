#!/bin/bash
# Builds a release .app bundle and installs it into /Applications, so the
# app behaves like a normal installed application (stable path, shows up
# in Spotlight/Launchpad, survives the build directory being cleaned).
set -euo pipefail

cd "$(dirname "$0")/.."

INSTALL_DIR="/Applications/TalkRemind.app"

pkill -x TalkRemind 2>/dev/null || true

./Scripts/build-app.sh release

# Must match build-app.sh's own arch selection exactly — a universal
# release build lands in a different --show-bin-path than a single-arch
# one, and reading the wrong one here would silently install whatever
# stale .app (or none) happens to already be sitting at that other path.
BIN_PATH=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)
BUILT_APP="$BIN_PATH/TalkRemind.app"

rm -rf "$INSTALL_DIR"
cp -R "$BUILT_APP" "$INSTALL_DIR"
xattr -cr "$INSTALL_DIR"

echo "Installed to $INSTALL_DIR (still ad-hoc signed — run Scripts/sign-and-notarize.sh before distributing)"
