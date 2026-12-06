## yourLyrics v0.6.1

### Fixes & Improvements
- **TV Remote Controls**: Pressing the center button while idle now toggles play/pause, wakes controls, and focuses the playback slider; pressing Left / Right while idle skips to the previous / next track without waking the UI. Added direct support for hardware remote media keys.
- **Android Stability**: Fixed background/resume crashes after >15 seconds by guarding Vulkan swapchain teardown, cleanly pausing audio loudness (`Visualizer`) and media polling while backgrounded, pausing animations/video while inactive, and invalidating lyric glyph atlas textures on scenegraph teardown.
- **Software Updates & Share Lyrics**: Built-in Software Update sheet (including Settings → About and full-screen tvOS presentation), GPU-accelerated Share Lyrics overlay with live backdrop-masked pills and PNG card export, compiled macOS `.icon` → `Assets.car`, and Android adaptive + Material You monochrome icons with Android TV Leanback banner.

### Platforms
- **macOS**: Apple Silicon (`arm64`) & Intel (`x64`) standalone `.app` bundles
- **Android**: `arm64-v8a`, `armeabi-v7a`, and `x86_64` APKs (phones, tablets & Android TV)
- **Windows**: `x64` (experimental)
- **Linux**: `x64` (experimental)
