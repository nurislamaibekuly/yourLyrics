## yourLyrics v0.6.9

### Fixes
- **Windows Media Helper Freezing**: The Windows media helper no longer freezes a couple of seconds after it starts. It locked up while reading album art, which made it restart every ~25 seconds and briefly show "No song playing". Album art is now read with a time limit, so it can never hang the helper.
- **Windows Cover Art**: Album artwork is now read in a way that can't come back empty, so covers from Spotify, browsers and other media apps should show up. If a player provides no artwork, the log now says so.
- **Windows Media Session**: If the helper ever has to restart, the current song stays on screen instead of flashing "No song playing".

> **Android sideloading note:** Because the APK is distributed outside Google Play, Play Protect may show an *"Unrecognized developer"* prompt. Tap **More details → Install anyway** to install. Signed updates from v0.6.2+ install cleanly in place.

### Platforms
- **macOS**: Apple Silicon (`arm64`) & Intel (`x64`)
- **Android**: Universal, `arm64-v8a`, `armeabi-v7a`, and `x86_64` APKs (phones, tablets & Android TV)
- **Windows**: `x64`
- **Linux**: `x64`
