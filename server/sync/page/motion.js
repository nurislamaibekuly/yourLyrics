// The app's springs (src/ui/motioncurves.cpp, qml/player/PlaybackMotion.js) as CSS easings.
const sample = (f, n = 60) => 'linear(' + Array.from({ length: n + 1 }, (_, i) => (i === n ? 1 : f(i / n)).toFixed(4)).join(',') + ')'
const spring = (omega, zeta, seconds) => sample(x => {
  const t = x * seconds, decay = zeta * omega
  if (zeta >= 1) return 1 - Math.exp(-omega * t) * (1 + omega * t)
  const wd = omega * Math.sqrt(1 - zeta * zeta)
  return 1 - Math.exp(-decay * t) * (Math.cos(wd * t) + decay / wd * Math.sin(wd * t))
})
const able = CSS.supports('transition-timing-function', 'linear(0, 1)')

export const ICON = able ? spring(Math.sqrt(260), 20 / (2 * Math.sqrt(260)), .621) : 'cubic-bezier(.3, 1.4, .5, 1)'
export const HANDOFF = 'cubic-bezier(.4, 1.51, .4, 1)'

if (able) {
  const set = (name, value) => document.documentElement.style.setProperty(name, value)
  set('--press-spring', spring(Math.log(1000) / (.4 * .9), .4, .9))
  set('--play-spring', spring(4 * Math.PI, .6, 1))
  set('--pause-spring', spring(4 * Math.PI, 1, .7))
  set('--slide-spring', spring(2 * Math.PI / .3, .7, .3))
}
