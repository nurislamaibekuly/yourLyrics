// Device sync for the browser, the same as src/devices/devicesync.cpp. The code comes after the #
// in the address, which the browser never sends anywhere.
const text = new TextEncoder(), LETTERS = '0123456789ABCDEFGHJKMNPQRSTVWXYZ'
const hex = bytes => [...bytes].map(b => b.toString(16).padStart(2, '0')).join('')
const random = n => crypto.getRandomValues(new Uint8Array(n))
const join = (...parts) => {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0))
  let at = 0
  for (const p of parts) { out.set(p, at); at += p.length }
  return out
}
const me = hex(random(8))
let room, cipher, mac, after = 0, offset = 0, timed = false, bestTrip = Infinity, leader = '', commands = [], tell = () => {}
const peers = {}, posting = {}

export const clean = code => {
  const c = code.toUpperCase().replace(/[\s-]/g, '').replace(/O/g, '0').replace(/[IL]/g, '1')
  return c.length === 12 && [...c].every(x => LETTERS.includes(x)) ? c : ''
}

async function unlock(code) {
  const base = await crypto.subtle.importKey('raw', text.encode(code), 'PBKDF2', false, ['deriveBits'])
  const keys = new Uint8Array(await crypto.subtle.deriveBits(
    { name: 'PBKDF2', hash: 'SHA-256', salt: text.encode('yourLyrics device sync 1'), iterations: 60000 }, base, 640))
  const key = part => crypto.subtle.importKey('raw', part, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'])
  room = hex(keys.slice(0, 16))
  cipher = await key(keys.slice(16, 48))
  mac = await key(keys.slice(48, 80))
}
const sign = async (key, data) => new Uint8Array(await crypto.subtle.sign('HMAC', key, data))
async function stream(nonce, data) {
  const out = data.slice()
  await Promise.all(Array.from({ length: Math.ceil(data.length / 32) }, async (_, block) => {
    const pad = await sign(cipher, join(nonce, new Uint8Array([block >>> 24, block >>> 16, block >>> 8, block])))
    for (let i = block * 32, k = 0; k < 32 && i < out.length; ++i, ++k) out[i] ^= pad[k]
  }))
  return out
}
async function seal(slot, plain) {
  const nonce = random(16), hidden = await stream(nonce, plain)
  return join(nonce, hidden, (await sign(mac, join(text.encode(slot + '\n'), nonce, hidden))).slice(0, 16))
}
async function unseal(slot, data) {
  if (data.length < 33) return null
  const nonce = data.slice(0, 16), hidden = data.slice(16, -16), tag = data.slice(-16)
  const right = await sign(mac, join(text.encode(slot + '\n'), nonce, hidden))
  let differs = 0
  for (let i = 0; i < 16; ++i) differs |= right[i] ^ tag[i]
  return differs ? null : stream(nonce, hidden)
}

export const serverNow = () => Date.now() + offset
function learnClock(answer, sent) {
  const trip = Date.now() - sent
  if (trip < bestTrip) { bestTrip = trip; offset = answer.now - (sent + trip / 2); timed = true }
}
async function askTime() {
  bestTrip = Infinity
  for (let i = 0; i < 6; ++i) {
    const sent = Date.now()
    try { learnClock(await (await fetch('/v1/time')).json(), sent) } catch { return }
  }
}
// One at a time for each slot, so an older message can't arrive last.
async function post(kind, message) {
  if (kind in posting) { posting[kind] = message; return }
  posting[kind] = null
  const slot = kind + '.' + me
  try {
    await fetch(`/v1/r/${room}/${slot}`, { method: 'POST', keepalive: true, body: await seal(slot, text.encode(JSON.stringify(message))) })
  } catch {}
  const next = posting[kind]
  delete posting[kind]
  if (next) post(kind, next)
}
const hello = () => post('s', { n: 'Browser', on: false, sent: serverNow() })

async function poll() {
  let wait = 1000
  for (;;) {
    try {
      const reply = await fetch(`/v1/r/${room}?after=${after}&me=${me}`)
      if (!reply.ok) throw 0
      const answer = await reply.json()
      after = answer.seq
      // Close enough to show the song at once. The clock gets exact a moment later.
      if (!timed) offset = answer.now - Date.now()
      wait = 1000
      for (const { slot, data } of answer.slots) {
        const plain = await unseal(slot, Uint8Array.from(atob(data), c => c.charCodeAt(0)))
        const id = slot.slice(2)
        if (!plain) continue
        if (slot[0] === 'c') {
          const peer = peers[id] ??= {}
          if (peer.url) URL.revokeObjectURL(peer.url)
          peer.coverId = new TextDecoder().decode(plain.slice(0, 16))
          peer.url = URL.createObjectURL(new Blob([plain.slice(16)], { type: 'image/jpeg' }))
        } else if (slot[0] === 's') {
          const state = JSON.parse(new TextDecoder().decode(plain))
          if (state.bye || serverNow() - state.sent > 50000) delete peers[id]
          else Object.assign(peers[id] ??= {}, { state, heard: Date.now() })
        }
      }
      choose()
    } catch {
      tell({ lost: true })
      await new Promise(done => setTimeout(done, wait))
      wait = Math.min(wait * 2, 30000)
    }
  }
}

// The device that plays now, or the last one that did.
function choose() {
  for (const id in peers) if (peers[id].heard && Date.now() - peers[id].heard > 50000) delete peers[id]
  const rank = ([id, p]) => (p.state.pl ? 1e15 : 0) + (id === leader ? 1e14 : 0) + p.state.since
  const best = Object.entries(peers).filter(([, p]) => p.state?.on).sort((a, b) => rank(b) - rank(a))[0]
  leader = best ? best[0] : ''
  const song = best && best[1].state
  tell({
    song,
    cover: song && song.c && best[1].coverId === song.c ? best[1].url : '',
    others: Object.values(peers).filter(p => p.state).map(p => p.state.n),
  })
}

export function press(name, value = 0) {
  if (!leader) return
  commands = [...commands, { id: hex(random(8)), to: leader, do: name, value, at: serverNow() }].slice(-8)
  post('k', { list: commands })
}

export async function start(code, listener) {
  tell = listener
  await unlock(code)
  poll()
  askTime().then(hello)
  setInterval(() => { hello(); choose() }, 20000)
  addEventListener('pagehide', () => post('s', { bye: true }))
  addEventListener('pageshow', event => { if (event.persisted) location.reload() })
  // A computer that slept may have moved its clock.
  document.addEventListener('visibilitychange', async () => {
    if (document.hidden) return
    await askTime()
    hello()
    choose()
  })
}
