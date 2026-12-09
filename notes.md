## yourLyrics v0.6.8

### Fixes
- **Windows Cover Art**: Album artwork from Windows media apps now shows up. The helper read the image into a buffer that PowerShell could hand back empty, and never retried after that. It now copies the image directly, checks it is a real image, and retries until it gets one.
- **Windows Media Session**:
  - The current song no longer disappears with "No song playing" after a couple of seconds. A slow or failed read from Windows now keeps the song on screen; it only clears when Windows actually reports that nothing is playing.
  - Play, pause, skip and seek work again. They now find the player's session fresh each time instead of relying on one that could go stale.
  - Slow media apps get the same time to answer as in the Electron version.
  - The log now says why the session dropped (helper exit code, no active session, or the read error), to make any remaining problems easy to pin down.

> **Android sideloading note:** Because the APK is distributed outside Google Play, Play Protect may show an *"Unrecognized developer"* prompt. Tap **More details → Install anyway** to install. Signed updates from v0.6.2+ install cleanly in place.

### Platforms
- **macOS**: Apple Silicon (`arm64`) & Intel (`x64`)
- **Android**: Universal, `arm64-v8a`, `armeabi-v7a`, and `x86_64` APKs (phones, tablets & Android TV)
- **Windows**: `x64`
- **Linux**: `x64`
