## yourLyrics 27.1

### New
- **Sing mode** (desktop): turns the singer down so you can take over, or keeps only the vocals. Works with the music app you already use. Needs macOS 14.2 or Windows 10 2004 and later; Windows and Linux download a 39 MB voice model first.
- **Music app picker** (desktop): click the AirPlay icon, or **••• → Music app**, to choose which app yourLyrics follows. **Automatic** still follows whatever is playing.
- **Immersive artwork**: the cover melts into the backdrop, in the macOS and iPadOS layouts. With lyrics off, it opens up to fill the window and uses the album's wide photo when there is one. On by default, and can be turned off in Settings.
- **Lyrics & Artwork**: add your own lyrics file, cover or animated cover to any song, and fix its title or artist. They are remembered for next time.
- **iOS 27 lyrics style**: used automatically in the iOS and iPadOS layouts, or pick a style yourself.
- **Song change animations**: covers, titles and lyrics now move out and in instead of just switching.

### Improved
- **Settings and Lyrics & Artwork** are redesigned, and Settings has search.
- **iPadOS layout** is closer to Apple Music, with an AirPlay icon under the volume bar.
- With immersive artwork and lyrics off, the controls hide when you stop moving the mouse.
- When you pause, the word being sung finishes filling instead of stopping halfway.
- Lines move one after another when the interlude dots appear or disappear.
- Background vocals follow the font weight setting.
- Songs without lyrics turn the lyrics button off. On a new install, lyrics start hidden.

### Fixes
- **Linux**: the download opens again, and the window no longer stays black on some systems.
- **Android**: switches to OpenGL by itself when the graphics driver can't draw the app with Vulkan.
- Animated covers load again for albums where they had stopped showing.
- Letter spacing in lyrics is correct for pairs like "AV" and "To".
- The iOS layout fits landscape windows on desktop.

> **Android sideloading note:** Because the APK is distributed outside Google Play, Play Protect may show an *"Unrecognized developer"* prompt. Tap **More details → Install anyway** to install. Signed updates from v0.6.2+ install cleanly in place.

### Platforms
- **macOS**: Apple Silicon (`arm64`) & Intel (`x64`)
- **Android**: Universal, `arm64-v8a`, `armeabi-v7a`, and `x86_64` APKs (phones, tablets & Android TV)
- **Windows**: `x64`
- **Linux**: `x64`
