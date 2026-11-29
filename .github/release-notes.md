## What's new in 0.7.0

- **Updates itself.** Music Notch now checks for new versions once a day and installs them when no music is playing, so this is the last update you'll install by hand. Turn it off or check now in Settings → General, or from the menu bar icon.
- **Much lighter on battery.** It only checks the music app often while a song is playing. With music paused it uses about 17× less CPU, and Spotify does less work too.

**Install:** download `MusicNotch-*.zip` below, unzip, drag **Music Notch** to Applications and open it. Or with Homebrew:

```bash
brew trust ryan-helou/tap
brew install --cask ryan-helou/tap/music-notch
```

**First launch:** Music Notch isn't notarized by Apple yet, so macOS will warn it can't verify it. Click **Done**, then **System Settings → Privacy & Security → Open Anyway**. Only needed once. Then click **OK** when it asks to control Spotify or Music.

Works on Apple Silicon and Intel, macOS 14 or newer. Liquid Glass needs macOS 26; older versions get frosted glass.
