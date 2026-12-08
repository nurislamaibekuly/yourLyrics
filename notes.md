## yourLyrics v0.6.5

### New & Improved
- **Desktop Wallpaper Mode**: New **Use as desktop wallpaper** switch in Settings → Backdrop. Shows the animated, artwork-tinted backdrop behind your desktop icons on every screen.
  - **macOS**: sits under the desktop icons on every Space, lets clicks through, and stays put when the app is hidden.
  - **Windows**: placed in Explorer's wallpaper layer (including Windows 11 24H2+); your normal wallpaper comes back when it's turned off.
  - **Linux**: X11 desktop window, or the Wayland layer-shell background layer when built with LayerShellQt 6.
  - Stops drawing while other windows cover the whole screen (macOS and Windows) and while nothing is playing, to save battery and heat.
- **Elastic Sliders (iOS portrait)**: The progress and volume sliders now grow when touched, stretch when dragged past either end, and nudge the time labels and volume icons aside. The track uses additive blending so it picks up colour from the backdrop.
- **Portrait Metadata Collapse**: Redesigned the iOS portrait collapse/expand. The artwork follows a spring, and the large and compact title/artist blocks cross-fade in place.
- **iOS & iPadOS Lyrics**:
  - **Line scale** is now on by default for iOS and iPadOS styles, with its own setting separate from desktop.
  - Softer progression gradient edge on the active line.
  - Finished lines always fade out from the dim colour, giving smoother line changes.
- **Liquid Glass & Menus**: Smoother menu open/close morph with a new lens shader. Press-and-drag on menu glass follows your finger. Dragging on glass controls no longer scrolls the lyrics underneath.

### Fixes
- **Windows Media Session**: Fixed now-playing detection never starting on Windows. The helper crashed at launch because it changed the console encoding without a console window. Non-Latin titles and artists also come through correctly now.
- **Share Lyrics**: Rows and their highlight are now properly centred, and the held line no longer jumps at the end of its flight into the sheet.
- **Phone Landscape**: Uses the landscape backdrop instead of the portrait one.
- **Lyrics Pill**: Removed the press/stretch animation.
- **Settings Sheet**: Fixed the grey patch behind the close button.
- Fixed a "Property value set multiple times" QML warning at startup.

> **Android sideloading note:** Because the APK is distributed outside Google Play, Play Protect may show an *"Unrecognized developer"* prompt. Tap **More details → Install anyway** to install. Signed updates from v0.6.2+ install cleanly in place.

### Platforms
- **macOS**: Apple Silicon (`arm64`) & Intel (`x64`) standalone `.app` bundles
- **Android**: Signed `arm64-v8a`, `armeabi-v7a`, and `x86_64` APKs (phones, tablets & Android TV)
- **Windows**: `x64`
- **Linux**: `x64`
