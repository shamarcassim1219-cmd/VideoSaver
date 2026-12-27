// =====================================================================
//  Extra servers (Shamar > Server > Extra servers). This server keeps the app, accounts, payments and chats of the app; the WhatsApp
//  bots run on the extra servers (worker.js). When none is there, everything runs here as before.
//    give()  a bot goes to an extra server: stopped here, its files copied, started there
//    take()  it comes back in order: stopped there for sure, last files copied, started here
//    lost()  the extra server is dead: after TAKE_MS (longer than its lease, so it has stopped by itself) the bots start here from
//            the copy that is kept up to date all the time
//  `at` (which number lives where) is written down before anything starts, so a restart in the middle never runs a number twice.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import http from 'node:http'
import crypto from 'node:crypto'
import v8 from 'node:v8'
import { LEASE_MS } from './worker.js'

const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
const okNum = (n) => /^\d{5,20}$/.test(String(n))
const okPath = (p) => typeof p === 'string' && p.length < 400 && !p.includes('\0') && !path.isAbsolute(p) && !p.split(/[\\/]/).includes('..')
const LATER = new Set(['then', 'catch', 'finally', 'toJSON', 'kind', 'constructor', 'inspect', 'length'])

export function createNodes(o) {
  // o: dataDir, sessionsDir, sessions(Map), startHere(n), isLinked(n), ctxOf(n), planOf(n), global(), onStatus(n, status), onFcm(token, data), onGone(n), mayMove(n, s)
  const T = { beat: 4000, lease: LEASE_MS, take: LEASE_MS + 20_000, settle: 180_000, move: 2000, quiet: 60_000, balance: 5000, first: 150_000, ...o.times }
  const file = path.join(o.dataDir, 'nodes.json')
  let db = { nodes: [], at: {}, trash: {} }
  try { db = { ...db, ...JSON.parse(fs.readFileSync(file, 'utf8')) } } catch (e) { if (e?.code !== 'ENOENT') { console.error('FATAL: nodes.json cannot be read: which bots run on an extra server is not known.'); process.exit(1) } }
  const save = () => { fs.writeFileSync(file + '.tmp', JSON.stringify(db), { mode: 0o600 }); fs.renameSync(file + '.tmp', file) }
  const live = new Map()    // node id -> what we know of it now
  const busy = new Set()    // numbers that are on their way
  const far = new Map()     // n -> its stand-in in `sessions`
  const since = new Map()   // n -> connected here since
  const agent = new http.Agent({ keepAlive: true, maxSockets: 256, timeout: 60_000 })
  const L = (id) => { let l = live.get(id); if (!l) live.set(id, l = { okAt: Date.now(), okTick: performance.now(), up: 0, tick: null, boot: '', ack: 0, got: {}, bots: {}, load: null, error: '' }); return l }
  const node = (id) => db.nodes.find((x) => x.id === id)
  let closed = false

  /** One question to an extra server. stop: gets a function that breaks it off. */
  function ask(nd, what, body, { ms = 120_000, stop = null } = {}) {
    return new Promise((resolve, reject) => {
      const data = v8.serialize(body)
      let ended = false
      const done = (f, v) => { if (ended) return; ended = true; clearTimeout(t); f(v) }
      const r = http.request({ host: '127.0.0.1', port: nd.port, path: '/' + what, method: 'POST', agent, headers: { 'x-node-key': nd.key, 'content-length': data.length } }, (res) => {
        const parts = []
        res.on('data', (d) => parts.push(d))
        res.on('error', () => done(reject, new Error('not_running')))
        res.on('end', () => {
          let j; try { j = v8.deserialize(Buffer.concat(parts)) } catch { return done(reject, new Error('not_running')) }
          if (j.ok) return done(resolve, j.r)
          done(reject, Object.assign(new Error(j.error || 'failed'), j.code ? { code: j.code } : {}, { there: true }))
        })
      })
      const t = setTimeout(() => { done(reject, new Error('not_running')); r.destroy() }, ms)
      r.on('error', () => done(reject, new Error('not_running')))
      stop?.(() => { done(resolve, false); r.destroy() })
      r.end(data)
    })
  }

  /** Stands in `sessions` for a bot that runs somewhere else: the same names, every answer comes later. */
  function standIn(n, id) {
    const me = { far: id, on: true, status: 'reconnecting', code: null, pairEnds: 0, settings: { off: [] }, up: '', user: null }
    const call = (p) => async (...args) => {
      const nd = node(id)
      if (!nd || !me.on || far.get(n) !== proxy) throw new Error('not_running')
      let stop = null
      if (typeof args[args.length - 1] === 'function') stop = args.pop()
      const one = () => ask(nd, 'call', { n, path: p, args }, { stop, ms: p === 'logout' ? 45_000 : 180_000 })
      let r
      // unlinking must reach WhatsApp also when the bot is just on its way
      if (p === 'logout') for (let i = 0; ; i++) { try { r = await one(); break } catch (e) { if (i >= 6 || e.message !== 'not_running' || !me.on) throw e; await sleep(T.beat) } }
      else r = await one()
      if (r === false) return false
      if (r.settings) me.settings = r.settings
      return r.value
    }
    const sub = (k) => new Proxy({}, { get: (_, p) => (typeof p === 'string' && !LATER.has(p) ? call(k + '.' + p) : undefined) })
    const own = {
      far: id,
      uptime: () => me.up,
      sock: { get user() { return me.user }, sendMessage: call('sock.sendMessage') },
      vcall: sub('vcall'), spy: sub('spy'),
      stop: () => { me.on = false; far.delete(n); const nd = node(id); if (nd) ask(nd, 'stop', { n }, { ms: 15_000 }).catch(() => {}) },   // it also ends with the next beat, or with the lease
    }
    const proxy = new Proxy(me, {
      get: (_, p) => (typeof p !== 'string' ? undefined : p in own ? own[p] : p in me ? me[p] : LATER.has(p) || p === 'endedTold' || p === 'ranAt' ? undefined : call(p)),
      has: () => true,
    })
    far.set(n, proxy)
    return proxy
  }

  // ---------------- for server.js ----------------
  /** A bot that lives on an extra server is started there: its stand-in comes back. null = start it here. */
  function start(n) {
    const id = db.at[n]
    if (!id) return null
    if (!node(id) || !o.isLinked(n)) { forget(n); return null }
    return far.get(n) || standIn(n, id)
  }
  /** The number is unlinked, or gets a new login: nothing of it may stay there. */
  function forget(n) {
    const id = db.at[n]
    since.delete(n)
    if (!id) return
    delete db.at[n]
    if (node(id)) (db.trash[id] ||= []).push(n)
    save()
    far.delete(n)
    sweep(id)
  }
  async function sweep(id) {
    const nd = node(id)
    for (const n of [...(db.trash[id] || [])]) {
      if (!nd) break
      try { if (db.at[n] !== id) await ask(nd, 'drop', { n }, { ms: 20_000 }) } catch { return }
      db.trash[id] = (db.trash[id] || []).filter((x) => x !== n); save()
    }
  }

  // ---------------- copies ----------------
  const home = (n) => path.join(o.sessionsDir, n)
  const put = (n, [p, at, buf]) => {
    if (!okPath(p) || p === 'meta.json') return
    const f = path.join(home(n), p)
    fs.mkdirSync(path.dirname(f), { recursive: true })
    fs.writeFileSync(f + '.tmp', buf, { mode: 0o600 }); fs.utimesSync(f + '.tmp', at / 1000, at / 1000); fs.renameSync(f + '.tmp', f)
  }
  async function pull(nd, n, names) {
    let left = names.filter((p) => okPath(p) && p !== 'meta.json')
    while (left.length) {
      const part = left.slice(0, 400), r = await ask(nd, 'get', { n, names: part })
      if (db.at[n] !== nd.id) return
      for (const f of r.files) put(n, f)
      for (const p of r.gone) if (okPath(p) && p !== 'creds.json') fs.rmSync(path.join(home(n), p), { force: true })
      const have = new Set([...r.files.map((f) => f[0]), ...r.gone])
      const rest = r.more ? part.filter((p) => !have.has(p)) : []
      if (r.more && !have.size) throw new Error('copy')
      left = [...rest, ...left.slice(400)]
      await sleep(0)
    }
  }
  /** Everything that differs. all = photos and videos too (they come only when a bot moves back in order). */
  async function same(nd, n, all) {
    const l = (await ask(nd, 'list', { n })).filter(([p]) => (all || !p.includes('/')) && okPath(p) && p !== 'meta.json')
    if (!l.some(([p]) => p === 'creds.json')) return
    const names = l.filter(([p, size, at]) => { try { const s = fs.statSync(path.join(home(n), p)); return s.size !== size || Math.round(s.mtimeMs) !== at } catch { return true } }).map(([p]) => p)
    await pull(nd, n, names)
    // login keys that are used up there must not stay in the copy
    const has = new Set(l.map(([p]) => p))
    for (const f of fs.readdirSync(home(n), { withFileTypes: true })) if (f.isFile() && f.name !== 'meta.json' && !f.name.endsWith('.tmp') && !has.has(f.name)) fs.rmSync(path.join(home(n), f.name), { force: true })
  }
  function walk(d, rel = '', out = []) {
    for (const f of fs.readdirSync(path.join(d, rel), { withFileTypes: true })) {
      const p = rel ? rel + '/' + f.name : f.name
      if (f.isDirectory()) walk(d, p, out); else if (f.isFile() && !f.name.endsWith('.tmp')) out.push(p)
    }
    return out
  }

  // ---------------- moving ----------------
  async function give(n, nd) {
    if (busy.has(n) || db.at[n] || closed) return false
    const s = o.sessions.get(n)
    if (!s || s.far) return false
    busy.add(n)
    console.log(`[${n}] moves to ${nd.name}`)
    // everybody who asks in the meantime hears "reconnecting", and nobody starts it here
    const st = standIn(n, nd.id)
    try {
      const sent = new Map(), send = (files, first, last) => ask(nd, 'put', { n, files, first, last })
      let first = true
      const all = async (names, last) => {
        let part = [], size = 0
        for (const p of names) {
          const f = path.join(home(n), p)
          let st2, b; try { st2 = fs.statSync(f); if (st2.size > 60 * 1048576 || sent.get(p) === st2.size + ':' + st2.mtimeMs) continue; b = fs.readFileSync(f) } catch { continue }
          if (size && size + b.length > 16 * 1048576) { await send(part, first, false); first = false; part = []; size = 0 }
          part.push([p, Math.round(st2.mtimeMs), b]); size += b.length
          sent.set(p, st2.size + ':' + st2.mtimeMs)
        }
        await send(part, first, last); first = false
      }
      // photos and videos go first, while it still works here: it is away for a few seconds only
      await all(walk(home(n)).filter((p) => p.includes('/')), false)
      if (closed || o.sessions.get(n) !== s || !o.isLinked(n)) throw new Error('changed')
      o.sessions.set(n, st)
      s.stop()
      await sleep(Math.min(3000, T.move * 1.5))   // what is still being written
      if (closed || o.sessions.get(n) !== st || !o.isLinked(n)) throw new Error('changed')
      await all(walk(home(n)), true)
      if (closed || o.sessions.get(n) !== st || !o.isLinked(n)) throw new Error('changed')
      delete L(nd.id).got[n]
      db.at[n] = nd.id; save()   // from here on it is theirs
      since.delete(n)
      return true
    } catch (e) {
      console.log(`[${n}] stays here: ${e?.message || 'Error'}`)
      far.delete(n); since.delete(n)
      if (o.sessions.get(n) === st) { o.sessions.delete(n); if (!closed) o.startHere(n) }
      return false
    } finally { busy.delete(n) }
  }
  /** Back in order. It starts here only when the other one says that it has stopped. */
  async function take(n) {
    const nd = node(db.at[n])
    if (!nd || busy.has(n)) return false
    busy.add(n)
    try {
      await same(nd, n, true)   // most of it while it still works there
      const run = o.sessions.get(n)?.far === nd.id
      if (!await ask(nd, 'stop', { n }, { ms: 20_000 })) return false
      await same(nd, n, true)
      if (db.at[n] !== nd.id) return false
      console.log(`[${n}] comes back from ${nd.name}`)
      delete db.at[n]; (db.trash[nd.id] ||= []).push(n); save()
      far.delete(n)
      if (run && o.sessions.get(n)?.far === nd.id) { o.sessions.delete(n); if (!closed) o.startHere(n) }
      sweep(nd.id)
      return true
    } catch (e) { console.log(`[${n}] could not come back yet: ${e?.message || 'Error'}`); return false } finally { busy.delete(n) }
  }
  function lost(nd) {
    const mine = Object.keys(db.at).filter((n) => db.at[n] === nd.id)
    if (!mine.length) return
    console.log(`${nd.name} does not answer: ${mine.length} bots start here`)
    for (const n of mine) { delete db.at[n]; (db.trash[nd.id] ||= []).push(n); far.delete(n) }
    save()   // first written, then started
    let i = 0
    for (const n of mine) {
      if (o.sessions.get(n)?.far !== nd.id) continue
      o.sessions.delete(n)
      const go = () => { if (!closed && !o.sessions.has(n) && !db.at[n]) o.startHere(n) }
      if (i++ < 5) go(); else setTimeout(go, i * 400)
    }
    o.onLost?.(nd, mine.length)
  }

  // ---------------- the beat ----------------
  async function beat(nd) {
    const l = L(nd.id)
    const want = {}, plans = {}
    for (const [n, id] of Object.entries(db.at)) if (id === nd.id && far.has(n) && o.sessions.get(n) === far.get(n) && !busy.has(n)) { want[n] = o.ctxOf(n); plans[n] = o.planOf(n) }
    const r = await ask(nd, 'beat', { tick: l.tick, boot: l.boot, ack: l.ack, got: l.got, want, global: { ...o.global(), plans } }, { ms: 10_000 })
    const again = r.boot !== l.boot
    if (again) { l.got = {}; l.ack = 0; l.boot = r.boot; l.full = new Set(Object.keys(r.bots)) }
    if (!l.up) { l.up = Date.now(); console.log(`${nd.name} answers`) }
    l.tick = r.tick; l.okAt = Date.now(); l.okTick = performance.now(); l.error = ''; l.load = r.load; l.bots = r.bots; l.version = r.version
    for (const [n, b] of Object.entries(r.bots)) {
      const s = far.get(n)
      if (!s || s.far !== nd.id || db.at[n] !== nd.id) continue
      s.status = b.status; s.code = b.code; s.pairEnds = b.pairEnds; s.user = b.user; s.up = b.up; s.settings = b.settings
    }
    for (const e of r.events) {
      if (e.seq <= l.ack) continue
      l.ack = e.seq
      if (e.type === 'fcm') { o.onFcm(e.token, e.data); continue }
      if (db.at[e.n] !== nd.id) continue   // it is not theirs any more: a new login must not be hurt by an old message
      if (e.type === 'missing') { console.log(`[${e.n}] its files are not there: starts here`); const n = e.n; delete db.at[n]; save(); far.delete(n); if (o.sessions.get(n)?.far) { o.sessions.delete(n); o.startHere(n) } continue }
      const s = far.get(e.n)
      if (s) s.status = e.status
      if (e.status === 'logged_out' || e.status === 'expired') { o.onGone(e.n); forget(e.n) }
      o.onStatus(e.n, e.status)
    }
    l.dirty = r.dirty
    if (again) await beat(nd)   // the first answer gives no lease: this one does
  }
  async function copy(nd) {
    const l = L(nd.id)
    if (l.copying) return
    l.copying = true
    try {
      for (const n of [...(l.full || [])]) { if (db.at[n] === nd.id && !busy.has(n)) await same(nd, n, false); l.full.delete(n) }
      for (const [n, d] of Object.entries(l.dirty || {})) {
        if (db.at[n] !== nd.id || busy.has(n)) continue
        await pull(nd, n, d.names.filter((p) => !p.includes('/')))
        l.got[n] = d.ver
      }
      l.dirty = {}
    } catch { /* again with the next beat */ } finally { l.copying = false }
  }
  async function run(nd) {
    while (!closed && node(nd.id) === nd) {
      const l = L(nd.id)
      try { await beat(nd); copy(nd); if (db.trash[nd.id]?.length) sweep(nd.id) } catch (e) {
        l.error = e?.message || 'Error'
        // both clocks, so a machine that slept does not count wrong
        const quiet = Math.min(Date.now() - l.okAt, performance.now() - l.okTick)
        if (quiet > T.beat * 2.5) { if (l.up) console.log(`${nd.name} is quiet`); l.up = 0 }
        if (quiet > T.take) { l.tick = null; lost(nd) }
      }
      await sleep(T.beat)
    }
  }

  // ---------------- who goes where ----------------
  const count = (id) => Object.values(db.at).filter((x) => x === id).length
  const ready = (nd) => { const l = L(nd.id); return nd.on && l.up && Date.now() - l.up > (l.first ? T.settle : 0) && l.load && l.load.avail > l.load.total * 0.12 && (!l.load.disk || l.load.disk[0] > 2e9) }
  const weight = (nd, more = 0) => (count(nd.id) + more) / Math.max(1, L(nd.id).load?.total / 1e9 || 1)
  async function balance() {
    // switched off, or being removed: its bots come back
    for (const nd of db.nodes) if (!nd.on && L(nd.id).up) for (const n of Object.keys(db.at)) if (db.at[n] === nd.id) { await take(n); await sleep(T.move) }
    const on = db.nodes.filter(ready)
    for (const nd of on) L(nd.id).first = true   // after its first time, a server that was away has to stay up a while before it gets bots
    if (!on.length) return
    const best = () => on.filter(ready).sort((a, b) => weight(a, 1) - weight(b, 1))[0]
    for (const [n, s] of [...o.sessions]) {
      if (closed) return
      if (s.far || !okNum(n)) continue
      if (s.status !== 'connected') { since.delete(n); continue }
      if (!since.has(n)) since.set(n, Date.now())
      if (Date.now() - since.get(n) < T.quiet || !o.mayMove(n, s)) continue
      const nd = best()
      if (!nd) return
      const went = await give(n, nd)
      await sleep(T.move)
      if (went && !nd.proven) {
        // the very first one goes alone: only when WhatsApp takes it there do the others follow
        const end = Date.now() + T.first
        while (Date.now() < end && db.at[n] === nd.id && far.get(n)?.status !== 'connected') await sleep(Math.min(1000, T.beat))
        if (far.get(n)?.status === 'connected') { nd.proven = true; save() }
        else if (db.at[n] === nd.id) {
          console.log(`${nd.name}: the first bot did not connect there, so nothing goes there`)
          nd.on = false; save(); o.onRefused?.(nd)
          return
        } else return
      }
    }
    if (on.length > 1) {   // one is much fuller than another: one bot at a time
      const l = on.filter(ready).sort((a, b) => weight(a) - weight(b)), low = l[0], high = l[l.length - 1]
      if (low && high !== low && weight(high, -1) > weight(low, 1) * 1.15) { const n = Object.keys(db.at).find((x) => db.at[x] === high.id && far.has(x)); if (n) await take(n) }
    }
  }
  ;(async () => { while (!closed) { await sleep(T.balance); try { await balance() } catch (e) { console.log('nodes: ' + (e?.message || 'Error')) } } })()

  // ---------------- Shamar ----------------
  const pub = () => db.nodes.map((nd) => {
    const l = L(nd.id), up = !!l.up
    return { id: nd.id, name: nd.name, ip: nd.ip, on: nd.on, up, quiet: up ? 0 : Date.now() - l.okAt, bots: count(nd.id), refused: !nd.on && !nd.proven, connected: up ? Object.values(l.bots).filter((b) => b.status === 'connected').length : 0,
      ram: l.load && up ? [l.load.total - l.load.avail, l.load.total] : null, disk: l.load?.disk && up ? [l.load.disk[1] - l.load.disk[0], l.load.disk[1]] : null, cpu: up ? l.load?.cpu ?? null : null }
  })
  const status = () => ({ ok: true, nodes: pub(), here: [...o.sessions.values()].filter((s) => !s.far).length, moving: busy.size })
  function add(b) {
    const nd = { id: String(b.id || '').replace(/[^a-z0-9]/g, '').slice(0, 16), name: String(b.name || '').trim().slice(0, 30) || 'Server 2', ip: String(b.ip || ''), port: +b.port, key: String(b.key || ''), on: true, at: Date.now() }
    if (!nd.id || node(nd.id) || !(nd.port > 1024 && nd.port < 65536) || nd.key.length < 32) return { error: 'bad_node' }
    db.nodes.push(nd); save(); run(nd)
    return status()
  }
  function set(b) {
    const nd = node(String(b.id || ''))
    if (!nd) return { error: 'not_found', message: 'This server is gone.' }
    if (typeof b.on === 'boolean') nd.on = b.on
    if (typeof b.name === 'string' && b.name.trim()) nd.name = b.name.trim().slice(0, 30)
    if (b.remove) {
      if (count(nd.id)) return { error: 'has_bots', message: 'Its bots are still coming back. Wait a little.' }
      db.nodes = db.nodes.filter((x) => x !== nd); delete db.trash[nd.id]; live.delete(nd.id)
    }
    save()
    return status()
  }
  for (const nd of db.nodes) run(nd)
  for (const [n, id] of Object.entries(db.at)) if (!node(id)) { delete db.at[n]; save() }
  return { start, forget, status, add, set, where: (n) => (db.at[n] ? node(db.at[n])?.name || '' : ''), isFar: (n) => !!db.at[n], give, take, node, close: () => { closed = true; agent.destroy() }, db: () => db }
}
