## yourLyrics v0.6.6

### New & Improved
- **Installer**: Opening yourLyrics from a download now shows a small installer first. Drag the icon onto the Applications folder (or press **Install**) and it copies itself into place and relaunches from there. It looks the same on every platform.
  - **macOS**: installs to `/Applications` (or `~/Applications` when that isn't writable).
  - **Windows**: installs to `%LOCALAPPDATA%\Programs\yourLyrics` without admin rights, adds a Start menu entry, an optional desktop shortcut, and an Apps & features entry for uninstalling.
  - **Linux**: installs to `~/.local/share/yourLyrics` and adds an app menu entry.
  - **Not now** opens the player from where it is and doesn't ask again for that location.
- **Smaller Updates**: Desktop updates now download only the parts that changed (app, assets or Qt runtime) instead of the whole package, verify every file, and install in place with **Restart to Update**. A QML or code change is a few MB instead of the full download. Updating from v0.6.5 still needs one full download.
- **Universal Android APK**: A single `android-universal` APK that runs on arm64, 32-bit ARM and x86_64 devices.
- **Website**: Redesigned landing page with a platform and architecture picker for downloads.

### Fixes
- **Windows Media Session**: Now-playing detection on Windows actually works now. The helper script was written to a temporary file that stayed locked, so PowerShell couldn't open it. (v0.6.5's encoding change was not the cause.)
- **macOS dev builds**: The app bundle is re-signed after every build, so rebuilt copies are no longer killed at launch.

> **Android sideloading note:** Because the APK is distributed outside Google Play, Play Protect may show an *"Unrecognized developer"* prompt. Tap **More details → Install anyway** to install. Signed updates from v0.6.2+ install cleanly in place.

### Platforms
- **macOS**: Apple Silicon (`arm64`) & Intel (`x64`)
- **Android**: Universal, `arm64-v8a`, `armeabi-v7a`, and `x86_64` APKs (phones, tablets & Android TV)
- **Windows**: `x64`
- **Linux**: `x64`
