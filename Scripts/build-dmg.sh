#!/bin/bash
# Packages the installed /Applications/TalkRemind.app into a distributable
# .dmg — the friendliest first-time download for someone who isn't already
# on Sparkle auto-updates: open it, drag the app onto the Applications
# shortcut, done. (Sparkle's own update mechanism keeps using the .zip
# uploaded to GitHub Releases — this .dmg is for the initial download only.)
#
# Run ./Scripts/sign-and-notarize.sh first — this script also signs and
# notarizes the .dmg itself, but expects the app already inside it to carry
# a stapled Developer ID signature, or the app's own notarization ticket
# won't be there once someone drags it out of the mounted volume.
set -euo pipefail

cd "$(dirname "$0")/.."

INSTALL_DIR="/Applications/TalkRemind.app"
if [ ! -d "$INSTALL_DIR" ]; then
  echo "No app at $INSTALL_DIR — run ./Scripts/install.sh first." >&2
  exit 1
fi

IDENTITY="Developer ID Application: INGO WOLFGANG JURZ (4952CT778U)"
KEYCHAIN_PROFILE="SideSchedule-Notarization"

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$INSTALL_DIR/Contents/Info.plist")
DMG_NAME="TalkRemind-${VERSION}.dmg"

STAGING_DIR=$(mktemp -d)
trap 'rm -rf "$STAGING_DIR"' EXIT

cp -R "$INSTALL_DIR" "$STAGING_DIR/TalkRemind.app"
ln -s /Applications "$STAGING_DIR/Applications"

rm -f "$DMG_NAME"
hdiutil create -volname "TalkRemind" -srcfolder "$STAGING_DIR" -ov -format UDZO "$DMG_NAME" -quiet

if security find-identity -v -p codesigning 2>/dev/null | grep -q "Developer ID Application"; then
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$DMG_NAME"
  xcrun notarytool submit "$DMG_NAME" --keychain-profile "$KEYCHAIN_PROFILE" --wait
  xcrun stapler staple "$DMG_NAME"
  echo "Signed, notarized and stapled $(pwd)/$DMG_NAME"
else
  echo "No Developer ID Application identity found — created $(pwd)/$DMG_NAME unsigned. Downloaders will see a Gatekeeper warning; set up Developer ID signing first."
fi
