#!/bin/bash
# Signs an app bundle with the Developer ID Application identity + Hardened
# Runtime. Called by install.sh (every local build) and by
# sign-and-notarize.sh (before it submits to Apple).
#
# Local dev builds need this too, not just releases: an ad-hoc/linker-signed
# binary has no stable code identity, and macOS TCC will not persist an
# Accessibility grant for one — the System Settings toggle appears on while
# AXIsProcessTrusted() keeps returning false, and every rebuild registers as
# a brand-new unknown app. Signing with the real identity keys the grant to
# the Team ID + bundle ID instead, so it survives rebuilds.
#
# Signing order matters under Hardened Runtime: nested executables must be
# signed before whatever contains them, or the outer signature is invalid.
# Sparkle ships Autoupdate/XPCServices/Updater.app pre-signed ad-hoc with
# the runtime flag already set — this re-signs each with our real identity
# in the order Sparkle's own docs specify, deepest first.
set -euo pipefail

APP="${1:-/Applications/TalkRemind.app}"
IDENTITY="Developer ID Application: INGO WOLFGANG JURZ (4952CT778U)"
SPARKLE_VERSIONED="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"

# A trusted timestamp keeps a signature valid after the signing certificate
# expires, which only matters for distributed builds. Local installs pass
# --no-timestamp so a slow or unreachable Apple timestamp server can't fail
# the build — TCC needs a stable identity, not a timestamp.
TIMESTAMP_FLAG="--timestamp"
if [ "${2:-}" = "--no-timestamp" ]; then
  TIMESTAMP_FLAG="--timestamp=none"
fi

if [ ! -d "$APP" ]; then
  echo "No app at $APP" >&2
  exit 1
fi

xattr -cr "$APP"

sign() {
  codesign --force --options runtime $TIMESTAMP_FLAG --sign "$IDENTITY" "$1"
}

sign "$SPARKLE_VERSIONED/Autoupdate"
sign "$SPARKLE_VERSIONED/XPCServices/Downloader.xpc"
sign "$SPARKLE_VERSIONED/XPCServices/Installer.xpc"
sign "$SPARKLE_VERSIONED/Updater.app"
sign "$APP/Contents/Frameworks/Sparkle.framework"

# TalkRemind needs no special entitlements: Accessibility permission is
# TCC-gated by a System Settings toggle, not a hardened-runtime entitlement.
codesign --force --options runtime $TIMESTAMP_FLAG --sign "$IDENTITY" "$APP"

codesign --verify --deep --strict "$APP"
echo "Signed with Developer ID: $APP"
