#!/bin/zsh
# Code-signs Printkeep.app, including the Sparkle framework inside it.
#   scripts/sign-app.sh <Printkeep.app> [identity]
# With no identity (or "-") the app is ad-hoc signed. With a Developer ID it uses the hardened
# runtime and a secure timestamp, signing Sparkle's helpers inside-out as Sparkle's docs describe.
set -euo pipefail
APP=$1 ID=${2:--}
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"

if [[ "$ID" == "-" ]]; then
  codesign --force --deep --sign - "$APP"
else
  sign() { codesign --force --timestamp --options runtime --sign "$ID" "$@"; }
  sign "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
  sign --preserve-metadata=entitlements "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"
  sign "$SPARKLE/Versions/B/Autoupdate"
  sign "$SPARKLE/Versions/B/Updater.app"
  sign "$SPARKLE"
  sign "$APP"
fi
codesign --verify --deep --strict "$APP"
