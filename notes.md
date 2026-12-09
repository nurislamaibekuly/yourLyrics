## yourLyrics v0.6.7

### Fixes
- **Windows & Linux Media Session Stability**:
  - Lyrics no longer jitter or jump back and forth while a song plays. The app now projects the player's last reported position itself instead of re-snapping to a fresh estimate every poll, and ignores tiny position differences.
  - Lyrics no longer disappear and reload when a track changes. A player briefly reporting nothing (Spotify does this between songs) no longer clears the screen; it only clears after about 2 seconds with nothing playing.
  - **Windows**: one unresponsive media app (such as a hung browser tab) no longer stalls updates for several seconds.
- **App Icon on Windows**: `yourLyrics.exe` now carries the app icon, so Explorer, the taskbar, the Start menu and shortcuts show it.
- **App Icon on Linux**: The window now matches its app menu entry, so docks and app switchers (including on Wayland) show the yourLyrics icon. The menu entry also points straight at the icon file.

> **Android sideloading note:** Because the APK is distributed outside Google Play, Play Protect may show an *"Unrecognized developer"* prompt. Tap **More details → Install anyway** to install. Signed updates from v0.6.2+ install cleanly in place.

### Platforms
- **macOS**: Apple Silicon (`arm64`) & Intel (`x64`)
- **Android**: Universal, `arm64-v8a`, `armeabi-v7a`, and `x86_64` APKs (phones, tablets & Android TV)
- **Windows**: `x64`
- **Linux**: `x64`
