#!/bin/zsh
# Builds a Printkeep release for other people: a universal (Apple Silicon + Intel) app in a .dmg.
#   scripts/release.sh 1.0.0 notes.md
#
# Signing is optional. Without it the app is ad-hoc signed, and people must approve it once in
# System Settings → Privacy & Security → Open Anyway. With an Apple Developer ID:
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
#   NOTARY_PROFILE=printkeep scripts/release.sh 1.0.0
# NOTARY_PROFILE is a saved notarytool login: xcrun notarytool store-credentials printkeep
#
# Also writes appcast.xml, the Sparkle update feed. Upload it to the same GitHub release as the DMG:
# installed copies read releases/latest/download/appcast.xml. The DMG is signed with the Sparkle key
# in your login Keychain (account "printkeep"; created with generate_keys --account printkeep).
# For testing an update locally: BUILD=<number> DOWNLOAD_BASE=http://localhost:8765 scripts/release.sh 9.9.9
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=${1:?usage: scripts/release.sh <version> [release-notes.md]}
# Markdown release notes, shown in the update window and used for the GitHub release.
NOTES=${2:-}
BUILD=${BUILD:-$(git rev-list --count HEAD)}
DOWNLOAD_BASE=${DOWNLOAD_BASE:-https://github.com/jdalbright/Printkeep/releases/download/v$VERSION}
SPARKLE_BIN=.build/artifacts/sparkle/Sparkle/bin
OUT=build/release
APP="$OUT/Printkeep.app"
DMG="$OUT/Printkeep-$VERSION.dmg"
rm -rf "$OUT" && mkdir -p "$OUT"

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Printkeep"
lipo -info "$BIN"
scripts/make-bundle.sh "$BIN" "$VERSION" "$BUILD" "$APP"

[[ -n "${SIGN_IDENTITY:-}" ]] || echo "warning: SIGN_IDENTITY not set, so this build is ad-hoc signed (unsigned beta)"
scripts/sign-app.sh "$APP" "${SIGN_IDENTITY:--}"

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

# Sparkle feed with one item: this release, signed with the Sparkle key.
SIG=$("$SPARKLE_BIN/sign_update" --account printkeep "$DMG")
if [[ -n "$NOTES" ]]; then NOTES_TEXT=$(<"$NOTES"); else NOTES_TEXT="Bug fixes and improvements."; fi
[[ "$NOTES_TEXT" != *"]]>"* ]] || { echo "error: release notes can't contain ]]>" >&2; exit 1; }
cat > "$OUT/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Printkeep</title>
    <item>
      <title>Printkeep $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
      <description sparkle:format="markdown"><![CDATA[
$NOTES_TEXT
]]></description>
      <sparkle:fullReleaseNotesLink>https://github.com/jdalbright/Printkeep/releases</sparkle:fullReleaseNotesLink>
      <enclosure url="$DOWNLOAD_BASE/Printkeep-$VERSION.dmg" type="application/octet-stream" $SIG/>
    </item>
  </channel>
</rss>
XML

# Remove the loose app so macOS doesn't list it next to the installed copy (only the DMG ships).
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -u "$APP" 2>/dev/null || true
rm -rf "$APP"

shasum -a 256 "$DMG"
echo "Built $DMG and $OUT/appcast.xml"
