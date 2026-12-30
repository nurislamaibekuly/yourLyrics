## yourLyrics 27.3

### New
- **Mini player redesign**: a square player with the cover in the middle and the controls along the bottom. Press the cover to fill the window with it, and again to bring the controls back. It also has a sound source button, a mute button and lyrics.
- **AutoMix** (macOS, experimental): the end of a song melts into a held chord and the next one rises through it, on its beat. Nothing repeats or changes speed. Some songs may not blend well yet. Turn it on in **Settings**, and turn off Crossfade or AutoMix in your music app while you use it.
- **macOS (Old) layout**: the full-screen player from macOS 15, with its own backdrop and word-by-word lyrics. Pick it in **Settings**, under Layout.
- **macOS 15 lyrics style**: lines that scroll like they did on macOS 15. It works in every layout and keeps its own line blur, scale, contrast and fade switches.
- **Line by line**: a switch in **Settings**, under Lyrics, that lights up whole lines instead of single words.
- **Immersive artwork** now works in the tvOS and macOS (Old) layouts too.
- **Looks**: save your layout, lyrics style, text, glass and artwork as one look, and switch between looks from the player's menu.
- **Each layout remembers its own** immersive artwork, wide photos and lyrics style.
- **Your week**: your most played songs and most replayed line, on a card you can share. The history stays on your device, and you can turn it off or clear it in **Settings**, under Storage & Reset.

### Improved
- **Lyrics find the right artist**: names that only look alike no longer match, and Arabic names match their English spelling. Artwork uses the same rules. Saved lyrics are looked up again once.
- **macOS and iOS lyrics styles**: line movement, blur and scrolling are closer to Apple Music.
- **Player menu**: shorter, with icons. Resync lyrics is now in Lyrics & Artwork.
- When two lines are sung together, the first stays until the second is done.
- **Touch**: scrolling lyrics feels more natural, and small buttons are easier to hit.
- **Ambient mode**: a better looking Night sky.
- **tvOS layout**: button icons are the right size, and the info button is glass like the others.
- The progress and volume sliders in the iOS layout are drawn on the GPU.
- The mini player remembers where you left it.

### Fixes
- Background vocals disappear once their main line is no longer highlighted.
- Pointing at the controls in the iOS layout no longer lights up the lyrics under them.
- Next and previous should work with Apple Music on Android.
- Settings show what the tvOS lyrics style really does with line blur and fade.

> **Android sideloading note:** Because the APK is distributed outside Google Play, Play Protect may show an *"Unrecognized developer"* prompt. Tap **More details → Install anyway** to install. Signed updates from v0.6.2+ install cleanly in place.

### Platforms
- **macOS**: Apple Silicon (`arm64`) & Intel (`x64`)
- **Android**: Universal, `arm64-v8a`, `armeabi-v7a`, and `x86_64` APKs (phones, tablets & Android TV)
- **Windows**: `x64`
- **Linux**: `x64`
