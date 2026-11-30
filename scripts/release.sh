#!/bin/bash
# Cut a release:  scripts/release.sh 0.7.0
# Sets the version, commits, tags, builds the universal zip, publishes the GitHub release
# with a signed appcast.xml (what the app's auto-updater reads), and checks the public download.
# The Homebrew tap picks it up within the hour.
#
# Needs the Sparkle signing key in your login Keychain (made once with Sparkle's generate_keys).
# Lose it and installed copies can never update again, so keep a backup:
#   .build/artifacts/sparkle/Sparkle/bin/generate_keys -x sparkle-key.txt   (store it somewhere safe)
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:?usage: scripts/release.sh <version>}"
TAG="v$VERSION"
[[ -z "$(git status --porcelain)" ]] || { echo "Commit your changes first."; exit 1; }

SIGN_UPDATE=.build/artifacts/sparkle/Sparkle/bin/sign_update
[[ -x "$SIGN_UPDATE" ]] || swift package resolve
"$SIGN_UPDATE" --help >/dev/null 2>&1 || { echo "Sparkle's sign_update is missing"; exit 1; }
# Make sure the signing key is reachable before anything is tagged or pushed. The Keychain
# refuses while the screen is locked (error -25320).
PROBE=$(mktemp); trap 'rm -f "$PROBE"' EXIT
"$SIGN_UPDATE" "$PROBE" >/dev/null || { echo "Can't read the Sparkle key from the Keychain. Unlock the Mac and retry."; exit 1; }

# Sparkle compares CFBundleVersion, so it moves with every release.
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  # A run that stopped after tagging. Carry on, as long as the app itself hasn't changed since.
  echo "$TAG already exists; resuming the release from it."
  git diff --quiet "$TAG" HEAD -- Sources Resources Package.swift Package.resolved build.sh \
    || { echo "The app changed since $TAG was tagged. Use a new version number."; exit 1; }
  gh release view "$TAG" >/dev/null 2>&1 && { echo "$TAG is already released."; exit 1; }
else
  /usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString $VERSION" Resources/Info.plist
  /usr/libexec/PlistBuddy -c "Set CFBundleVersion $VERSION" Resources/Info.plist
  if ! git diff --quiet; then git commit -qam "v$VERSION"; fi
  git tag -a "$TAG" -m "Music Notch $TAG"
fi
git push -q origin HEAD:main "$TAG"

./build.sh --package
ZIP="dist/MusicNotch-$VERSION.zip"
NOTES=".github/release-notes.md"
URL="https://github.com/ryan-helou/MusicNotch/releases/download/$TAG/MusicNotch-$VERSION.zip"

# The appcast lives on the release itself, so .../releases/latest/download/appcast.xml always
# points at the newest one. sign_update prints: sparkle:edSignature="..." length="..."
SIGNATURE=$("$SIGN_UPDATE" "$ZIP")
[[ "$SIGNATURE" == *edSignature* ]] || { echo "Signing the update failed: $SIGNATURE"; exit 1; }
cat > dist/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Music Notch</title>
    <item>
      <title>Music Notch $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$VERSION</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <sparkle:releaseNotesLink>https://github.com/ryan-helou/MusicNotch/releases/tag/$TAG</sparkle:releaseNotesLink>
      <enclosure url="$URL" $SIGNATURE type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML

gh release create "$TAG" "$ZIP" dist/appcast.xml --title "Music Notch $TAG" --notes-file "$NOTES" --latest

curl -sfL -o /tmp/musicnotch-check.zip "$URL"
[[ "$(shasum -a 256 < /tmp/musicnotch-check.zip)" == "$(shasum -a 256 < "$ZIP")" ]] || { echo "Download mismatch"; exit 1; }
# GitHub's "latest" link can lag a few seconds behind a new release.
for attempt in $(seq 1 12); do
  curl -sfL "https://github.com/ryan-helou/MusicNotch/releases/latest/download/appcast.xml?$attempt" \
    | grep -q "<sparkle:version>$VERSION<" && break
  [[ $attempt == 12 ]] && { echo "The latest appcast doesn't show $VERSION"; exit 1; }
  sleep 5
done
echo "Released $TAG: $URL"
echo "sha256 $(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
