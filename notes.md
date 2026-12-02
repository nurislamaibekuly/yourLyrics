### Added
- **TTML pronunciation & translation support** (#1 by @yaseenabouasy): Parses TTML transliteration and translation blocks (preserving joined syllables and `x-bg` backing vocals), adds pronunciation/translation toggles and swap-order controls in Settings, and displays an "Automatically created pronunciation" credit line with a 3-star SF Symbol icon when auto-generated transliteration is active.

### Improved
- **Per-visual-line romanization & unified karaoke sweep**: Multi-line wrapped lyrics now split and interleave their corresponding romanization directly beneath each visual line — adapting dynamically on window resize — and animate through the unified `--fill` / `--fade-width` karaoke sweep engine with proper left-to-right sweep on RTL lines.
- **Apple Music `animationHeadstart` & accelerated fill**: Matched Apple Music (`LyricsX`) karaoke pacing with a `0.1s` visual headstart on word fill and word motion, exact syllable-duration sweeps (removing post-vocal 3x stretching), `wordLength`-based feather-band lead factors (`1.0 / 0.5 / 0.25 / 0.12`), and early `finishLine` handoff on slight (`< 0.5s`) overlaps while keeping true duet overlaps unaccelerated.
- **Curved background line animation**: Upgraded attached backing vocal reveal and exit to a 3-spring system — decoupling vertical travel (row movement spring) from independent scale (`0.9 ↔ 1.0`) and opacity (`0 ↔ 0.3`) springs — with center-behind-parent fresh emergence, velocity-preserving mid-exit interruption, behind-lead layering, and a `2/255` visibility cutoff.
- **Browser cover art fallback** (#2 by @yaseenabouasy): Browser media sources now fall back to catalog/LyricsFlow cover art when no artwork is provided by the source.

### Fixed
- **RTL & Arabic pronunciation rendering**: Removed the legacy `--pron-progress` sweep path and fixed font fallback metrics so Arabic and other RTL romanizations render consistently using the app font family.
