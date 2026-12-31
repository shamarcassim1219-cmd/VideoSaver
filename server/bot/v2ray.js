// =====================================================================
//  V2Ray: an ordinary VPN that runs on Shamar's own VPS. A user picks a package, the app makes a config (VLESS / VMess / Trojan)
//  for them, and they connect (through the app's own tunnel, or by copying the config into NetMod). The config belongs to the
//  account, one for each. Free and Pro have a data cap and a number of days; when either runs out the config turns off by itself
//  (the VPS agent is told to drop its UUID), and a new month gives a fresh cap.
//
//  Hidden until Shamar turns it on (admin "on"), and the app only shows the page when the "v2ray" remote flag is on too.
//
//  WHAT IS NOT HERE: the tunnel itself. The bytes come from the VPS (xray) through its agent; this file keeps the accounts,
//  the caps and the configs, and tells the agent whom to add or drop. The agent's address and key live in Shamar > Server > Keys,
//  never in the code.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'

const FILE = process.env.V2RAY_FILE || './v2ray.json'
const DAY = 24 * 60 * 60 * 1000
const GB = 1024 * 1024 * 1024
const PROTOCOLS = ['vless', 'vmess', 'trojan']
// the packages a user may pick; "normal" = everything goes through the VPN, the others keep that app on its own package
export const V2RAY_PACKAGES = ['normal', 'zoom', 'youtube', 'whatsapp', 'facebook', 'games']
const SIMS = ['dialog', 'mobitel', 'hutch', 'airtel', 'other']

const fresh = () => ({
  on: false, // Shamar's master switch; off = the service gives nothing, the page says "coming soon"
  server: '', // the address users connect to, e.g. vpn.example.com (set by Shamar)
  port: 443, // the port on the server
  path: '/', // the ws path on the server
  // each package and the domains that stay on the user's own package (kept out of the VPN, so that package is billed as itself);
  // "normal" has none, so everything goes through the VPN. Shamar edits these.
  pkgs: {
    normal: { name: 'Normal', hosts: [] },
    zoom: { name: 'Zoom', hosts: ['zoom.us', 'zoomgov.com'] },
    youtube: { name: 'YouTube', hosts: ['youtube.com', 'googlevideo.com', 'ytimg.com', 'youtu.be'] },
    whatsapp: { name: 'WhatsApp', hosts: ['whatsapp.net', 'whatsapp.com'] },
    facebook: { name: 'Facebook', hosts: ['facebook.com', 'fbcdn.net', 'fb.com'] },
    games: { name: 'Games', hosts: [] },
  },
  // the protocol for each SIM; Shamar can change one when a network blocks another
  sims: Object.fromEntries(SIMS.map((s) => [s, 'vless'])),
  free: { gb: 20, days: 14 },
  pro: { gb: 100, days: 30 },
  stopTorrents: true,
  users: {}, // acc -> { uuid, package, sim, name, pro, startedAt, endsAt, usedBytes, cap, off, offWhy }
})

let db = fresh()
try { db = { ...fresh(), ...JSON.parse(fs.readFileSync(FILE, 'utf8')) } } catch {}
const save = () => {
  fs.mkdirSync(path.dirname(path.resolve(FILE)), { recursive: true })
  fs.writeFileSync(FILE + '.tmp', JSON.stringify(db))
  fs.renameSync(FILE + '.tmp', FILE)
}

const isAcc = (d) => String(d || '').startsWith('acc-')
const clean = (s, n) => String(s || '').replace(/[\u0000-\u001f]/g, ' ').trim().slice(0, n)
const simOf = (s) => (SIMS.includes(String(s)) ? String(s) : 'other')
const uuid = () => crypto.randomUUID()

/** The cap and length for this account, by whether it has Pro now. */
const planFor = (pro) => (pro ? db.pro : db.free)

/** Is the account's config finished (data gone, or the days are over)? Marks it off and remembers why. Returns the user. */
function settle(u, t = Date.now()) {
  if (!u || u.off) return u
  if (u.usedBytes >= u.cap) { u.off = true; u.offWhy = 'data' }
  else if (t >= u.endsAt) { u.off = true; u.offWhy = 'time' }
  return u
}

/** The config link a user copies into NetMod (or that the app's own tunnel uses). */
function link(u) {
  const { server, path: p, port } = db, name = encodeURIComponent(u.name || 'Zonara'), host = server
  const proto = db.sims[u.sim] || 'vless'
  if (!server) return ''
  if (proto === 'vmess') {
    const j = { v: '2', ps: u.name || 'Zonara', add: host, port: String(port), id: u.uuid, aid: '0', scy: 'auto', net: 'ws', type: 'none', host, path: p, tls: 'tls', sni: host }
    return 'vmess://' + Buffer.from(JSON.stringify(j)).toString('base64')
  }
  if (proto === 'trojan') {
    return `trojan://${u.uuid}@${host}:${port}?security=tls&type=ws&host=${host}&path=${encodeURIComponent(p)}&sni=${host}#${name}`
  }
  return `vless://${u.uuid}@${host}:${port}?encryption=none&security=tls&type=ws&host=${host}&path=${encodeURIComponent(p)}&sni=${host}#${name}`
}

/** What the app shows the user now. Never the UUIDs or usage of anyone else. */
export function v2rayStatus(acc, pro = false, t = Date.now()) {
  if (!isAcc(acc)) return { ok: true, on: false }
  if (!db.on || !db.server) return { ok: true, on: false, packages: V2RAY_PACKAGES }
  const u = settle(db.users[acc], t)
  const plan = planFor(pro)
  if (u && (!u.off || u.offWhy)) {
    // keep an off config visible so the user sees "used up / renews on ..."; a new month gives a fresh one (see v2rayMake)
    return {
      ok: true, on: true, packages: V2RAY_PACKAGES,
      config: u.off ? null : link(u), protocol: db.sims[u.sim] || 'vless',
      name: u.name, package: u.package, sim: u.sim, exclude: (db.pkgs[u.package] || {}).hosts || [],
      usedBytes: u.usedBytes, cap: u.cap, endsAt: u.endsAt, off: !!u.off, offWhy: u.offWhy || '',
      pro, free: db.free, proPlan: db.pro, now: t,
    }
  }
  return { ok: true, on: true, packages: V2RAY_PACKAGES, config: null, pro, free: db.free, proPlan: db.pro, now: t }
}

/** Make (or renew) the account's config. The app sends the chosen package and the SIM it detected. */
export function v2rayMake(acc, body, pro = false, t = Date.now()) {
  if (!isAcc(acc)) return { error: 'need_login', message: 'Log in first.' }
  if (!db.on || !db.server) return { error: 'off', message: 'This is not ready yet.' }
  const pkg = V2RAY_PACKAGES.includes(String(body.package)) ? String(body.package) : 'normal'
  const sim = simOf(body.sim)
  const name = clean(body.name, 40) || 'Zonara'
  const plan = planFor(pro)
  const old = settle(db.users[acc], t)
  // a config that is still good is not remade (only its package / name / SIM change); a used-up or expired one starts a new period
  if (old && !old.off) {
    old.package = pkg; old.sim = sim; old.name = name
    save()
    return { ok: true, had: true, ...v2rayStatus(acc, pro, t) }
  }
  // a fresh period only when the last one has truly ended (data gone, or the days over) — or the very first time
  const u = {
    uuid: old?.uuid || uuid(), // the same UUID is kept, so a renew needs no change in NetMod
    package: pkg, sim, name, pro,
    startedAt: t, endsAt: t + plan.days * DAY, usedBytes: 0, cap: plan.gb * GB,
    off: false, offWhy: '',
  }
  db.users[acc] = u
  save()
  return { ok: true, ...v2rayStatus(acc, pro, t) }
}

/** The VPS agent reports how many bytes an account used (added to what it had). Turns the config off when it runs over. */
export function v2rayReport(acc, bytes, t = Date.now()) {
  const u = db.users[acc]
  if (!u) return { ok: true }
  u.usedBytes = Math.max(u.usedBytes, Math.floor(+bytes) || 0)
  const was = u.off
  settle(u, t)
  save()
  return { ok: true, off: !!u.off, changed: u.off !== was }
}

/** The UUIDs the VPS should let through right now (not off). The agent drops the rest. */
export function v2rayLive(t = Date.now()) {
  const out = []
  for (const [acc, u] of Object.entries(db.users)) {
    settle(u, t)
    if (!u.off) out.push({ uuid: u.uuid, cap: u.cap, used: u.usedBytes, sim: u.sim })
  }
  return out
}

/** Shamar's page. No body = read; otherwise change the settings, or act on one user. */
export function v2rayAdmin(body, t = Date.now()) {
  if (body) {
    if (body.remove && db.users[body.remove]) { delete db.users[body.remove]; save() }
    else if (body.user && db.users[body.user]) {
      const u = db.users[body.user]
      if (body.act === 'off') { u.off = true; u.offWhy = 'admin' }
      else if (body.act === 'on') { u.off = false; u.offWhy = ''; if (t >= u.endsAt) u.endsAt = t + planFor(u.pro).days * DAY; if (u.usedBytes >= u.cap) u.usedBytes = 0 }
      else if (body.act === 'addData') u.cap += Math.max(0, Math.floor(+body.gb) || 0) * GB
      else if (body.act === 'addDays') { u.endsAt += Math.max(0, Math.floor(+body.days) || 0) * DAY; if (u.off && u.offWhy === 'time') { u.off = false; u.offWhy = '' } }
      else if (body.act === 'reset') { u.usedBytes = 0; u.startedAt = t; u.endsAt = t + planFor(u.pro).days * DAY; u.off = false; u.offWhy = '' }
      save()
    } else if ('settings' in body || 'on' in body) {
      const s = body.settings || body
      if ('on' in s) db.on = s.on === true
      if (typeof s.server === 'string') db.server = clean(s.server, 120).toLowerCase().replace(/^https?:\/\//, '').replace(/\/.*$/, '')
      if (typeof s.path === 'string') db.path = '/' + clean(s.path, 60).replace(/^\/+/, '')
      if (s.port != null) { const n = Math.floor(+s.port); if (n >= 1 && n <= 65535) db.port = n }
      if (s.pkgs && typeof s.pkgs === 'object') for (const k of V2RAY_PACKAGES) if (s.pkgs[k]) {
        const pk = db.pkgs[k] || { name: k, hosts: [] }
        if (typeof s.pkgs[k].name === 'string') pk.name = clean(s.pkgs[k].name, 30) || k
        if (Array.isArray(s.pkgs[k].hosts)) pk.hosts = [...new Set(s.pkgs[k].hosts.map((h) => clean(h, 80).toLowerCase().replace(/^https?:\/\//, '').replace(/\/.*$/, '')).filter(Boolean))].slice(0, 40)
        db.pkgs[k] = pk
      }
      if (s.sims && typeof s.sims === 'object') for (const k of SIMS) if (PROTOCOLS.includes(s.sims[k])) db.sims[k] = s.sims[k]
      if (s.free) { db.free = { gb: lim(s.free.gb, db.free.gb, 1, 10000), days: lim(s.free.days, db.free.days, 1, 365) } }
      if (s.pro) { db.pro = { gb: lim(s.pro.gb, db.pro.gb, 1, 100000), days: lim(s.pro.days, db.pro.days, 1, 365) } }
      if ('stopTorrents' in s) db.stopTorrents = s.stopTorrents !== false
      save()
    }
  }
  // the list with usage, newest first
  const users = Object.entries(db.users).map(([acc, u]) => {
    settle(u, t)
    return { acc, name: u.name, package: u.package, sim: u.sim, pro: u.pro, usedBytes: u.usedBytes, cap: u.cap, startedAt: u.startedAt, endsAt: u.endsAt, off: !!u.off, offWhy: u.offWhy || '' }
  }).sort((a, b) => b.startedAt - a.startedAt)
  const online = users.filter((u) => !u.off).length
  const month = users.reduce((n, u) => n + u.usedBytes, 0)
  return { ok: true, now: t, on: db.on, server: db.server, port: db.port, path: db.path, sims: db.sims, pkgs: db.pkgs, free: db.free, pro: db.pro, stopTorrents: db.stopTorrents, online, users: users.length, monthBytes: month, list: users.slice(0, 1000) }
}
const lim = (v, old, lo, hi) => { const n = Math.floor(+v); return n >= lo && n <= hi ? n : old }

// for the test only: start from nothing
export function _reset() { db = fresh() }
