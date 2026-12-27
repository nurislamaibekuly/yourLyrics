<p align="center">
  <img src="images/header.png" alt="yourLyrics: word-by-word lyrics for whatever you're playing" width="900">
</p>

<p align="center">
  Synced, word-by-word lyrics for the music already playing on your device.<br>
  macOS · Windows · Linux · Android phones, tablets, car head units and TV
</p>

<p align="center">
  <a href="https://github.com/nurislamaibekuly/yourLyrics/releases/latest"><b>Download</b></a> ·
  <a href="https://yourlyrics.necois.fun">Website</a> ·
  <a href="https://necois.gay/discord">Discord</a> ·
  <a href="#build-and-run">Build from source</a>
</p>

<p align="center">
  <img src="images/player-immersive-light.webp" alt="Immersive artwork blending into the backdrop, with word-by-word lyrics" width="900">
</p>

<p align="center">
  <img src="images/player-immersive-dark.webp" alt="The same view with a dark album cover" width="900">
</p>

<p align="center">
  <img src="images/showcaseiosplayer.png" alt="Player on a phone" height="420">
  &nbsp;
  <img src="images/showcaseioslyrics.png" alt="Lyrics on a phone" height="420">
</p>

## What it does

yourLyrics doesn't play music itself. It follows whatever player you already use (Spotify, Apple Music, a browser tab and so on), finds synced lyrics, and shows them word by word over a moving backdrop made from the album art.

- **Works with your player.** Reads the system's now-playing info: MediaRemote on macOS, media sessions on Android, System Media Transport Controls on Windows (10 version 1809 or later), MPRIS on Linux. Play, pause, skip and seek from the app.
- **Finds the lyrics.** Checks LyricsFlow, Unison / Better Lyrics, Paxsenix, [lrc.red](https://lrc.red), LiriQo, the AMLL TTML DB and LRCLIB in turn, and caches results for 30 days. You can reorder or turn off providers in **Settings → Lyrics Providers**, or open your own `.lrc` / `.ttml` files.
- **Fills each word as it's sung.** Duets, background vocals, right-to-left scripts, translations and pronunciation are supported. Instrumental breaks show animated dots.
- **Moves with the music.** The blurred artwork backdrop slowly rotates and pulses with the audio. Animated album covers play where available.
- **Fits the device.** macOS, iOS, iPadOS and tvOS-style layouts, picked automatically for desktops, phones, tablets and TVs, with Liquid Glass or frosted menus and sheets.

## Under the hood

Native C++20 and Qt 6 / QML, with no web view.

- **Lyrics engine:** TTML, QRC and LRC / Enhanced LRC parsers (`src/lyrics/`), and a custom `LyricLineItem` that draws each line from a glyph atlas in a single draw call, with the karaoke fill done in a shader (`word_sweep`).
- **Backdrop:** the `amlbg` shader pipeline: rotating artwork layers, a two-pass Gaussian blur, a warped mesh, colour grading and dithering (`assets/shaders/`).
- **Audio pulse:** a CoreAudio process tap on macOS, WASAPI loopback on Windows and a loudness bridge on Android drive the backdrop.
- **Animated covers:** played through QtMultimedia's FFmpeg backend.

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

### Simulated controller test

Runs the SDL controller input (used on Windows and Linux) against virtual controllers.
Works on macOS too.

```sh
cmake -S . -B build-controller -DYOURLYRICS_BUILD_CONTROLLER_CHECK=ON
cmake --build build-controller --target yourLyricsControllerCheck
ctest --test-dir build-controller --output-on-failure -R ControllerCheck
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

## Community

Questions, ideas or bugs? [Join the Discord server](https://necois.gay/discord).

## Credits

[yourLyrics](https://github.com/nurislamaibekuly/yourLyrics) by [nurislamaibekuly](https://github.com/nurislamaibekuly).

Licensed under [GPL-3.0](LICENSE) with attribution terms in [NOTICE](NOTICE). If you fork or build on yourLyrics, keep this line in your app's About screen and README:

```
Based on yourLyrics by nurislamaibekuly: https://github.com/nurislamaibekuly/yourLyrics
```
