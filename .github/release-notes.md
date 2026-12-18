## What's new in 0.8.3

- **Keep typing after a playback click.** Skip, play, or pause from the notch while your current window keeps keyboard focus.

## What's new in 0.8.2

- **Out of the way when you go fullscreen.** Watching a movie or using any app in fullscreen, the island hides, and comes back when you leave.

## What's new in 0.8.1

- **The ✓ now shows for songs already in your playlist**, including ones you added in Spotify itself. Before, it only knew about songs added from Music Notch while the island stayed open long enough.

## What's new in 0.8.0

- **Add to playlist.** A + in the open player adds the song to a playlist you pick in Settings → General. Click the ✓ to take it back out. Works with Apple Music right away; Spotify needs a free developer app of your own (Settings walks you through it, 2 minutes).
- **A better-looking island.** On Macs without a notch it now floats as its own capsule instead of pretending to be a notch. The open player glows with the song's own cover, blurred and slowly drifting. Smoother corners, colours that match the cover, and a calmer paused state.
- **Never covers your menu bar icons.** It stays centred when there's room and steps aside only when the menu bar is full, so icons like the green camera light are never hidden.

**Install:** download `MusicNotch-*.zip` below, unzip, drag **Music Notch** to Applications and open it. Or with Homebrew:

```bash
brew trust ryan-helou/tap
brew install --cask ryan-helou/tap/music-notch
```

**First launch:** Music Notch isn't notarized by Apple yet, so macOS will warn it can't verify it. Click **Done**, then **System Settings → Privacy & Security → Open Anyway**. Only needed once. Then click **OK** when it asks to control Spotify or Music.

Works on Apple Silicon and Intel, macOS 14 or newer. Liquid Glass needs macOS 26; older versions get frosted glass.
