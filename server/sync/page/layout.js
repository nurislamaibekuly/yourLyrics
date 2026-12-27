// Where everything goes: the numbers of qml/player/PlayerColumn.qml and TransportControls.qml with
// the lyrics hidden, for the same four shapes of screen.
const clamp = (low, x, high) => Math.max(low, Math.min(high, x))
const coarse = matchMedia('(pointer: coarse)')

export function styleFor(w, h) {
  if (h >= w) return 'ios'
  if (Math.min(w, h) < 600) return 'phone_landscape'
  return coarse.matches ? 'ipados' : 'macos'
}

export function measure(w, h) {
  const style = styleFor(w, h), cluster = Math.min(w, 460)
  if (style === 'ios') {
    const art = Math.min(w * .855, h * .46), x = w * .085, width = w * .83
    const title = clamp(18, w * .049, 21), artist = clamp(17, w * .047, 20)
    const block = title * 1.24 + 2 + artist * 1.24
    const titleY = Math.min(h * .565, h * .655 - block - Math.max(14, h * .024))
    const key = cluster * .135, row = cluster * .816, left = (w - row) / 2
    return {
      style, art, artX: (w - art) / 2, artY: h * .311 - art / 2, radius: 10, paused: .73,
      x, width, title, titleY, artist, artistY: titleY + title * 1.24 + 2,
      bar: Math.max(4, h * .008), barY: h * .655, time: 12, timeY: h * .655 + 16,
      key, play: cluster * .16, keysY: h * .767, previousX: left + row / 6, playX: w / 2, nextX: left + row * 5 / 6,
      skipW: cluster * .145, skipH: cluster * .097, playIcon: cluster * .132,
      statusY: h * .86, status: 14, statusX: w / 2, app: { x: w / 2, y: h * .925, h: 40, size: 15 },
    }
  }
  if (style === 'phone_landscape') {
    const margin = Math.max(16, w * .085), gap = Math.max(28, w * .052), art = Math.min(h * .66, w * .40)
    const width = Math.max(180, Math.min(w - 2 * margin - art - gap, Math.max(400, art * 1.25)))
    const artX = Math.max(16, (w - art - gap - width) / 2), artY = h * .5 - art / 2, x = artX + art + gap
    const title = Math.max(17, art * .064), artist = Math.max(15, Math.round(title * .88))
    const top = artY + art * .035, bottom = top + title * 1.24 + 2 + artist * 1.24
    const actions = Math.min(h - 28, artY + art - Math.max(10, art * .07)), span = Math.max(80, actions - bottom)
    const key = Math.max(clamp(38, h * .13, 54), art * .15), play = Math.max(clamp(44, h * .155, 62), art * .175)
    const row = width * .84, left = x + (width - row) / 2, barY = bottom + span * .19
    return {
      style, art, artX, artY, radius: Math.max(10, Math.round(art * .042)), paused: .93,
      x, width, title, titleY: top, artist, artistY: top + title * 1.24 + 1,
      bar: Math.max(4, h * .008), barY, time: Math.max(12, art * .034), timeY: barY + Math.max(14, art * .034),
      key, play, keysY: bottom + span * .5, previousX: left + row / 6, playX: left + row / 2, nextX: left + row * 5 / 6,
      skipW: key * .88, skipH: key * .59, playIcon: play * .72,
      statusY: bottom + span * .8, status: 13, statusX: x + width / 2, app: { x: x + width / 2, y: actions + 6, h: 34, size: 14 },
    }
  }
  const pad = style === 'ipados'
  let art, artY, title, titleY, artist, artistY, bar, barY, time, timeY, radius
  if (pad) {
    const margin = Math.max(18, h * .10)
    art = Math.min(w * .34, Math.max(110, (h - 2 * margin) / 1.5))
    artY = Math.max(margin, (h - art * 1.5) / 2)
    title = Math.max(15, art * .0376); artist = Math.max(14, art * .0366)
    titleY = artY + art + Math.max(10, art * .13 - title * .62); artistY = titleY + title * 1.24 + 1
    bar = Math.max(5, art * .0135); barY = Math.max(artY + art * 1.226, artistY + artist * 1.28 + 10)
    time = Math.max(11, art * .0215); timeY = barY + Math.max(12, art * .026); radius = 10
  } else {
    art = Math.min(h * .42, w * .42); artY = h * .16955; radius = h * .00861
    title = Math.max(15, h * .020863); artist = Math.max(14, h * .020721)
    titleY = Math.max(artY + art + 14, h * .6557 - title * .8554)
    artistY = Math.max(titleY + title * 1.24, h * .6779 - artist * .8554)
    bar = Math.max(4, h * .00677); barY = Math.max(artistY + artist * 1.35 + 10, h * .69574)
    time = Math.max(10, h * .011496); timeY = Math.max(barY + bar + 6, h * .7204 - time * .8554)
  }
  const x = (w - art) / 2, aux = Math.min(Math.max(24, h * .034), Math.max(20, art * .14))
  const key = Math.min(pad ? clamp(40, h * .089, 78) : Math.max(44, h * .074), Math.max(24, (art - aux * 2.1 - 24) / (pad ? 3.15 : 3)))
  const play = pad ? Math.min(clamp(42, h * .08, 70), key * 1.15) : key
  const gap = Math.max(4, Math.min(pad ? Math.max(6, h * .03) : Math.max(12, h * .015), (art - aux * 2.1 - key * 2 - play) / 4))
  const keysY = pad ? Math.max(artY + art * 1.34, timeY + time + 8 + play / 2)
    : Math.max(timeY + time * 1.2 + 6, h * .7254) + play / 2
  const pill = clamp(32, .042 * h, 44)
  return {
    style, art, artX: x, artY, radius, paused: .73, x, width: art, title, titleY, artist, artistY, bar, barY, time, timeY,
    key, play, keysY, previousX: w / 2 - play / 2 - gap - key / 2, playX: w / 2, nextX: w / 2 + play / 2 + gap + key / 2,
    skipW: key * (pad ? .78 : .70), skipH: key * (pad ? .62 : .44), playIcon: play * (pad ? .72 : .56),
    statusY: pad ? Math.max(artY + art * 1.447, keysY + play / 2 + 14) : keysY + play / 2 + Math.max(18, h * .022),
    status: Math.max(13, time * 1.15), statusX: w / 2,
    app: { right: Math.max(20, h * .026), bottom: Math.max(20, h * .026), h: pill, size: Math.max(13, pill * .36) },
  }
}

// The outline of a square with continuous corners, the same curve as in the app.
export function corners(side, radius) {
  const k = Math.min(radius, side / 2 / 1.52866483), at = value => +(value * k).toFixed(3)
  const curve = [[1.08849323, 0], [.86840689, 0], [.63149399, .074911], [.37282392, .16905899], [.16905899, .37282392], [.074911, .63149399],
    [0, .86840689], [0, 1.08849323], [0, 1.52866483]]
  // Top right, bottom right, bottom left, top left: `back` runs along the side before the corner, `down` along the one after it.
  const place = [(back, down) => [side - back, down], (back, down) => [side - down, side - back],
    (back, down) => [back, side - down], (back, down) => [down, back]]
  return place.map((to, i) => (i ? 'L' : 'M') + to(at(1.52866483), 0).join(' ')
    + 'C' + curve.map(([back, down]) => to(at(back), at(down)).join(' ')).join(' ')).join('') + 'Z'
}
