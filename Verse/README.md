# Verse: Spotify lyrics for macOS

**[⬇︎ Download Verse.dmg](https://github.com/aazimnabil74-rgb/verse-and-tide/releases/latest/download/Verse.dmg)** · macOS 14 or newer · Apple and Intel Macs

1. Open `Verse.dmg` and drag **Verse** into **Applications**.
2. Open Verse. macOS blocks it the first time because it isn't signed with a paid Apple Developer ID. Click **Done**.
3. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
4. Allow Verse to control Spotify when macOS asks.

You need the Spotify desktop app. Verse is an independent project, not made or endorsed by Spotify.

A SwiftUI app that shows what's playing in Spotify, beautifully.

**Main window**
- Big album artwork on a slowly moving ambient background made from the cover's colors
- Time-synced lyrics that scroll on their own, with a karaoke-style fill on the line being sung
- Click any line to jump there. Play/pause, next/previous and a draggable progress bar

**Desktop widget** (Window → Show Desktop Widget, ⇧⌘W)
- Small, Medium or Large. Right-click the widget to switch sizes
- Sits on the desktop behind your windows, or floats on top
- Drag it anywhere. It reopens where you left it

**Full-screen Now Playing** (⇧⌘F)
- Comes up on its own when the Mac has been idle for a minute and Spotify is playing (change the delay in Settings)
- Big cover, huge karaoke lyrics and a clock on the moving background. Move the mouse or press a key to exit
- macOS doesn't let apps draw on the lock screen, so this is the closest thing: it shows until the Mac locks

**Keyboard light sync** (Settings → Keyboard Light, or the menu bar panel)
- The MacBook's built-in keyboard light pulses on the beat, or glows with the loudness
- Needs macOS 14.2+ and the System Audio Recording permission. Only Spotify's sound is used, and nothing is saved
- Your own brightness comes back when the music stops. External keyboards aren't supported

**Battery Saver** (Settings → Battery Saver, or the menu bar panel)
- On battery (default), Always or Never
- Still background, no karaoke fill or blur, fewer Spotify checks. Lyrics and the keyboard light keep working

**Menu bar**
- Shows the line being sung right in the menu bar. Click it for a mini player

**Shortcuts**
| Keys | Action |
|---|---|
| Space | Play / pause |
| ⌘← / ⌘→ | Previous / next track |
| ⌥⌘← / ⌥⌘→ | Back / forward 10 seconds |
| ⌘[ / ⌘] | Show lyrics earlier / later (fix out-of-sync lyrics) |
| ⌥⌘0 | Reset lyric timing |
| ⌘+ / ⌘- | Bigger / smaller lyrics |
| ⇧⌘W | Show the desktop widget |
| ⇧⌘F | Full-screen Now Playing |
| ⌘, | Settings (text size, timing, widget, menu bar, open at login) |

Verse reads the Spotify **desktop app** through AppleScript, so it needs no Spotify login.
Lyrics come from [LRCLIB](https://lrclib.net), a free and open lyrics database.

## Build
Needs macOS 14+ and the Xcode Command Line Tools (`xcode-select --install`).

    bash build-app.sh             # builds Verse.app here
    bash build-app.sh --install   # builds, copies to /Applications and opens it

The app icon is drawn by `Scripts/make-icon.swift` and stored in `Resources/AppIcon.icns`.

## Put it on another Mac
    bash make-download.sh         # makes download/Verse.dmg for Apple and Intel Macs
