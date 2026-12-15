#!/bin/bash
# Builds TickBar.app and installs it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
APP="TickBar.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/TickBar" "$APP/Contents/MacOS/TickBar"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"

mkdir -p "$HOME/Applications"
pkill -x TickBar 2>/dev/null || true
rm -rf "$HOME/Applications/$APP"
cp -R "$APP" "$HOME/Applications/"
echo "Installed to ~/Applications/$APP — open it with: open ~/Applications/$APP"
