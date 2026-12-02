# yourLyrics — Qt 6 / QML macOS UI port

This directory contains the first slice of the Qt 6 port: the macOS player
window, recreated with Qt Quick and a mock now-playing backend. The Electron
application at the repository root is untouched and remains the shipping app
while the port grows.

## What is here

- Frameless, rounded, transparent macOS window with custom traffic lights,
  drag region, pin/minimise/maximise/close behaviour and native edge resizing.
- Player column reusing the Electron geometry: artwork, title/artist marquee,
  metadata menu, progress bar with drag-to-seek, elapsed/remaining time and
  transport controls.
- Lyrics column with the mock track's timed lines, active-line highlight,
  distance blur, top/bottom fades and animated scroll positioning.
- Bottom-right lyrics/translation pill, including the cut-out lyric glyph
  (`lyrics_cutout.frag` compiled to `.qsb`).
- Top-right volume platter with AirPlay glyph, divider, draggable slider and
  speaker glyph.
- Blurred, slowly breathing artwork backdrop using `MultiEffect`.
- Bundled SF Pro Display faces and shared icons from the existing Electron
  `assets/` tree.

The lyrics parser, word timing, translation data, media integrations, settings,
sheets and menus from the Electron app are **not** ported yet. `MockNowPlaying`
stands in for the native now-playing provider so every control is interactive.

## Requirements

- macOS on Apple Silicon or Intel
- Qt 6.8 or newer (developed against Qt 6.12) with `Quick`, `QuickEffects`,
  `Svg` and the Qt Shader Tools
- CMake 3.21+, a C++20 compiler and optionally Ninja

Homebrew Qt is enough:

```sh
brew install qt cmake ninja
```

## Build and run

From the repository root:

```sh
cmake -S qt -B qt/build -G Ninja \
  -DCMAKE_PREFIX_PATH="$(brew --prefix qt)" \
  -DCMAKE_BUILD_TYPE=Debug
cmake --build qt/build
open qt/build/yourLyricsQt.app
```

If the `cmake` on your `PATH` runs under Rosetta while Qt is arm64, tell CMake
to target the host architecture explicitly:

```sh
cmake -S qt -B qt/build -G Ninja \
  -DCMAKE_PREFIX_PATH="$(brew --prefix qt)" \
  -DCMAKE_BUILD_TYPE=Debug \
  -DCMAKE_OSX_ARCHITECTURES=arm64
```

Run the binary directly when you want console/QML warnings:

```sh
./qt/build/yourLyricsQt.app/Contents/MacOS/yourLyricsQt
```

### Headless screenshot aid

For layout checks on machines where screen capture is unavailable:

```sh
YOURLYRICS_QT_SCREENSHOT=/tmp/yourlyrics-qt.png \
  ./qt/build/yourLyricsQt.app/Contents/MacOS/yourlyricsQt
```

The app renders the window once after two seconds and exits.

## Layout notes

Geometry is expressed against the window height exactly like the Electron
stylesheet (`qt/qml/Theme.qml`):

| Element | Value |
| --- | --- |
| Default window | `1335 × 935`, minimum `800 × 600` |
| Window radius | `22 px` |
| Titlebar / drag strip | `38 px` |
| Artwork | `42vh`, centre at `25vw`, top at `16.955vh` |
| Title baseline | `65.57vh` |
| Artist baseline | `67.79vh` |
| Progress top | `69.574vh` |
| Time baseline | `72.04vh` |
| Lyrics column | `left: 50vw + 20px`, `width: 46vw`, top `38px` |

Lyrics text is `min(5vh, 3.843vw)` and wraps at 85% of the column. The active
line anchors around 43.5% of the window height, matching the Electron lyrics
view.

## Source map

- `CMakeLists.txt` — Qt build, resource registration and macOS bundle config.
- `src/main.cpp` — application setup and the `playerBackend` context property.
- `src/mocknowplaying.*` — mock tracks, timed lines, transport, seek, volume.
- `qml/Main.qml` — window and component wiring.
- `qml/Theme.qml` — metrics, colours and motion constants.
- `qml/Backdrop.qml` — blurred artwork and bloom.
- `qml/PlayerColumn.qml` — artwork, labels, progress and transport.
- `qml/LyricsColumn.qml` — placeholder lyrics presentation.
- `qml/LyricsPill.qml`, `qml/VolumePill.qml` — glass controls.
- `qml/MetadataMenu.qml` — dots menu and menu items.
- `assets/shaders/` — source plus compiled `qsb` files for the lyric cut-out.
- `assets/icons/`, `assets/demo/` — Qt-only transport/volume glyphs and demo art.

Shared Electron assets are registered under `qrc:/shared/…`; Qt-only assets are
under `qrc:/…`.
