## yourLyrics v0.6.0 — Native Qt 6 Rewrite

yourLyrics has been rewritten from the ground up in native **C++20 + Qt 6 / QML** with hardware-accelerated Metal / Vulkan / OpenGL shaders. The legacy Electron version is now deprecated and archived on the `legacy/electron` branch.

### Highlights
- **Native Qt 6 Engine**: Single-draw-call Retina glyph atlas karaoke sweep, word-level lift & emphasis glow, 2-pass separable Gaussian line blur, spring-driven line & interlude animations, and native audio-reactive mesh backdrop.
- **Android & Android TV Support**: Native `MediaSession` integration, Vulkan rendering, HLS animated artwork playback, touch drag scrolling, phone landscape layout, and full D-pad/remote navigation with tvOS-style focus styling and full-screen Settings & Lyrics views.
- **TTML Pronunciation & Translation**: Native TTML-only `<transliteration>` and `<translation>` parsing with per-word ruby pronunciation under non-Latin words (line-level for Arabic/RTL), timed karaoke sweep, smooth Apple Music reveal/collapse animations, and a **Swap pronunciation & lyrics** setting.
- **Layouts & Solarium UI**: macOS Liquid Glass, iOS (portrait & phone landscape), iPadOS, and tvOS layouts with Solarium glass menus, sheets, and alerts.

### Platforms
- **macOS**: Apple Silicon (`arm64`) & Intel (`x64`) standalone `.app` bundles
- **Android**: `arm64-v8a`, `armeabi-v7a`, and `x86_64` APKs
- **Windows**: `x64` (experimental)
- **Linux**: `x64` (experimental)
