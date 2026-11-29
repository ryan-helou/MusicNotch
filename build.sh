#!/bin/bash
# Build Music Notch.
#   ./build.sh            build, install to ~/Applications (or replace the /Applications copy) and launch
#   ./build.sh --package  build a universal (Apple Silicon + Intel) zip in dist/ for a release
set -euo pipefail
cd "$(dirname "$0")"
NAME="Music Notch"
APP="build/$NAME.app"

if [[ "${1:-}" == "--package" ]]; then
  swift build -c release --arch arm64 --arch x86_64
  OUT=".build/apple/Products/Release"
else
  swift build -c release
  OUT=".build/release"
fi
BIN="$OUT/MusicNotch"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/MusicNotch"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
ditto "$OUT/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"  # ditto keeps its symlinks

# Sign inside out: Sparkle's helpers, then the framework, then the app.
sign_all() {
  local id="$1" fw="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
  for item in "$fw"/XPCServices/*.xpc "$fw/Autoupdate" "$fw/Updater.app" "$APP/Contents/Frameworks/Sparkle.framework"; do
    [[ -e "$item" ]] && codesign --force --sign "$id" "$item"
  done
  codesign --force --sign "$id" "$APP"
}

if [[ "${1:-}" == "--package" ]]; then
  # Releases are ad-hoc signed (no Developer ID yet, so not notarized).
  sign_all -
  VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
  mkdir -p dist
  ZIP="dist/MusicNotch-$VERSION.zip"
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
  echo "Packaged $ZIP"
  exit 0
fi

# Local builds use a real identity when there is one, so the Automation permission
# survives rebuilds (an ad-hoc signature changes every build and re-prompts).
IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')
sign_all "${IDENTITY:--}"

pkill -x MusicNotch 2>/dev/null || true
while pgrep -x MusicNotch >/dev/null; do sleep 0.1; done  # else `open` can reuse the dying copy
# Replace the copy you already have (e.g. from Homebrew in /Applications) so there's only ever one.
DEST=~/Applications
[[ -d "/Applications/$NAME.app" ]] && DEST=/Applications
mkdir -p "$DEST"
rm -rf "$DEST/$NAME.app"
cp -R "$APP" "$DEST/"
[[ "$DEST" == /Applications ]] && rm -rf ~/Applications/"$NAME.app"
# LaunchServices sometimes isn't ready for a freshly copied bundle yet (error -600/-609).
for _ in 1 2 3 4 5; do open "$DEST/$NAME.app" 2>/dev/null && break; sleep 1; done
echo "Installed $DEST/$NAME.app. Hover the notch."
