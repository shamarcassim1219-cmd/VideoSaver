// =====================================================================
//  Zanebot: Freefire box. Guild Glory + Like + Level Up, sold from the app and delivered by a RESELLER API
//  (https://www.ffglory.pro/client for Guild Glory). The user pays from the wallet, the order goes to the reseller API at once,
//  and when it is done the app plays the "Congratulations" animation. A failed order gives the money back by itself.
//
//  Nothing about the reseller API is hard-coded: the base address, the key, the endpoint paths and the request/response
//  field names are all set from the admin app (Shamar) with POST /admin/ff/cfg, so when the Like / Level Up API docs arrive
//  they are filled in there, no new build needed.
//  Data: <data dir>/freefire.json
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { walletOf, walletSpend, walletRefund, WALLET_CURRENCY } from './plans.js'
import { lookupPlayer, lookupGuild, initGuilds } from './ffinfo.js'

let C = null
const now = () => Date.now()
const id8 = () => crypto.randomBytes(6).toString('hex')
const money = (x) => Math.round((+x || 0) * 100) / 100

const SERVICES = ['guild', 'like', 'level']
const TITLES = { guild: 'Guild Glory', like: 'Like Bot', level: 'Level Up Bot' }
const UNIT = { guild: 'Bots', like: 'Likes', level: 'Levels' }
const ASKS = { guild: 'Guild ID', like: 'Player UID', level: 'Player UID' }
const BOTS_PER_GROUP = 4 // ffglory.pro: 1 credit = 1 group = 4 bots farming a clan's glory, no fixed amount

const MAX_LEVEL = 100
const MAX_DAYS = 30
const DAY = 86_400_000
const multi = (o) => (o.days || 1) > 1
// What the customer reads. The reseller's own words are kept in o.message and only shown to the admin.
const FAIL_TEXT = 'This order could not be completed.'

/** One service. `qty` of each package is the number sent to the reseller; `price` is what the user pays (0 = hidden from users). */
const svc = (key, packs) => ({
  on: false,                       // the admin turns a service on once the API of it is filled in
  title: TITLES[key], unit: UNIT[key], ask: ASKS[key],
  path: '', method: 'POST',        // reseller endpoint, relative to base (or a full https:// address)
  body: '{"uid":"{uid}","amount":{qty},"ref":"{order}"}', // template: {uid} {qty} {order} {service}
  okPath: '', okValue: '',         // optional: the order counts as accepted only when this response field equals okValue
  idPath: 'id',                    // field of the response that holds the reseller's order id
  statusPath: '', statusMethod: 'GET', // optional: status endpoint, {remote} is replaced; empty = the order is done once accepted
  statusField: 'status', doneValues: 'completed,done,success,finished', failValues: 'failed,error,cancelled,canceled,refunded,rejected',
  msgPath: 'message',              // field with the reseller's error text
  etaDays: 0,                      // shown to the user as "delivered within N days" before they buy (0 = not shown)
  dailyCap: key === 'like' ? 200 : 0, // most-per-UID the service allows per reset-day (0 = no limit). Like Bot defaults to the usual 200/day.
  resetHourUtc: key === 'like' ? 5.5 : 0, // the reseller's own daily reset clock time in UTC (5.5 = 5:30 UTC = 11:00 Colombo). The day
                                          // "resets" at this clock time, not 24h after each order, so it lines up with the reseller's own cutoff.
  onceOnly: key === 'level',       // once one order for a UID is delivered, that UID cannot order this service again
  levelVerify: key === 'level',    // confirm the real level went up with the check API instead of trusting the script's own status
  check: {                         // optional "look up this UID before paying" step, filled in once the reseller's profile-check API is set up
    on: false, path: '', method: 'GET',          // {uid} and {region} in path/body are replaced the same way as the order call
    body: '{"uid":"{uid}"}',
    region: '',                    // some lookup APIs need a fixed region code (e.g. ind) alongside the uid
    nameField: 'name', levelField: '', extraField: '', msgPath: 'message',
  },
  packs: packs.map((qty) => ({ id: id8(), qty, price: 0 }))
})

let db = {
  cfg: { base: '', key: '', authHeader: 'x-api-key', authScheme: '' },
  services: { guild: svc('guild', [4, 20, 40, 100, 400]), like: svc('like', [100, 500, 1000]), level: svc('level', [10, 30, 50, 70]) },
  freeDevices: [],                 // phones that order without paying (the owner's phone)
  orders: [],
  rate: 335,                       // how many LKR make 1 USDT, changed by the admin (335 = about the market price in December 2026)
  wallets: {}                      // Freefire's own wallet per phone, kept in USDT: { bal, log[] }
}

// ---------------- the Mini Wallet (USDT) ----------------
const u4 = (n) => Math.round((+n || 0) * 10000) / 10000
const toUsdt = (lkr) => (db.rate > 0 ? u4(lkr / db.rate) : 0)
const ffBal = (dev) => db.wallets[dev]?.bal || 0
/** Adds (or takes, when negative) USDT. ref makes a refund happen only once. */
function ffMove(dev, usdt, title, ref = '', by = '') {
  const w = (db.wallets[dev] ||= { bal: 0, log: [] })
  if (ref && w.log.some((e) => e.ref === ref)) return { ok: true, again: true }
  if (u4(w.bal + usdt) < 0) return { error: 'low_balance', message: 'Not enough money in your Mini Wallet.' }
  w.bal = u4(w.bal + usdt)
  w.log.push({ at: now(), title, amount: u4(usdt), bal: w.bal, ref, ...(by ? { by } : {}) })
  if (w.log.length > 300) w.log.splice(0, w.log.length - 300)
  saveDb()
  return { ok: true }
}
/** Money of an order goes back where it came from: the Mini Wallet, or the main wallet for older orders. */
function giveBack(o, share, title, ref) {
  if (o.paidUsdt > 0) return ffMove(o.device, u4(o.paidUsdt * share), title, ref)
  return walletRefund(o.device, money(o.paid * share), title, ref)
}

const byUid = (service, uid) => db.orders.filter((o) => o.service === service && o.uid === uid)

const file = () => path.join(C.dataDir, 'freefire.json')
function loadDb() {
  try {
    const j = JSON.parse(fs.readFileSync(file(), 'utf8'))
    db = { ...db, ...j, cfg: { ...db.cfg, ...(j.cfg || {}) }, services: { ...db.services, ...(j.services || {}) } }
    for (const k of SERVICES) db.services[k] = { ...svc(k, []), ...db.services[k], check: { ...svc(k, []).check, ...(db.services[k].check || {}) } }
    if (!(db.rate > 0)) db.rate = 335   // saved before a rate was set: transfers must not stay closed
  } catch { /* first run */ }
}
function saveDb() {
  fs.mkdirSync(C.dataDir, { recursive: true })
  fs.writeFileSync(file() + '.tmp', JSON.stringify(db))
  fs.renameSync(file() + '.tmp', file())
}

export function initFreefire(ctx) {
  C = ctx
  initGuilds(C.dataDir)
  loadDb()
  // orders that were still being sent when the server stopped are checked again, or given back
  setTimeout(() => { for (const o of db.orders) if (o.status === 'processing') settle(o).catch(() => {}) }, 4000).unref?.()
  setInterval(() => { for (const o of db.orders) if (o.status === 'processing' && now() - o.created > 4000) settle(o).catch(() => {}) }, 30_000).unref?.()
}

// ---------------- the reseller API ----------------
const get = (obj, p) => String(p || '').split('.').filter(Boolean).reduce((a, k) => (a == null ? undefined : a[k]), obj)
const fill = (t, vars) => String(t).replace(/\{(\w+)\}/g, (_, k) => (vars[k] == null ? '' : String(vars[k])))
const list = (t) => String(t || '').split(',').map((x) => x.trim().toLowerCase()).filter(Boolean)
const configured = (s) => !!(db.cfg.base && db.cfg.key && s.path)

function target(p) {
  const u = /^https:\/\//i.test(p) ? p : db.cfg.base.replace(/\/+$/, '') + '/' + String(p).replace(/^\/+/, '')
  return /^https:\/\//i.test(u) ? u : ''
}

async function callApi(s, method, p, bodyText) {
  const url = target(p)
  if (!url) return { ok: false, message: 'The reseller address is not set.' }
  const headers = { Accept: 'application/json' }
  if (db.cfg.authHeader) headers[db.cfg.authHeader] = (db.cfg.authScheme ? db.cfg.authScheme + ' ' : '') + db.cfg.key
  const init = { method, headers, signal: AbortSignal.timeout(25_000) }
  if (method !== 'GET' && bodyText) { headers['Content-Type'] = 'application/json'; init.body = bodyText }
  let r, text
  try { r = await fetch(url, init); text = await r.text() } catch { return { ok: false, net: true, message: 'The reseller did not answer.' } }
  let j = {}
  try { j = JSON.parse(text) } catch { /* not json */ }
  return { ok: r.ok, http: r.status, json: j, message: String(get(j, s.msgPath) || '').slice(0, 160) }
}

/** Sends the order to the reseller. Returns { accepted, remoteId, message, retry } */
async function sendOrder(o) {
  const s = db.services[o.service]
  const body = fill(s.body, { uid: String(o.uid).replace(/"/g, ''), qty: o.qty, order: o.daysDone ? `${o.id}-d${o.daysDone + 1}` : o.id, service: o.service })
  const r = await callApi(s, (s.method || 'POST').toUpperCase(), s.path, body)
  if (r.net) return { accepted: false, retry: true, message: r.message }
  let ok = r.ok
  if (ok && s.okPath) ok = String(get(r.json, s.okPath)).toLowerCase() === String(s.okValue).toLowerCase()
  if (!ok) return { accepted: false, message: r.message || `The reseller refused the order (${r.http}).` }
  return { accepted: true, remoteId: String(get(r.json, s.idPath) || ''), json: r.json }
}

/** Calls the profile-check API for a service (if set up) and returns { found, name, level, extra, message } or null if not configured. */
async function checkProfile(s, uid, region) {
  if (!s.check?.on || !s.check.path) return null
  const vars = { uid, region: region ?? (s.check.region || '') }
  const bodyText = (s.check.method || 'GET').toUpperCase() === 'GET' ? '' : fill(s.check.body, vars)
  const r = await callApi(s.check, (s.check.method || 'GET').toUpperCase(), fill(s.check.path, vars), bodyText)
  if (!r.ok) return { found: false, message: r.message || 'Could not find that account.' }
  const name = String(get(r.json, s.check.nameField) || '').slice(0, 60)
  const level = s.check.levelField ? Number(get(r.json, s.check.levelField)) : NaN
  const extra = s.check.extraField ? String(get(r.json, s.check.extraField) || '').slice(0, 60) : ''
  return { found: !!name, name, level: Number.isFinite(level) ? level : null, extra }
}

/** Guild Glory: 1 credit launches 1 group of BOTS_PER_GROUP bots, farming a clan continuously - there is no "deliver
 * exactly N glory" call on ffglory.pro's side. So an order here buys a number of bots, in steps of BOTS_PER_GROUP:
 * launch that many groups (one credit each) and the order is delivered the moment they're accepted - we don't track
 * glory afterwards. If credits run out partway, whatever launched is kept and the unstarted part is refunded. */
async function settleGuildGroups(o, s) {
  if (!o.groupsWanted) {
    o.groupsWanted = Math.max(1, Math.round((o.qty || BOTS_PER_GROUP) / BOTS_PER_GROUP))
    o.groupsLaunched = 0
    o.remoteIds = []
  }
  while (o.groupsLaunched < o.groupsWanted) {
    const body = fill(s.body, { uid: String(o.uid).replace(/"/g, ''), qty: o.qty, order: o.id, service: 'guild' })
    const r = await callApi(s, (s.method || 'POST').toUpperCase(), s.path, body)
    if (r.net) {
      o.tries = (o.tries || 0) + 1
      if (o.tries < 3) { saveDb(); return o }
      o.lastGroupError = r.message
      break
    }
    let ok = r.ok
    if (ok && s.okPath) ok = String(get(r.json, s.okPath)).toLowerCase() === String(s.okValue).toLowerCase()
    if (!ok) { o.lastGroupError = r.message || `The reseller refused group ${o.groupsLaunched + 1} (${r.http}).`; break }
    o.groupsLaunched++
    o.remoteIds.push(String(get(r.json, s.idPath) || ''))
    o.tries = 0
    saveDb()
  }
  if (o.groupsLaunched >= o.groupsWanted) return done(o)
  if (o.groupsLaunched === 0) return fail(o, o.lastGroupError || 'The reseller could not start any group.')
  // Partial: keep the groups that did launch, refund the share that didn't.
  const wantedBots = o.groupsWanted * BOTS_PER_GROUP
  const deliveredBots = o.groupsLaunched * BOTS_PER_GROUP
  o.qty = deliveredBots
  o.status = 'done'
  o.finished = now()
  o.partial = true
  o.message = `Only ${deliveredBots} of ${wantedBots} bots could be started (${o.lastGroupError || 'reseller limit reached'}).`
  if (o.paid > 0) {
    const share = (o.groupsWanted - o.groupsLaunched) / o.groupsWanted
    const r = giveBack(o, share, 'Guild Glory partial refund', `ff-${o.id}-p`)
    o.partialRefund = money(o.paid * share)
    o.refunded = !!r.ok
    if (o.refunded) o.message += ' The unstarted part was refunded.'
  }
  saveDb()
  C.tellAdmins?.(`⚠️ Freefire order ${o.id}: ${o.message}`, 'Shamar', 'ff-fail:' + o.id)
  notify(o, 'Partly delivered', partText(o))
  return o
}

/** Looks at the reseller's status of an order that is not done yet. Moves it to done / failed when the reseller says so. */
async function settle(o) {
  if (o.status !== 'processing' || o.busy) return o
  if (o.nextAt > now()) return o   // waiting for the next day of a daily plan
  o.busy = true
  try {
    const s = db.services[o.service]
    if (o.service === 'guild') return await settleGuildGroups(o, s)
    // Only verify by the real level once a profile-check API is actually set up - otherwise this would hang
    // every order forever (nothing to check against), so it falls back to the usual status-endpoint behaviour.
    const verifying = s.levelVerify && s.check?.on && s.check.path
    const timeout = verifying && s.etaDays > 0 ? s.etaDays * 86_400_000 : 6 * 3600_000
    if (!o.sent) {
      const r = await sendOrder(o)
      if (r.retry) { o.tries = (o.tries || 0) + 1; if (o.tries < 3) return o; return fail(o, r.message) }
      if (!r.accepted) return fail(o, r.message)
      o.sent = true
      o.remote = r.remoteId
      o.sentAt = now()
      if (verifying) { saveDb(); return o } // checked below from now on, not the script's own say-so
      if (!s.statusPath) return done(o)
      const st = statusOf(s, r.json)
      if (st === 'done') return done(o)
      if (st === 'failed') return fail(o, 'The reseller could not finish the order.')
      saveDb()
      return o
    }
    if (verifying) {
      // Trust what the account itself reports, not the script's say-so: done only once the level actually rose by the amount bought.
      const chk = await checkProfile(s, o.uid)
      if (chk?.found && chk.level != null) {
        const start = o.startLevel ?? chk.level
        if (chk.level - start >= o.qty || chk.level >= 99) return done(o)
      }
      if (now() - (o.sentAt || o.created) > timeout) return fail(o, 'The level did not go up in time.')
      return o
    }
    if (!s.statusPath || !o.remote) return done(o)
    const r = await callApi(s, (s.statusMethod || 'GET').toUpperCase(), fill(s.statusPath, { remote: o.remote, order: o.id }), '')
    if (r.net || !r.ok) { if (now() - (o.sentAt || o.created) > timeout) return fail(o, 'The order took too long.'); return o }
    const st = statusOf(s, r.json)
    if (st === 'done') return done(o)
    if (st === 'failed') return fail(o, 'The reseller could not finish the order.')
    if (now() - (o.sentAt || o.created) > timeout) return fail(o, 'The order took too long.')
    return o
  } finally { o.busy = false }
}
function statusOf(s, json) {
  const v = String(get(json, s.statusField) ?? '').toLowerCase()
  if (list(s.doneValues).includes(v)) return 'done'
  if (list(s.failValues).includes(v)) return 'failed'
  return 'wait'
}
function notify(o, title, text) {
  if (!o.device) return
  Promise.resolve(C.sendFcmTopic?.(`dev_${o.device}`, { type: 'notice', title, body: text.slice(0, 180), open: 'bots', at: String(now()) })).catch(() => {})
}
/** One day of a daily plan is delivered: wait for the same clock time tomorrow. */
function nextDay(o) {
  o.daysDone = (o.daysDone || 0) + 1
  if (o.daysDone >= o.days) return false
  o.sent = false; o.remote = ''; o.tries = 0; o.dayTries = 0
  o.nextAt = Math.max(o.created + o.daysDone * DAY, now() + 60_000)
  saveDb()
  notify(o, `Day ${o.daysDone} of ${o.days} delivered`, `${o.qty} ${UNIT[o.service]} were sent to ${o.name || o.uid}.`)
  return true
}
function done(o) {
  if (multi(o) && nextDay(o)) return o
  o.status = 'done'; o.finished = now(); o.message = ''
  saveDb()
  notify(o, 'Congratulations! 🎉', `${o.qty} ${UNIT[o.service]} were delivered to ${o.uid}.`)
  return o
}
function fail(o, message) {
  C.tellAdmins?.(`⚠️ Freefire order ${o.id} (${TITLES[o.service]}): ${message || 'failed'}${/\b402\b|credit|balance/i.test(message || '') ? ' - the reseller account looks empty, add credits.' : ''}`, 'Shamar', 'ff-fail:' + o.id)
  if (multi(o) && o.daysDone > 0) {
    // some days are delivered already: try this day again (only when it was never accepted), then pay back the days that are left
    o.dayTries = (o.dayTries || 0) + 1
    if (!o.sent && o.dayTries < 4) { o.tries = 0; o.nextAt = now() + 3600_000; saveDb(); return o }
    const share = (o.days - o.daysDone) / o.days
    if (o.paid > 0) {
      const r = giveBack(o, share, `${TITLES[o.service]} refund`, `ff-${o.id}-p`)
      o.refunded = !!r.ok
      if (r.ok) { o.paid = money(o.paid * (1 - share)); o.paidUsdt = u4(o.paidUsdt * (1 - share)) }
    }
    o.status = 'done'; o.finished = now(); o.nextAt = 0; o.partial = true
    o.message = message || ''
    saveDb()
    notify(o, 'Partly delivered', partText(o))
    return o
  }
  o.status = 'failed'; o.finished = now(); o.message = message || 'The order could not be completed.'
  if (o.paid > 0) {
    const r = giveBack(o, 1, `${TITLES[o.service]} refund`, `ff-${o.id}`)
    o.refunded = !!r.ok
  }
  saveDb()
  notify(o, 'Order not completed', `${TITLES[o.service]}: ${FAIL_TEXT}${o.refunded ? ' Your money is back in the wallet.' : ''}`)
  return o
}

// ---------------- shapes sent to the app ----------------
const partText = (o) => (multi(o) ? `${o.daysDone} of ${o.days} days were delivered.` : 'Only a part of the order was delivered.') + (o.refunded ? ' The rest was refunded.' : '')
const pubMessage = (o) => (o.status === 'failed' ? FAIL_TEXT : o.status === 'done' && (o.partial || o.message) ? partText(o) : '')
const pubOrder = (o, admin = false) => ({
  id: o.id, service: o.service, title: TITLES[o.service], unit: UNIT[o.service], uid: o.uid, qty: o.qty, price: o.paid, usdt: o.paidUsdt || 0, free: !!o.free,
  status: o.status, sent: !!o.sent, message: admin ? o.message || '' : pubMessage(o), refunded: !!o.refunded, created: o.created, finished: o.finished || 0,
  name: o.name || '', startLevel: o.startLevel ?? null, startLikes: o.startLikes ?? null,
  days: o.days || 1, daysDone: multi(o) ? o.daysDone || 0 : undefined, nextAt: o.status === 'processing' ? o.nextAt || 0 : 0,
  groupsLaunched: o.service === 'guild' ? (o.groupsLaunched ?? null) : undefined
})
function pubServices(forDevice) {
  const free = db.freeDevices.includes(forDevice)
  return SERVICES.map((k) => {
    const s = db.services[k]
    const packs = s.packs.filter((p) => p.qty > 0 && (p.price > 0 || free)).sort((a, b) => a.qty - b.qty).map((p) => ({ id: p.id, qty: p.qty, price: free ? 0 : p.price, usdt: free ? 0 : toUsdt(p.price) }))
    return { key: k, title: s.title, unit: s.unit, ask: s.ask, available: !!(s.on && configured(s) && packs.length), packs, etaDays: s.etaDays || 0, maxDays: k === 'like' ? MAX_DAYS : 1, canCheck: !!(s.check?.on && db.cfg.base && db.cfg.key && s.check.path) }
  })
}

// ---------------- player lookup by UID (read only) ----------------
// The lookup itself (and its settings) is in ffinfo.js.
const REGIONS = ['SG', 'IND', 'BD', 'PK', 'ID', 'TH', 'VN', 'TW', 'ME', 'BR', 'US', 'RU', 'CIS']
const infoHits = new Map()

function tooMany(key, max, ms) {
  const t = now(), hits = (infoHits.get(key) || []).filter((x) => t - x < ms)
  if (hits.length >= max) return true
  hits.push(t)
  if (infoHits.size > 2000) infoHits.clear()
  infoHits.set(key, hits)
  return false
}

// A confirmed lookup: the app shows the card, the person presses Continue, and the order then carries this ticket.
const tickets = new Map()
function newTicket(t) {
  for (const [k, v] of tickets) if (now() - v.at > 30 * 60_000) tickets.delete(k)
  const id = crypto.randomBytes(12).toString('hex')
  tickets.set(id, { ...t, at: now() })
  return id
}

// ---------------- app routes (/api/ff/...) ----------------
export async function ffApp(req, res, url, body) {
  const p = url.pathname
  const send = C.send
  const dev = String(body.device || '').slice(0, 80)
  if (dev.length < 8) return send(res, 400, { error: 'no_device', message: 'Device missing.' }), true
  const mine = () => db.orders.filter((o) => o.device === dev).sort((a, b) => b.created - a.created)

  if (p === '/api/ff/info') {
    return send(res, 200, {
      ok: true, currency: WALLET_CURRENCY, balance: walletOf(dev).balance, free: db.freeDevices.includes(dev),
      rate: db.rate, ffBalance: ffBal(dev), ffLog: (db.wallets[dev]?.log || []).slice(-30).reverse().map(({ at, title, amount, bal }) => ({ at, title, amount, bal })),
      services: pubServices(dev), orders: mine().slice(0, 40).map((o) => pubOrder(o))
    }), true
  }
  // main wallet (LKR) -> Mini Wallet (USDT), one way
  if (p === '/api/ff/transfer' && req.method === 'POST') {
    const lkr = money(body.amount)
    if (!(db.rate > 0)) return send(res, 503, { error: 'off', message: 'The Mini Wallet is being set up. Please try again later.' }), true
    if (!(lkr > 0) || !(toUsdt(lkr) > 0)) return send(res, 400, { error: 'bad_amount', message: 'Enter an amount.' }), true
    const pay = walletSpend(dev, lkr, 'Moved to Mini Wallet', id8(), 'ffmove')
    if (pay.error) return send(res, pay.error === 'low_balance' ? 402 : 400, pay), true
    ffMove(dev, toUsdt(lkr), 'From main wallet')
    return send(res, 200, { ok: true, balance: walletOf(dev).balance, ffBalance: ffBal(dev) }), true
  }
  if (p === '/api/ff/player' && req.method === 'POST') {
    const uid = String(body.uid || '').replace(/\s+/g, '')
    const region = String(body.region || '').toUpperCase()   // empty = any region
    if (!/^\d{5,16}$/.test(uid)) return send(res, 400, { error: 'bad_uid', message: 'Enter a correct Player UID (numbers only).' }), true
    if (region && !REGIONS.includes(region)) return send(res, 400, { error: 'bad_region', message: 'Choose a region.' }), true
    if (tooMany('dev:' + dev, 30, 10 * 60_000) || tooMany('all', 60, 60_000)) return send(res, 429, { error: 'too_many', message: 'Too many searches. Try again in a few minutes.' }), true
    let player
    try { player = await lookupPlayer(uid, region) } catch { return send(res, 502, { error: 'lookup_failed', message: 'Player lookup is not available right now.' }), true }
    if (!player) return send(res, 404, { error: 'not_found', message: 'Player not found. Check the UID and region.' }), true
    return send(res, 200, { ok: true, player }), true
  }
  // step 1 of buying: look the ID up, show it back, and give a ticket for the order. Guild Glory takes the guild ID;
  // when guilds cannot be looked up right now, the card says so and the person checks the ID with their own eyes.
  if (p === '/api/ff/verify' && req.method === 'POST') {
    const key = String(body.service || '')
    if (!SERVICES.includes(key)) return send(res, 400, { error: 'bad_service', message: 'Choose a service.' }), true
    const uid = String(body.uid || '').replace(/\s+/g, '')
    if (!/^\d{5,14}$/.test(uid)) return send(res, 400, { error: 'bad_uid', message: `Enter a correct ${ASKS[key]} (numbers only).` }), true
    if (tooMany('dev:' + dev, 30, 10 * 60_000) || tooMany('all', 60, 60_000)) return send(res, 429, { error: 'too_many', message: 'Too many searches. Try again in a few minutes.' }), true
    try {
      if (key === 'guild') {
        // a guild that is not in our list yet: the UID of one member (optional) tells its name, and the list remembers it
        const member = String(body.member || '').replace(/\s+/g, '')
        if (member) {
          if (!/^\d{5,14}$/.test(member)) return send(res, 400, { error: 'bad_member', message: 'Enter a correct Player UID (numbers only).' }), true
          const m = await lookupPlayer(member, '', true)
          if (!m) return send(res, 404, { error: 'member_not_found', message: 'Player not found. Check the UID.' }), true
          if (m.guildId !== uid) return send(res, 404, { error: 'other_guild', message: 'This player is not in that guild.' }), true
        }
        let guild
        try { guild = await lookupGuild(uid) } catch (e) { console.log('[ff]', e?.message || 'guild lookup failed'); guild = { id: uid, name: '', unchecked: true } }
        if (!guild) return send(res, 404, { error: 'not_found', message: 'Guild not found. Check the Guild ID.' }), true
        return send(res, 200, { ok: true, guild, ticket: newTicket({ key, dev, uid: guild.id, name: guild.name }) }), true
      }
      let player
      try { player = await lookupPlayer(uid, '', key === 'level') } catch (e) {
        // the lookup service is down or limited: do not stop the sale, but say clearly that nothing was checked
        console.log('[ff]', e?.message || 'player lookup failed')
        return send(res, 200, { ok: true, player: { uid, name: '', unchecked: true }, ticket: newTicket({ key, dev, uid, name: '' }) }), true
      }
      if (!player) return send(res, 404, { error: 'not_found', message: 'Player not found. Check the UID.' }), true
      return send(res, 200, { ok: true, player, ticket: newTicket({ key, dev, uid, name: player.name, level: player.level, likes: player.likes }) }), true
    } catch (e) {
      console.log('[ff] lookup failed:', e?.message || 'error')
      return send(res, 502, { error: 'lookup_failed', message: 'The lookup is not available right now. Please try again later.' }), true
    }
  }
  if (p === '/api/ff/check') {
    const key = String(body.service || '')
    const s = db.services[key]
    if (!s) return send(res, 400, { error: 'bad_service', message: 'Choose a service.' }), true
    if (!s.check?.on || !s.check.path) return send(res, 200, { ok: true, checked: false }), true
    const uid = String(body.uid || '').replace(/\s+/g, '')
    if (!/^\d{5,16}$/.test(uid)) return send(res, 400, { error: 'bad_uid', message: `Enter a correct ${s.ask} (numbers only).` }), true
    const r = await checkProfile(s, uid)
    return send(res, 200, { ok: true, checked: true, found: !!r.found, name: r.name || '', level: r.level ?? '', extra: r.extra || '', message: r.message || '', etaDays: s.etaDays || 0 }), true
  }
  if (p === '/api/ff/status') {
    const o = mine().find((x) => x.id === String(body.id || ''))
    if (!o) return send(res, 404, { error: 'not_found', message: 'Order not found.' }), true
    if (o.status === 'processing') await settle(o)
    return send(res, 200, { ok: true, order: pubOrder(o), balance: walletOf(dev).balance }), true
  }
  if (p === '/api/ff/order' && req.method === 'POST') {
    const key = String(body.service || '')
    const s = db.services[key]
    if (!s) return send(res, 400, { error: 'bad_service', message: 'Choose a service.' }), true
    if (!s.on || !configured(s)) return send(res, 503, { error: 'off', message: `${s.title} is not available right now. Please try again later.` }), true
    // the new app sends the ticket of a confirmed lookup; older apps still send only the uid
    const t = body.ticket ? tickets.get(String(body.ticket)) : null
    if (body.ticket && (!t || t.dev !== dev || t.key !== key || now() - t.at > 30 * 60_000)) return send(res, 409, { error: 'ticket', message: 'Confirm the ID again.' }), true
    const uid = t ? t.uid : String(body.uid || '').replace(/\s+/g, '')
    if (!/^\d{5,16}$/.test(uid)) return send(res, 400, { error: 'bad_uid', message: `Enter a correct ${s.ask} (numbers only).` }), true
    const days = key === 'like' ? Math.trunc(+body.days || 1) : 1
    if (!(days >= 1 && days <= MAX_DAYS)) return send(res, 400, { error: 'bad_days', message: `Choose 1 to ${MAX_DAYS} days.` }), true
    const pack = s.packs.find((x) => x.id === String(body.pack || ''))
    const free = db.freeDevices.includes(dev)
    if (!pack || pack.qty <= 0 || (!(pack.price > 0) && !free)) return send(res, 400, { error: 'bad_pack', message: 'Choose a package.' }), true
    if (mine().filter((o) => o.status === 'processing' && !(o.nextAt > now())).length >= 3) return send(res, 429, { error: 'busy', message: 'You already have 3 orders being delivered. Wait for them to finish.' }), true
    const prior = byUid(key, uid)
    if (s.onceOnly && prior.some((o) => o.status === 'done')) return send(res, 409, { error: 'already_done', message: `${s.title} was already delivered for this ${s.ask}.` }), true
    if (t && key === 'level' && t.level > 0 && t.level + pack.qty > MAX_LEVEL) return send(res, 400, { error: 'too_high', message: `This player is level ${t.level}. The highest level is ${MAX_LEVEL}.` }), true
    if (prior.some((o) => o.status === 'processing' && multi(o))) return send(res, 409, { error: 'plan_running', message: 'This ID already has a daily plan running. Wait for it to finish.' }), true
    if (s.dailyCap > 0) {
      // The reseller's own day does not roll 24h from each order - it resets at a fixed UTC clock time (resetHourUtc).
      // Two orders are "the same day" only if they fall in the same window between one reset and the next.
      const resetMs = (s.resetHourUtc || 0) * 3600_000
      const dayKey = (t) => Math.floor((t - resetMs) / 86_400_000)
      const today = dayKey(now())
      const used = prior.filter((o) => (o.status === 'done' || o.status === 'processing') && dayKey(multi(o) ? o.finished || o.created : o.created) === today).reduce((a, o) => a + o.qty, 0)
      if (used + pack.qty > s.dailyCap) {
        const h = Math.floor(s.resetHourUtc || 0), m = Math.round(((s.resetHourUtc || 0) % 1) * 60)
        const resetAt = new Date(((today + 1) * 86_400_000) + resetMs)
        return send(res, 429, {
          error: 'daily_cap',
          message: `Only ${s.dailyCap} ${s.unit.toLowerCase()} allowed per ${s.ask} each day (resets ${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')} UTC). ${Math.max(0, s.dailyCap - used)} left today.`,
          resetAt: resetAt.getTime(),
        }), true
      }
    }
    const o = { id: id8(), service: key, device: dev, uid, qty: pack.qty, paid: 0, free, status: 'processing', created: now(), sent: false }
    if (t) { o.name = t.name; if (t.level > 0) o.startLevel = t.level; if (t.likes != null) o.startLikes = t.likes }
    if (days > 1) { o.days = days; o.daysDone = 0 }
    if (s.levelVerify && s.check?.on && s.check.path) { const chk = await checkProfile(s, uid); if (chk?.level != null) o.startLevel = chk.level }
    if (!free) {
      const usdt = u4(toUsdt(pack.price) * days)
      if (!(usdt > 0)) return send(res, 503, { error: 'off', message: 'The Mini Wallet is being set up. Please try again later.' }), true
      const pay = ffMove(dev, -usdt, `${s.title} ${pack.qty}${days > 1 ? ` × ${days} days` : ''}`, `buy-${o.id}`)
      if (pay.error) return send(res, 402, pay), true
      o.paid = money(pack.price * days)       // LKR value, used by the sales page
      o.paidUsdt = usdt
    }
    if (body.ticket) tickets.delete(String(body.ticket))   // one confirmation = one order (a double tap cannot buy twice)
    db.orders.push(o)
    if (db.orders.length > 5000) db.orders.splice(0, db.orders.length - 5000)
    saveDb()
    C.tellAdmins?.(`🔥 Freefire order: ${s.title} ${pack.qty}${days > 1 ? ` × ${days} days` : ''} → ${uid}${free ? ' (free)' : ` · ${o.paidUsdt} USDT`}`, 'Shamar', 'ff:' + o.id)
    await settle(o)   // sent straight away; the app keeps asking /api/ff/status while it is still processing
    return send(res, 200, { ok: true, order: pubOrder(o), balance: walletOf(dev).balance }), true
  }
  return send(res, 404, { error: 'not_found' }), true
}

// ---------------- admin routes (/admin/ff/..., the admin key is already checked) ----------------
const mask = (k) => (k ? k.slice(0, 3) + '…' + k.slice(-3) : '')
export async function ffAdmin(req, res, url) {
  const p = url.pathname
  if (!p.startsWith('/admin/ff/')) return false
  const send = C.send
  const body = req.method === 'POST' ? await C.readBody(req, 40_000) : Object.fromEntries(url.searchParams)

  const sub = req.subAdmin || ''
  if (p === '/admin/ff/wallets') {
    const rows = Object.entries(db.wallets).map(([device, w]) => ({ device, balance: w.bal, last: w.log.at(-1)?.at || 0 })).sort((a, b) => b.last - a.last).slice(0, 300)
    return send(res, 200, { ok: true, rate: db.rate, wallets: rows }), true
  }
  // the admin types the money in LKR (negative takes it back); it lands as USDT at today's rate
  if (p === '/admin/ff/wallet' && req.method === 'POST') {
    const d = String(body.device || '').trim().slice(0, 80)
    const lkr = money(body.amount)
    if (!/^[\w-]{8,80}$/.test(d)) return send(res, 400, { error: 'no_device', message: 'Enter the phone id.' }), true
    if (!(db.rate > 0)) return send(res, 400, { error: 'no_rate', message: 'Set the USDT rate first.' }), true
    if (!lkr) return send(res, 400, { error: 'bad_amount', message: 'Enter an amount.' }), true
    const r = ffMove(d, toUsdt(lkr), lkr > 0 ? 'Added by admin' : 'Removed by admin', '', sub || 'owner')
    if (r.error) return send(res, 400, { error: r.error, message: 'That is more than this wallet holds.' }), true
    return send(res, 200, { ok: true, balance: ffBal(d) }), true
  }
  if (p === '/admin/ff/rate' && req.method === 'POST') {
    const r = money(body.rate)
    if (!(r >= 1 && r <= 100000)) return send(res, 400, { error: 'bad_rate', message: 'Enter how many LKR make 1 USDT.' }), true
    db.rate = r; saveDb()
    return send(res, 200, { ok: true, rate: r }), true
  }
  if (p === '/admin/ff/cfg') {
    if (req.method === 'POST') {
      if (sub) {
        // packages, prices and on/off only
        for (const k of SERVICES) {
          const n = body.services?.[k]; if (!n) continue
          delete body.services[k]
          body.services[k] = { on: n.on, packs: n.packs, etaDays: n.etaDays, dailyCap: n.dailyCap, onceOnly: n.onceOnly }
        }
        for (const f of ['base', 'key', 'authHeader', 'authScheme']) delete body[f]
      }
      if (body.base != null) {
        const b = String(body.base).trim().replace(/\/+$/, '')
        if (b && !/^https:\/\/[\w.-]+(:\d+)?(\/[\w./-]*)?$/i.test(b)) return send(res, 400, { error: 'bad_base', message: 'The address must start with https://' }), true
        db.cfg.base = b
      }
      if (body.key != null && String(body.key).trim() && !String(body.key).includes('…')) db.cfg.key = String(body.key).trim().slice(0, 300)
      if (body.authHeader != null) db.cfg.authHeader = String(body.authHeader).replace(/[^\w-]/g, '').slice(0, 40)
      if (body.authScheme != null) db.cfg.authScheme = String(body.authScheme).replace(/[^\w ]/g, '').slice(0, 20)
      const S = body.services || {}
      for (const k of SERVICES) {
        const n = S[k]; if (!n) continue
        const s = db.services[k]
        if (n.on != null) s.on = !!n.on
        for (const f of ['path', 'body', 'okPath', 'okValue', 'idPath', 'statusPath', 'statusField', 'doneValues', 'failValues', 'msgPath']) if (n[f] != null) s[f] = String(n[f]).slice(0, 400)
        if (n.method != null) s.method = String(n.method).toUpperCase() === 'GET' ? 'GET' : 'POST'
        if (n.statusMethod != null) s.statusMethod = String(n.statusMethod).toUpperCase() === 'POST' ? 'POST' : 'GET'
        if (n.etaDays != null) s.etaDays = Math.max(0, Math.trunc(+n.etaDays) || 0)
        if (n.dailyCap != null) s.dailyCap = Math.max(0, Math.trunc(+n.dailyCap) || 0)
        if (n.resetHourUtc != null) s.resetHourUtc = Math.max(0, Math.min(23.98, +n.resetHourUtc || 0))
        if (n.onceOnly != null) s.onceOnly = !!n.onceOnly
        if (n.levelVerify != null) s.levelVerify = !!n.levelVerify
        if (n.check && typeof n.check === 'object') {
          const c = s.check
          if (n.check.on != null) c.on = !!n.check.on
          if (n.check.method != null) c.method = String(n.check.method).toUpperCase() === 'POST' ? 'POST' : 'GET'
          for (const f of ['path', 'body', 'region', 'nameField', 'levelField', 'extraField', 'msgPath']) if (n.check[f] != null) c[f] = String(n.check[f]).slice(0, 400)
        }
        if (Array.isArray(n.packs)) {
          s.packs = n.packs.slice(0, 30).map((x) => {
            let qty = Math.max(0, Math.trunc(+x.qty) || 0)
            if (k === 'guild' && qty > 0) qty = Math.min(400, Math.max(BOTS_PER_GROUP, Math.round(qty / BOTS_PER_GROUP) * BOTS_PER_GROUP)) // bots come in groups of 4, 400 max (ffglory.pro's 100-group cap)
            return { id: String(x.id || '').replace(/\W/g, '').slice(0, 12) || id8(), qty, price: Math.max(0, money(x.price)) }
          }).filter((x) => x.qty > 0)
        }
      }
      saveDb()
    }
    if (sub) {
      const services = Object.fromEntries(SERVICES.map((k) => { const s = db.services[k]; return [k, { on: s.on, packs: s.packs, etaDays: s.etaDays, dailyCap: s.dailyCap, resetHourUtc: s.resetHourUtc, onceOnly: s.onceOnly }] }))
      return send(res, 200, { ok: true, cfg: {}, services, freeDevices: db.freeDevices, currency: WALLET_CURRENCY, rate: db.rate }), true
    }
    return send(res, 200, { ok: true, cfg: { base: db.cfg.base, key: mask(db.cfg.key), keySet: !!db.cfg.key, authHeader: db.cfg.authHeader, authScheme: db.cfg.authScheme }, services: db.services, freeDevices: db.freeDevices, currency: WALLET_CURRENCY, rate: db.rate }), true
  }
  if (p === '/admin/ff/orders') {
    const rows = [...db.orders].sort((a, b) => b.created - a.created).slice(0, 200).map((o) => ({ ...pubOrder(o, true), device: o.device, remote: o.remote || '' }))
    return send(res, 200, { ok: true, orders: rows }), true
  }
  // Freefire's own revenue (paid, delivered orders only), kept apart from the plan/top-up sales on the main Sales page.
  if (p === '/admin/ff/sales') {
    const q = body
    const off = (+process.env.TZ_OFFSET_MIN || 330) * 60_000
    const toMs = (v, end) => { const t = /^\d{4}-\d{2}-\d{2}$/.test(String(v || '')) ? Date.parse(v + 'T00:00:00Z') - off + (end ? 86400_000 - 1 : 0) : +v; return Number.isFinite(t) && t > 0 ? t : 0 }
    const from = toMs(q.from, false) || 0, to = toMs(q.to, true) || now()
    const rows = db.orders.filter((o) => o.paid > 0 && o.status === 'done' && o.finished >= from && o.finished <= to)
    const by = (keyf) => { const o = {}; for (const x of rows) { const k = keyf(x) || '-'; const e = (o[k] ||= { count: 0, total: 0 }); e.count++; e.total += x.paid } return Object.entries(o).map(([name, v]) => ({ name, ...v })).sort((a, b) => b.total - a.total) }
    const total = rows.reduce((t, x) => t + x.paid, 0)
    return send(res, 200, { ok: true, from, to, count: rows.length, total, avg: rows.length ? total / rows.length : 0, byService: by((x) => TITLES[x.service]), currency: WALLET_CURRENCY }), true
  }
  if (p === '/admin/ff/free' && req.method === 'POST') {
    const d = String(body.device || '').slice(0, 80)
    if (d.length < 8) return send(res, 400, { error: 'no_device', message: 'Enter the phone id.' }), true
    db.freeDevices = db.freeDevices.filter((x) => x !== d)
    if (body.on !== false) db.freeDevices.push(d)
    saveDb()
    return send(res, 200, { ok: true, freeDevices: db.freeDevices }), true
  }
  // the admin orders for any UID with no charge (even on a phone that is not in the free list)
  if (p === '/admin/ff/order' && req.method === 'POST') {
    const key = String(body.service || '')
    const s = db.services[key]
    if (!s) return send(res, 400, { error: 'bad_service', message: 'Choose a service.' }), true
    if (!configured(s)) return send(res, 503, { error: 'off', message: 'Fill in the reseller address, key and endpoint first.' }), true
    const uid = String(body.uid || '').replace(/\s+/g, '')
    const qty = Math.trunc(+body.qty)
    if (!/^\d{5,16}$/.test(uid) || !(qty > 0)) return send(res, 400, { error: 'bad_input', message: 'Enter a UID and an amount.' }), true
    const o = { id: id8(), service: key, device: String(body.device || '').slice(0, 80), uid, qty, paid: 0, free: true, status: 'processing', created: now(), sent: false }
    if (s.levelVerify && s.check?.on && s.check.path) { const chk = await checkProfile(s, uid); if (chk?.level != null) o.startLevel = chk.level }
    db.orders.push(o); saveDb()
    await settle(o)
    return send(res, 200, { ok: true, order: pubOrder(o) }), true
  }
  return send(res, 404, { error: 'not_found' }), true
}
