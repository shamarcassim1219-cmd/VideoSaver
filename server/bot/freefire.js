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
import { walletOf, walletSpend, walletCredit, walletRefund, WALLET_CURRENCY } from './plans.js'

let C = null
const now = () => Date.now()
const id8 = () => crypto.randomBytes(6).toString('hex')
const money = (x) => Math.round((+x || 0) * 100) / 100

const SERVICES = ['guild', 'like', 'level']
const TITLES = { guild: 'Guild Glory', like: 'Like Bot', level: 'Level Up Bot' }
const UNIT = { guild: 'Bots', like: 'Likes', level: 'Levels' }
const ASKS = { guild: 'Guild ID', like: 'Player UID', level: 'Player UID' }
const BOTS_PER_GROUP = 4 // ffglory.pro: 1 credit = 1 group = 4 bots farming a clan's glory, no fixed amount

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
// A transfer always cuts, never rounds up: with rounding, many tiny moves back and forth would make money out of nothing.
const cut = (n, d) => Math.floor((+n || 0) * 10 ** d + 1e-6) / 10 ** d
/** What an amount of LKR gives in USDT at today's rate (0 = the rate is not set). */
export const ffQuote = (lkr) => (db.rate > 0 ? cut(lkr / db.rate, 4) : 0)
/** An approved Mini Wallet top-up. payId makes sure the same payment is never added twice. */
export const ffCredit = (dev, usdt, payId, by = '') => {
  if (!(usdt > 0)) return { error: 'bad_amount' }
  const r = ffMove(dev, usdt, 'Top-up', 'top-' + payId, by)
  return r.error ? r : { ok: true, balance: ffBal(dev) }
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
    for (const o of db.orders) {
      delete o.busy   // it could be saved as "busy" and then stayed so for ever
      if (o.sending) { delete o.sending; if (o.status === 'processing') o.check = { at: now(), why: 'The server stopped while this order was being sent.' } }
    }
    if (!(db.rate > 0)) db.rate = 335   // saved before a rate was set: transfers must not stay closed
  } catch (e) { if (fs.existsSync(file())) throw e /* a damaged file must not be overwritten with empty wallets */ }
}
function saveDb() {
  fs.mkdirSync(C.dataDir, { recursive: true })
  fs.writeFileSync(file() + '.tmp', JSON.stringify(db, (k, v) => (k === 'busy' ? undefined : v)), { mode: 0o600 })
  fs.renameSync(file() + '.tmp', file())
}

export function initFreefire(ctx) {
  C = ctx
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

const UNSENT = new Set(['ECONNREFUSED', 'ENOTFOUND', 'EAI_AGAIN', 'UND_ERR_CONNECT_TIMEOUT', 'EHOSTUNREACH', 'ENETUNREACH'])
const GATEWAY = new Set([408, 502, 504, 520, 522, 524])
async function callApi(s, method, p, bodyText) {
  const url = target(p)
  if (!url) return { ok: false, message: 'The reseller address is not set.' }
  const headers = { Accept: 'application/json' }
  if (db.cfg.authHeader) headers[db.cfg.authHeader] = (db.cfg.authScheme ? db.cfg.authScheme + ' ' : '') + db.cfg.key
  const init = { method, headers, signal: AbortSignal.timeout(25_000) }
  if (method !== 'GET' && bodyText) { headers['Content-Type'] = 'application/json'; init.body = bodyText }
  let r, text
  // unsent = the connection was never made, so trying again is safe. Any other break may have come after the reseller took the order.
  try { r = await fetch(url, init); text = await r.text() } catch (e) { return { ok: false, net: true, unsent: UNSENT.has(e?.cause?.code), message: 'The reseller did not answer.' } }
  // a gateway in between gave up waiting: the reseller itself may have done it
  if (GATEWAY.has(r.status)) return { ok: false, net: true, unsent: false, http: r.status, message: `The reseller did not answer in time (${r.status}).` }
  let j = {}
  try { j = JSON.parse(text) } catch { /* not json */ }
  return { ok: r.ok, http: r.status, json: j, message: String(get(j, s.msgPath) || '').slice(0, 160) }
}

/** Sends the order to the reseller. Returns { accepted, remoteId, message, retry } */
async function sendOrder(o) {
  const s = db.services[o.service]
  const body = fill(s.body, { uid: String(o.uid).replace(/"/g, ''), qty: o.qty, order: o.id, service: o.service })
  const r = await callApi(s, (s.method || 'POST').toUpperCase(), s.path, body)
  if (r.net) return { accepted: false, retry: r.unsent, unsure: !r.unsent, message: r.message }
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
    o.sending = true; saveDb()
    const r = await callApi(s, (s.method || 'POST').toUpperCase(), s.path, body)
    delete o.sending
    if (r.net && !r.unsent) return hold(o, `Group ${o.groupsLaunched + 1} of ${o.groupsWanted}: ${r.message}`)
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
  return endGuild(o)
}
function endGuild(o) {
  if (o.groupsLaunched >= o.groupsWanted) return done(o)
  if (o.groupsLaunched === 0) return fail(o, o.lastGroupError || 'The reseller could not start any group.')
  // Partial: keep the groups that did launch, refund the share that didn't.
  const wantedBots = o.groupsWanted * BOTS_PER_GROUP
  const deliveredBots = o.groupsLaunched * BOTS_PER_GROUP
  o.qty = deliveredBots
  o.status = 'done'
  o.finished = now()
  o.message = `Only ${deliveredBots} of ${wantedBots} bots could be started (${o.lastGroupError || 'reseller limit reached'}).`
  if (o.paid > 0) {
    const share = (o.groupsWanted - o.groupsLaunched) / o.groupsWanted
    const r = giveBack(o, share, 'Guild Glory partial refund', `ff-${o.id}-p`)
    o.partialRefund = money(o.paid * share)
    o.refunded = !!r.ok
    if (o.refunded) o.message += ' The unstarted part was refunded.'
  }
  saveDb()
  notify(o, 'Partly delivered', `${TITLES.guild}: ${o.message}`)
  return o
}

/** Looks at the reseller's status of an order that is not done yet. Moves it to done / failed when the reseller says so. */
async function settle(o) {
  if (o.status !== 'processing' || o.busy || o.check) return o
  o.busy = true
  try {
    const s = db.services[o.service]
    if (o.service === 'guild') return await settleGuildGroups(o, s)
    // Only verify by the real level once a profile-check API is actually set up - otherwise this would hang
    // every order forever (nothing to check against), so it falls back to the usual status-endpoint behaviour.
    const verifying = s.levelVerify && s.check?.on && s.check.path
    const timeout = verifying && s.etaDays > 0 ? s.etaDays * 86_400_000 : 6 * 3600_000
    if (!o.sent) {
      o.sending = true; saveDb()
      const r = await sendOrder(o)
      delete o.sending
      if (r.unsure) return hold(o, r.message)
      if (r.retry) { o.tries = (o.tries || 0) + 1; if (o.tries < 3) { saveDb(); return o } return fail(o, r.message) }
      if (!r.accepted) return fail(o, r.message)
      o.sent = true
      o.remote = r.remoteId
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
      if (now() - o.created > timeout) return fail(o, 'The level did not go up in time.')
      return o
    }
    if (!s.statusPath || !o.remote) return done(o)
    const r = await callApi(s, (s.statusMethod || 'GET').toUpperCase(), fill(s.statusPath, { remote: o.remote, order: o.id }), '')
    if (r.net || !r.ok) { if (now() - o.created > timeout) return hold(o, 'The reseller took the order but its status can not be read.'); return o }
    const st = statusOf(s, r.json)
    if (st === 'done') return done(o)
    if (st === 'failed') return fail(o, 'The reseller could not finish the order.')
    if (now() - o.created > timeout) return hold(o, 'The reseller took the order but did not finish it in time.')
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
/** Nobody knows if the reseller did this order: it is not sent again and not refunded until the admin looked at the reseller's page. */
function hold(o, why) {
  o.check = { at: now(), why: String(why || '').slice(0, 200) }
  o.message = 'We are checking this order with the supplier. Your money is safe.'
  saveDb()
  C.tellAdmins?.(`⚠️ Check order ${o.id}: ${TITLES[o.service]} ${o.qty} → ${o.uid}. ${o.check.why}`, 'Shamar', 'ff:' + o.id)
  return o
}
/** The admin's answer for an order on hold. For Guild Glory it is about the one group that was unclear. */
async function resolve(o, delivered) {
  if (o.status !== 'processing' || !o.check || o.busy) return { error: 'not_waiting', message: 'This order is not waiting for a check.' }
  const why = o.check.why
  delete o.check
  o.message = ''
  if (o.service === 'guild' && o.groupsWanted) {
    if (delivered) { o.groupsLaunched++; saveDb(); await settle(o) } else { o.lastGroupError = why; endGuild(o) }
  } else if (delivered) done(o)
  else fail(o, 'The reseller could not finish the order.')
  return { ok: true }
}
function done(o) {
  o.status = 'done'; o.finished = now(); o.message = ''
  saveDb()
  notify(o, 'Congratulations! 🎉', `${o.qty} ${UNIT[o.service]} were delivered to ${o.uid}.`)
  return o
}
function fail(o, message) {
  o.status = 'failed'; o.finished = now(); o.message = message || 'The order could not be completed.'
  if (o.paid > 0) {
    const r = giveBack(o, 1, `${TITLES[o.service]} refund`, `ff-${o.id}`)
    o.refunded = !!r.ok
  }
  saveDb()
  notify(o, 'Order not completed', `${TITLES[o.service]}: ${o.message}${o.refunded ? ' Your money is back in the wallet.' : ''}`)
  return o
}

// ---------------- shapes sent to the app ----------------
const pubOrder = (o) => ({
  id: o.id, service: o.service, title: TITLES[o.service], unit: UNIT[o.service], uid: o.uid, qty: o.qty, price: o.paid, usdt: o.paidUsdt || 0, free: !!o.free,
  status: o.status, check: !!o.check, sent: !!o.sent, message: o.message || '', refunded: !!o.refunded, created: o.created, finished: o.finished || 0,
  groupsLaunched: o.service === 'guild' ? (o.groupsLaunched ?? null) : undefined
})
function pubServices(forDevice) {
  const free = db.freeDevices.includes(forDevice)
  return SERVICES.map((k) => {
    const s = db.services[k]
    const packs = s.packs.filter((p) => p.qty > 0 && (p.price > 0 || free)).sort((a, b) => a.qty - b.qty).map((p) => ({ id: p.id, qty: p.qty, price: free ? 0 : p.price, usdt: free ? 0 : toUsdt(p.price) }))
    return { key: k, title: s.title, unit: s.unit, ask: s.ask, available: !!(s.on && configured(s) && packs.length), packs, etaDays: s.etaDays || 0, canCheck: !!(s.check?.on && db.cfg.base && db.cfg.key && s.check.path) }
  })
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
      rate: db.rate, ffBalance: ffBal(dev), topups: C.miniTopups?.of(dev) || [], ffLog: (db.wallets[dev]?.log || []).slice(-30).reverse().map(({ at, title, amount, bal }) => ({ at, title, amount, bal })),
      services: pubServices(dev), orders: mine().slice(0, 40).map(pubOrder)
    }), true
  }
  // main wallet (LKR) -> Mini Wallet (USDT); with dir 'main' the other way round, and the amount is then USDT
  if (p === '/api/ff/transfer' && req.method === 'POST') {
    if (!(db.rate > 0)) return send(res, 503, { error: 'off', message: 'The Mini Wallet is being set up. Please try again later.' }), true
    const back = body.dir === 'main', id = id8()
    const give = back ? cut(body.amount, 4) : cut(body.amount, 2)
    const get = back ? cut(give * db.rate, 2) : ffQuote(give)
    if (!(give > 0) || !(get > 0)) return send(res, 400, { error: 'bad_amount', message: 'Enter an amount.' }), true
    const pay = back ? ffMove(dev, -give, 'To main wallet', 'out-' + id) : walletSpend(dev, give, 'Moved to Mini Wallet', id, 'ffmove')
    if (pay.error) return send(res, pay.error === 'low_balance' ? 402 : 400, pay), true
    const put = back ? walletCredit(dev, get, 'From Mini Wallet', 'mini-' + id) : ffMove(dev, get, 'From main wallet', 'in-' + id)
    if (put.error) {   // never lose money on the way
      if (back) ffMove(dev, give, 'Transfer returned', 'ret-' + id); else walletRefund(dev, give, 'Transfer returned', 'ret-' + id)
      return send(res, 500, { error: 'failed', message: 'The transfer did not work. Your money is back.' }), true
    }
    return send(res, 200, { ok: true, got: get, balance: walletOf(dev).balance, ffBalance: ffBal(dev) }), true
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
    const uid = String(body.uid || '').replace(/\s+/g, '')
    if (!/^\d{5,16}$/.test(uid)) return send(res, 400, { error: 'bad_uid', message: `Enter a correct ${s.ask} (numbers only).` }), true
    const pack = s.packs.find((x) => x.id === String(body.pack || ''))
    const free = db.freeDevices.includes(dev)
    if (!pack || pack.qty <= 0 || (!(pack.price > 0) && !free)) return send(res, 400, { error: 'bad_pack', message: 'Choose a package.' }), true
    // looked up first: two orders at once must not both pass the limits below
    const chk = s.levelVerify && s.check?.on && s.check.path ? await checkProfile(s, uid) : null
    if (mine().filter((o) => o.status === 'processing').length >= 3) return send(res, 429, { error: 'busy', message: 'You already have 3 orders being delivered. Wait for them to finish.' }), true
    const prior = byUid(key, uid)
    if (s.onceOnly && prior.some((o) => o.status === 'done' || o.status === 'processing')) return send(res, 409, { error: 'already_done', message: `${s.title} was already delivered for this ${s.ask}.` }), true
    if (s.dailyCap > 0) {
      // The reseller's own day does not roll 24h from each order - it resets at a fixed UTC clock time (resetHourUtc).
      // Two orders are "the same day" only if they fall in the same window between one reset and the next.
      const resetMs = (s.resetHourUtc || 0) * 3600_000
      const dayKey = (t) => Math.floor((t - resetMs) / 86_400_000)
      const today = dayKey(now())
      const used = prior.filter((o) => (o.status === 'done' || o.status === 'processing') && dayKey(o.created) === today).reduce((a, o) => a + o.qty, 0)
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
    if (chk?.level != null) o.startLevel = chk.level
    if (!free) {
      const usdt = toUsdt(pack.price)
      if (!(usdt > 0)) return send(res, 503, { error: 'off', message: 'The Mini Wallet is being set up. Please try again later.' }), true
      const pay = ffMove(dev, -usdt, `${s.title} ${pack.qty}`, `buy-${o.id}`)
      if (pay.error) return send(res, 402, pay), true
      o.paid = pack.price       // LKR value, used by the sales page
      o.paidUsdt = usdt
    }
    db.orders.push(o)
    if (db.orders.length > 5000) db.orders.splice(0, db.orders.length - 5000)
    saveDb()
    C.tellAdmins?.(`🔥 Freefire order: ${s.title} ${pack.qty} → ${uid}${free ? ' (free)' : ` · ${o.paidUsdt} USDT`}`, 'Shamar', 'ff:' + o.id)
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
  const may = (k) => !sub || req.subPerms?.[k] === true
  const no = () => (send(res, 403, { error: 'not_allowed', message: 'The admin did not allow this for you.' }), true)
  const note = (t) => { if (sub) C.noteSub?.(sub, t) }

  // top-ups that go to the Mini Wallet only: a slip from the user, or money a sub admin asks the owner to add
  // without the right for slips a sub admin sees only the money he asked for himself
  if (p === '/admin/ff/topups') return send(res, 200, { ok: true, ...C.miniTopups.list(String(body.status || ''), may('slips') ? '' : sub), rate: db.rate, currency: WALLET_CURRENCY }), true
  if (p === '/admin/ff/topups/slip') return may('slips') ? (C.miniTopups.slip(res, String(body.id || '')), true) : no()
  // an order the reseller never answered for: only the owner says what happened
  if (p === '/admin/ff/order/resolve' && req.method === 'POST') {
    if (sub) return no()
    const o = db.orders.find((x) => x.id === String(body.id || ''))
    if (!o) return send(res, 404, { error: 'not_found', message: 'Order not found.' }), true
    if (typeof body.delivered !== 'boolean') return send(res, 400, { error: 'bad_input', message: 'Say if it was delivered.' }), true
    const r = await resolve(o, body.delivered)
    return send(res, r.error ? 409 : 200, r.error ? r : { ok: true, order: pubOrder(o) }), true
  }
  if (p === '/admin/ff/topups/decide' && req.method === 'POST') {
    if (!may('slips')) return no()
    const out = C.miniTopups.decide(String(body.id || ''), body.approve === true, String(body.reason || ''), sub)
    return send(res, out.error ? out.http || 400 : 200, out), true
  }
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
    if (!may('money')) {
      if (lkr < 0) return no()
      const out = C.miniTopups.ask(d, lkr, sub, String(body.note || ''))
      return send(res, out.error ? 400 : 200, out), true
    }
    const r = ffMove(d, toUsdt(lkr), lkr > 0 ? 'Added by admin' : 'Removed by admin', '', sub || 'owner')
    if (r.error) return send(res, 400, { error: r.error, message: 'That is more than this wallet holds.' }), true
    note(`${lkr > 0 ? 'Added' : 'Removed'} ${WALLET_CURRENCY} ${Math.abs(lkr)} · phone ${d.slice(0, 8)}`)
    return send(res, 200, { ok: true, balance: ffBal(d) }), true
  }
  if (p === '/admin/ff/rate' && req.method === 'POST') {
    if (!may('prices')) return no()
    const r = money(body.rate)
    if (!(r >= 1 && r <= 100000)) return send(res, 400, { error: 'bad_rate', message: 'Enter how many LKR make 1 USDT.' }), true
    db.rate = r; saveDb()
    note(`Set the rate: 1 USDT = ${WALLET_CURRENCY} ${r}`)
    return send(res, 200, { ok: true, rate: r }), true
  }
  if (p === '/admin/ff/cfg') {
    if (req.method === 'POST') {
      if (!may('prices')) return no()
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
      note('Changed packages or prices')
    }
    if (sub) {
      const services = Object.fromEntries(SERVICES.map((k) => { const s = db.services[k]; return [k, { on: s.on, packs: s.packs, etaDays: s.etaDays, dailyCap: s.dailyCap, resetHourUtc: s.resetHourUtc, onceOnly: s.onceOnly }] }))
      return send(res, 200, { ok: true, cfg: {}, services, freeDevices: db.freeDevices, currency: WALLET_CURRENCY, rate: db.rate }), true
    }
    return send(res, 200, { ok: true, cfg: { base: db.cfg.base, key: mask(db.cfg.key), keySet: !!db.cfg.key, authHeader: db.cfg.authHeader, authScheme: db.cfg.authScheme }, services: db.services, freeDevices: db.freeDevices, currency: WALLET_CURRENCY, rate: db.rate }), true
  }
  if (p === '/admin/ff/orders') {
    const rows = [...db.orders].sort((a, b) => b.created - a.created).slice(0, 200).map((o) => ({ ...pubOrder(o), device: o.device, remote: o.remote || '', checkWhy: o.check?.why || '' }))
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
    if (!may('free')) return no()
    const d = String(body.device || '').slice(0, 80)
    if (d.length < 8) return send(res, 400, { error: 'no_device', message: 'Enter the phone id.' }), true
    db.freeDevices = db.freeDevices.filter((x) => x !== d)
    if (body.on !== false) db.freeDevices.push(d)
    saveDb()
    note(`${body.on !== false ? 'Made free' : 'No longer free'}: phone ${d.slice(0, 8)}`)
    return send(res, 200, { ok: true, freeDevices: db.freeDevices }), true
  }
  // the admin orders for any UID with no charge (even on a phone that is not in the free list)
  if (p === '/admin/ff/order' && req.method === 'POST') {
    if (!may('free')) return no()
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
    note(`Free order: ${s.title} ${qty} → ${uid}`)
    await settle(o)
    return send(res, 200, { ok: true, order: pubOrder(o) }), true
  }
  return send(res, 404, { error: 'not_found' }), true
}

/** Mini Wallet or orders on this phone? (devkey.js) */
export const ffUsed = (d) => !!db.wallets?.[d] || db.orders.some((o) => o.device === d)
