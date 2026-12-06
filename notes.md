## yourLyrics v0.6.2

### New & Improved
- **Signed Android Release APKs**: Android builds are now page-aligned (`zipalign -p 4`) and signed with a persistent release keystore (`apksigner` v1/v2/v3) with an automatically bumped `versionCode`, so future updates install cleanly on top of previous releases. *(If upgrading from v0.6.1 or earlier, uninstall the previous debug-signed build once before installing v0.6.2.)*
- **GPU-Accelerated Rolling Clock Digits**: Added `NumericTextItem` — a custom Qt Quick Scene Graph GPU renderer with a closed-form damped spring solver, Retina dual-atlas blur crossfade, vertical feather mask, and additive `plusLighter` blending for both elapsed and remaining clocks while scrubbing the progress slider.
- **Animate Pronunciation Toggle**: Pronunciation (including Arabic/RTL and inline per-word ruby) now sweeps cleanly with the gradient only by default. Added an **Animate pronunciation** toggle in Settings → Lyrics (off by default) to enable word-lift animations across all pronunciations.
- **Progress Bar Polish**: Fixed a double-animation glitch when clicking once on the playback progress bar.

### Platforms
- **macOS**: Apple Silicon (`arm64`) & Intel (`x64`) standalone `.app` bundles
- **Android**: Signed `arm64-v8a`, `armeabi-v7a`, and `x86_64` APKs (phones, tablets & Android TV)
- **Windows**: `x64` (experimental)
- **Linux**: `x64` (experimental)
