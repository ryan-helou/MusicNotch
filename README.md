# Music Notch

A Dynamic Island for the Mac. The notch at the top of your screen turns into a live music player: album art and a moving equalizer sit beside the camera, and hovering it opens the full player.

- Album art, song and artist from Spotify or Apple Music
- Previous, play/pause and next right from the notch
- Live progress bar
- Click the album art to jump to the app
- Works on Macs without a notch too (a black island at the top of the screen)
- No Dock icon, no menu bar clutter

Work in progress. More widgets are coming to the island.

## Install

```bash
./build.sh
```

Builds, installs to `~/Applications` and launches. The first time, macOS asks to let Music Notch control Spotify / Music; click OK. Right-click the open island to quit.

## How it works

Swift + SwiftUI, a borderless panel above the menu bar. Since macOS 15.4 Apple locks the private "now playing" API to its own apps, so Music Notch talks to Spotify and Music directly over AppleScript, refreshes the instant they announce a track change, and never launches an app that is closed.

Requires macOS 14+.
