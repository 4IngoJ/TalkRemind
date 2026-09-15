#!/bin/bash
# Re-signs the installed app for distribution with the Developer ID
# Application identity + Hardened Runtime, then submits it to Apple for
# notarization and staples the ticket. Run after install.sh and before
# zipping/dmg'ing a release — without this, Gatekeeper shows every
# first-time downloader an "Apple could not verify this app is free of
# malware" warning instead of opening it directly.
#
# Signing order matters under Hardened Runtime: nested executables must be
# signed before whatever contains them, or the outer signature is invalid.
# Sparkle ships Autoupdate/XPCServices/Updater.app pre-signed ad-hoc with
# the runtime flag already set — this re-signs each with our real identity
# in the order Sparkle's own docs specify, deepest first. Mirrors
# sideschedule's Scripts/sign-and-notarize.sh, which established this
# order the hard way.
#
# The "SideSchedule-Notarization" keychain profile is not app-specific —
# `xcrun notarytool store-credentials` stores Apple ID/API-key credentials
# for the whole Apple Developer account, so the same profile notarizes any
# app under that account. Reused here rather than creating a
# TalkRemind-specific profile with the same underlying credentials.
set -euo pipefail

cd "$(dirname "$0")/.."

APP="/Applications/TalkRemind.app"
IDENTITY="Developer ID Application: INGO WOLFGANG JURZ (4952CT778U)"
KEYCHAIN_PROFILE="SideSchedule-Notarization"
SPARKLE_VERSIONED="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"

if [ ! -d "$APP" ]; then
  echo "No app at $APP — run ./Scripts/install.sh first." >&2
  exit 1
fi

xattr -cr "$APP"

sign() {
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$1"
}

sign "$SPARKLE_VERSIONED/Autoupdate"
sign "$SPARKLE_VERSIONED/XPCServices/Downloader.xpc"
sign "$SPARKLE_VERSIONED/XPCServices/Installer.xpc"
sign "$SPARKLE_VERSIONED/Updater.app"
sign "$APP/Contents/Frameworks/Sparkle.framework"

# TalkRemind needs no special entitlements (unlike Sideschedule's Calendar
# access): Accessibility permission is TCC-gated by a System Settings
# toggle, not a hardened-runtime entitlement, so a plain sign is enough.
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"

echo "Verifying signature..."
codesign --verify --deep --strict --verbose=2 "$APP"
spctl --assess --type execute --verbose=4 "$APP" || echo "(spctl will report rejected until notarization completes below — that's expected at this point)"

echo "Signed with Developer ID. Submitting for notarization (can take a few minutes)..."

NOTARIZE_ZIP=$(mktemp -d)/TalkRemind-notarize.zip
ditto -c -k --keepParent "$APP" "$NOTARIZE_ZIP"

xcrun notarytool submit "$NOTARIZE_ZIP" --keychain-profile "$KEYCHAIN_PROFILE" --wait

xcrun stapler staple "$APP"

echo "Notarized and stapled: $APP"
