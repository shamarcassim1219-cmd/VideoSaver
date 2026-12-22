// Who runs a bot right now: the user's phone (normal) or the VPS (takes over when the phone stops).
// One "lease" per bot. The phone claims it and sends a heartbeat; while the lease is fresh the VPS keeps that bot OFF.
// When the heartbeat stops for LEASE_MS the lease expires and the VPS starts the bot itself.
// Every claim gets a new, bigger fencing token: anything sent with an old token is refused, so a late
// phone and the VPS can never both act as the bot.
import fs from 'node:fs'
import path from 'node:path'

const num = (v, d) => { const n = Number(v); return Number.isFinite(n) && n > 0 ? n : d }
export const LEASE_MS = num(process.env.LEASE_MS, 30_000)      // no heartbeat for this long -> the VPS takes over
export const BEAT_MS = num(process.env.BEAT_MS, 10_000)        // the phone sends a heartbeat this often
export const SELF_STOP_MS = num(process.env.SELF_STOP_MS, 20_000) // the phone stops itself if the server was unreachable this long (must be < LEASE_MS)

let file = null
const leases = new Map() // key ("wa:<number>") -> { device, token, since, beat }
let lastToken = 0

export function initRunner(dataDir) {
  file = path.join(dataDir, 'runner-leases.json')
  try {
    const saved = JSON.parse(fs.readFileSync(file, 'utf8'))
    lastToken = Number(saved.lastToken) || 0
    // After a server restart every saved lease gets a fresh 30s window, so a phone that is still alive can keep its bot.
    for (const [k, v] of Object.entries(saved.leases || {})) leases.set(k, { ...v, beat: Date.now() })
  } catch {}
}

function save() {
  if (!file) return
  try {
    const out = {}
    for (const [k, v] of leases) out[k] = { device: v.device, token: v.token, since: v.since }
    fs.writeFileSync(file, JSON.stringify({ lastToken, leases: out }), { mode: 0o600 })
  } catch {}
}

const fresh = (l) => !!l && Date.now() - l.beat < LEASE_MS

/** true while a phone holds this bot (the VPS must keep it off) */
export const active = (key) => fresh(leases.get(key))
/** true when this bot has ever been phone-managed (a lease exists, fresh or expired) */
export const managed = (key) => leases.has(key)
export const since = (key) => leases.get(key)?.since || 0
export const keys = () => [...leases.keys()]

/** The phone asks to run this bot. Refused while a different phone holds a fresh lease. */
export function claim(key, device) {
  const cur = leases.get(key)
  if (fresh(cur) && cur.device !== device) return { ok: false, reason: 'other_device' }
  const token = ++lastToken
  leases.set(key, { device, token, since: Date.now(), beat: Date.now() })
  save()
  return { ok: true, token, ttl: LEASE_MS, beatEvery: BEAT_MS, selfStop: SELF_STOP_MS }
}

/** Heartbeat. Refused when the token is old (the VPS or another claim took over): the phone must stop at once. */
export function beat(key, device, token) {
  const cur = leases.get(key)
  if (!cur || cur.device !== device || cur.token !== Number(token)) return { ok: false, reason: 'stale' }
  if (!fresh(cur)) return { ok: false, reason: 'expired' } // the VPS may already be running it: claim again, do not just carry on
  cur.beat = Date.now()
  return { ok: true, ttl: LEASE_MS }
}

/** The phone closes the app normally and gives the bot back. */
export function release(key, device, token) {
  const cur = leases.get(key)
  if (!cur) return true
  if (cur.device !== device || cur.token !== Number(token)) return false
  leases.delete(key)
  save()
  return true
}

/** Admin / unlink: forget the lease. */
export function drop(key) { if (leases.delete(key)) save() }

const fmt = (ms) => {
  let s = Math.floor(ms / 1000)
  const d = Math.floor(s / 86400); s %= 86400
  const h = Math.floor(s / 3600); s %= 3600
  const m = Math.floor(s / 60); s %= 60
  return `${d ? d + 'd ' : ''}${h}h ${m}m ${s}s`
}
export const uptime = (key) => { const l = leases.get(key); return l ? fmt(Date.now() - l.since) : '' }
