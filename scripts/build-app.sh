#!/bin/zsh
# Development build: builds Printkeep.app for this Mac and installs it to ~/Applications.
# For a build to share with other people, use scripts/release.sh.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Printkeep"
VERSION="$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)"
APP="build/Printkeep.app"
scripts/make-bundle.sh "$BIN" "${VERSION:-0.0}-dev" "$(git rev-list --count HEAD 2>/dev/null || echo 1)" "$APP"
codesign --force --sign - "$APP"

DEST="$HOME/Applications/Printkeep.app"
mkdir -p "$HOME/Applications"
pkill -x Printkeep 2>/dev/null || true
rm -rf "$DEST"
mv "$APP" "$DEST"   # move, not copy, so Spotlight and Launchpad only see one app
echo "Installed $DEST"
