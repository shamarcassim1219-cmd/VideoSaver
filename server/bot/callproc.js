// Runs one video call in a process of its own (vcall-child.js) and looks like the call library to videocall.js.
import { fork } from 'node:child_process'
import path from 'node:path'
import crypto from 'node:crypto'
import { fileURLToPath } from 'node:url'

const CHILD = path.join(path.dirname(fileURLToPath(import.meta.url)), 'vcall-child.js')
const NODES = ['CB:call', 'CB:receipt', 'CB:notification']
/** Only these may be asked for by the call process. */
const ALLOWED = new Set(['authState.keys.get', 'authState.keys.set', 'signalRepository.lidMapping.getLIDForPN', 'signalRepository.lidMapping.getPNForLID', 'signalRepository.lidMapping.storeLIDPNMappings',
  'signalRepository.decryptMessage', 'signalRepository.encryptMessage', 'signalRepository.validateSession', 'signalRepository.injectE2ESession',
  'query', 'sendNode', 'waitForMessage', 'getUSyncDevices', 'assertSessions', 'presenceSubscribe'])
/** Pure data for a message to the other process. */
const plain = (x) => {
  if (x == null || typeof x !== 'object' || x instanceof Uint8Array) return typeof x === 'function' ? undefined : x
  if (Array.isArray(x)) return x.map(plain)
  if (x instanceof Map) return new Map([...x].map(([k, v]) => [k, plain(v)]))
  return Object.fromEntries(Object.entries(x).filter(([, v]) => typeof v !== 'function').map(([k, v]) => [k, plain(v)]))
}

export function callLibrary ({ caller = 'baileys-caller', baileys = '@whiskeysockets/baileys', stuckMs = 7000 } = {}) {
  /** later: the connection to use when it is not open yet (the engine starts meanwhile); `sock` gives the login only. */
  const makeVoipClient = (sock, { logger = () => {}, later = Promise.resolve(sock) } = {}) => new Promise((resolve, reject) => {
    const env = Object.fromEntries(['PATH', 'HOME', 'TMPDIR', 'LANG', 'FFMPEG_PATH'].filter((k) => process.env[k]).map((k) => [k, process.env[k]]))
    const p = fork(CHILD, [], { env, serialization: 'advanced', stdio: ['ignore', 'ignore', 'pipe', 'ipc'], execArgv: ['--max-old-space-size=1024'] })
    const send = (m) => { try { if (p.connected) p.send(m) } catch {} }
    let over = false, ready = false, call = null, heard = Date.now(), onStart = null, stuck = ''
    const off = []
    const finish = (reason) => {
      if (over) return
      over = true
      clearInterval(ping)
      for (const f of off) f()
      if (!ready) reject(new Error(reason))
      onStart?.no(new Error(reason))
      if (call) { call.state = 0; call._done(reason) }
    }
    p.stderr.on('data', (d) => { const t = String(d); const m = /STUCK in .*/.exec(t); if (m) { stuck = m[0]; logger('[ENGINE ERROR]', stuck) } })
    p.on('error', (e) => finish(e.message))
    p.on('exit', (c, sig) => finish(stuck || `engine_exit_${sig || c}`))
    const ping = setInterval(() => {
      send({ t: 'ping' })
      if (Date.now() - heard < (ready ? stuckMs : 25_000)) return
      if (!stuck) logger('[ENGINE ERROR]', 'no answer')
      p.kill('SIGKILL')
    }, 1000)
    const line = Promise.resolve(later).then((x) => { if (!x) throw new Error('not_running'); sock = x; if (!over) listen(); return x })
    line.catch((e) => { reject(e); if (!over) { finish(e.message); p.kill('SIGKILL') } })
    const listen = () => {
      for (const n of NODES) { const f = (node) => send({ t: 'node', name: n, node: plain(node) }); sock.ws.on(n, f); off.push(() => sock.ws.off(n, f)) }
      const chats = (u) => { const x = (u || []).filter((y) => y?.tcToken).map((y) => ({ id: y.id, tcToken: y.tcToken })); if (x.length) send({ t: 'node', name: 'ev:chats.update', node: x }) }
      sock.ev?.on?.('chats.update', chats); off.push(() => sock.ev?.off?.('chats.update', chats))
    }

    p.on('message', async (m) => {
      heard = Date.now()
      if (m.t === 'rpc') {
        try {
          if (!ALLOWED.has(m.path)) throw new Error('not allowed')
          await line
          const keys = m.path.split('.'), name = keys.pop(), on = keys.reduce((o, k) => o?.[k], sock)
          if (typeof on?.[name] !== 'function') throw new Error(`${m.path} is not there`)
          send({ t: 'ans', id: m.id, value: plain(await on[name](...m.args)) })
        } catch (e) { send({ t: 'ans', id: m.id, error: String(e?.message || e) }) }
      } else if (m.t === 'log') logger(...m.a)
      else if (m.t === 'ready') { ready = true; line.then(() => resolve(client), () => {}) }
      else if (m.t === 'fail') { if (ready && onStart) { onStart.no(new Error(m.error)); onStart = null } else if (!ready) finish(m.error); else logger('[ENGINE ERROR]', m.error); if (!call) p.kill('SIGKILL') }
      else if (m.t === 'started') { onStart?.yes(); onStart = null }
      else if (m.t === 'notes') logger('[ENGINE NOTES]', m.notes)
      else if (m.t === 'pulse') { net = m.net; logger('[PULSE]', m.sound, m.picture) }
      else if (m.t === 'state') { if (call) call.state = m.state }
      else if (m.t === 'ended') { net = m.net; if (call) { call.state = 0; call._done(m.reason) } }
    })
    let net = null
    const client = {
      _relay: { getStats: () => net },
      alive: () => !over,
      async call (number, opts) {
        if (over) throw new Error('engine_exit')
        let done
        const end = new Promise((r) => { done = r })
        call = { state: 1, _done: done, waitForEnd: () => end, startVideo: (file) => send({ t: 'play', file }),
          end () { send({ t: 'end' }); setTimeout(() => { done('local_end'); }, 1200) } }
        await new Promise((yes, no) => { onStart = { yes, no }; send({ t: 'call', number, opts }) })
        return call
      },
      // the goodbye still goes out for a moment; then the process is gone for sure
      disconnect () { setTimeout(() => { finish('disconnect'); p.kill('SIGKILL') }, 2500) }
    }
    send({ t: 'init', creds: plain({ me: sock.authState.creds.me, account: sock.authState.creds.account, registered: true }), user: plain(sock.user), lib: { caller, baileys }, address: crypto.randomBytes(5).toString('hex') })
  })
  return { CallState: { Active: 6 }, makeVoipClient }
}
