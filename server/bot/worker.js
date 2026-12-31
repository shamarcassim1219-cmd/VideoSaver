// =====================================================================
//  An extra server: it only runs WhatsApp bots that the main server (nodes.js) gives it. No accounts, no payments, no app.
//  It listens on this machine only; the main server comes in through its own SSH tunnel and shows a key.
//
//  One number never runs in two places (WhatsApp would log it out). So a bot runs here only while the main server keeps
//  saying so: every "beat" carries the tick of our last answer, and we may run for LEASE_MS after THAT tick. A late or repeated
//  beat has an old tick and gives nothing. When the main server is quiet, everything here stops by itself, and only after that
//  time (TAKE_MS in nodes.js) does the main server start the bots at its own place.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import http from 'node:http'
import os from 'node:os'
import crypto from 'node:crypto'
import v8 from 'node:v8'
import { pathToFileURL } from 'node:url'

export const LEASE_MS = 90_000
const MAX = 90 * 1048576
const okNum = (n) => /^\d{5,20}$/.test(String(n))
const okPath = (p) => typeof p === 'string' && p.length < 400 && !p.includes('\0') && !path.isAbsolute(p) && !p.split(/[\\/]/).includes('..')

export function startWorker({ createBot, dir, key, port, host = '127.0.0.1', lease = LEASE_MS, setGlobal = () => {}, version = '' }) {
  if (String(key).length < 32) throw new Error('NODE_KEY is missing')
  fs.mkdirSync(dir, { recursive: true })
  const boot = crypto.randomBytes(8).toString('hex')
  const bots = new Map(), ctx = new Map(), halt = new Map(), over = new Set()   // over: logged out here; not started again until the main server lets go of it
  const seen = new Map()   // n -> { ver, names: Map(name -> ver), w }  root files that changed: the main server copies them
  let events = [], seq = 0, until = 0, untilWall = 0, global = {}
  const tick = () => Math.round(performance.now())
  const alive = () => tick() < until && Date.now() < untilWall
  const say = (e) => { events.push({ ...e, seq: ++seq }); if (events.length > 3000) events = events.slice(-3000) }
  const home = (n) => path.join(dir, String(n))
  const hasLogin = (n) => fs.existsSync(path.join(home(n), 'creds.json'))

  function watch(n) {
    if (seen.has(n)) return
    const s = { ver: 1, names: new Map(), w: null }
    seen.set(n, s)
    try {
      s.w = fs.watch(home(n), (_, f) => { if (f && !f.endsWith('.tmp') && f !== 'meta.json') s.names.set(f, ++s.ver) })
      s.w.on('error', () => {})
    } catch {}
  }
  const unwatch = (n) => { try { seen.get(n)?.w?.close() } catch {} seen.delete(n) }

  function start(n) {
    watch(n)
    const s = createBot(n, {
      vcallMax: () => global.vcallMax || 1,
      toolOff: (k) => ctx.get(n)?.off?.[k] || '',
      onStatus: (status) => {
        console.log(`[${n}] ${status}`)
        say({ n, type: 'status', status })
        if (['expired', 'logged_out'].includes(status)) { bots.delete(n); over.add(n); unwatch(n) }
      },
      onError: (e) => console.log(`[${n}] error: ${e?.name || 'Error'}`),
    })
    // logged out in the very first moment: do not bring it back
    if (!over.has(n)) bots.set(n, s)
  }
  function stop(n, why = '') {
    const s = bots.get(n)
    if (!s) return
    bots.delete(n)
    try { s.stop() } catch (e) { console.log(`[${n}] stop: ${e?.name || 'Error'}`) }
    console.log(`[${n}] stopped ${why}`)
  }
  const guard = setInterval(() => {
    if (!bots.size || alive()) return
    console.log(`The main server is quiet: ${bots.size} bots stop here`)
    for (const n of [...bots.keys()]) stop(n, '(no lease)')
  }, 1000)

  const snap = (s) => {
    const o = {}
    for (const [k, v] of Object.entries(s.settings || {})) if (typeof v === 'boolean') o[k] = v
    o.off = Array.isArray(s.settings?.off) ? s.settings.off : []
    o.mode = s.settings?.mode
    return o
  }
  const look = (s) => ({ status: s.status, code: s.code, pairEnds: s.pairEnds, user: s.sock?.user ? { id: s.sock.user.id, name: s.sock.user.name } : null, up: (() => { try { return s.uptime() } catch { return '' } })(), settings: snap(s) })

  function beat(b) {
    events = events.filter((e) => e.seq > (b.boot === boot ? b.ack || 0 : 0))
    const left = b.boot === boot && Number.isFinite(b.tick) && b.tick <= tick() ? b.tick + lease - tick() : 0
    {
      if (left > 0) { until = Math.max(until, tick() + left); untilWall = Math.max(untilWall, Date.now() + left) }
    }
    // only a message that knows our last answer may change anything (not one from before a restart, or one that was stuck on the way)
    if (left > 0 && alive() && b.want) {
      if (b.global) { global = b.global; setGlobal(global) }
      for (const n of [...bots.keys()]) if (!b.want[n]) stop(n, '(taken back)')
      for (const n of [...over]) if (!b.want[n]) over.delete(n)
      ctx.clear()
      let fresh = 0
      for (const [n, c] of Object.entries(b.want)) {
        if (!okNum(n)) continue
        ctx.set(n, c)
        if (bots.has(n) || over.has(n) || fresh >= 4) continue
        // written before we were told to stop it: that message is out of date
        if (halt.has(n)) { if (b.tick <= halt.get(n)) continue; halt.delete(n) }
        if (!hasLogin(n)) { over.add(n); say({ n, type: 'missing' }); continue }
        fresh++
        try { start(n) } catch (e) { console.log(`[${n}] did not start: ${e?.name || 'Error'}`) }
      }
    }
    const out = {}, dirty = {}
    for (const [n, s] of bots) out[n] = look(s)
    for (const [n, s] of seen) {
      const from = b.got?.[n] ?? 0, names = []
      for (const [f, v] of s.names) if (v > from) names.push(f)
      if (names.length) dirty[n] = { ver: s.ver, names: names.slice(0, 5000) }
    }
    return { boot, tick: tick(), version, bots: out, events, dirty, load: { free: os.freemem(), avail: avail(), total: os.totalmem(), cpu: os.loadavg()[0] / (os.cpus().length || 1), disk: disk() } }
  }
  const avail = () => { try { return +/MemAvailable:\s+(\d+)/.exec(fs.readFileSync('/proc/meminfo', 'utf8'))[1] * 1024 } catch { return os.freemem() } }
  const disk = () => { try { const d = fs.statfsSync(dir); return [d.bavail * d.bsize, d.blocks * d.bsize] } catch { return null } }

  function walk(d, rel = '', out = []) {
    let l = []
    try { l = fs.readdirSync(path.join(d, rel), { withFileTypes: true }) } catch {}
    for (const f of l) {
      const p = rel ? rel + '/' + f.name : f.name
      if (f.isDirectory()) walk(d, p, out)
      else if (f.isFile() && !f.name.endsWith('.tmp')) { try { const s = fs.statSync(path.join(d, p)); out.push([p, s.size, Math.round(s.mtimeMs)]) } catch {} }
    }
    return out
  }
  const inbox = (n) => path.join(dir, '..', 'incoming', String(n))
  const ACT = {
    beat,
    async call({ n, path: p, args }, gone) {
      const s = bots.get(String(n))
      if (!s) throw new Error('not_running')
      const parts = String(p).split('.')
      if (parts.length > 2 || parts.some((x) => !/^[A-Za-z]+$/.test(x) || ['constructor', 'prototype'].includes(x)) || (parts.length === 2 && !['sock.sendMessage'].includes(p) && !['vcall', 'spy'].includes(parts[0]))) throw new Error('bad_call')
      const on = parts.length === 2 ? s[parts[0]] : s, f = on?.[parts[parts.length - 1]]
      if (typeof f !== 'function') throw new Error('not_running')
      if (parts[0] === 'waitChange' || parts[0] === 'waitChat') args = [...args, gone]
      const value = await f.apply(on, args)
      return { value, ...(['set', 'setTexts'].includes(p) ? { settings: snap(s) } : {}) }
    },
    /** The files of a bot, in pieces, before it runs here. */
    put({ n, first, last, files }) {
      if (!okNum(n) || bots.has(n)) throw new Error('running')
      const to = inbox(n)
      if (first) fs.rmSync(to, { recursive: true, force: true })
      for (const [p, at, buf] of files) {
        if (!okPath(p)) throw new Error('bad_path')
        const f = path.join(to, p)
        fs.mkdirSync(path.dirname(f), { recursive: true, mode: 0o700 })
        fs.writeFileSync(f, buf, { mode: 0o600 })
        fs.utimesSync(f, at / 1000, at / 1000)
      }
      if (last) {
        if (!fs.existsSync(path.join(to, 'creds.json'))) throw new Error('no_login')
        unwatch(n); over.delete(n)
        fs.rmSync(home(n), { recursive: true, force: true })
        fs.renameSync(to, home(n))
      }
      return true
    },
    list: ({ n }) => (okNum(n) ? walk(home(n)) : []),
    get({ n, names }) {
      if (!okNum(n)) throw new Error('bad_path')
      const files = [], gone = []
      let size = 0, more = 0
      for (const p of names) {
        if (!okPath(p)) continue
        if (size > 24 * 1048576) { more++; continue }
        const f = path.join(home(n), p)
        try { const st = fs.statSync(f); if (!st.isFile()) continue; const b = fs.readFileSync(f); size += b.length; files.push([p, Math.round(st.mtimeMs), b]) } catch (e) { if (e?.code === 'ENOENT') gone.push(p) }
      }
      return { files, gone, more }
    },
    /** Stops for sure, then waits a moment for what is still being written. */
    async stop({ n }) { halt.set(String(n), tick()); stop(String(n), '(asked)'); ctx.delete(String(n)); await new Promise((r) => setTimeout(r, 2500)); return !bots.has(String(n)) },
    drop({ n }) { if (!okNum(n)) return false; halt.set(String(n), tick()); stop(String(n), '(removed)'); unwatch(n); over.delete(String(n)); fs.rmSync(home(n), { recursive: true, force: true }); fs.rmSync(inbox(n), { recursive: true, force: true }); return true },
    numbers: () => fs.readdirSync(dir).filter(okNum),
  }

  const want = crypto.createHash('sha256').update(String(key)).digest()
  const server = http.createServer((req, res) => {
    const reply = (code, o) => { if (res.destroyed) return; const b = v8.serialize(o); res.writeHead(code, { 'content-type': 'application/octet-stream', 'content-length': b.length }); res.end(b) }
    if (!crypto.timingSafeEqual(want, crypto.createHash('sha256').update(String(req.headers['x-node-key'] || '')).digest())) { req.resume(); return reply(401, { error: 'key' }) }
    const f = Object.hasOwn(ACT, req.url.slice(1)) && ACT[req.url.slice(1)]
    if (!f || req.method !== 'POST') { req.resume(); return reply(404, { error: 'not_found' }) }
    const parts = []
    let size = 0
    req.on('data', (d) => { size += d.length; if (size > MAX) req.destroy(); else parts.push(d) })
    req.on('end', async () => {
      try {
        const cancels = []
        res.once('close', () => { if (!res.writableEnded) for (const c of cancels) try { c() } catch {} })
        reply(200, { ok: true, r: await f(v8.deserialize(Buffer.concat(parts)), (c) => cancels.push(c)) })
      } catch (e) { reply(500, { error: String(e?.message || 'failed').slice(0, 300), code: e?.code, name: e?.name }) }
    })
  })
  server.headersTimeout = 20_000
  server.requestTimeout = 0
  server.keepAliveTimeout = 120_000
  server.listen(port, host)
  return { server, bots, alive, close: () => { clearInterval(guard); for (const n of [...bots.keys()]) stop(n, '(closed)'); for (const n of [...seen.keys()]) unwatch(n); server.closeAllConnections?.(); server.close() }, fcm: (token, data) => say({ type: 'fcm', token, data }) }
}

if (import.meta.url === pathToFileURL(process.argv[1] || '').href) {
  const { requireDataKey } = await import('./vault.js')
  requireDataKey()
  const { createBot, SESSIONS_DIR } = await import('./bot.js')
  const { setPlanSource } = await import('./plans.js')
  const { setFcmRelay } = await import('./fcm.js')
  const { setSpecialNumbers, setJoinLinks } = await import('./supers.js')
  let last = '', plans = {}
  const w = startWorker({
    createBot, dir: path.resolve(SESSIONS_DIR), key: process.env.NODE_KEY, port: +process.env.PORT || 8790,
    version: (() => { try { return fs.readFileSync('.commit', 'utf8').trim() } catch { return '' } })(),
    setGlobal: (g) => {
      plans = g.plans || {}
      const t = JSON.stringify([g.special, g.joins])
      if (t === last) return
      last = t
      setSpecialNumbers(g.special || []); setJoinLinks((g.joins || []).map((c) => 'https://chat.whatsapp.com/' + c))
    },
  })
  setPlanSource((n) => {
    const p = plans[n]
    // no word from the main server about it, or its time ran out since the last word: locked, never open by itself
    return p && !(p.until > 0 && p.until <= Date.now()) ? p : { type: 'basic', until: 0, active: true, locked: true, tier: null }
  })
  setFcmRelay((token, data) => { w.fcm(token, data); return true })
  process.on('unhandledRejection', (e) => console.error('Unhandled rejection:', e?.name || 'Error'))
  console.log('Extra server: ready')
}
