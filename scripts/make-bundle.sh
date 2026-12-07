#!/bin/zsh
# Wraps a built Printkeep binary into Printkeep.app. Used by build-app.sh and release.sh.
#   scripts/make-bundle.sh <binary> <version> <build-number> <output.app>
set -euo pipefail
cd "$(dirname "$0")/.."
BIN=$1 VERSION=$2 BUILD=$3 APP=$4

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/Printkeep"
# Sparkle (automatic updates) is built next to the binary; ditto keeps the framework's symlinks.
ditto "$(dirname "$BIN")/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/Printkeep"

# App icon, drawn by scripts/make-icon.swift.
ICONSET="$(mktemp -d)/AppIcon.iconset"
swift scripts/make-icon.swift "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONSET")"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Printkeep</string>
  <key>CFBundleDisplayName</key><string>Printkeep</string>
  <key>CFBundleIdentifier</key><string>io.github.jdalbright.printkeep</string>
  <key>CFBundleExecutable</key><string>Printkeep</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSUIElement</key><true/>
  <key>SUFeedURL</key><string>https://github.com/jdalbright/Printkeep/releases/latest/download/appcast.xml</string>
  <key>SUPublicEDKey</key><string>//+1NflPgIofScYiZyVYGtclgNTP6Qc5fYtoC823GUo=</string>
  <key>SUEnableAutomaticChecks</key><true/>
  <key>NSHumanReadableCopyright</key><string>© $(date +%Y) Jake Albright. MIT License.</string>
</dict>
</plist>
PLIST
