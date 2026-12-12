# yourLyrics

Native C++20 / Qt 6 / QML lyrics player for macOS, Android (phones, tablets, car head units, and Android TV), Windows, and Linux.

## Features

- **Adaptive UI styles**: `macOS`, `iOS`, `iPadOS`, `tvOS`, and `Auto` (automatically picks `tvOS` on Android TV, `iPadOS` on landscape Android tablets, phone landscape on landscape phones, and `iOS` on portrait devices).
- **Live media integration**:
  - **macOS**: native MediaRemote streaming (`vendor/mediaremote-adapter`) for metadata, artwork, high-resolution playback clock, transport controls, and seeking, plus CoreAudio process loudness tap (`vendor/loudness-tap`) for audio-reactive backdrop pulse.
  - **Android**: `MediaSessionManager` + `NotificationListenerService` bridge (`MediaSessionBridge.java`) with system volume sync and audio loudness capture (`LoudnessBridge.java`).
  - **Windows**: System Media Transport Controls for now-playing metadata, cover art, playback position, transport controls, and seeking on supported players. WASAPI loopback on the default audio output drives the backdrop pulse. Requires Windows 10 version 1809 or later.
  - **Linux**: MPRIS over the desktop session bus for now-playing metadata, cover art, lyrics sync, playback controls, and seeking on supported players.
- **Word-by-word GPU lyrics engine**:
  - Native C++20 TTML, QRC, and LRC/Enhanced LRC parsers with duet alignment, RTL support, and folded background vocals.
  - Multi-provider lyrics waterfall (LyricsFlow, Unison / Better Lyrics, Paxsenix, LiriQo, AMLL TTML DB, LRCLIB) with in-memory and 30-day SHA-256 disk caching, plus local `.lrc`/`.ttml` file loading.
  - Enable, disable, and reorder the built-in providers in **Settings → Lyrics Providers**.
  - Custom `LyricLineItem` Retina glyph atlas renderer with single-draw-call karaoke sweep (`word_sweep`), emphasis glow/stagger/lift, viewport culling, optional 2-pass Gaussian line blur, fade completed lines, fill acceleration, and instrumental interlude dots.
- **Animated backdrop & covers**:
  - Hardware-accelerated `amlbg` shader pipeline (3 rotating artwork layers, 2-pass separable Gaussian blur, subdivided pinch meshes, color grading, and dithering) with smooth crossfades.
  - Motion artwork playback (`QtMultimedia` FFmpeg backend) with extended portrait/wide artwork composition.
- **Liquid Glass (Solarium) & frosted UI**: morphing pull-down menus, settings and lyrics sheets, volume pill, and lyrics/translation toggle.

## Requirements

### macOS (host)
- macOS on Apple Silicon or Intel
- Qt 6.8+ (developed against Qt 6.12) with `Quick`, `QuickEffects`, `Svg`, `ShaderTools`, `Network`, and `Multimedia`
- CMake 3.21+, C++20 compiler, Ninja

```sh
brew install qt cmake ninja
```

### Android
- Qt 6.8+ Android kit (`android_arm64_v8a`) and matching host Qt tools
- Android SDK (API 36), Android NDK, and JDK 17+

## Build and run

### Simulated Linux media test

With Qt D-Bus, Qt Test, and `dbus-daemon` available, run the Linux media backend
against a fake MPRIS player on a private D-Bus session. This also works from a
Windows build with those dependencies.

```sh
cmake -S . -B build-mpris -DYOURLYRICS_BUILD_MPRIS_CHECK=ON
cmake --build build-mpris --target yourLyricsMprisCheck
ctest --test-dir build-mpris --output-on-failure -R MprisCheck
```

### App builds

Use [`scripts/build.sh`](scripts/build.sh) for both host and Android builds:

```sh
# macOS host build (Debug)
./scripts/build.sh host
./scripts/build.sh host --run          # build and launch
./scripts/build.sh host --release      # Release build

# Android APK build (arm64-v8a)
./scripts/build.sh android
./scripts/build.sh android --install   # build and install via adb install -r
./scripts/build.sh android --release   # Release APK
```

Common flags: `--clean`, `--reconfigure`, `--abi <abi>`.
Environment overrides: `QT_HOST_DIR`, `QT_ANDROID_DIR`, `ANDROID_SDK_ROOT`, `ANDROID_NDK_ROOT`, `JAVA_HOME`.

### Headless screenshot aid (macOS)

```sh
YOURLYRICS_QT_SCREENSHOT=/tmp/yourlyrics.png \
  ./build/yourLyrics.app/Contents/MacOS/yourLyrics
```

Set `YOURLYRICS_QT_PAUSED=1` or `YOURLYRICS_QT_SEEK=<seconds>` to inspect specific playback states.

## Source map

- `CMakeLists.txt` — Qt 6 build, shader compilation (`.qsb`), resource bundling, and macOS/Android packaging.
- `scripts/build.sh` — unified host and Android build script.
- `src/main.cpp` — app entry point, graphics backend setup (Metal on macOS, Vulkan on Android), QML context wiring.
- `src/app/` — persistent `AppSettings` (with per-style tvOS defaults & Android TV detection) and shared asset registration.
- `src/lyrics/` — `LyricsParser` (TTML/QRC/LRC), `LyricsProvider` (network waterfall & cache), `LyricLineItem` (GPU word renderer), `LyricsSpringEngine` & `LyricsSprings` (timeline, springs, stagger, culling).
- `src/media/` — `MediaRemoteBackend` (macOS), `AndroidMediaBackend` (Android), `ArtworkImageProvider`, `AnimatedArtProvider`, and `LoudnessTap`.
- `src/ui/` — `MotionCurves` (`QEasingCurve` springs) and `WindowController` (frameless macOS window handling).
- `qml/` — `Main.qml`, `Theme.qml`, `chrome/` (`Backdrop`, `LyricsPill`, `VolumePill`, `IosBottomBar`, `WindowChrome`), `lyrics/` (`LyricsColumn`, `LyricsSpinner`), `player/` (`PlayerColumn`, `ProgressBar`, `TransportControls`, `MetadataMenu`, `AnimatedArtworkLayer`, `ExtendedArtwork`, `InlineVolumeBar`, `MarqueeLabel`), `solarium/` (Liquid Glass surfaces & controls), and `ui/` (`SettingsSheet`, `LyricsSheet`, `MenuView`, `SheetView`, `AlertView`).
- `android/` — `AndroidManifest.xml` and Java bridges (`MediaSessionBridge`, `MediaNotificationListener`, `LoudnessBridge`, `ImmersiveHelper`, `HttpBridge`).
- `assets/` — GLSL shaders (`assets/shaders/`), `amlbg` pinch meshes (`assets/amlbg/`), SF Pro / SF Arabic fonts, and SVG/PNG icons.

### Regenerating `amlbg` meshes

```sh
node scripts/generate-amlbg.mjs
```
