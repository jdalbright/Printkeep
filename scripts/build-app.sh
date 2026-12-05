#!/bin/zsh
# Builds PrintSorter.app and installs it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/PrintSorter"

APP="build/PrintSorter.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/PrintSorter"

# App icon, drawn by scripts/make-icon.swift.
rm -rf build/AppIcon.iconset
swift scripts/make-icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>PrintSorter</string>
  <key>CFBundleDisplayName</key><string>PrintSorter</string>
  <key>CFBundleIdentifier</key><string>local.printsorter</string>
  <key>CFBundleExecutable</key><string>PrintSorter</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string></string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"

DEST="$HOME/Applications/PrintSorter.app"
mkdir -p "$HOME/Applications"
pkill -x PrintSorter 2>/dev/null || true
rm -rf "$DEST"
mv "$APP" "$DEST"   # move, not copy, so Spotlight and Launchpad only see one app
echo "Installed $DEST"
