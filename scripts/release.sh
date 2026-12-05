#!/bin/zsh
# Builds a Printkeep release for other people: a universal (Apple Silicon + Intel) app in a .dmg.
#   scripts/release.sh 1.0.0
#
# Signing is optional. Without it the app is ad-hoc signed, and people must approve it once in
# System Settings → Privacy & Security → Open Anyway. With an Apple Developer ID:
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
#   NOTARY_PROFILE=printkeep scripts/release.sh 1.0.0
# NOTARY_PROFILE is a saved notarytool login: xcrun notarytool store-credentials printkeep
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=${1:?usage: scripts/release.sh <version, e.g. 1.0.0>}
BUILD=$(git rev-list --count HEAD)
OUT=build/release
APP="$OUT/Printkeep.app"
DMG="$OUT/Printkeep-$VERSION.dmg"
rm -rf "$OUT" && mkdir -p "$OUT"

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Printkeep"
lipo -info "$BIN"
scripts/make-bundle.sh "$BIN" "$VERSION" "$BUILD" "$APP"

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
else
  echo "warning: SIGN_IDENTITY not set, so this build is ad-hoc signed (unsigned beta)"
  codesign --force --sign - "$APP"
fi
codesign --verify --strict "$APP"

# A disk image with the app and a shortcut to Applications to drag it into.
STAGE="$OUT/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
diskutil image create from --format UDZO --volumeName "Printkeep $VERSION" "$STAGE" "$DMG" >/dev/null
rm -rf "$STAGE"

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
  fi
fi

shasum -a 256 "$DMG"
echo "Built $DMG"
