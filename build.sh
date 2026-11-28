#!/bin/bash
# Build Music Notch, install to ~/Applications and launch it.
set -euo pipefail
cd "$(dirname "$0")"
NAME="Music Notch"
APP="build/$NAME.app"

swift build -c release
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/MusicNotch "$APP/Contents/MacOS/MusicNotch"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Sign with a real identity when there is one, so the Automation permission
# survives rebuilds (an ad-hoc signature changes every build and re-prompts).
IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')
codesign --force --sign "${IDENTITY:--}" "$APP"

pkill -x MusicNotch 2>/dev/null || true
while pgrep -x MusicNotch >/dev/null; do sleep 0.1; done  # else `open` can reuse the dying copy
mkdir -p ~/Applications
rm -rf ~/Applications/"$NAME.app"
cp -R "$APP" ~/Applications/
open ~/Applications/"$NAME.app"
echo "Installed ~/Applications/$NAME.app. Hover the notch."
