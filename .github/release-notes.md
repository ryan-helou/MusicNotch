## What's new in 0.7.2

- **Always centred.** On Macs without a notch, the island stays in the exact middle of the menu bar. When menu bar icons get close, it narrows so it stops short of them, instead of sliding sideways as 0.7.1 did. If your icons reach past the middle, hide a few (⌘-drag them off the menu bar) to give the island room.

**Install:** download `MusicNotch-*.zip` below, unzip, drag **Music Notch** to Applications and open it. Or with Homebrew:

```bash
brew trust ryan-helou/tap
brew install --cask ryan-helou/tap/music-notch
```

**First launch:** Music Notch isn't notarized by Apple yet, so macOS will warn it can't verify it. Click **Done**, then **System Settings → Privacy & Security → Open Anyway**. Only needed once. Then click **OK** when it asks to control Spotify or Music.

Works on Apple Silicon and Intel, macOS 14 or newer. Liquid Glass needs macOS 26; older versions get frosted glass.
