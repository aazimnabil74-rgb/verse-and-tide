# Tide: waves on your MacBook keyboard

**[⬇︎ Download Tide.dmg](https://github.com/aazimnabil74-rgb/verse-and-tide/releases/latest/download/Tide.dmg)** · macOS 14 or newer · MacBooks with a keyboard light

The keyboard light rests at a faint glow, rolls in like a beach wave when you type, then drains away.

- Lives in the menu bar (wave icon): on/off, Calm / Normal / Lively, brightness, open at login
- Sees how many keys you press, never which ones, and needs no permission
- A MacBook has one light for all its keys, so the whole keyboard glows together. External keyboard lights aren't supported
- Your own brightness comes back when you turn it off or quit
- With [Verse](../Verse) pulsing the light to music, Tide waits and takes over again afterwards

## Build
Needs the Xcode Command Line Tools (`xcode-select --install`).

    bash build.sh             # builds Tide.app and download/Tide.dmg
    bash build.sh --install   # also puts it in /Applications and opens it
