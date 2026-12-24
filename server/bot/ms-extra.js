// =====================================================================
//  Zanebot: plan payments (bank slip + reference number) and in-app support (Report a problem + Help chat).
//  Data: <data dir>/payments.json, <data dir>/support.json, pictures in <data dir>/uploads/.
// =====================================================================
import { aiReady, supportAnswer, wantsHuman, helloText, handText } from './support-ai.js'
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { walletOf, walletCredit, walletAdjust, walletsAll, walletBuy, walletBuyDays, packMax, packPrice, packDays, PICK_MAX, claimNumber, giftStatus, planOfDevice, packageOfDevice, FEATURES, priceAmount, findOffer, promoStatus, promoCheck, promoPrice, promoHold, promoUse, numberOwner, isAcc, WALLET_CURRENCY, WALLET_MIN_TOPUP, WALLET_MAX_TOPUP } from './plans.js'

const ACC = Symbol.for('account')   // set by server.js on a request: the account it is logged in with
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
  // help chats belong to the email account. The ones from before: to the account that holds their number, else to the first
  // account of that phone (never to whoever logs in there next).
  if (!sup.byAcc) {
    for (const t of sup.threads) {
      const a = [numberOwner(t.number || ''), C.ownerOf?.(t.device)].find(isAcc)
      if (a && !t.acc) t.acc = a
    }
    sup.byAcc = true
    if (sup.threads.length) saveSup()
  }
}
/** Who the chat belongs to: the account it was written from, or the phone when nobody was logged in. */
const whose = (t) => t.acc || t.device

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
const lastOf = (n) => pay.payments.filter((p) => p.number === n).sort((a, b) => b.created - a.created)[0] || null
/** The last plan payment: of the number, or of this phone when no number is linked. */
const lastFor = (n, dev) => (n ? lastOf(n) : pay.payments.filter((p) => !p.number && own(p) === dev && p.type !== 'topup').sort((a, b) => b.created - a.created)[0] || null)
/** The account (or phone) a payment belongs to: what was sent before the account update moved along. */
const own = (p) => p.acc || C.ownerOf(p.device)
/** What an account put into its wallet and bought since then: approved top-ups, wallet purchases and approved slips. */
export function paidSince(acc, since) {
  const log = walletOf(acc).log.filter((e) => e.at >= since), sum = (l) => Math.round(l.reduce((a, x) => a + x.amount, 0) * 100) / 100
  const buys = log.filter((e) => e.type === 'purchase').map((e) => ({ name: e.title, amount: Math.abs(e.amount), at: e.at }))
  for (const x of pay.payments) if (x.type !== 'topup' && x.status === 'approved' && x.created >= since && own(x) === acc) buys.push({ name: `${x.offer} plan (slip)`, amount: priceAmount(x.price), at: x.decided || x.created })
  return { deposited: sum(log.filter((e) => e.type === 'topup')), spent: sum(buys), buys: buys.sort((a, b) => b.at - a.at) }
}
const moneyOps = new Map()
const pubOffers = () => C.getOffers().filter((o) => !o.feats || o.feats.length).map((o) => ({ ...o, amount: priceAmount(o.price), maxDays: packMax(o) }))
const pubPay = (p) => p && ({ type: p.type || 'plan', amount: p.amount || 0, id: p.id, status: p.status, reason: p.reason || '', offer: p.offer, days: p.days, price: p.price, method: p.method || '', ref: p.ref, created: p.created, decided: p.decided || 0 })

/** The app may pay for a number when it owns the bot (token), or when this phone is tied to that number. */
function mayPay(body) {
  const n = C.cleanNumber(body.number)
  if (!/^\d{9,15}$/.test(n)) return ''
  const meta = C.readMeta(n)
  const d0 = String(body.device || '')
  if (meta?.acc && meta.acc !== d0 && !body[Symbol.for('webPay')]) return ''   // linked with another account, or logged out of it
  if (meta && C.tokenOk(n, meta, body.token)) return n
  // web app, number not linked yet: anyone may SEND a payment for a number (set in server.js; a request body cannot hold a symbol)
  if (body[Symbol.for('webPay')]) return n
  const dev = String(body.device || body.did || '')
  if (dev && (C.deviceNumber(dev) === n || C.devicesOf?.(n)?.includes(dev))) return n
  return ''
}

// ---------------- support ----------------
const BAD_PIC = { error: 'bad_picture', message: 'That photo cannot be used. Send a JPG, PNG or WebP picture.' }
const SUBJECTS = ['Bot not working', 'Payment or plan', 'Video download', 'App problem', 'Other']
// Auto-reply sent the moment someone opens a help chat, so they are never left waiting with no answer.
const WELCOME_SUPPORT = '👋 Welcome to support! Thanks for reaching out. Tell us what you need and the team will reply here as soon as possible. 💬'
const pubThread = (t, withMsgs) => ({
  id: t.id, type: t.type, subject: t.subject, status: t.status, created: t.created, updated: t.updated,
  ai: !!t.bot && !t.human, number: t.number || '', device: t.device, unread: t.unreadUser || 0, unreadAdmin: t.unreadAdmin || 0,
  last: t.messages.length ? { from: t.messages.at(-1).from, text: t.messages.at(-1).text, at: t.messages.at(-1).at } : null,
  ...(withMsgs ? { messages: t.messages } : {})
})
/** For the user's own app: without the phone id. */
const userThread = (t, withMsgs) => { const { device, ...out } = pubThread(t, withMsgs); return out }
function addMsg(t, from, text, img, ai = false) {
  t.messages.push({ from, text: String(text || '').slice(0, 2000), img: img || '', at: now(), ...(ai ? { ai: true } : {}) })
  if (t.messages.length > 300) t.messages.splice(0, t.messages.length - 300)
  t.updated = now()
  if (from === 'user') t.unreadAdmin = (t.unreadAdmin || 0) + 1
  else t.unreadUser = (t.unreadUser || 0) + 1
}

const tellTeam = (t, text) => C.tellAdmins?.(`${t.type === 'help' ? '💬 Help chat' : '💬 ' + t.subject}: ${(text || 'Photo').slice(0, 120)}`, 'Shamar', 'inbox:' + t.id)
/** From here on people answer this chat, the AI stays quiet. */
function handOver(t, say, tech = false) {
  if (t.human) return
  t.human = true
  t.tech = tech      // only because the AI could not be reached: it may try again with the next message
  const asked = t.messages.filter((m) => m.from === 'user').at(-1)?.text || ''
  if (!tech || !isHand(t.messages.filter((m) => m.from === 'admin').at(-1))) addMsg(t, 'admin', say || handText(asked, t.lang), '', true)   // said once is enough
  t.unreadAdmin = Math.max(1, t.unreadAdmin || 0)
  saveSup()
  C.tellAdmins?.(`👤 Needs you: ${(asked || 'Photo').slice(0, 120)}`, 'Shamar', 'inbox:' + t.id)
}
const answering = new Set()
// who is typing right now, for a few seconds after each key ('<thread>:user' / '<thread>:admin'); only in memory
const typingAt = new Map()
const setTyping = (id, who) => { typingAt.set(`${id}:${who}`, now()); if (typingAt.size > 500) for (const [k, v] of typingAt) if (now() - v > 6000) typingAt.delete(k) }
const isTyping = (id, who) => now() - (typingAt.get(`${id}:${who}`) || 0) < 6000
/** What the server itself knows about the customer of this chat, for the AI: nothing here comes from what they typed. */
export function customerFacts(t) {
  let bot = null
  try { bot = C.botOfDevice?.(whose(t)) || null } catch {}
  const me = own(t), plan = planOfDevice(me), left = (plan?.until || 0) - now(), out = []
  const long = (ms) => ms > 48 * 3600_000 ? `${Math.floor(ms / 86400_000)} days` : `${Math.max(1, Math.ceil(ms / 3600_000))} hours`
  const exact = (ms) => { const m = Math.max(1, Math.floor(ms / 60_000)), d = Math.floor(m / 1440), h = Math.floor(m / 60) % 24; return d ? `${d} days and ${h} hours` : h ? `${h} hours and ${m % 60} minutes` : `${m} minutes` }
  const at = (ms) => new Date(ms).toLocaleString('en-GB', { timeZone: 'Asia/Colombo', weekday: 'short', day: 'numeric', month: 'short', year: 'numeric', hour: 'numeric', minute: '2-digit', hour12: true })
  const cash = (v) => `${WALLET_CURRENCY} ${Number(v || 0).toLocaleString('en-US', { maximumFractionDigits: 2 })}`
  out.push(`Now: ${at(now())} (Sri Lanka)`)
  const parts = Object.entries(packageOfDevice(me)).filter(([, end]) => end > now())
  if (bot?.plan?.type === 'free') out.push('Plan: free for ever for their number, it does not end')
  else if (left > 0 && !plan.pkg) out.push(`Plan: ${plan.type === 'trial' ? 'free trial' : plan.tier ? 'Pro (everything)' : 'WhatsApp bot time (not Pro)'}, exactly ${exact(left)} left, ends ${at(plan.until)}`)
  for (const [k, end] of parts) out.push(`Package part "${FEATURES.find((f) => f[0] === k)?.[1] || k}": ${exact(end - now())} left, ends ${at(end)}`)
  if (bot?.plan?.type !== 'free' && !(left > 0) && !parts.length) out.push(plan?.until ? `Plan: ended on ${at(plan.until)}, nothing active now` : 'Plan: none, nothing active now')
  try {
    const b = bot
    if (b) out.push('WhatsApp bot: ' + (!b.linked ? 'no number linked in this account' : `number ending in ${b.end}, ` + (b.off ? 'turned off by the Local Team (forward)' : { connected: 'connected and running now', stopped: 'linked, but not running now', unlinked: 'not linked any more: it has to be linked again', pairing: 'waiting for the pairing code to be typed in WhatsApp' }[b.status] || 'connecting again right now')))
    const off = C.toolsOff?.() || []
    if (off.length) out.push('Tools the team has turned off for everyone now: ' + off.join(', '))
    const w = walletOf(me)
    out.push(`Wallet balance: ${cash(w.balance)}`)
    const logs = (w.log || []).slice().sort((a, b) => (b.at || 0) - (a.at || 0)).slice(0, 3)
    if (logs.length) out.push('Last wallet entries: ' + logs.map((x) => `${String(x.title || x.type || 'entry').replace(/\s+/g, ' ').slice(0, 50)}: ${x.amount < 0 ? 'paid' : 'added'} ${cash(Math.abs(x.amount))} (${at(x.at)})`).join('; '))
    const p = pay.payments.filter((x) => own(x) === me).sort((a, b) => b.created - a.created)[0]
    if (p && now() - p.created < 30 * 86400_000) out.push(`Last ${p.type === 'topup' ? 'wallet top-up' : 'payment'}: ${p.amount ? cash(p.amount) + ', ' : ''}${({ pending: 'waiting for the check of the Local Team', approved: 'approved', rejected: 'rejected' }[p.status] || p.status)}, sent ${long(now() - p.created)} ago${p.status === 'rejected' && p.reason ? `, reason: ${String(p.reason).replace(/\s+/g, ' ').slice(0, 120)}` : ''}`)
  } catch {}
  return out.join('\n')
}
/** The AI gave up only for a technical reason, nobody of the team has written since, and it works again. */
const isHand = (m) => !!m?.ai && m.text.startsWith('👤')
const canRetry = (t) => t.bot && t.human && t.status !== 'closed' && aiReady() && !t.messages.some((m) => m.from === 'admin' && !m.ai) &&
  (t.tech === true || (t.tech === undefined && t.created < Date.parse('2026-12-23T20:30:00Z') && isHand(t.messages.filter((m) => m.ai).at(-1)) && !t.messages.some((m) => m.from === 'user' && wantsHuman(m.text))))   // older chats: handed over while the key did not work
/** A new message of the customer: the AI answers it in the background, or the team is told. */
async function answer(t) {
  const lastUser = () => t.messages.at(-1)?.from === 'user' ? t.messages.at(-1) : null
  if (canRetry(t)) { t.human = false; t.tech = false }
  if (!t.bot || t.human || t.status === 'closed') return tellTeam(t, lastUser()?.text)
  if (wantsHuman(lastUser()?.text)) return handOver(t)
  if (!aiReady()) return handOver(t, '', true)
  if (answering.has(t.id)) return   // the running one looks again when it is done
  answering.add(t.id)
  try {
    while (!t.human && t.status !== 'closed' && lastUser()) {
      const seen = t.messages.at(-1)
      let r = null
      try {
        r = await supportAnswer({
          who: t.device, messages: t.messages, offers: pubOffers(), methods: pubMethods().map((m) => m.name),
          mine: `App: ${/^ios-/.test(t.device) ? 'iPhone' : 'Android'} ${/v[\d.]{1,12}/.exec(t.info || '')?.[0] || ''}\n${customerFacts(t)}`, lang: t.lang, notes: sup.notes || '',
          readImg: (name) => { try { return fs.readFileSync(path.join(upDir(), path.basename(name))) } catch { return null } }
        })
      } catch (e) { console.log('[support ai] ' + String(e?.message || 'error').slice(0, 140)) }
      if (t.human || t.status === 'closed' || !sup.threads.includes(t)) return   // the team was faster
      if (t.messages.at(-1) !== seen) continue       // more was written meanwhile: answer all of it together
      if (!r || r.forward) return handOver(t, r?.reply, !r)
      // the first answer also says that it is an AI: one message, not a greeting and an answer
      const first = !t.messages.some((m) => m.ai && !isHand(m))
      addMsg(t, 'admin', (first ? helloText(seen.text, t.lang) + '\n\n' : '') + r.reply, '', true)
      t.unreadAdmin = 0
      if (r.done) { t.status = 'closed'; t.bye = true }   // they said goodbye
      saveSup()
    }
  } finally { answering.delete(t.id) }
}
const answerSoon = (t) => { answer(t).catch((e) => console.log('[support ai] ' + (e?.name || 'Error'))) }

/** App routes. Returns true when handled. */
export async function appExtra(req, res, url, body) {
  const p = url.pathname
  const send = C.send
  const dev = String(body.device || '').slice(0, 80)

  // ---- payments ----
  if (p === '/api/pay/info') {
    const n = C.cleanNumber(body.number)
    return send(res, 200, {
      offers: pubOffers(), dayPrice: C.dayPrice?.() || {}, dayMax: PICK_MAX, bank: pay.bank, methods: pubMethods(),
      plan: n && mayPay(body) ? C.planOf(n) : null, promo: promoStatus(dev).promo,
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
    const days = packDays(o, body.days)
    if (!days) return send(res, 400, { error: 'bad_days', message: `Choose ${o.days} to ${packMax(o)} days.` }), true
    const ref = cleanRef(body.ref)
    if (ref.length < 4) return send(res, 400, { error: 'bad_ref', message: 'Enter the reference number from your payment.' }), true
    if (refUsed(ref)) return send(res, 409, { error: 'ref_used', message: 'This reference number was already used. Check it and try again.' }), true
    const last = lastFor(n, dev)
    if (last && last.status === 'pending') return send(res, 409, { error: 'pending', message: 'Your last payment is still being checked.' }), true
    const inText = (v) => String(o.price).replace(/\d[\d,]*(?:\.\d+)?/, String(v))
    let price = days === o.days ? o.price : inText(packPrice(o, days)), promo = null
    if (body.promo) {
      promo = promoCheck(dev, body.promo)
      if (promo.error) return send(res, 400, promo), true
      const a = packPrice(o, days)
      if (a > 0) price = inText(promoPrice(a, promo.percent))
    }
    const methods = pubMethods()
    const method = methods.find((m) => m.id === String(body.method || '')) || methods[0] || { id: 'bank', name: 'Bank transfer', needSlip: true }
    let slipName = ''
    if (method.needSlip !== false || body.slip) {
      const pic = savePicture(body.slip, 'slip')
      if (pic.error) return send(res, 400, { error: pic.error, message: 'Add a clear photo of your payment slip.' }), true
      slipName = pic.name
    }
    const rec = { id: id8(), number: n, device: dev, email: C.accountEmail(dev), phone: String(body.phone || ''), offer: o.name, days, price, tier: o.tier, feats: o.feats || null, ref, slip: slipName, method: method.name, status: 'pending', created: now() }
    if (promo) { rec.promo = promo.code; rec.percent = promo.percent; promoHold(dev, true) }
    pay.payments.push(rec)
    savePay()
    C.tellAdmins?.(`💳 New payment (${method.name}): ${rec.email || (n ? '+' + n : 'phone ' + dev.slice(0, 8))} · ${o.name} (${days} days${price ? ', ' + price : ''}${promo ? `, promo -${promo.percent}%` : ''}) · ref ${ref}. Open Shamar to check it.`, 'Shamar', 'payments')
    return send(res, 200, { ok: true, last: pubPay(rec) }), true
  }


  // ---- wallet (money belongs to the ACCOUNT the app is logged in with) ----
  if (p === '/api/wallet' || p === '/api/wallet/topup' || p === '/api/wallet/buy') {
    if (dev.length < 8) return send(res, 400, { error: 'no_device', message: 'Device missing.' }), true
    const wInfo = () => {
      const w = walletOf(dev)
      const g = giftStatus(dev)
      const rows = w.log.map((e) => ({ id: e.id, at: e.at, type: e.type, title: e.title, amount: e.amount, days: e.days || 0, balance: e.bal, status: 'done', ref: e.ref || '' }))
      for (const x of pay.payments) {
        if (own(x) !== dev) continue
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
        pendingTopup: pay.payments.some((x) => own(x) === dev && x.type === 'topup' && x.status === 'pending'),
        plan: { ...planOfDevice(dev), now: now() }, history: rows.slice(0, 300) }
    }
    if (p === '/api/wallet') return send(res, 200, wInfo()), true
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    if (p === '/api/wallet/buy') {
      const out = body.what ? walletBuyDays(dev, String(body.what), body.days, Number(C.dayPrice?.()[String(body.what)]) || 0, body.price, body.promo)
        : walletBuy(dev, body.offer, body.offerId, body.promo, body.days, body.price)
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
    const ref = cleanRef(body.ref)
    if (ref.length < 4) return send(res, 400, { error: 'bad_ref', message: 'Enter the reference number from your payment.' }), true
    if (refUsed(ref)) return send(res, 409, { error: 'ref_used', message: 'This reference number was already used. Check it and try again.' }), true
    if (pay.payments.some((x) => own(x) === dev && x.type === 'topup' && x.status === 'pending')) return send(res, 409, { error: 'pending', message: 'Your last top-up is still being checked.' }), true
    const methods = pubMethods()
    const method = methods.find((m) => m.id === String(body.method || '')) || methods[0] || { id: 'bank', name: 'Bank transfer', needSlip: true }
    let slipName = ''
    if (method.needSlip !== false || body.slip) {
      const pic = savePicture(body.slip, 'slip')
      if (pic.error) return send(res, 400, { error: pic.error, message: 'Add a clear photo of your payment slip.' }), true
      slipName = pic.name
    }
    const rec = { id: id8(), type: 'topup', amount, number: '', device: dev, email: C.accountEmail(dev), phone: String(body.phone || ''), offer: 'Wallet top-up', days: 0, price: `${WALLET_CURRENCY} ${amount}`, ref, slip: slipName, method: method.name, status: 'pending', created: now() }
    pay.payments.push(rec)
    savePay()
    C.tellAdmins?.(`💰 Wallet top-up (${method.name})${rec.email ? ' from ' + rec.email : ''}: ${WALLET_CURRENCY} ${amount} · ref ${ref}. Open Shamar to check it.`, 'Shamar', 'payments')
    return send(res, 200, { ok: true, ...wInfo() }), true
  }

  // ---- support ----
  if (!p.startsWith('/api/support/')) return false
  if (!dev) return send(res, 400, { error: 'no_device' }), true
  // another email on the same phone starts with an empty Help page; the same email finds its chats on every phone
  const acc = body[ACC] || ''
  if (acc) {   // written on this phone before logging in (for example "I cannot log in"): goes along with the login
    let moved = false
    for (const t of sup.threads) if (!t.acc && t.device === dev) { t.acc = acc; moved = true }
    if (moved) saveSup()
  }
  const isMine = (t) => acc ? t.acc === acc : !t.acc && t.device === dev
  const mine = (id) => sup.threads.find((t) => t.id === String(id || '') && isMine(t))
  if (p === '/api/support/subjects') return send(res, 200, { subjects: SUBJECTS }), true
  if (p === '/api/support/list') {
    return send(res, 200, { threads: sup.threads.filter(isMine).sort((a, b) => b.updated - a.updated).map((t) => userThread(t)) }), true
  }
  if (p === '/api/support/new' && req.method === 'POST') {
    const type = body.type === 'help' ? 'help' : 'report'
    const text = String(body.text || '').trim()
    if (!text && !body.image) return send(res, 400, { error: 'empty', message: 'Write your message.' }), true
    const open = sup.threads.filter((t) => isMine(t) && t.status === 'open')
    if (open.length >= 5) return send(res, 429, { error: 'too_many', message: 'You already have 5 open messages. Wait for a reply first.' }), true
    if (type === 'help') {
      const h = open.find((t) => t.type === 'help')
      if (h) {
        let img = ''
        if (body.image) { const r = savePicture(body.image, 'sup'); if (r.error) return send(res, 400, BAD_PIC), true; img = r.name }
        addMsg(h, 'user', text, img); saveSup(); answerSoon(h); return send(res, 200, { ok: true, thread: userThread(h, true) }), true
      }
    }
    let img = ''
    if (body.image) { const r = savePicture(body.image, 'sup'); if (r.error) return send(res, 400, BAD_PIC), true; img = r.name }
    const t = {
      id: id8(), type, device: dev, ...(acc ? { acc } : {}), number: C.cleanNumber(body.number || ''),
      subject: type === 'help' ? 'Help' : (SUBJECTS.includes(body.subject) ? body.subject : 'Other'),
      info: String(body.info || '').slice(0, 300), lang: ['en', 'si', 'singlish', 'ta', 'tanglish'].includes(body.lang) ? body.lang : '', status: 'open', created: now(), updated: now(), messages: []
    }
    // with the AI on, its first answer says that it is one
    if (type === 'help' && aiReady()) t.bot = true
    addMsg(t, 'user', text, img)
    if (type === 'help' && !t.bot) addMsg(t, 'admin', WELCOME_SUPPORT)
    sup.threads.push(t)
    if (sup.threads.length > 3000) sup.threads.splice(0, sup.threads.length - 3000)
    saveSup()
    if (t.bot) answerSoon(t)
    else C.tellAdmins?.(`📩 New ${type === 'help' ? 'help message' : 'report (' + t.subject + ')'}: ${text.slice(0, 120)}`, 'Shamar', 'inbox:' + t.id)
    return send(res, 200, { ok: true, thread: userThread(t, true) }), true
  }
  if (p === '/api/support/thread') {
    const t = mine(body.id)
    if (!t) return send(res, 404, { error: 'not_found' }), true
    if (t.unreadUser) { t.unreadUser = 0; saveSup() }
    return send(res, 200, { thread: { ...userThread(t, true), typing: answering.has(t.id) || isTyping(t.id, 'admin') } }), true
  }
  if (p === '/api/support/typing' && req.method === 'POST') {
    const t = mine(body.id)
    if (t && t.status !== 'closed') setTyping(t.id, 'user')
    return send(res, 200, { ok: true }), true
  }
  if (p === '/api/support/send' && req.method === 'POST') {
    const t = mine(body.id)
    if (!t) return send(res, 404, { error: 'not_found' }), true
    const text = String(body.text || '').trim()
    let img = ''
    if (body.image) { const r = savePicture(body.image, 'sup'); if (r.error) return send(res, 400, BAD_PIC), true; img = r.name }
    if (!text && !img) return send(res, 400, { error: 'empty' }), true
    if (t.status === 'closed' && t.bye) { t.status = 'open'; t.bye = false }   // the helper closed it after a goodbye: writing opens it again
    if (t.status === 'closed') return send(res, 403, { error: 'closed', message: 'The Local Team closed this chat. Start a new message if you need more help.' }), true
    addMsg(t, 'user', text, img)
    typingAt.delete(t.id + ':user')
    saveSup()
    answerSoon(t)
    return send(res, 200, { ok: true, thread: userThread(t, true) }), true
  }
  // the "talk to the team" button
  if (p === '/api/support/human' && req.method === 'POST') {
    const t = mine(body.id)
    if (!t) return send(res, 404, { error: 'not_found' }), true
    if (t.bot && t.status !== 'closed') handOver(t)
    return send(res, 200, { ok: true, thread: userThread(t, true) }), true
  }
  if (p === '/api/support/img') {
    const t = mine(body.id)
    if (!t || !t.messages.some((m) => m.img === body.name)) return send(res, 404, { error: 'not_found' }), true
    return sendPicture(res, body.name), true
  }
  return send(res, 404, { error: 'not_found' }), true
}

/** Notification on one phone, also when the app is closed (the app joins the topic dev_<device id>). */
function notify(device, title, text, open = '') {
  if (!device) return
  Promise.resolve(C.sendFcmTopic?.(`dev_${device}`, { type: 'notice', title, body: text.slice(0, 180), open, at: String(now()) }))
    .then((ok) => { if (!ok) console.log(`[push] not sent: ${title}`) })
    .catch((e) => console.log(`[push] ${title}: ${e?.name || 'Error'}`))
}

/** Changes the money of a top-up; what the user typed first is kept in "asked". */
function setAmount(x, v) {
  const a = Math.round((+v || 0) * 100) / 100
  if (!(a > 0) || a > WALLET_MAX_TOPUP) return { error: 'bad_amount', message: `Enter an amount up to ${WALLET_CURRENCY} ${WALLET_MAX_TOPUP}.` }
  if (a === x.amount) return null
  x.asked ??= x.amount
  x.amount = a
  x.price = `${WALLET_CURRENCY} ${a}`
  return null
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
    const rows = pay.payments.filter((x) => x.status === 'approved' && (x.decided || x.created) >= from && (x.decided || x.created) <= to)
    const by = (keyf) => { const o = {}; for (const x of rows) { const k = keyf(x) || '-'; const e = (o[k] ||= { count: 0, total: 0 }); e.count++; e.total += money(x.price) } return Object.entries(o).map(([name, v]) => ({ name, ...v })).sort((a, b) => b.total - a.total) }
    const byDay = by((x) => day(x.decided || x.created)).sort((a, b) => a.name.localeCompare(b.name))
    const total = rows.reduce((t, x) => t + money(x.price), 0)
    const pending = pay.payments.filter((x) => x.status === 'pending')
    return send(res, 200, { ok: true, from, to, count: rows.length, total, avg: rows.length ? total / rows.length : 0, byOffer: by((x) => x.offer), byMethod: by((x) => x.method || 'Bank transfer'), byDay, pending: { count: pending.length, total: pending.reduce((t, x) => t + money(x.price), 0) }, today: day(now()) }), true
  }
  // wallets: look one up by number / phone id (or list the biggest), give or take money
  if (p === '/admin/wallet') {
    const s = String(q.q || '').trim()
    let devices = []
    if (s) {
      devices = s.includes('@') ? [C.accId(s)].filter((d) => C.accountEmail(d)) : /^\+?[\d\s-]{9,16}$/.test(s) ? (C.devicesForNumber?.(s) || []) : [C.ownerOf(s)]
    }
    const rows = (s ? devices.map((d) => ({ device: d, ...walletOf(d) })) : walletsAll().sort((a, b) => b.balance - a.balance).slice(0, 100).map((r) => ({ ...r, ...walletOf(r.device) })))
      .map((r) => ({ device: r.device, email: C.accountEmail(r.device), number: C.deviceNumber?.(r.device) || '', balance: r.balance, history: r.log.slice(-30).reverse() }))
    return send(res, 200, { wallets: rows, currency: WALLET_CURRENCY }), true
  }
  if (p === '/admin/wallet/adjust' && req.method === 'POST') {
    // by email: only an account that exists, so a wrong letter never puts the money nowhere
    const dev = body.email ? C.accId(String(body.email)) : String(body.device || ''), amount = Number(body.amount)
    if (body.email && !C.accountEmail(dev)) return send(res, 404, { error: 'not_found', message: 'No account has this email.' }), true
    if (!Number.isFinite(amount) || Math.abs(amount) > 1_000_000) return send(res, 400, { error: 'bad_amount', message: 'Enter an amount up to 1,000,000.' }), true
    // the same press sent twice (bad internet, a double tap) counts once
    const op = String(body.op || '').slice(0, 40)
    if (op && moneyOps.has(op)) return send(res, 200, moneyOps.get(op)), true
    const out = walletAdjust(dev, amount, String(body.note || '').slice(0, 40))
    if (out.error) return send(res, 400, out), true
    if (op) { moneyOps.set(op, out); if (moneyOps.size > 500) moneyOps.delete(moneyOps.keys().next().value) }
    if (amount > 0) notify(dev, 'Wallet topped up', `${WALLET_CURRENCY} ${amount} was added to your wallet.`, 'wallet')
    return send(res, 200, out), true
  }
  if (p === '/admin/payments') {
    const st = String(q.status || '')
    const list = pay.payments.filter((x) => !st || x.status === st).sort((a, b) => b.created - a.created).slice(0, 500)
      .map((x) => ({ ...x, email: x.email || C.accountEmail(own(x)), linked: x.number || C.deviceNumber(own(x)) || '' }))
    const counts = { pending: 0, approved: 0, rejected: 0 }
    for (const x of pay.payments) counts[x.status] = (counts[x.status] || 0) + 1
    return send(res, 200, { payments: list, counts }), true
  }
  if (p === '/admin/payments/slip') {
    const x = pay.payments.find((y) => y.id === q.id)
    if (!x) return send(res, 404, { error: 'not_found' }), true
    return sendPicture(res, x.slip), true
  }
  // an approved top-up had the wrong amount: the wallet gets (or gives back) the difference
  if (p === '/admin/payments/correct' && req.method === 'POST') {
    const x = pay.payments.find((y) => y.id === String(body.id || ''))
    if (!x || x.type !== 'topup') return send(res, 404, { error: 'not_found', message: 'Top-up not found.' }), true
    if (x.status !== 'approved') return send(res, 409, { error: 'not_approved', message: 'Only an approved top-up can be corrected here.' }), true
    const before = x.amount, copy = { ...x }
    const bad = setAmount(copy, body.amount)
    if (bad) return send(res, 400, bad), true
    const diff = Math.round((copy.amount - before) * 100) / 100
    if (!diff) return send(res, 200, { ok: true, balance: walletOf(own(x)).balance }), true
    const w = walletAdjust(own(x), diff, 'top-up corrected')
    if (w.error) return send(res, 400, w), true
    Object.assign(x, copy, { corrected: now() })
    savePay()
    notify(own(x), 'Top-up corrected', `Your top-up is now ${WALLET_CURRENCY} ${x.amount}.`, 'wallet')
    return send(res, 200, { ok: true, balance: w.balance }), true
  }
  if (p === '/admin/payments/decide' && req.method === 'POST') {
    const x = pay.payments.find((y) => y.id === String(body.id || ''))
    if (!x) return send(res, 404, { error: 'not_found', message: 'Payment not found.' }), true
    if (x.status !== 'pending') return send(res, 409, { error: 'done', message: 'This payment was already checked.' }), true
    if (body.approve && x.type === 'topup' && body.amount != null) {   // the slip shows another amount than the user typed
      const bad = setAmount(x, body.amount)
      if (bad) return send(res, 400, bad), true
    }
    x.decided = now()
    if (body.approve && x.type === 'topup') {
      const w = walletCredit(own(x), x.amount, 'Wallet top-up', x.id, x.ref)
      if (w.error) { x.decided = 0; return send(res, 400, { error: w.error, message: 'Could not add the money to the wallet.' }), true }
      x.status = 'approved'
      savePay()
      notify(own(x), 'Wallet topped up', `${WALLET_CURRENCY} ${x.amount} was added to your wallet. Thank you!`, 'wallet')
      return send(res, 200, { ok: true, balance: w.balance }), true
    }
    if (body.approve) {
      x.status = 'approved'
      const plan = C.addDays(x.number, x.days, true, !x.feats && x.tier === 'premium' ? 'premium' : undefined, own(x), x.feats)   // the days go to the phone (every number it links)
      if (x.promo) promoUse(own(x), 'slip')
      const linked = x.number || C.deviceNumber(own(x))
      if (linked) C.startIfLinked?.(linked)
      savePay()
      notify(own(x), 'Payment approved', `${x.days} days were added to your bot. Thank you!`, 'bots')
      return send(res, 200, { ok: true, plan }), true
    }
    x.status = 'rejected'
    x.reason = String(body.reason || 'The payment could not be confirmed.').slice(0, 200)
    if (x.promo) promoHold(own(x), false)
    savePay()
    notify(own(x), x.type === 'topup' ? 'Top-up not approved' : 'Payment not approved', x.reason, x.type === 'topup' ? 'wallet' : 'bots')
    return send(res, 200, { ok: true }), true
  }
  if (p === '/admin/support') {
    const st = String(q.status || '')
    const list = sup.threads.filter((t) => !st || t.status === st).sort((a, b) => b.updated - a.updated).slice(0, 500).map((t) => pubThread(t))
    const unread = sup.threads.reduce((a, t) => a + (t.unreadAdmin ? 1 : 0), 0)
    return send(res, 200, { threads: list, unread, subjects: SUBJECTS }), true
  }
  // what the team teaches the AI helper, and a question to try it with
  if (p === '/admin/support/notes') {
    if (req.method === 'POST') { sup.notes = String(body.notes || '').replace(/\r/g, '').trim().slice(0, 6000); saveSup() }
    return send(res, 200, { ok: true, notes: sup.notes || '', max: 6000, ai: aiReady() }), true
  }
  if (p === '/admin/support/try' && req.method === 'POST') {
    const text = String(body.text || '').trim().slice(0, 1000)
    if (!text) return send(res, 400, { error: 'empty', message: 'Write a question.' }), true
    if (!aiReady()) return send(res, 409, { error: 'off', message: 'The AI helper has no working key on the server.' }), true
    try {
      const r = await supportAnswer({ who: 'team-try', messages: [{ from: 'user', text }], offers: pubOffers(), methods: pubMethods().map((m) => m.name), mine: 'App: Android\nPlan: paid plan active, about 12 days left\nWhatsApp bot: connected and running now', notes: String(body.notes ?? sup.notes ?? '').slice(0, 6000), lang: '', readImg: () => null })
      return send(res, 200, { ok: true, ...r }), true
    } catch (e) { return send(res, 502, { error: 'failed', message: e?.message === 'limit' ? 'No more answers today (daily limit).' : 'The AI did not answer. Try again.' }), true }
  }
  if (p === '/admin/support/thread') {
    const t = sup.threads.find((x) => x.id === q.id)
    if (!t) return send(res, 404, { error: 'not_found' }), true
    if (t.unreadAdmin) { t.unreadAdmin = 0; saveSup() }
    return send(res, 200, { thread: { ...pubThread(t, true), info: t.info || '', typing: isTyping(t.id, 'user') } }), true
  }
  if (p === '/admin/support/typing' && req.method === 'POST') {
    const t = sup.threads.find((x) => x.id === String(body.id || ''))
    if (t && t.status !== 'closed') setTyping(t.id, 'admin')
    return send(res, 200, { ok: true }), true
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
      typingAt.delete(t.id + ':admin')
      if (t.bot) t.human = true   // a person took over
      if (body.close) { t.status = 'closed'; t.bye = false }
      // push a background notification to this phone, even if the app is closed
      notify(whose(t), 'Local Team replied', text, 'support')
    } else if (p.endsWith('/close')) { t.status = 'closed'; t.bye = false }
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
    const th = sup.threads.filter((t) => (t.acc ? t.acc === C.holderOf(dev) : t.device === dev) && t.type === 'help').sort((a, b) => b.updated - a.updated)[0]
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
      const th = sup.threads.filter((t) => (t.acc ? t.acc === C.holderOf(dev) : t.device === dev) && t.type === 'help').sort((a, b) => b.updated - a.updated)[0]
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
  const ts = sup.threads.filter((t) => devices.includes(whose(t)) || (t.number && t.number === n))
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
