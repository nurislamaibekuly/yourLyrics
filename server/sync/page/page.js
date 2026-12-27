// The app's player in a browser: the song of the device that plays, at the same moment.
import MeshBackdrop from './amlbg/amlbg.js'
import { corners, measure } from './layout.js'
import { melt } from './melt.js'
import { HANDOFF, ICON } from './motion.js'
import { clean, press, serverNow, start } from './sync.js'

const FALLBACK = new URL('fallback.jpg', import.meta.url).href

const $ = id => document.getElementById(id)
const px = n => n + 'px'
const pause = ms => new Promise(done => setTimeout(done, ms))
const android = /Android/.test(navigator.userAgent)
const touchApple = !android && (/iPhone|iPad|iPod/.test(navigator.userAgent) || navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)

// ---- The backdrop ----
let backdrop, resting = 0, playing = false, picture = null

function makeBackdrop() {
  try {
    backdrop = new MeshBackdrop($('backdrop'), {
      seed: String(Math.random()), cover: picture,
      parameters: { renderScale: android ? .35 : .5 },
    })
  } catch { backdrop = null } // no WebGL 2: the plain background stays
}
// A paused song's backdrop comes to rest once any change has finished.
function stir() {
  if (!backdrop) return
  clearTimeout(resting)
  backdrop.play()
  if (!playing) resting = setTimeout(() => backdrop.pause(), 1800)
}
// Phones take the graphics away from pages in the background.
function recover(event) {
  event.preventDefault()
  backdrop?.pause()
  backdrop = null
  const fresh = $('backdrop').cloneNode()
  $('backdrop').replaceWith(fresh)
  fresh.addEventListener('webglcontextlost', recover)
  setTimeout(() => { makeBackdrop(); stir() }, 100)
}
$('backdrop').addEventListener('webglcontextlost', recover)

// ---- The cover ----
let wanted = '', melting = false, late = 0, waitingFor = ''

const load = url => new Promise((done, fail) => {
  const image = new Image()
  image.onload = () => done(image)
  image.onerror = fail
  image.src = url
})
async function showCover(url) {
  wanted = url
  if (melting) return // finish this one, then go straight to the latest
  melting = true
  let current = picture?.dataset.url
  while (current !== wanted) {
    current = wanted
    const next = await load(current).catch(() => load(FALLBACK)).catch(() => null)
    if (!next) break
    next.dataset.url = current
    const before = picture
    picture = next
    const place = () => { $('art').style.backgroundImage = `url("${next.src}")` }
    if (backdrop) backdrop.setCover(next)
    else makeBackdrop()
    stir()
    if (before) await melt($('melt'), before, next, place)
    else place()
  }
  melting = false
}

// ---- Title and artist, which scroll together when they don't fit ----
const labels = [$('title'), $('artist')].map((box, i) => ({ box, strip: box.firstElementChild, text: '', delay: i * 70 }))
let round = 0

async function setLabel(label, text, key) {
  const { box, strip } = label
  if (label.text === text && label.key === key) return
  const first = label.key === undefined
  const swap = key !== label.key && !first
  Object.assign(label, { text, key })
  const h = box.offsetHeight
  if (swap)
    await strip.animate([{ opacity: 1, translate: '0 0' }, { opacity: 0, translate: `0 ${-h * .32}px` }], { duration: 190, easing: 'cubic-bezier(.12, 0, .39, 0)', fill: 'forwards' }).finished
  if (label.text !== text) return
  strip.getAnimations().forEach(a => a.cancel())
  strip.textContent = text
  roll()
  if (swap)
    strip.animate([{ opacity: 0, translate: `0 ${h * .42}px` }, { opacity: 1, translate: '0 0' }], { duration: 480, delay: label.delay, easing: 'cubic-bezier(.33, 1, .68, 1)', fill: 'backwards' })
}
async function roll() {
  const mine = ++round
  const long = labels.filter(({ box, strip, text }) => {
    strip.textContent = text
    const over = strip.offsetWidth > box.clientWidth - 30
    box.classList.toggle('long', over)
    if (over) strip.append(Object.assign(document.createElement('b'), { textContent: text, ariaHidden: 'true' }))
    return over
  })
  if (!long.length || matchMedia('(prefers-reduced-motion: reduce)').matches) return
  for (;;) {
    await pause(2000)
    if (mine !== round) return
    const passes = long.map(({ strip, text }) => {
      const by = strip.lastElementChild.offsetLeft - strip.offsetLeft
      return strip.animate([{ transform: 'none' }, { transform: `translateX(${-by}px)` }], { duration: by / 60 * 1000 })
    })
    await Promise.all(passes.map(p => p.finished.catch(() => {})))
    if (mine !== round) return
  }
}

// ---- The buttons ----
let symbol = null

function showSymbol(isPlaying) {
  if (symbol === isPlaying) return
  const first = symbol === null
  symbol = isPlaying
  $('toggle').ariaLabel = isPlaying ? 'Pause' : 'Play'
  const [play, stop] = $('toggle').querySelectorAll('img')
  const [comes, goes] = isPlaying ? [stop, play] : [play, stop]
  const now = image => getComputedStyle(image).transform
  const from = [now(comes), now(goes)]
  for (const image of [comes, goes]) image.getAnimations().forEach(a => a.cancel())
  comes.style.transform = 'scale(1)'
  goes.style.transform = 'scale(0)'
  if (first) return
  comes.animate([{ transform: from[0] }, { transform: 'scale(1)' }], { duration: 621, delay: 70, easing: ICON, fill: 'backwards' })
  goes.animate([{ transform: from[1] }, { transform: 'scale(0)' }], { duration: 130, easing: 'cubic-bezier(.4, 0, 1, 1)' })
}
function skip(name) {
  const [a, b, c] = $(name).querySelectorAll('img')
  if (!a.getAnimations().length) {
    a.animate([{ translate: '0' }, { translate: '100%' }], { duration: 600, easing: HANDOFF })
    b.animate([{ transform: 'scale(1)', opacity: 1 }, { transform: 'scale(0)', opacity: 0 }], { duration: 200, easing: 'cubic-bezier(.33, 1, .68, 1)' })
    b.animate([{ opacity: 0 }, { opacity: 0 }], { duration: 400, delay: 200 })
    c.animate([{ transform: 'scale(0)', translate: '-37.5%', opacity: 0 }, { transform: 'scale(1)', translate: '0', opacity: 1 }], { duration: 600, easing: HANDOFF })
  }
  press(name)
}
function toggle() {
  if (!song) return
  press(song.pl ? 'pause' : 'play')
  // Shown at once; the other device's answer follows.
  song = { ...song, p: position(), at: serverNow(), pl: !song.pl }
  showPlaying()
}
$('toggle').onclick = toggle
$('next').onclick = () => skip('next')
$('previous').onclick = () => skip('previous')
addEventListener('keydown', event => {
  if (event.target.closest?.('button, a, input') || event.metaKey || event.ctrlKey || event.altKey || !song) return
  const step = { ArrowLeft: -5, ArrowRight: 5 }[event.key]
  if (event.key === ' ') toggle()
  else if (step) seekTo(position() + step)
  else return
  event.preventDefault()
})

// ---- The slider ----
let drag = null
const seek = $('seek')

function seekTo(seconds) {
  const to = Math.max(0, Math.min(song.d, seconds))
  press('seek', to)
  song = { ...song, p: to, at: serverNow() }
}
seek.onpointerdown = event => {
  if (!song || event.button) return
  seek.setPointerCapture(event.pointerId)
  seek.classList.add('dragging')
  drag = { from: event.clientX, start: position() / song.d, at: 0 }
  moveTo(event)
}
// On a phone the thumb moves along with the finger; elsewhere it goes to the pointer.
function moveTo(event) {
  const box = seek.getBoundingClientRect()
  const at = place.style === 'ios' ? drag.start + (event.clientX - drag.from) / (box.width + 18) : (event.clientX - box.left) / box.width
  drag.at = Math.max(0, Math.min(1, at))
}
seek.onpointermove = event => { if (drag) moveTo(event) }
seek.onpointerup = () => {
  if (drag && song) seekTo(drag.at * song.d)
  letGo()
}
seek.onpointercancel = letGo
function letGo() {
  drag = null
  seek.classList.remove('dragging')
}

// ---- What is playing ----
let song = null, place, second = ''

const position = () => Math.min(song.d, Math.max(0, song.p + (song.pl ? (serverNow() - song.at) / 1000 : 0)))
function clock(seconds) {
  const s = Math.max(0, Math.floor(seconds)), two = n => String(n).padStart(2, '0')
  return s >= 3600 ? `${Math.floor(s / 3600)}:${two(Math.floor(s / 60) % 60)}:${two(s % 60)}` : `${Math.floor(s / 60)}:${two(s % 60)}`
}
function tick() {
  requestAnimationFrame(tick)
  if (!song) return
  const at = drag ? drag.at * song.d : position()
  seek.style.setProperty('--at', (song.d ? at / song.d * 100 : 0).toFixed(3) + '%')
  const now = clock(at) + clock(song.d - at)
  if (now === second) return
  second = now
  $('elapsed').textContent = clock(at)
  $('remaining').textContent = '-' + clock(song.d - at)
  seek.ariaValueNow = Math.floor(at)
  seek.ariaValueMax = Math.floor(song.d)
  seek.ariaValueText = `${clock(at)} of ${clock(song.d)}`
}
function showPlaying() {
  playing = !!song?.pl
  $('cover').classList.toggle('paused', !playing)
  showSymbol(playing)
  stir()
}
function say(text, isDevice) {
  $('status').lastElementChild.textContent = text
  $('status').classList.toggle('plain', !isDevice)
}
function show({ song: next, cover, others, lost }) {
  if (lost && labels[0].key === undefined) show({ others: [] })
  document.body.classList.remove('loading')
  if (lost) { say("Can't reach the server. Trying again."); return }
  song = next && next.d > 0 ? next : next ? { ...next, d: 0 } : null
  for (const name of ['previous', 'toggle', 'next']) $(name).disabled = !song
  seek.classList.toggle('off', !song?.d)
  seek.tabIndex = song?.d ? 0 : -1
  if (!song) {
    letGo()
    seek.style.setProperty('--at', '0%')
    $('elapsed').textContent = '0:00'
    $('remaining').textContent = '-0:00'
    second = ''
  }
  const key = song ? song.t + '\n' + song.a : ''
  setLabel(labels[0], song ? song.t : 'No song playing', key)
  setLabel(labels[1], song ? song.a : '', key)
  document.title = song ? `${song.t} · ${song.a}` : 'yourLyrics'
  if (song) say(`Playing on ${song.n}`, true)
  else say(others.length ? `Connected to ${others.join(', ')}` : 'Waiting for your other device. Open yourLyrics there.')
  // A new song's cover comes a moment later: until then the old one stays.
  if (cover || !song || key !== waitingFor) clearTimeout(late)
  if (cover || !song) showCover(cover || FALLBACK)
  else if (key !== waitingFor) late = setTimeout(() => showCover(FALLBACK), 5000)
  waitingFor = cover ? '' : key
  showPlaying()
}

// ---- Layout ----
function layout() {
  const m = place = measure(innerWidth, innerHeight)
  document.body.classList.remove('ios', 'phone_landscape', 'ipados', 'macos')
  document.body.classList.add(m.style)
  const put = (id, style) => { for (const name in style) $(id).style.setProperty(name, style[name]) }
  const box = (x, y, w, h) => ({ left: px(x), top: px(y), width: px(w), height: px(h) })
  put('cover', { ...box(m.artX, m.artY, m.art, m.art), '--radius': px(m.radius), '--corners': `path("${corners(m.art, m.radius)}")`, '--unit': px(m.radius / 10), '--paused': m.paused })
  put('title', { ...box(m.x - 15, m.titleY, m.width + 30, Math.ceil(m.title * 1.35)), 'font-size': px(m.title) })
  put('artist', { ...box(m.x - 15, m.artistY, m.width + 30, Math.ceil(m.artist * 1.35)), 'font-size': px(m.artist) })
  put('seek', { ...box(m.x, m.barY - (32 - m.bar) / 2, m.width, 32), '--bar': px(m.bar) })
  put('elapsed', { left: px(m.x), top: px(m.timeY), 'font-size': px(m.time) })
  put('remaining', { left: px(m.x + m.width - 120), width: '120px', top: px(m.timeY), 'font-size': px(m.time) })
  for (const [id, x, size, w, h] of [['previous', m.previousX, m.key, m.skipW, m.skipH], ['toggle', m.playX, m.play, m.playIcon, m.playIcon], ['next', m.nextX, m.key, m.skipW, m.skipH]])
    put(id, { ...box(Math.round(x - size / 2), m.keysY - size / 2, size, size), '--w': px(w), '--h': px(h) })
  put('status', { ...box(m.statusX - 160, m.statusY - 12, 320, 24), 'font-size': px(m.status) })
  const { app } = m, wide = app.size * 11.6
  put('app', { width: px(wide), height: px(app.h), 'font-size': px(app.size),
    left: px(app.x === undefined ? innerWidth - app.right - wide : app.x - wide / 2),
    top: px(app.x === undefined ? innerHeight - app.bottom - app.h : app.y - app.h / 2) })
  roll()
  // Resizing empties the backdrop, and a resting one wouldn't draw again.
  stir()
}
addEventListener('resize', layout)
matchMedia('(pointer: coarse)').addEventListener('change', layout)

// ---- Start ----
$('ask').onsubmit = event => {
  event.preventDefault()
  const code = clean($('code').value)
  if (code) location.hash = code
  else $('wrong').textContent = "That isn't a full code."
}
$('code').oninput = () => {
  $('wrong').textContent = ''
  if (clean($('code').value)) $('code').form.requestSubmit()
}
addEventListener('hashchange', () => location.reload())

layout()
tick()
const code = clean(location.hash.slice(1))
if (code) {
  $('app').href = `yourlyrics://join/${code}?server=${encodeURIComponent(location.origin)}`
  $('app').hidden = touchApple // there is no app for these
  // Stays dark for the moment it takes to connect, instead of showing an empty player first.
  setTimeout(() => { if (labels[0].key === undefined) { show({ others: [] }); say('Connecting') } }, 2500)
  start(code, show)
} else {
  document.body.classList.add('asking')
  $('ask').hidden = false
  showCover(FALLBACK).then(() => document.body.classList.remove('loading'))
}
