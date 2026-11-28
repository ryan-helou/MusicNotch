#!/bin/bash
# Cut a release:  scripts/release.sh 0.7.0
# Sets the version, commits, tags, builds the universal zip, publishes the GitHub release
# and checks the public download. The Homebrew tap picks it up within the hour.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:?usage: scripts/release.sh <version>}"
TAG="v$VERSION"
[[ -z "$(git status --porcelain)" ]] || { echo "Commit your changes first."; exit 1; }

/usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString $VERSION" Resources/Info.plist
if ! git diff --quiet; then git commit -qam "v$VERSION"; fi
git tag -a "$TAG" -m "Music Notch $TAG"
git push -q origin main "$TAG"

./build.sh --package
ZIP="dist/MusicNotch-$VERSION.zip"
NOTES=".github/release-notes.md"
gh release create "$TAG" "$ZIP" --title "Music Notch $TAG" --notes-file "$NOTES" --latest

URL="https://github.com/ryan-helou/MusicNotch/releases/download/$TAG/MusicNotch-$VERSION.zip"
curl -sfL -o /tmp/musicnotch-check.zip "$URL"
[[ "$(shasum -a 256 < /tmp/musicnotch-check.zip)" == "$(shasum -a 256 < "$ZIP")" ]] || { echo "Download mismatch"; exit 1; }
echo "Released $TAG: $URL"
echo "sha256 $(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
