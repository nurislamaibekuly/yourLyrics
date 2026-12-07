## yourLyrics v0.6.4

### New & Improved
- **Configurable Lyrics Providers**: Added a **Lyrics Providers** section in Settings (desktop, mobile, and tvOS) to enable, disable, reorder priority, and reset lyrics providers with automatic reload.
- **Native Windows & Linux Media Sessions**: Added native Windows SMTC (`windowsmediasession`) and Linux MPRIS (`linuxmediasession`) media session backends for smoother now-playing detection and playback controls on Windows and Linux.
- **Backdrop Loudness Pulse**: Fixed audio loudness wake-up when resuming or hiding lyrics, kept the backdrop smoothly animating while playing even without lyrics, restored full desktop `renderScale: 0.5` blur softness, and re-attached the loudness tap on playback state changes.
- **Landscape iOS Layout Scaling**: Updated `phone_landscape` metrics so title, artist, lyrics, artwork corner radius, timestamps, and bottom action icons scale proportionally on larger landscape windows while keeping exact phone proportions on mobile.
- **UI Polish, Copy & Hardening**:
  - Replaced Unicode arrows/checkmarks in Settings and tvOS Settings with crisp vector chevrons and checkmarks, improved secondary label contrast, and hid the macOS-only Backdrop section on Android.
  - Added interrupted-gesture cancellation guards across `ProgressBar`, `InlineVolumeBar`, and `LiquidGlassSlider`, `H:MM:SS` formatting for tracks over 1 hour, empty-state tvOS equalizer/progress bar cleanup, Arabic/Persian Yeh & Kaf search normalization, and clearer settings & error copy.

> **Android sideloading note:** Because the APK is distributed outside Google Play, Play Protect may show an *"Unrecognized developer"* prompt — tap **More details → Install anyway** to install. Signed updates from v0.6.2+ install cleanly in place.

### Platforms
- **macOS**: Apple Silicon (`arm64`) & Intel (`x64`) standalone `.app` bundles
- **Android**: Signed `arm64-v8a`, `armeabi-v7a`, and `x86_64` APKs (phones, tablets & Android TV)
- **Windows**: `x64`
- **Linux**: `x64`
