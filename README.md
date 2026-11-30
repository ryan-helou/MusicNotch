# Music Notch

<p align="center"><img src="docs/icon.png" width="110" alt="Music Notch icon"></p>

<p align="center"><img src="docs/demo.gif" width="560" alt="Demo: a song change peeks the title, hovering opens the player, pause and play, seek, then it tucks back into the notch"></p>

<p align="center">
  <a href="https://github.com/ryan-helou/MusicNotch/releases/latest"><img src="https://img.shields.io/github/v/release/ryan-helou/MusicNotch?label=download&color=8a5cf6" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-555" alt="Universal">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

**Turn your Mac's notch into a Dynamic Island for your music.** Album art and a live equalizer sit beside the camera; hover and it opens into a full player. Free, open source, 2 MB, and it works on Macs and external displays without a notch too.

Every part of it is yours to change: 9 one-click presets, your own saved setups, Liquid Glass or solid black, colors pulled from the album cover, size, corners, fonts, animation speed and bounce, and what shows in each state.

- Album art, song and artist from Spotify or Apple Music
- Previous, play/pause and next right from the notch
- Add the playing song to a playlist you choose (Apple Music or Spotify), and click again to remove it
- Live progress bar
- Click the album art to jump to the app
- Works on Macs without a notch too (a floating island at the top of the screen)
- Peeks the new song's name when the track changes
- Drag the progress bar to seek
- Solid black or frosted Liquid Glass island, tinted by the album cover
- Presets that set up everything at once (Classic, Glass, Aurora, Minimal, Neon, Soft, Focus, Party, Studio), plus your own saved setups, in a glass settings window with a live preview
- Optional volume slider (music app or whole Mac), plus scroll on the island to change volume
- Fully customizable: colors, size, roundness, fonts, animation speed and bounce, hover or click to open, delays, what shows in each state, which display, which music app
- Updates itself: checks once a day and installs new versions when no music is playing
- No Dock icon; an optional menu bar icon for Settings and Quit

Work in progress. More widgets are coming to the island.

## Make it yours

Pick a preset and every option changes at once, or tune anything yourself and save it as your own.

<p align="center"><img src="docs/presets.gif" width="600" alt="Clicking through presets: Neon, Minimal, Aurora, Soft and Classic, with the live preview changing each time"></p>

## Install (1 minute)

1. **[Download the latest version](https://github.com/ryan-helou/MusicNotch/releases/latest)** and unzip it.
2. Drag **Music Notch** into your **Applications** folder and open it.
3. macOS will warn that it can't verify the app (it isn't notarized by Apple yet). Click **Done**, then go to **System Settings → Privacy & Security** and click **Open Anyway**. Only needed once.
4. Click **OK** when it asks to control Spotify or Music, then hover the top of your screen.

Works on Apple Silicon and Intel, macOS 14 or newer. Liquid Glass needs macOS 26; older versions get frosted glass.

Open Settings from the gear in the island, the menu bar icon, right-clicking the island, or by opening the app again.

<details>
<summary><b>Install with Homebrew</b></summary>

```bash
brew trust ryan-helou/tap
brew install --cask ryan-helou/tap/music-notch
```
</details>

<details>
<summary><b>Build it yourself</b></summary>

You need Apple's free developer tools (your Mac offers to install them if missing).

```bash
git clone https://github.com/ryan-helou/MusicNotch.git
cd MusicNotch
./build.sh
```

Cut a release with `scripts/release.sh <version>`; the Homebrew tap picks it up within the hour.
</details>

## License

MIT. Built by [Ryan Helou](https://github.com/ryan-helou).

## How it works

Swift + SwiftUI, a borderless panel above the menu bar. Since macOS 15.4 Apple locks the private "now playing" API to its own apps, so Music Notch talks to Spotify and Music directly over AppleScript, refreshes the instant they announce a track change, and never launches an app that is closed.

Requires macOS 14+.
