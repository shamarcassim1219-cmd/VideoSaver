// The video call engine in a process of its own (started by callproc.js, one per call). It is WhatsApp's own call code in WASM with
// 20+ helper threads; when it got stuck inside the server every bot stood still. Here only this one call is lost.
// It has no login of its own: everything it needs from WhatsApp it asks the server's connection for (see "rpc").
import { EventEmitter } from 'node:events'
import { Worker } from 'node:worker_threads'
import { spawn } from 'node:child_process'

const say = (m) => { try { process.send(m) } catch {} }
process.on('disconnect', () => process.exit(0))
process.on('uncaughtException', (e) => { say({ t: 'log', a: ['[CHILD ERROR]', String(e?.stack || e).slice(0, 300)] }) })
process.on('unhandledRejection', (e) => { say({ t: 'log', a: ['[CHILD ERROR]', String(e?.message || e).slice(0, 300)] }) })

// ---- which step of the engine is running: a helper thread reads it when this thread does not answer any more ----
const names = ['idle'], trail = new Int32Array(new SharedArrayBuffer(12))   // [0] tick, [1] step now, [2] step before
setInterval(() => Atomics.add(trail, 0, 1), 250).unref()
const spy = new Worker(`
  const { parentPort, workerData: t } = require('node:worker_threads'), fs = require('node:fs')
  let names = [], last = -1, quiet = 0, told = false
  parentPort.on('message', (m) => { names = m })
  setInterval(() => {
    const now = Atomics.load(t, 0)
    quiet = now === last ? quiet + 1 : 0
    last = now
    if (quiet === 0) told = false
    if (quiet < 16 || told) return
    told = true
    fs.writeSync(2, 'STUCK in ' + (names[Atomics.load(t, 1)] || '?') + ' after ' + (names[Atomics.load(t, 2)] || '?') + '\\n')
  }, 250)`, { eval: true, workerData: trail })
spy.unref()
const watched = (o, label) => {
  for (const k of Object.keys(o)) {
    let f
    try { f = o[k] } catch { continue }
    if (typeof f !== 'function') continue
    const n = names.push(label + '.' + k) - 1
    try {
      o[k] = (...a) => {
        const before = Atomics.exchange(trail, 1, n)
        try { return f(...a) } finally { Atomics.store(trail, 2, n); Atomics.store(trail, 1, before) }
      }
    } catch {}
  }
  spy.postMessage(names)
}

// ---- the server's WhatsApp connection, by messages ----
let seq = 0, tag = 0
const open = new Map()
const rpc = (path, args) => new Promise((resolve, reject) => { const id = ++seq; open.set(id, { resolve, reject }); say({ t: 'rpc', id, path, args }) })
const far = (path) => (...args) => rpc(path, args)
const events = new EventEmitter()
let client = null, call = null
// what the engine writes about itself: sent on in small bundles, without numbers and keys
let notes = []
const born = Date.now()
const note = (x) => { if (notes.length < 2000) notes.push(`${((Date.now() - born) / 1000).toFixed(1)} ${String(x).replace(/\s+/g, ' ').replace(/\d{7,}/g, '#').replace(/[A-Fa-f0-9]{20,}/g, '#').slice(0, 260)}`) }
const flush = () => { if (notes.length) { say({ t: 'notes', notes }); notes = [] } }
setInterval(flush, 400).unref()
let screen = 9 / 20   // width by height of the phone that is called; the engine learns the real one with the answer
globalThis.zaneLog = (level, text) => {
  const m = /peer screen: (\d+)w x (\d+)h/.exec(text)
  if (m && +m[1] > 200 && +m[2] > 200) screen = Math.min(+m[1], +m[2]) / Math.max(+m[1], +m[2])
  note(`${String(level)[0]} ${text}`)
}
const errWrite = process.stderr.write.bind(process.stderr)
process.stderr.write = (x, ...r) => { note('ffmpeg ' + x); return errWrite(x, ...r) }
/** Once a second of a call: is picture and sound going in, and is anything going out and coming back? */
function pulse () {
  const a = client?._feeder, v = client?._videoFeeder, n = client?._relay?.getStats?.()
  const p = { state: call?.state, sound: a ? `${a.chunksEmitted}/${a.underflowChunks} ${a.currentTrack ? (/mp4$/.test(a.currentTrack) ? 'video' : a.currentTrack) : 'nothing'}` : 'off', picture: v ? `${v.framesEmitted}/${v.underflowFrames} ${v.width}x${v.height}@${v.fps} ${v.currentTrack ? (/mp4$/.test(v.currentTrack) ? 'video' : v.currentTrack) : 'nothing'}` : 'off', out: n?.sentPackets, in: n?.receivedPackets, lines: n?.openConnections }
  note('PULSE ' + JSON.stringify(p))
  say({ t: 'pulse', net: n && { sentPackets: n.sentPackets, receivedPackets: n.receivedPackets }, sound: p.sound, picture: p.picture })
}

process.on('message', async (m) => {
  if (m.t === 'ping') return say({ t: 'pong' })
  if (m.t === 'ans') { const o = open.get(m.id); open.delete(m.id); return o && (m.error ? o.reject(new Error(m.error)) : o.resolve(m.value)) }
  if (m.t === 'node') return events.emit(m.name, m.node)
  try {
    if (m.t === 'init') await init(m)
    if (m.t === 'call') await start(m)
    if (m.t === 'play' && call) await play(m.file)
    if (m.t === 'end') call ? call.end() : process.exit(0)
  } catch (e) { say({ t: 'fail', error: String(e?.message || e) }) }
})

async function init ({ creds, user, lib, address }) {
  const baileys = await import(lib.baileys)
  const { VoipClient, CallState } = await import(lib.caller)
  // the same names Baileys gives to its Signal sessions (needed at once, so not by message)
  const signalId = (jid) => {
    const d = baileys.jidDecode(jid) || {}
    return `${d.domainType ? `${d.user}_${d.domainType}` : d.user}.${d.device || 0}`
  }
  const sock = {
    user, authState: { creds, keys: { get: far('authState.keys.get'), set: far('authState.keys.set') } },
    ws: { on: (n, f) => events.on(n, f), off: (n, f) => events.off(n, f), isOpen: true, close () {} },
    ev: { on: (n, f) => events.on('ev:' + n, f) },
    generateMessageTag: () => `${address}-${++tag}`,
    signalRepository: {
      lidMapping: { getLIDForPN: far('signalRepository.lidMapping.getLIDForPN'), getPNForLID: far('signalRepository.lidMapping.getPNForLID'), storeLIDPNMappings: far('signalRepository.lidMapping.storeLIDPNMappings') },
      decryptMessage: far('signalRepository.decryptMessage'), encryptMessage: far('signalRepository.encryptMessage'),
      validateSession: far('signalRepository.validateSession'), injectE2ESession: far('signalRepository.injectE2ESession'), jidToSignalProtocolAddress: signalId
    }
  }
  for (const k of ['query', 'sendNode', 'waitForMessage', 'getUSyncDevices', 'assertSessions', 'presenceSubscribe']) sock[k] = far(k)
  client = new VoipClient({ socket: sock, baileys, logger: (...a) => { if (/AUDIO|VIDEO|STATE|START CALL|ERROR|STANZA\]/.test(String(a[0]))) note('L ' + a.map((x) => (x && typeof x === 'object' ? JSON.stringify(x, (k, y) => (y instanceof Uint8Array ? `<${y.length}>` : y)) : x)).join(' ')); say({ t: 'log', a: a.map((x) => (x && typeof x === 'object' ? { tag: x.tag, error: x.error, message: x.message } : x)) }) } })
  await client.connect()
  watched(client._engine, 'engine')
  watched(client._signaling, 'signaling')
  say({ t: 'ready', active: CallState?.Active ?? 6 })
}

async function start ({ number, opts }) {
  call = await client.call(number, opts)
  say({ t: 'started' })
  let state = -1
  const look = setInterval(() => { if (call.state !== state) say({ t: 'state', state: state = call.state }) }, 60)
  const beat = setInterval(pulse, 1000)
  const reason = await call.waitForEnd()
  clearInterval(look); clearInterval(beat); pulse(); flush()
  const net = client._relay?.getStats?.()
  say({ t: 'ended', reason, net: net && { sentPackets: net.sentPackets, receivedPackets: net.receivedPackets } })
  // a moment for the goodbye to reach WhatsApp through the server
  setTimeout(() => process.exit(0), 1500)
}

/** Width and height of the made-ready video. */
const sizeOf = (file) => new Promise((resolve) => {
  const p = spawn(process.env.FFMPEG_PATH || 'ffmpeg', ['-hide_banner', '-nostdin', '-i', file], { stdio: ['ignore', 'ignore', 'pipe'] })
  let t = ''
  p.stderr.on('data', (d) => { t += d })
  p.on('error', () => resolve(null))
  p.on('close', () => { const m = /Video:.*?[ ,](\d{2,4})x(\d{2,4})[ ,]/.exec(t); resolve(m ? [+m[1], +m[2]] : null) })
})
/** The phone fills its screen with the 360x640 picture and cuts off what does not fit: this is the part of it that stays. */
const roomOn = (ratio) => { const even = (x) => Math.floor(x / 2) * 2; return ratio < 360 / 640 ? { w: even(640 * ratio), h: 640 } : { w: 360, h: even(360 / ratio) } }
async function play (file) {
  const size = await sizeOf(file)
  call._audioSource = call._videoSource = file   // if the line drops and comes back, it is this video again
  const v = call._videoFeeder
  if (v?.turnTo) v.turnTo(file, size && size[0] < size[1] * 1.2 ? roomOn(screen) : null); else call.playVideo(file)
  call.play(file)
}
