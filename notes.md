## yourLyrics v0.6.3

### Fixes & Improvements
- **Animated Artwork Caching & Instant Resume**: Animated artworks are now cached locally on disk across all platforms (macOS, Windows, Linux, and Android) with a persistent index and 250 MB LRU cap. Toggling lyrics on/off in iOS mode now pauses and resumes the loaded video instead of refetching it, with a smooth synchronized cover morph.
- **Swapped Lyrics & Pronunciation**: Fixed swapped lyrics (such as Arabic/RTL) falling back to static text — the secondary original lyric line now keeps full word-by-word karaoke sweep.
- **Android Security & Compatibility**: Removed `RECORD_AUDIO` permission and `Visualizer` bridge on Android (reducing false-positive security scanner warnings), set `allowBackup="false"`, and ensured APKs are signed with v1 + v2 + v3 schemes for broad Android / MIUI compatibility.

> **Android sideloading note:** Because the APK is distributed outside Google Play, Play Protect may show an *"Unrecognized developer"* prompt — tap **More details → Install anyway** to install. Future updates signed with the same key will install cleanly in place.

### Platforms
- **macOS**: Apple Silicon (`arm64`) & Intel (`x64`) standalone `.app` bundles
- **Android**: Signed `arm64-v8a`, `armeabi-v7a`, and `x86_64` APKs (phones, tablets & Android TV)
- **Windows**: `x64` (experimental)
- **Linux**: `x64` (experimental)
