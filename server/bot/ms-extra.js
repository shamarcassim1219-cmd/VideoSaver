// =====================================================================
//  Zanebot: plan payments (bank slip + reference number) and in-app support (Report a problem + Help chat).
//  Data: <data dir>/payments.json, <data dir>/support.json, pictures in <data dir>/uploads/.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { walletOf, walletCredit, walletAdjust, walletsAll, walletBuy, claimNumber, giftStatus, planOfDevice, priceAmount, findOffer, promoStatus, promoCheck, promoPrice, promoHold, promoUse, WALLET_CURRENCY, WALLET_MIN_TOPUP, WALLET_MAX_TOPUP } from './plans.js'

let C = null            // helpers from server.js (see initExtra)
let pay = { payments: [], bank: { holder: '', account: '', bank: '', branch: '', note: '' }, bankOn: true, methods: [], logo: { file: '', v: 0 } }
let sup = { threads: [] }

const now = () => Date.now()
const id8 = () => crypto.randomBytes(6).toString('hex')
const file = (n) => path.join(C.dataDir, n)
const upDir = () => path.join(C.dataDir, 'uploads')
function load(name, def) { try { return { ...def, ...JSON.parse(fs.readFileSync(file(name), 'utf8')) } } catch { return def } }
function save(name, obj) {
  fs.mkdirSync(C.dataDir, { recursive: true })
  fs.writeFileSync(file(name) + '.tmp', JSON.stringify(obj))
  fs.renameSync(file(name) + '.tmp', file(name))
}
const savePay = () => save('payments.json', pay)
const saveSup = () => save('support.json', sup)

export function initExtra(ctx) {
  C = ctx
  pay = load('payments.json', pay)
  sup = load('support.json', sup)
}

/** base64 picture -> saved jpg/png file name, or an error text */
function savePicture(b64, prefix) {
  const raw = String(b64 || '').replace(/^data:image\/\w+;base64,/, '')
  if (!raw) return { error: 'no_picture' }
  const buf = Buffer.from(raw, 'base64')
  if (buf.length < 100 || buf.length > 3_000_000) return { error: 'bad_picture' }
  const jpg = buf[0] === 0xff && buf[1] === 0xd8, png = buf[0] === 0x89 && buf[1] === 0x50
  const webp = buf.slice(0, 4).toString() === 'RIFF' && buf.slice(8, 12).toString() === 'WEBP'
  if (!jpg && !png && !webp) return { error: 'bad_picture' }
  fs.mkdirSync(upDir(), { recursive: true })
  const name = `${prefix}-${id8()}.${jpg ? 'jpg' : png ? 'png' : 'webp'}`
  fs.writeFileSync(path.join(upDir(), name), buf)
  return { name }
}
function sendPicture(res, name) {
  const safe = path.basename(String(name || ''))
  const p = path.join(upDir(), safe)
  if (!safe || !fs.existsSync(p)) return C.send(res, 404, { error: 'not_found' })
  const type = safe.endsWith('.png') ? 'image/png' : safe.endsWith('.webp') ? 'image/webp' : 'image/jpeg'
  res.writeHead(200, { 'Content-Type': type, 'Cache-Control': 'private, max-age=3600' })
  fs.createReadStream(p).pipe(res)
}

// ---------------- payments ----------------
const cleanRef = (r) => String(r || '').toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 40)
const refUsed = (ref) => pay.payments.some((p) => p.ref === ref && p.status !== 'rejected')

const KINDS = ['bank', 'cash', 'crypto', 'wallet', 'other']
/** "Label: value" lines -> [{label, value}] (a line without a colon is a value with no label) */
function parseFields(text) {
  return String(text || '').split('\n').map((l) => l.trim()).filter(Boolean).slice(0, 12).map((l) => {
    const i = l.indexOf(':')
    return i > 0 && i < 40 ? { label: l.slice(0, i).trim(), value: l.slice(i + 1).trim() } : { label: '', value: l }
  })
}
/** The methods a user can pick: the bank transfer (when filled in) first, then the methods the admin added. */
function pubMethods() {
  const out = []
  const b = pay.bank
  if (pay.bankOn !== false && (b.account || b.holder)) {
    out.push({ id: 'bank', name: 'Bank transfer', kind: 'bank', needSlip: true, note: b.note || '',
      fields: [['Account name', b.holder], ['Account number', b.account], ['Bank', b.bank], ['Branch', b.branch]].filter((x) => x[1]).map((x) => ({ label: x[0], value: x[1] })) })
  }
  for (const m of pay.methods || []) if (m.on !== false) out.push({ id: m.id, name: m.name, kind: m.kind, needSlip: m.needSlip !== false, note: m.note || '', fields: parseFields(m.details) })
  return out
}
const isTopup = (p) => p.type === 'topup' || p.type === 'mini'   // mini = goes to the Freefire Mini Wallet, never to the main one
const lastOf = (n) => pay.payments.filter((p) => p.number === n).sort((a, b) => b.created - a.created)[0] || null
/** The last plan payment: of the number, or of this phone when no number is linked. */
const lastFor = (n, dev) => (n ? lastOf(n) : pay.payments.filter((p) => !p.number && p.device === dev && !isTopup(p)).sort((a, b) => b.created - a.created)[0] || null)
const pubOffers = () => C.getOffers().map((o) => ({ ...o, amount: priceAmount(o.price) }))
const pubPay = (p) => p && ({ type: p.type || 'plan', amount: p.amount || 0, id: p.id, status: p.status, reason: p.reason || '', offer: p.offer, days: p.days, price: p.price, method: p.method || '', ref: p.ref, created: p.created, decided: p.decided || 0 })

/** The app may pay for a number when it owns the bot (token), or when this phone is tied to that number. */
function mayPay(body) {
  const n = C.cleanNumber(body.number)
  if (!/^\d{9,15}$/.test(n)) return ''
  const meta = C.readMeta(n)
  if (meta && C.tokenOk(n, meta, body.token)) return n
  const dev = String(body.device || body.did || '')
  if (dev && (C.deviceNumber(dev) === n || C.devicesOf?.(n)?.includes(dev))) return n
  return ''
}

// ---------------- support ----------------
const SUBJECTS = ['Bot not working', 'Payment or plan', 'Video download', 'App problem', 'Other']
const pubThread = (t, withMsgs) => ({
  id: t.id, type: t.type, subject: t.subject, status: t.status, created: t.created, updated: t.updated,
  number: t.number || '', device: t.device, unread: t.unreadUser || 0, unreadAdmin: t.unreadAdmin || 0,
  last: t.messages.length ? { from: t.messages.at(-1).from, text: t.messages.at(-1).text, at: t.messages.at(-1).at } : null,
  ...(withMsgs ? { messages: t.messages } : {})
})
function addMsg(t, from, text, img) {
  t.messages.push({ from, text: String(text || '').slice(0, 2000), img: img || '', at: now() })
  if (t.messages.length > 300) t.messages.splice(0, t.messages.length - 300)
  t.updated = now()
  if (from === 'user') t.unreadAdmin = (t.unreadAdmin || 0) + 1
  else t.unreadUser = (t.unreadUser || 0) + 1
}

/** App routes. Returns true when handled. */
export async function appExtra(req, res, url, body) {
  const p = url.pathname
  const send = C.send
  const dev = String(body.device || '').slice(0, 80)

  // ---- payments ----
  if (p === '/api/pay/info') {
    const n = C.cleanNumber(body.number)
    return send(res, 200, {
      offers: pubOffers(), bank: pay.bank, methods: pubMethods(),
      plan: mayPay(body) ? C.planOf(n) : null, promo: promoStatus(dev).promo,
      last: (n ? mayPay(body) : dev.length >= 8) ? pubPay(lastFor(n, dev)) : null
    }), true
  }
  if (p === '/api/pay/status') {
    const n = mayPay(body)
    if (!n && (C.cleanNumber(body.number) || dev.length < 8)) return send(res, 403, { error: 'not_yours', message: 'This number is not linked on this phone.' }), true
    return send(res, 200, { last: pubPay(lastFor(n, dev)), plan: n ? C.planOf(n) : planOfDevice(dev) }), true
  }
  if (p === '/api/pay/submit' && req.method === 'POST') {
    // no number typed at all = the plan goes to this phone (for example a Telegram package without a WhatsApp bot)
    const n = mayPay(body)
    if (!n && (C.cleanNumber(body.number) || dev.length < 8)) return send(res, 403, { error: 'not_yours', message: 'This number is not linked on this phone.' }), true
    const o = findOffer(body.offer, body.offerId)
    if (!o) return send(res, 400, { error: 'bad_plan', message: 'Choose a plan.' }), true
    const ref = cleanRef(body.ref)
    if (ref.length < 4) return send(res, 400, { error: 'bad_ref', message: 'Enter the reference number from your payment.' }), true
    if (refUsed(ref)) return send(res, 409, { error: 'ref_used', message: 'This reference number was already used. Check it and try again.' }), true
    const last = lastFor(n, dev)
    if (last && last.status === 'pending') return send(res, 409, { error: 'pending', message: 'Your last payment is still being checked.' }), true
    let price = o.price, promo = null
    if (body.promo) {
      promo = promoCheck(dev, body.promo)
      if (promo.error) return send(res, 400, promo), true
      const a = priceAmount(o.price)
      if (a > 0) price = String(o.price).replace(/\d[\d,]*(?:\.\d+)?/, String(promoPrice(a, promo.percent)))
    }
    const methods = pubMethods()
    const method = methods.find((m) => m.id === String(body.method || '')) || methods[0] || { id: 'bank', name: 'Bank transfer', needSlip: true }
    let slipName = ''
    if (method.needSlip !== false || body.slip) {
      const pic = savePicture(body.slip, 'slip')
      if (pic.error) return send(res, 400, { error: pic.error, message: 'Add a clear photo of your payment slip.' }), true
      slipName = pic.name
    }
    const rec = { id: id8(), number: n, device: dev, offer: o.name, days: o.days, price, tier: o.tier, feats: o.feats || null, ref, slip: slipName, method: method.name, status: 'pending', created: now() }
    if (promo) { rec.promo = promo.code; rec.percent = promo.percent; promoHold(dev, true) }
    pay.payments.push(rec)
    savePay()
    C.tellAdmins?.(`💳 New payment (${method.name}): ${n ? '+' + n : 'phone ' + dev.slice(0, 8)} · ${o.name} (${o.days} days${price ? ', ' + price : ''}${promo ? `, promo -${promo.percent}%` : ''}) · ref ${ref}. Open Shamar to check it.`, 'Shamar', 'payments')
    return send(res, 200, { ok: true, last: pubPay(rec) }), true
  }


  // ---- wallet (money belongs to the PHONE) ----
  if (p === '/api/wallet' || p === '/api/wallet/topup' || p === '/api/wallet/buy') {
    if (dev.length < 8) return send(res, 400, { error: 'no_device', message: 'Device missing.' }), true
    const wInfo = () => {
      const w = walletOf(dev)
      const g = giftStatus(dev)
      const rows = w.log.map((e) => ({ id: e.id, at: e.at, type: e.type, title: e.title, amount: e.amount, days: e.days || 0, balance: e.bal, status: 'done', ref: e.ref || '' }))
      for (const x of pay.payments) {
        if (x.device !== dev || x.type === 'mini') continue   // Mini Wallet top-ups are shown on the Freefire page
        if (x.type === 'topup') {
          if (x.status === 'approved') continue   // already in the wallet's own entries
          rows.push({ id: x.id, at: x.created, type: 'topup', title: 'Wallet top-up', amount: x.amount || 0, days: 0, balance: null, status: x.status, ref: x.ref, reason: x.reason || '' })
        } else {
          rows.push({ id: x.id, at: x.created, type: 'slip', title: `${x.offer} plan (slip)`, amount: 0, days: x.days, balance: null, status: x.status, ref: x.ref, reason: x.reason || '', price: x.price })
        }
      }
      if (g.claimedAt) rows.push({ id: 'gift', at: g.claimedAt, type: 'gift', title: 'December Season Offer', amount: 0, days: g.days, balance: null, status: 'done', ref: '' })
      rows.sort((a, b) => b.at - a.at)   // newest first, by date and time
      return { ok: true, balance: w.balance, currency: WALLET_CURRENCY, minTopup: WALLET_MIN_TOPUP, maxTopup: WALLET_MAX_TOPUP,
        offers: pubOffers(), methods: pubMethods(),
        pendingTopup: pay.payments.some((x) => x.device === dev && x.type === 'topup' && x.status === 'pending'),
        pendingMini: pay.payments.some((x) => x.device === dev && x.type === 'mini' && !x.by && x.status === 'pending'),
        plan: { ...planOfDevice(dev), now: now() }, history: rows.slice(0, 300) }
    }
    if (p === '/api/wallet') return send(res, 200, wInfo()), true
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    if (p === '/api/wallet/buy') {
      const out = walletBuy(dev, body.offer, body.offerId, body.promo)
      if (out.error) return send(res, out.error === 'low_balance' ? 402 : 400, out), true
      const n = C.deviceNumber(dev)
      if (n) {
        claimNumber(n, dev)   // the bot number of this phone runs on the plan just bought (it may still be tied to an old phone id)
        C.startIfLinked?.(n)  // a bot that was locked by the ended plan runs again
      }
      return send(res, 200, out), true
    }
    // top-up: amount + reference + slip, the Local Team approves it and the money lands in the wallet
    const amount = Math.round((+body.amount || 0) * 100) / 100
    if (!(amount >= WALLET_MIN_TOPUP) || amount > WALLET_MAX_TOPUP) return send(res, 400, { error: 'bad_amount', message: `Enter an amount from ${WALLET_CURRENCY} ${WALLET_MIN_TOPUP} to ${WALLET_CURRENCY} ${WALLET_MAX_TOPUP}.` }), true
    // to: 'mini' = straight to the Freefire Mini Wallet (USDT at the rate of this moment)
    const mini = body.to === 'mini', type = mini ? 'mini' : 'topup'
    const usdt = mini ? C.ffQuote(amount) : 0
    if (mini && (!(usdt > 0) || !C.ffOn())) return send(res, 503, { error: 'off', message: 'The Mini Wallet is being set up. Please try again later.' }), true
    const ref = cleanRef(body.ref)
    if (ref.length < 4) return send(res, 400, { error: 'bad_ref', message: 'Enter the reference number from your payment.' }), true
    if (refUsed(ref)) return send(res, 409, { error: 'ref_used', message: 'This reference number was already used. Check it and try again.' }), true
    if (pay.payments.some((x) => x.device === dev && x.type === type && !x.by && x.status === 'pending')) return send(res, 409, { error: 'pending', message: 'Your last top-up is still being checked.' }), true
    const methods = pubMethods()
    const method = methods.find((m) => m.id === String(body.method || '')) || methods[0] || { id: 'bank', name: 'Bank transfer', needSlip: true }
    let slipName = ''
    if (method.needSlip !== false || body.slip) {
      const pic = savePicture(body.slip, 'slip')
      if (pic.error) return send(res, 400, { error: pic.error, message: 'Add a clear photo of your payment slip.' }), true
      slipName = pic.name
    }
    const rec = { id: id8(), type, amount, ...(mini ? { usdt } : {}), number: '', device: dev, offer: mini ? 'Mini Wallet top-up' : 'Wallet top-up', days: 0, price: `${WALLET_CURRENCY} ${amount}`, ref, slip: slipName, method: method.name, status: 'pending', created: now() }
    pay.payments.push(rec)
    savePay()
    if (mini) C.tellAdmins?.(`🔥 Mini Wallet top-up (${method.name}): ${WALLET_CURRENCY} ${amount} = ${usdt} USDT · ref ${ref}. Open the app to check it.`, 'Mini Wallet top-up', 'ff:topups')
    else C.tellAdmins?.(`💰 Wallet top-up (${method.name}): ${WALLET_CURRENCY} ${amount} · ref ${ref}. Open Shamar to check it.`, 'Shamar', 'payments')
    return send(res, 200, { ok: true, ...wInfo() }), true
  }

  // ---- support ----
  if (!p.startsWith('/api/support/')) return false
  if (!dev) return send(res, 400, { error: 'no_device' }), true
  const mine = (id) => sup.threads.find((t) => t.id === String(id || '') && t.device === dev)
  if (p === '/api/support/subjects') return send(res, 200, { subjects: SUBJECTS }), true
  if (p === '/api/support/list') {
    return send(res, 200, { threads: sup.threads.filter((t) => t.device === dev).sort((a, b) => b.updated - a.updated).map((t) => pubThread(t)) }), true
  }
  if (p === '/api/support/new' && req.method === 'POST') {
    const type = body.type === 'help' ? 'help' : 'report'
    const text = String(body.text || '').trim()
    if (!text) return send(res, 400, { error: 'empty', message: 'Write your message.' }), true
    const open = sup.threads.filter((t) => t.device === dev && t.status === 'open')
    if (open.length >= 5) return send(res, 429, { error: 'too_many', message: 'You already have 5 open messages. Wait for a reply first.' }), true
    if (type === 'help') {
      const h = open.find((t) => t.type === 'help')
      if (h) { addMsg(h, 'user', text); saveSup(); C.tellAdmins?.(`💬 Help chat: ${text.slice(0, 120)}`, 'Shamar', 'inbox:' + h.id); return send(res, 200, { ok: true, thread: pubThread(h, true) }), true }
    }
    let img = ''
    if (body.image) { const r = savePicture(body.image, 'sup'); if (!r.error) img = r.name }
    const t = {
      id: id8(), type, device: dev, number: C.cleanNumber(body.number || ''),
      subject: type === 'help' ? 'Help' : (SUBJECTS.includes(body.subject) ? body.subject : 'Other'),
      info: String(body.info || '').slice(0, 300), status: 'open', created: now(), updated: now(), messages: []
    }
    addMsg(t, 'user', text, img)
    sup.threads.push(t)
    if (sup.threads.length > 3000) sup.threads.splice(0, sup.threads.length - 3000)
    saveSup()
    C.tellAdmins?.(`📩 New ${type === 'help' ? 'help message' : 'report (' + t.subject + ')'}: ${text.slice(0, 120)}`, 'Shamar', 'inbox:' + t.id)
    return send(res, 200, { ok: true, thread: pubThread(t, true) }), true
  }
  if (p === '/api/support/thread') {
    const t = mine(body.id)
    if (!t) return send(res, 404, { error: 'not_found' }), true
    if (t.unreadUser) { t.unreadUser = 0; saveSup() }
    return send(res, 200, { thread: pubThread(t, true) }), true
  }
  if (p === '/api/support/send' && req.method === 'POST') {
    const t = mine(body.id)
    if (!t) return send(res, 404, { error: 'not_found' }), true
    const text = String(body.text || '').trim()
    let img = ''
    if (body.image) { const r = savePicture(body.image, 'sup'); if (!r.error) img = r.name }
    if (!text && !img) return send(res, 400, { error: 'empty' }), true
    if (t.status === 'closed') return send(res, 403, { error: 'closed', message: 'The Local Team closed this chat. Start a new message if you need more help.' }), true
    addMsg(t, 'user', text, img)
    saveSup()
    C.tellAdmins?.(`💬 ${t.type === 'help' ? 'Help chat' : t.subject}: ${(text || 'Photo').slice(0, 120)}`, 'Shamar', 'inbox:' + t.id)
    return send(res, 200, { ok: true, thread: pubThread(t, true) }), true
  }
  if (p === '/api/support/img') {
    const t = mine(body.id)
    if (!t || !t.messages.some((m) => m.img === body.name)) return send(res, 404, { error: 'not_found' }), true
    return sendPicture(res, body.name), true
  }
  return send(res, 404, { error: 'not_found' }), true
}

// ---------------- top-ups of the Freefire Mini Wallet: checked by the owner or by a sub admin ----------------
// A waiting slip gives the USDT of today's rate, never more than on the day it was sent: a slip sent just before the rate goes up must not get the cheaper USDT.
const usdtNow = (x) => (x.status === 'pending' && !x.by ? Math.min(x.usdt, C.ffQuote(x.amount) || x.usdt) : x.usdt)
const pubMini = (x) => ({ id: x.id, device: x.device, amount: x.amount, usdt: usdtNow(x), price: x.price, ref: x.ref, method: x.method || '', slip: !!x.slip,
  by: x.by || '', note: x.note || '', status: x.status, reason: x.reason || '', decidedBy: x.decidedBy || '', created: x.created, decided: x.decided || 0 })
export const miniTopups = {
  /** The user's own ones, newest first. */
  of: (dev) => pay.payments.filter((x) => x.type === 'mini' && !x.by && x.device === dev).slice(-20).reverse()
    .map((x) => ({ id: x.id, amount: x.amount, usdt: x.usdt, status: x.status, reason: x.reason || '', ref: x.ref, created: x.created, decided: x.decided || 0 })),
  list(status, onlyBy = '') {
    const all = pay.payments.filter((x) => x.type === 'mini' && (!onlyBy || x.by === onlyBy)), counts = { pending: 0, approved: 0, rejected: 0 }
    for (const x of all) counts[x.status] = (counts[x.status] || 0) + 1
    return { topups: all.filter((x) => !status || x.status === status).sort((a, b) => b.created - a.created).slice(0, 300).map(pubMini), counts }
  },
  slip(res, id) {
    const x = pay.payments.find((y) => y.id === id && y.type === 'mini')
    return x?.slip ? sendPicture(res, x.slip) : C.send(res, 404, { error: 'not_found' })
  },
  /** A sub admin without the "money" permission: the owner has to approve it. */
  ask(device, amount, by, noteText) {
    const usdt = C.ffQuote(amount)
    if (!(usdt > 0) || amount > WALLET_MAX_TOPUP) return { error: 'bad_amount', message: `Enter an amount up to ${WALLET_CURRENCY} ${WALLET_MAX_TOPUP}.` }
    if (pay.payments.filter((x) => x.type === 'mini' && x.by === by && x.status === 'pending').length >= 20) return { error: 'too_many', message: 'Too many requests are waiting for the admin.' }
    pay.payments.push({ id: id8(), type: 'mini', amount, usdt, number: '', device, offer: 'Mini Wallet, asked by ' + by, days: 0, price: `${WALLET_CURRENCY} ${amount}`, ref: '', slip: '', method: '', by, note: noteText.trim().slice(0, 120), status: 'pending', created: now() })
    savePay()
    C.noteSub?.(by, `Asked to add ${WALLET_CURRENCY} ${amount} · phone ${device.slice(0, 8)}`)
    C.tellAdmins?.(`🙋 ${by} asks to add ${WALLET_CURRENCY} ${amount} to a Mini Wallet. Open Shamar to approve it.`, 'Shamar', 'payments')
    return { ok: true, asked: true }
  },
  /** by = the sub admin's name, '' = the owner */
  decide(id, approve, reason, by) {
    const x = pay.payments.find((y) => y.id === id && y.type === 'mini')
    if (!x) return { http: 404, error: 'not_found', message: 'Top-up not found.' }
    if (x.status !== 'pending') return { http: 409, error: 'done', message: 'This top-up was already checked.' }
    if (by && x.by) return { http: 403, error: 'owner_only', message: 'Only the admin can approve this one.' }
    let balance
    if (approve) {
      x.usdt = usdtNow(x)
      const w = C.ffCredit(x.device, x.usdt, x.id, x.by || by || 'owner')
      if (w.error) return { error: w.error, message: 'Could not add the money to the Mini Wallet.' }
      balance = w.balance
    } else x.reason = (reason.trim() || 'The payment could not be confirmed.').slice(0, 200)
    x.status = approve ? 'approved' : 'rejected'
    x.decided = now()
    x.decidedBy = by || 'owner'
    savePay()
    if (approve) notify(x.device, 'Mini Wallet topped up', `${x.usdt} USDT was added to your Mini Wallet. Thank you!`, 'bots')
    else if (!x.by) notify(x.device, 'Top-up not approved', x.reason, 'bots')
    if (by) {
      C.noteSub?.(by, `${approve ? 'Approved' : 'Rejected'} ${x.price} · ref ${x.ref}`)
      C.tellAdmins?.(`${approve ? '✅' : '❌'} ${by} ${approve ? 'approved' : 'rejected'} a Mini Wallet top-up: ${x.price} · ref ${x.ref}`, 'Shamar', 'payments')
    } else if (x.by) C.tellAdmins?.(`${approve ? '✅ Approved' : '❌ Not approved'}: ${x.price} asked by ${x.by}`, 'Mini Wallet', 'ff:topups')
    return { ok: true, balance }
  },
}

/** Notification on one phone, also when the app is closed (the app joins the topic dev_<device id>). */
function notify(device, title, text, open = '') {
  if (!device) return
  Promise.resolve(C.sendFcmTopic?.(`dev_${device}`, { type: 'notice', title, body: text.slice(0, 180), open, at: String(now()) }))
    .then((ok) => { if (!ok) console.log(`[push] not sent: ${title}`) })
    .catch((e) => console.log(`[push] ${title}: ${e?.name || 'Error'}`))
}

/** Admin routes (the admin key is already checked). Returns true when handled. */
export async function adminExtra(req, res, url) {
  const p = url.pathname
  const send = C.send
  const mineRoute = p === '/admin/paycfg' || p === '/admin/logo' || p === '/admin/sales' || p.startsWith('/admin/payments') || p.startsWith('/admin/support') || p === '/admin/wallet' || p === '/admin/wallet/adjust' || p === '/admin/device/free' || p === '/admin/device/resets'
  if (!mineRoute) return false
  const q = Object.fromEntries(url.searchParams)
  const body = req.method === 'POST' ? await C.readBody(req, p === '/admin/logo' ? 4_000_000 : 40_000) : q

  if (p === '/admin/paycfg') {
    if (req.method === 'POST') {
      for (const k of ['holder', 'account', 'bank', 'branch', 'note']) if (body[k] != null) pay.bank[k] = String(body[k]).slice(0, k === 'note' ? 300 : 80)
      if (body.bankOn != null) pay.bankOn = !!body.bankOn
      if (Array.isArray(body.methods)) {
        pay.methods = body.methods.slice(0, 20).map((m) => ({
          id: String(m.id || '').replace(/[^a-z0-9]/gi, '').slice(0, 12) || id8(),
          name: String(m.name || '').trim().slice(0, 40),
          kind: KINDS.includes(m.kind) ? m.kind : 'other',
          details: String(m.details || '').slice(0, 800),
          note: String(m.note || '').slice(0, 300),
          needSlip: m.needSlip !== false,
          on: m.on !== false,
        })).filter((m) => m.name)
      }
      savePay()
    }
    return send(res, 200, { ok: true, bank: pay.bank, bankOn: pay.bankOn !== false, methods: pay.methods || [], offers: C.getOffers() }), true
  }
  if (p === '/admin/logo') {
    if (req.method === 'POST') {
      if (body.remove) {
        if (pay.logo?.file) { try { fs.unlinkSync(path.join(upDir(), pay.logo.file)) } catch {} }
        pay.logo = { file: '', v: now() }
      } else {
        const r = savePicture(body.image, 'logo')
        if (r.error) return send(res, 400, { error: r.error, message: 'Choose a PNG, JPG or WebP picture (up to 3 MB).' }), true
        if (pay.logo?.file) { try { fs.unlinkSync(path.join(upDir(), pay.logo.file)) } catch {} }
        pay.logo = { file: r.name, v: now() }
      }
      savePay()
    }
    return send(res, 200, { ok: true, has: !!pay.logo?.file, v: pay.logo?.v || 0 }), true
  }
  if (p === '/admin/sales') {
    // approved payments between two dates (ms or YYYY-MM-DD, Sri Lanka day), money = the first number in the price text
    const off = (+process.env.TZ_OFFSET_MIN || 330) * 60_000
    const day = (t) => new Date(t + off).toISOString().slice(0, 10)
    const toMs = (v, end) => { const t = /^\d{4}-\d{2}-\d{2}$/.test(String(v || '')) ? Date.parse(v + 'T00:00:00Z') - off + (end ? 86400_000 - 1 : 0) : +v; return Number.isFinite(t) && t > 0 ? t : 0 }
    const from = toMs(q.from, false) || 0, to = toMs(q.to, true) || now()
    const money = (x) => { const m = /[0-9][0-9,]*(\.[0-9]+)?/.exec(String(x || '')); return m ? parseFloat(m[0].replace(/,/g, '')) : 0 }
    const rows = pay.payments.filter((x) => !x.by && x.status === 'approved' && (x.decided || x.created) >= from && (x.decided || x.created) <= to)
    const by = (keyf) => { const o = {}; for (const x of rows) { const k = keyf(x) || '-'; const e = (o[k] ||= { count: 0, total: 0 }); e.count++; e.total += money(x.price) } return Object.entries(o).map(([name, v]) => ({ name, ...v })).sort((a, b) => b.total - a.total) }
    const byDay = by((x) => day(x.decided || x.created)).sort((a, b) => a.name.localeCompare(b.name))
    const total = rows.reduce((t, x) => t + money(x.price), 0)
    const pending = pay.payments.filter((x) => !x.by && x.status === 'pending')
    return send(res, 200, { ok: true, from, to, count: rows.length, total, avg: rows.length ? total / rows.length : 0, byOffer: by((x) => x.offer), byMethod: by((x) => x.method || 'Bank transfer'), byDay, pending: { count: pending.length, total: pending.reduce((t, x) => t + money(x.price), 0) }, today: day(now()) }), true
  }
  // wallets: look one up by number / phone id (or list the biggest), give or take money
  if (p === '/admin/wallet') {
    const s = String(q.q || '').trim()
    let devices = []
    if (s) {
      devices = /^\+?[\d\s-]{9,16}$/.test(s) ? (C.devicesForNumber?.(s) || []) : [s]
    }
    const rows = (s ? devices.map((d) => ({ device: d, ...walletOf(d) })) : walletsAll().sort((a, b) => b.balance - a.balance).slice(0, 100).map((r) => ({ ...r, ...walletOf(r.device) })))
      .map((r) => ({ device: r.device, number: C.deviceNumber?.(r.device) || '', balance: r.balance, history: r.log.slice(-30).reverse() }))
    return send(res, 200, { wallets: rows, currency: WALLET_CURRENCY }), true
  }
  if (p === '/admin/wallet/adjust' && req.method === 'POST') {
    const out = walletAdjust(String(body.device || ''), body.amount, String(body.note || '').slice(0, 40))
    if (out.error) return send(res, 400, out), true
    if (+body.amount > 0) notify(String(body.device), 'Wallet topped up', `${WALLET_CURRENCY} ${+body.amount} was added to your wallet.`, 'wallet')
    return send(res, 200, out), true
  }
  if (p === '/admin/payments') {
    const st = String(q.status || '')
    const list = pay.payments.filter((x) => !st || x.status === st).sort((a, b) => b.created - a.created).slice(0, 500)
    const counts = { pending: 0, approved: 0, rejected: 0 }
    for (const x of pay.payments) counts[x.status] = (counts[x.status] || 0) + 1
    return send(res, 200, { payments: list, counts }), true
  }
  if (p === '/admin/payments/slip') {
    const x = pay.payments.find((y) => y.id === q.id)
    if (!x) return send(res, 404, { error: 'not_found' }), true
    return sendPicture(res, x.slip), true
  }
  if (p === '/admin/payments/decide' && req.method === 'POST') {
    const x = pay.payments.find((y) => y.id === String(body.id || ''))
    if (!x) return send(res, 404, { error: 'not_found', message: 'Payment not found.' }), true
    if (x.status !== 'pending') return send(res, 409, { error: 'done', message: 'This payment was already checked.' }), true
    if (x.type === 'mini') {
      const out = miniTopups.decide(x.id, body.approve === true, String(body.reason || ''), '')
      return send(res, out.error ? out.http || 400 : 200, out), true
    }
    x.decided = now()
    if (body.approve && x.type === 'topup') {
      const w = walletCredit(x.device, x.amount, 'Wallet top-up', x.id, x.ref)
      if (w.error) { x.decided = 0; return send(res, 400, { error: w.error, message: 'Could not add the money to the wallet.' }), true }
      x.status = 'approved'
      savePay()
      notify(x.device, 'Wallet topped up', `${WALLET_CURRENCY} ${x.amount} was added to your wallet. Thank you!`, 'wallet')
      return send(res, 200, { ok: true, balance: w.balance }), true
    }
    if (body.approve) {
      x.status = 'approved'
      const plan = C.addDays(x.number, x.days, true, !x.feats && x.tier === 'premium' ? 'premium' : undefined, x.device, x.feats)   // the days go to the phone (every number it links)
      if (x.promo) promoUse(x.device, 'slip')
      const linked = x.number || C.deviceNumber(x.device)
      if (linked) C.startIfLinked?.(linked)
      savePay()
      notify(x.device, 'Payment approved', `${x.days} days were added to your bot. Thank you!`, 'bots')
      return send(res, 200, { ok: true, plan }), true
    }
    x.status = 'rejected'
    x.reason = String(body.reason || 'The payment could not be confirmed.').slice(0, 200)
    if (x.promo) promoHold(x.device, false)
    savePay()
    notify(x.device, x.type === 'topup' ? 'Top-up not approved' : 'Payment not approved', x.reason, x.type === 'topup' ? 'wallet' : 'bots')
    return send(res, 200, { ok: true }), true
  }
  if (p === '/admin/support') {
    const st = String(q.status || '')
    const list = sup.threads.filter((t) => !st || t.status === st).sort((a, b) => b.updated - a.updated).slice(0, 500).map((t) => pubThread(t))
    const unread = sup.threads.reduce((a, t) => a + (t.unreadAdmin ? 1 : 0), 0)
    return send(res, 200, { threads: list, unread, subjects: SUBJECTS }), true
  }
  if (p === '/admin/support/thread') {
    const t = sup.threads.find((x) => x.id === q.id)
    if (!t) return send(res, 404, { error: 'not_found' }), true
    if (t.unreadAdmin) { t.unreadAdmin = 0; saveSup() }
    return send(res, 200, { thread: { ...pubThread(t, true), info: t.info || '' } }), true
  }
  if (p === '/admin/support/img') {
    const t = sup.threads.find((x) => x.id === q.id)
    if (!t || !t.messages.some((m) => m.img === q.name)) return send(res, 404, { error: 'not_found' }), true
    return sendPicture(res, q.name), true
  }
  if ((p === '/admin/support/reply' || p === '/admin/support/close' || p === '/admin/support/delete') && req.method === 'POST') {
    const i = sup.threads.findIndex((x) => x.id === String(body.id || ''))
    if (i < 0) return send(res, 404, { error: 'not_found' }), true
    const t = sup.threads[i]
    if (p.endsWith('/reply')) {
      const text = String(body.text || '').trim()
      if (!text) return send(res, 400, { error: 'empty', message: 'Write a reply.' }), true
      addMsg(t, 'admin', text)
      if (body.close) t.status = 'closed'
      // push a background notification to this phone, even if the app is closed
      notify(t.device, 'Local Team replied', text, 'support')
    } else if (p.endsWith('/close')) t.status = 'closed'
    else sup.threads.splice(i, 1)
    saveSup()
    return send(res, 200, { ok: true }), true
  }
  if (p === '/admin/device/resets' && req.method === 'POST') {
    // gives one phone ONE more "change number" (each press +1, max 3), whether or not it has a number or a plan
    const dev = String(body.device || '').slice(0, 80)
    if (!dev) return send(res, 400, { error: 'no_device' }), true
    C.clearDeviceResets(dev)
    // the answer also lands in the phone's Help chat (latest help thread, reopened), plus a notification that opens it
    const msg = '✅ The Local Team gave you one more number change. You can change your number now.'
    const th = sup.threads.filter((t) => t.device === dev && t.type === 'help').sort((a, b) => b.updated - a.updated)[0]
    if (th) { addMsg(th, 'admin', msg); th.status = 'open'; saveSup() }
    notify(dev, 'Local Team replied', msg, 'support')
    return send(res, 200, { ok: true, resetsLeft: C.deviceResetsLeft(dev) }), true
  }
  if (p === '/admin/device/free' && req.method === 'POST') {
    // Free one phone, or every phone tied to a number, so it can link a different number.
    // Also confirm the action in the user's Help chat and with a push notification.
    // By old number: every phone that used it (even one that already used all 3 links) is freed and gets 3 fresh resets.
    // Only the phone is freed: the number's bot, plan and data are not touched.
    const devices = body.number
      ? C.devicesForNumber(String(body.number))
      : [String(body.device || '').slice(0, 80)].filter(Boolean)
    let freed = 0
    const freedDevices = []
    for (const dev of devices) {
      if (!C.freeDevice(dev)) continue
      freed++
      freedDevices.push(dev.slice(0, 10))
      const msg = '✅ The Local Team reset your phone. You can now link a different WhatsApp number.'
      const th = sup.threads.filter((t) => t.device === dev && t.type === 'help').sort((a, b) => b.updated - a.updated)[0]
      if (th) { addMsg(th, 'admin', msg); th.status = 'open'; saveSup() }
      notify(dev, 'Local Team', msg, 'support')
    }
    if (body.number && !freed) return send(res, 404, { error: 'not_found', message: 'No phone has used this number.' }), true
    return send(res, 200, { ok: true, freed, devices: freedDevices, resetsLeft: 3 }), true
  }
  return false
}

// ---------------- admin: one bot's account details (no WhatsApp message content) ----------------
export function accountExtra(n, devices) {
  const pays = pay.payments.filter((p) => p.number === n).sort((a, b) => b.created - a.created).slice(0, 20).map(pubPay)
  const ts = sup.threads.filter((t) => devices.includes(t.device) || (t.number && t.number === n))
  return {
    payments: pays,
    support: {
      total: ts.length,
      open: ts.filter((t) => t.status === 'open').length,
      threads: ts.sort((a, b) => b.updated - a.updated).slice(0, 10).map((t) => ({ id: t.id, type: t.type, subject: t.subject, status: t.status, updated: t.updated, unreadAdmin: t.unreadAdmin || 0 })),
    },
  }
}

/** Public: the app logo the admin picked (404 when none) and its version. */
export function logoRoute(req, res, url) {
  if (url.pathname === '/api/logo/info') return C.send(res, 200, { has: !!pay.logo?.file, v: pay.logo?.v || 0 }), true
  if (url.pathname !== '/api/logo') return false
  if (!pay.logo?.file) return C.send(res, 404, { error: 'none' }), true
  const safe = path.basename(pay.logo.file)
  const p = path.join(upDir(), safe)
  if (!fs.existsSync(p)) return C.send(res, 404, { error: 'none' }), true
  const type = safe.endsWith('.png') ? 'image/png' : safe.endsWith('.webp') ? 'image/webp' : 'image/jpeg'
  res.writeHead(200, { 'Content-Type': type, 'Cache-Control': 'public, max-age=86400' })
  fs.createReadStream(p).pipe(res)
  return true
}

/** Help chats or payments on this phone? (devkey.js) */
export const supportUsed = (d) => sup.threads.some((t) => t.device === d) || pay.payments.some((p) => p.device === d)
