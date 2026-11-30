### Added
- **Spicy Lyrics provider**: New lyrics provider with syllable-synced timing, backing vocals, and native maker/uploader attribution. It runs when LyricsFlow Community fails — before Unison — and only accepts community submissions, so the Apple Music and Spotify upstreams are never returned or credited as Spicy Lyrics. Community results keep their songwriters, sync maker, and uploader profile links, and the provider links its own Discord invite.
- **Provider credit lines**: Every automatic provider now renders a "Lyrics from:" row beneath the lyrics beside the existing writer, syncer, and uploader credits, with a linked profile where one exists. Credit links are keyboard-accessible (Enter/Space) as well as clickable.
- **Redesigned Lyrics sheet**: The lyrics menu is now a dedicated sheet showing the source provider under an icon, "Synced by" and "Uploaded by" rows with profile links, the provider's Discord invite, and the open-file action — with contributor names on their own readable line.
- **Settings sections**: Settings gained a titled header and new Typography, Window, and Discord activity sections. Font, weight, lyric case, text size, and line spacing are grouped under Typography, and the negative "Disable Solarium" toggle became a positive "Liquid Glass" switch under Appearance.

### Improved
- **Share Lyrics sheet**: Shows the track's title, artist, and artwork (falling back to the current cover), a "Share Lyrics" heading, and a live selection status with the line count and character total against the 300-character cap — turning red when over the limit. Copy and Save gained icons, busy states ("Copying…"/"Saving…") with the stage locked during export, and a clear toast if the image cannot be created. Selection state is exposed to assistive tech (aria-pressed, aria-live), and the picker scrolls in a rounded backdrop container.
- **Frosted titles**: The song title now samples the artwork through its glyph masks on every interface style — previously tvOS only — with a consistent bright tint and no additive double-brightening, including while the iOS title marquee moves. Bundled the SF Pro Display Semibold face so weight 600 is never synthesised.
- **Share card typography**: The track title on exported share images uses the same frosted glyph treatment as the player instead of a drop shadow.
- **Duet placement**: Explicit opposite-alignment metadata from providers now puts lines on the correct side even on the first line of a track.
- **Standard sheet header**: Non-Solarium sheets use a modern titled header with a close button, rounded inset groups, and hairline separators — pure CSS with no glass renderer allocated.

### Fixed
- **Stale lyrics cache**: Cache version bumped to 16 so previously cached tracks re-resolve through the new provider order.
- **Lyrics sheet freshness**: The lyrics sheet refreshes when lyrics load, fail, or the track changes, so the source and contributor credits never go stale.
