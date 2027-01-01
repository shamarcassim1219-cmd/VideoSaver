// =====================================================================
//  Zanebot: plan payments (bank slip + reference number) and in-app support (Report a problem + Help chat).
//  Data: <data dir>/payments.json, <data dir>/support.json, pictures in <data dir>/uploads/.
// =====================================================================
import { translate } from './helpers.js'
import { initDesk, answered, ended, share, pickHelper, deskState, given, pingHelper, helperById, helperFace, rate, deskAdmin } from './helpers-desk.js'
import { initAiUse } from './ai-use.js'
import { aiReady, aiUsed, closing, supportAnswer, wantsHuman, helloText, wayText, forAll } from './support-ai.js'
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { walletOf, walletCredit, walletAdjust, walletsAll, walletBuy, packMax, packPrice, packDays, claimNumber, giftStatus, planOfDevice, packageOfDevice, FEATURES, priceAmount, findOffer, promoOffer, promoStatus, promoCheck, promoPrice, promoHold, promoUse, numberOwner, isAcc, WALLET_CURRENCY, WALLET_MIN_TOPUP, WALLET_MAX_TOPUP } from './plans.js'

const ACC = Symbol.for('account')   // set by server.js on a request: the account it is logged in with
let C = null            // helpers from server.js (see initExtra)
let pay = { payments: [], bank: { holder: '', account: '', bank: '', branch: '', note: '' }, bankOn: true, methods: [], logo: { file: '', v: 0 } }
let sup = { threads: [] }

const now = () => Date.now()
const NOTICE_BASE = (process.env.PUBLIC_URL || 'https://bot.zanebot.online').replace(/\/+$/, '')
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
  initAiUse(file('ai-use.json'))
  pay = load('payments.json', pay)
  sup = load('support.json', sup)
  initDesk(ctx, deskHooks)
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
  // chats that were given to the team before there was a line and never got an answer: they are the first in it
  if (!sup.lined) {
    for (const t of sup.threads) if (isHelp(t) && t.human && !t.q && !t.live && now() - t.updated < 3 * 24 * 3600_000) { const i = t.messages.findLastIndex((m) => m.from === 'admin' && !m.ai); if (t.messages.slice(i + 1).some((m) => m.from === 'user')) { t.q = t.updated; t.human = false } }
    sup.lined = true
    if (sup.threads.length) saveSup()
  }
  for (const t of sup.threads) if (!t.no) t.no = chatNo()
  setInterval(closeQuiet, 60_000).unref()
  setTimeout(sweepChats, 60_000).unref()
  setInterval(sweepChats, 30 * 60_000).unref()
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
/** A voice message of a helper: m4a or ogg, at most two minutes. */
function saveVoice(b64) {
  const buf = Buffer.from(String(b64 || ''), 'base64')
  const m4a = buf.slice(4, 8).toString('latin1') === 'ftyp', ogg = buf.slice(0, 4).toString('latin1') === 'OggS'
  if (buf.length < 500 || buf.length > 3_000_000 || (!m4a && !ogg)) return ''
  fs.mkdirSync(upDir(), { recursive: true })
  const name = `voice-${id8()}.${m4a ? 'm4a' : 'ogg'}`
  fs.writeFileSync(path.join(upDir(), name), buf)
  return name
}
function sendVoice(res, name) {
  const safe = path.basename(String(name || '')), p = path.join(upDir(), safe)
  if (!/^voice-/.test(safe) || !fs.existsSync(p)) return C.send(res, 404, { error: 'not_found' })
  res.writeHead(200, { 'Content-Type': safe.endsWith('.ogg') ? 'audio/ogg' : 'audio/mp4', 'Content-Length': fs.statSync(p).size, 'Cache-Control': 'private, max-age=3600' })
  fs.createReadStream(p).pipe(res)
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
    out.push({ id: 'bank', name: 'Bank transfer', kind: 'bank', needSlip: pay.bankSlip !== false, note: b.note || '',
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
const pubThread = (t, withMsgs) => ({
  id: t.id, no: t.no || '', type: t.type, subject: t.subject, status: t.status, created: t.created, updated: t.updated,
  ai: !!t.bot && !t.human && !t.quiet, live: !!t.live, number: t.number || '', device: t.device, unread: t.unreadUser || 0, unreadAdmin: t.unreadAdmin || 0, assignee: t.assignee || '',
  last: t.messages.length ? { from: t.messages.at(-1).from, text: t.messages.at(-1).text, at: t.messages.at(-1).at } : null,
  ...(withMsgs ? { messages: t.messages } : {})
})
/** For the user's own app: without the phone id. */
const userThread = (t, withMsgs) => { const { device, ...out } = pubThread(t, withMsgs); const h = helperById(t.agent || t.helped); if (h) out.helper = helperFace(h); if (t.helped && t.rated === false && t.status === 'closed') out.askRate = true; return t.q && !t.live && t.status !== 'closed' ? { ...out, queue: { n: placeOf(t), here: sup.agentOn === true } } : out }
function addMsg(t, from, text, img, ai = false) {
  t.messages.push({ from, text: String(text || '').slice(0, 2000), img: img || '', at: now(), ...(ai ? { ai: true } : {}) })
  if (t.messages.length > 300) t.messages.splice(0, t.messages.length - 300)
  t.updated = now()
  if (from === 'user') { t.unreadAdmin = (t.unreadAdmin || 0) + 1; if (t.agent) t.unreadAgent = (t.unreadAgent || 0) + 1 }
  else t.unreadUser = (t.unreadUser || 0) + 1
}

// ---------------- reports: the AI collects them in the Help chat and the admin hears of them at once ----------------
/** Not answered by the AI alone any more: a report nobody opened yet keeps its red number. */
const seenByAi = (t) => { t.unreadAdmin = t.reportNew ? 1 : 0 }
const inReports = (t) => (t.type !== 'help' && t.status !== 'closed') || (!!t.reports?.length && (t.reportNew || now() - t.reports.at(-1).at < 7 * 86400_000))
/** A problem the AI found out. It is always kept; the notification and the email stop at 5 a day for one person. */
function report(t, text, quiet = false) {
  t.reports ||= []
  if (t.reports.some((r) => r.text.toLowerCase() === text.toLowerCase())) return
  const today = sup.threads.reduce((a, x) => a + (whose(x) === whose(t) ? (x.reports || []).filter((r) => now() - r.at < 86400_000).length : 0), 0)
  t.reports.push({ text, at: now() })
  if (t.reports.length > 10) t.reports.shift()
  t.reportNew = true
  t.unreadAdmin = Math.max(1, t.unreadAdmin || 0)
  saveSup()
  if (today >= 5) return
  if (!quiet) C.tellAdmins?.(`🛠 Report: ${text.slice(0, 160)}`, 'Shamar', 'inbox:' + t.id)
  Promise.resolve(C.mailReport?.({ subject: 'Report', text: `${text}\n\n"${lastSaid(t).slice(0, 600)}"`, from: C.accountEmail(whose(t)) || '', number: t.number, info: t.info, no: t.no })).catch(() => {})
}

const tellTeam = (t, text) => C.tellAdmins?.(`${t.type === 'help' ? '💬 Help chat' : '💬 ' + t.subject}: ${(text || 'Photo').slice(0, 120)}`, 'Shamar', 'inbox:' + t.id)
// ---------------- the live agent: one chat at a time, the others wait in line ----------------
// sup.agentOn = the switch in Shamar. t.q = since when this chat waits, t.live = since when a person is in it.
const isHelp = (t) => t.type === 'help' && t.status !== 'closed'
const inLine = () => sup.threads.filter((t) => isHelp(t) && t.q && !t.live).sort((a, b) => a.q - b.q)
const talking = () => sup.threads.filter((t) => isHelp(t) && t.live && !t.agent).sort((a, b) => a.live - b.live)   // the owner's own
const placeOf = (t) => { const l = inLine(), i = l.indexOf(t); return (i < 0 ? l.length : i) + 1 }
/** free = a person can take this chat right now; nobody goes past the ones who wait. */
const ahead = (t) => inLine().some((x) => x !== t && !x.moved && !(t.q && t.q < x.q))
const ownerFree = () => sup.agentOn === true && !talking().length
const teamNow = (t) => {
  const desk = deskState()
  if (desk === 'away' && !sup.agentOn) return 'away'
  return !ahead(t) && (desk === 'free' || ownerFree()) ? 'free' : 'busy'
}
const lastSaid = (t) => t.messages.filter((m) => m.from === 'user' && m.text).at(-1)?.text || ''
const joinedText = (name, lang) => ({ si: `${name} ඔයාට උදව් කරන්න chat එකට ආවා.`, singlish: `${name} oyata udaw karanna chat ekata awa.`, ta: `${name} உங்களுக்கு உதவ chat-ல் சேர்ந்தார்.`, tanglish: `${name} ungalukku help panna chat-ku vandhaanga.` }[lang] || `${name} joined the chat to help you.`)
/** A person is in the chat now, the AI is quiet. agent = the helper; without one it is the owner. */
function connect(t, agent = null) {
  const waited = !!t.q
  t.live = now(); t.q = 0; t.human = true; t.quiet = false
  t.unreadAdmin = Math.max(1, t.unreadAdmin || 0)
  const hello = agent ? joinedText(agent.name, t.lang) : wayText('turn', lastSaid(t), t.lang)
  if (agent) t.agent = agent.id; else delete t.agent
  addMsg(t, 'admin', hello, '', true)
  t.messages.at(-1).joined = true
  if (agent) t.messages.at(-1).agent = helperFace(agent)
  saveSup()
  if (waited) notify(whose(t), 'Zonara', hello, 'support')
}
/** This chat needs a person: into the chat at once when somebody is free, else in line. */
function needPerson(t, say = '', about = '') {
  if (t.live || t.q || !isHelp(t)) return
  const state = teamNow(t), asked = lastSaid(t)
  if (about) t.about = about
  addMsg(t, 'admin', say || wayText(state, asked, t.lang, inLine().length + 1), '', true)
  const helper = state === 'free' ? pickHelper() : null
  if (helper) { connect(t, helper); return given(helper) }   // a helper has it: the owner hears of it only when it is passed on
  if (state === 'free') connect(t)
  else { t.q = now(); t.unreadAdmin = Math.max(1, t.unreadAdmin || 0); saveSup() }
  C.tellAdmins?.(`${state === 'free' ? '👤 Talk now' : '⏳ Waiting, number ' + placeOf(t)}: ${(t.about ? t.about + ' · ' : '') + (asked || 'Photo').slice(0, 120)}`, 'Shamar', 'inbox:' + t.id)
}
const shut = (t) => { if (t.agent) { ended(t.agent, t.label); t.helped = t.agent; t.rated = false; delete t.agent } delete t.moved; t.status = 'closed'; t.auto = false; t.q = 0; t.live = 0; t.asks = 0; t.quiet = false; t.close = '' }
/** The AI cannot answer now. */
function noAi(t) {
  if (!t.q) needPerson(t)
  else tellTeam(t, lastSaid(t))
  if (t.q) { t.quiet = true; saveSup() }
}
/** The number people say when they ask about a chat, and the admin types to find it. */
function chatNo() { for (;;) { const n = String(crypto.randomInt(100000, 1000000)); if (!sup.threads.some((t) => t.no === n)) return n } }
/** The customer did not answer for 30 minutes: the chat ends by itself and says so. Never one where the customer waits for us. */
const QUIET = 30 * 60_000
export function closeQuiet(at = now()) {
  let n = 0
  for (const t of sup.threads) {
    if (!isHelp(t) || t.q || !t.messages.length || t.messages.at(-1).from === 'user' || answering.has(t.id) || isTyping(t.id, 'user') || at - t.updated < QUIET) continue
    const was = t.unreadAdmin, live = t.live && !t.agent
    addMsg(t, 'admin', wayText('quiet', lastSaid(t), t.lang, t.no), '', true)
    t.unreadAdmin = was
    shut(t); t.bye = true; t.auto = true
    n++
    if (live && sup.agentOn && !talking().length && inLine()[0]) C.tellAdmins?.('⏳ The chat ended by itself. The next one is waiting.', 'Shamar', 'inbox:' + inLine()[0].id)
  }
  if (n) saveSup()
  share()
  return n
}
/** The customer sees a chat for 24 hours after its last message; the team finds it by its number for 90 days. Not over: the ones that
 *  still wait for a person, and a report without an answer. */
const KEEP = 24 * 3600_000, HISTORY = 90 * 24 * 3600_000
const waitsForUs = (t) => (isHelp(t) && (t.q || t.live)) || (t.type !== 'help' && t.status !== 'closed' && t.messages.at(-1)?.from === 'user')
const shown = (t) => now() - t.updated <= KEEP || !!waitsForUs(t)
export function sweepChats() {
  const old = sup.threads.filter((t) => now() - t.updated > HISTORY && !waitsForUs(t))
  if (!old.length) return
  for (const t of old) for (const m of t.messages) for (const x of [m.img, m.snd]) if (x) try { fs.unlinkSync(path.join(upDir(), path.basename(x))) } catch {}
  const gone = new Set(old)
  sup.threads = sup.threads.filter((t) => !gone.has(t))
  saveSup()
}
/** For Shamar: with the email of the account and what it is about. */
const lastReport = (t) => t.reports?.at(-1)?.text || ''
const agentRow = (t) => ({ ...pubThread(t), helper: helperById(t.agent)?.name || '', moved: t.moved || null, report: lastReport(t), reports: t.reports || [], email: (t.acc && C.accountEmail?.(t.acc)) || '', about: t.about || '', q: t.q || 0, liveAt: t.live || 0 })
const agentState = () => ({ on: sup.agentOn === true, live: talking().map(agentRow), line: inLine().map((t, i) => ({ ...agentRow(t), n: i + 1 })) })
const answering = new Set()
// ---------------- what the helper app may see and do (helpers-desk.js) ----------------
const helperSlips = (t) => pay.payments.filter((x) => own(x) === own(t)).sort((a, b) => b.created - a.created).slice(0, 20)
/** Since when the customer waits for an answer: the first message after our last one. 0 = nobody waits. */
const waitsSince = (t) => {
  let at = 0
  for (let i = t.messages.length - 1; i >= 0; i--) { const m = t.messages[i]; if (m.from === 'user') at = m.at; else if (m.joined) continue; else break }
  return at && t.live ? Math.max(at, t.live) : at
}
const deskRow = (t) => ({ id: t.id, no: t.no || '', about: t.about || '', label: t.label || '', waits: waitsSince(t) ? now() - waitsSince(t) : 0, email: (t.acc && C.accountEmail?.(t.acc)) || '', unread: t.unreadAgent || 0, updated: t.updated, last: t.messages.length ? { from: t.messages.at(-1).from, text: t.messages.at(-1).text, at: t.messages.at(-1).at } : null })
const deskHooks = {
  chatsOf: (id) => sup.threads.filter((t) => isHelp(t) && t.live && t.agent === id).sort((a, b) => a.live - b.live),
  waiting: () => inLine().filter((t) => !t.moved),
  connect: (t, a) => connect(t, a),
  giveBack: (t) => { delete t.agent; t.live = 0; t.q = now(); saveSup() },
  row: deskRow,
  waitsSince,
  who: (t) => own(t),
  whoIs: (email) => (C.findAccounts?.(email) || []).find((x) => x.email === email)?.id || '',
  label: (t, l) => { if (l) t.label = l; else delete t.label; saveSup() },
  voice: (res, t, name) => t.messages.some((m) => m.snd && m.snd === name) ? sendVoice(res, name) : C.send(res, 404, { error: 'not_found' }),
  /** The videos of Settings > How to use. */
  videos: () => (C.howto?.() || []).map((v) => ({ id: v.id, title: v.title, cover: v.cover, secs: v.secs })),
  translate: async (t, at, to) => {
    const m = t.messages.find((x) => x.at === at && x.text)
    if (!m) return ''
    try { return String((await (C.translate || translate)(m.text, to)).text || '').slice(0, 4000) } catch { return '' }
  },
  /** An answer the AI would give. It is only shown to the helper, who reads, changes and sends it. */
  suggest: async (t, a) => {
    if (t.messages.at(-1)?.from !== 'user') return { message: 'The customer has not asked anything new.' }
    if (!aiReady()) return { message: 'The AI is not on. Shamar > Server > Keys.' }
    try {
      const r = await supportAnswer({
        who: 'desk-' + a.id, messages: t.messages, offers: pubOffers(), methods: pubMethods().map((m) => m.name),
        mine: `App: ${/^ios-/.test(t.device) ? 'iPhone' : 'Android'} ${/v[\d.]{1,12}/.exec(t.info || '')?.[0] || ''}\n${customerFacts(t)}`, lang: t.lang, notes: sup.notes || '', learned: (sup.learned || []).slice(-60),
        readImg: (name) => { try { return fs.readFileSync(path.join(upDir(), path.basename(name))) } catch { return null } },
        team: { state: 'free', n: 1, waiting: false }, helper: a.name
      })
      return { text: r.reply }
    } catch (e) { console.log('[support ai] draft: ' + String(e?.message || 'error').slice(0, 140)); return { message: e?.message === 'limit' ? 'No more AI answers today.' : 'The AI did not answer. Try again.' } }
  },
  full: (t) => { t.unreadAgent = 0; return { ...deskRow(t), messages: t.messages.map((m) => ({ from: m.from, text: m.text, img: m.img || '', at: m.at, ...(m.snd ? { snd: m.snd, secs: m.secs || 0 } : {}), ...(m.vid ? { vid: m.vid } : {}), ai: !!m.ai, helper: m.agent?.name || '' })), typing: isTyping(t.id, 'user') } },
  typing: (t) => setTyping(t.id, 'admin'),
  picture: (res, t, name) => t.messages.some((m) => m.img === name) ? sendPicture(res, name) : C.send(res, 404, { error: 'not_found' }),
  slip: (res, t, id) => { const x = helperSlips(t).find((y) => y.id === id); return x?.slip ? sendPicture(res, x.slip) : C.send(res, 404, { error: 'not_found' }) },
  /** Looking a customer up without a chat: the same page, nothing more. */
  find: (q) => (C.findAccounts?.(q) || []).map((a) => ({ email: a.email })),
  account: (email) => { const a = (C.findAccounts?.(email) || []).find((x) => x.email === email); return a ? deskHooks.customer({ acc: a.id, info: '' }) : null },
  slipById: (res, id) => { const x = pay.payments.find((y) => y.id === id); return id && x?.slip ? sendPicture(res, x.slip) : C.send(res, 404, { error: 'not_found' }) },
  photo: (b64) => savePicture(b64, 'helper'),
  /** The plan, wallet and payments of the customer of this chat. No phone id, no WhatsApp chats, no password. */
  customer: (t) => {
    const d = own(t)
    let plan = null, parts = [], wallet = { balance: 0, log: [] }, bot = null
    try { plan = planOfDevice(d) } catch {}
    // Pro that was given to the email itself in Shamar counts too, when it lasts longer
    try { const o = t.acc && C.accountOwnPlan?.(C.accountEmail(t.acc)); if (o && !((plan?.until || 0) > (o.until || 0) && !plan.pkg)) plan = { until: o.until || now() + 1000, tier: true, open: !o.until, type: o.type } } catch {}
    try { parts = Object.entries(packageOfDevice(d)).filter(([, end]) => end > now()).map(([k, end]) => ({ name: FEATURES.find((f) => f[0] === k)?.[1] || k, until: end })) } catch {}
    try { wallet = walletOf(d) } catch {}
    try { bot = C.botOfDevice?.(whose(t)) || null } catch {}
    return {
      email: (t.acc && C.accountEmail?.(t.acc)) || '', app: String(t.info || '').slice(0, 120),
      plan: bot?.plan?.type === 'free' ? { name: 'Free for ever', until: 0 } : (plan?.until || 0) > now() && !plan.pkg ? { name: plan.type === 'trial' ? 'Free trial' : plan.tier ? 'Premium' : 'WhatsApp bot time', until: plan.open ? 0 : plan.until } : { name: parts.length ? 'Package' : 'No Pro', until: 0 },
      parts, currency: WALLET_CURRENCY, balance: Number(wallet.balance) || 0,
      wallet: (wallet.log || []).slice().sort((a, b) => (b.at || 0) - (a.at || 0)).slice(0, 15).map((x) => ({ title: String(x.title || x.type || '').slice(0, 60), amount: x.amount || 0, at: x.at })),
      bot: bot?.linked ? { end: bot.end, status: bot.off ? 'turned off' : bot.status } : null,
      payments: helperSlips(t).map((x) => ({ id: x.id, what: x.type === 'topup' ? 'Wallet top-up' : x.offer, price: x.price || '', method: x.method || '', ref: x.ref || '', status: x.status, reason: x.reason || '', at: x.created, slip: !!x.slip }))
    }
  },
  say: (t, a, { text, image, audio, secs, video }) => {
    let img = '', snd = '', vid = null
    const since = waitsSince(t), s = Math.min(120, Math.max(1, Math.round(+secs) || 1))
    if (audio) { snd = saveVoice(audio); if (!snd) return { error: 'bad_voice', message: 'That voice message cannot be used. Record it again.' } }
    if (video) {
      const v = deskHooks.videos().find((x) => x.id === String(video))
      if (!v) return { error: 'no_video', message: 'This video is not there any more.' }
      vid = { id: v.id, title: v.title, cover: v.cover }
    }
    // an app from before this has no player for them: it shows these words
    if (snd) text = `🎤 Voice message (${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}). Update Zonara to hear it.`
    else if (vid) text = `▶ ${vid.title}\nSettings > How to use`
    if (image && !snd && !vid) { const r = savePicture(image, 'sup'); if (r.error) return BAD_PIC; img = r.name }
    if (!text && !img) return { error: 'empty', message: 'Write a reply.' }
    addMsg(t, 'admin', text, img)
    Object.assign(t.messages.at(-1), { agent: helperFace(a), ...(snd ? { snd, secs: s } : {}), ...(vid ? { vid } : {}) })
    answered(a.id, since)
    typingAt.delete(t.id + ':admin')
    saveSup()
    notify(whose(t), a.name + ' replied', snd ? '🎤 Voice message' : vid ? '▶ ' + vid.title : text || 'Photo', 'support')
    return { ok: true }
  },
  transfer: (t, a, why) => {
    const said = { si: 'ඔයාගේ chat එක admin වෙත transfer කළා. ඉක්මනට reply කරයි.', singlish: 'Oyage chat eka admin wetha transfer kala. Ikmanata reply karai.', ta: 'உங்கள் chat admin-க்கு அனுப்பப்பட்டது. விரைவில் பதில் வரும்.', tanglish: 'Unga chat admin-ku transfer pannirukom. Seekkiram reply varum.' }[t.lang] || 'Your chat was transferred to the admin. They will reply soon.'
    addMsg(t, 'admin', said, '', true)
    t.messages.at(-1).moved = true
    delete t.agent
    t.moved = { by: a.name, reason: why, at: now() }
    t.live = 0; t.q = now(); t.about = `From ${a.name}: ${why}`.slice(0, 160); t.unreadAdmin = Math.max(1, t.unreadAdmin || 0)
    saveSup()
    notify(whose(t), 'Zonara', said, 'support')
    C.tellAdmins?.(`↗ Transferred by ${a.name}: ${why.slice(0, 120)}`, 'Shamar', 'inbox:' + t.id)
  },
  close: (t, a) => {
    addMsg(t, 'admin', { si: 'මේ chat එක close කළා. තව උදව් ඕන නම් ආයෙ ලියන්න.', singlish: 'Me chat eka close kala. Thawa udaw ona nam aye liyanna.', ta: 'இந்த chat மூடப்பட்டது. மேலும் உதவி தேவையென்றால் எழுதுங்கள்.', tanglish: 'Indha chat close pannirukom. Innum help venumna ezhudhunga.' }[t.lang] || 'This chat is closed. Write again if you need more help.', '', true)
    shut(t); t.bye = true
    saveSup()
  }
}
// who is typing right now, for a few seconds after each key ('<thread>:user' / '<thread>:admin'); only in memory
const typingAt = new Map()
const setTyping = (id, who) => { typingAt.set(`${id}:${who}`, now()); if (typingAt.size > 500) for (const [k, v] of typingAt) if (now() - v > 6000) typingAt.delete(k) }
// a real person never needs more; without it one account could fill the disk with photos
const chatHits = new Map()
function chatFast(who, photo) {
  const t = now(), over = (k, max) => { const l = (chatHits.get(k) || []).filter((x) => t - x < 10 * 60_000); if (l.length < max) l.push(t); else { chatHits.set(k, l); return true } chatHits.set(k, l); return false }
  if (chatHits.size > 3000) for (const [k, v] of chatHits) if (t - (v[v.length - 1] || 0) > 10 * 60_000) chatHits.delete(k)
  return over('m|' + who, 80) || (photo && over('p|' + who, 15))
}
const SLOW = { error: 'too_many', message: 'Too many messages. Wait a few minutes and try again.' }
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
  else if (left > 0 && !plan.pkg) out.push(`Plan: ${plan.type === 'trial' ? 'free trial' : plan.tier ? 'Premium (WhatsApp and Telegram, everything; called Pro in older versions of the app)' : 'WhatsApp bot time (no package)'}, exactly ${exact(left)} left, ends ${at(plan.until)}`)
  for (const [k, end] of parts) out.push(`Package part "${FEATURES.find((f) => f[0] === k)?.[1] || k}": ${exact(end - now())} left, ends ${at(end)}`)
  if (bot?.plan?.type !== 'free' && !(left > 0) && !parts.length) out.push((plan?.ended ? `Plan: Pro ended on ${at(plan.ended)}` : 'Plan: no Pro') + '. The WhatsApp bot can be linked and works, only the Pro tools are locked')
  try {
    const b = bot
    if (b) out.push('WhatsApp bot: ' + (!b.linked ? 'no number linked in this account' : `number ending in ${b.end}, ` + (b.off ? 'turned off by the Shamzzz team (forward)' : { connected: 'connected and running now', stopped: 'linked, but not running now', unlinked: 'not linked any more: it has to be linked again', pairing: 'waiting for the pairing code to be typed in WhatsApp' }[b.status] || 'connecting again right now')))
    const off = C.toolsOff?.() || []
    if (off.length) out.push('Tools the team has turned off for everyone now: ' + off.join(', '))
    const w = walletOf(me)
    out.push(`Wallet balance: ${cash(w.balance)}`)
    const logs = (w.log || []).slice().sort((a, b) => (b.at || 0) - (a.at || 0)).slice(0, 3)
    if (logs.length) out.push('Last wallet entries: ' + logs.map((x) => `${String(x.title || x.type || 'entry').replace(/\s+/g, ' ').slice(0, 50)}: ${x.amount < 0 ? 'paid' : 'added'} ${cash(Math.abs(x.amount))} (${at(x.at)})`).join('; '))
    const p = pay.payments.filter((x) => own(x) === me).sort((a, b) => b.created - a.created)[0]
    if (p && now() - p.created < 30 * 86400_000) out.push(`Last ${p.type === 'topup' ? 'wallet top-up' : 'payment'}: ${p.amount ? cash(p.amount) + ', ' : ''}${({ pending: 'waiting for the check of the Shamzzz team', approved: 'approved', rejected: 'rejected' }[p.status] || p.status)}, sent ${long(now() - p.created)} ago${p.status === 'rejected' && p.reason ? `, reason: ${String(p.reason).replace(/\s+/g, ' ').slice(0, 120)}` : ''}`)
  } catch {}
  return out.join('\n')
}
/** A new message of the customer: the AI answers it in the background, or the person in the chat is told. */
async function answer(t) {
  const lastUser = () => t.messages.at(-1)?.from === 'user' ? t.messages.at(-1) : null
  if (t.type === 'help' && t.live && t.agent) return pingHelper(t.agent, 'A customer wrote to you')
  if (t.type !== 'help' || t.live || t.moved) return tellTeam(t, lastUser()?.text)   // passed to the admin: the AI stays quiet
  if (t.status === 'closed') return
  t.bot = true; t.human = false
  if (answering.has(t.id)) return   // the running one looks again when it is done
  // an "ok" after help: is it solved, can the chat be closed? Not while it waits for a person.
  const end = t.q ? null : closing(t.messages, t.close || '', t.lang)
  if (end) {
    addMsg(t, 'admin', end.reply, '', true)
    seenByAi(t)
    t.close = end.next
    if (end.done) { shut(t); t.bye = true }
    return saveSup()
  }
  if (!aiReady()) return noAi(t)
  answering.add(t.id)
  try {
    while (!t.live && t.status !== 'closed' && lastUser()) {
      const seen = t.messages.at(-1), asks = wantsHuman(seen.text), state = teamNow(t), n = placeOf(t), waiting = !!t.q
      const must = asks && !waiting
      // "give me the admin": passed on at once, without a question and without waiting for the AI
      if (must) { t.asks = (t.asks || 0) + 1; return needPerson(t) }
      let r = null
      try {
        r = await supportAnswer({
          who: t.device, messages: t.messages, offers: pubOffers(), methods: pubMethods().map((m) => m.name),
          mine: `App: ${/^ios-/.test(t.device) ? 'iPhone' : 'Android'} ${/v[\d.]{1,12}/.exec(t.info || '')?.[0] || ''}\n${customerFacts(t)}`, lang: t.lang, notes: sup.notes || '', learned: (sup.learned || []).slice(-60),
          readImg: (name) => { try { return fs.readFileSync(path.join(upDir(), path.basename(name))) } catch { return null } },
          team: { state, n, waiting }, asked: t.asks || 0, must, close: t.close || '', reported: (t.reports || []).map((x) => x.text)
        })
      } catch (e) { console.log('[support ai] ' + String(e?.message || 'error').slice(0, 140)) }
      if (t.live || t.status === 'closed' || !sup.threads.includes(t)) return   // the team was faster
      if (t.messages.at(-1) !== seen) continue       // more was written meanwhile: answer all of it together
      if (!r) return noAi(t)
      t.quiet = false
      if (asks || r.person) t.asks = (t.asks || 0) + 1
      // the first answer also says that it is an AI: one message, not a greeting and an answer
      const first = !t.messages.some((m) => m.ai), reply = (first ? helloText(seen.text, t.lang) + '\n\n' : '') + r.reply
      if (r.report) report(t, r.report, r.forward && !t.q)   // passed on to a person: that is already a notification
      // what it says about the team must still be true
      if ((r.forward || r.person) && !t.q) return needPerson(t, r.forward && teamNow(t) === state && placeOf(t) === n ? reply : '', r.about)
      if (r.about && !t.q) t.about = r.about
      addMsg(t, 'admin', reply, '', true)
      if (!t.q) seenByAi(t)
      // after a "no" it is asked again only when there was new help: more than a few words
      t.close = r.check ? 'asked' : t.close && r.reply.length < 90 ? 'stays' : ''
      if (r.done) { shut(t); t.bye = true }   // they said goodbye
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
      offers: pubOffers(), bank: pay.bankOn === false ? {} : pay.bank, methods: pubMethods(),
      plan: n && mayPay(body) ? C.planOf(n) : null, promo: promoStatus(dev).promo, promoOffer: promoOffer(dev),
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
    const method = methods.find((m) => m.id === String(body.method || '')) || methods[0] || { id: 'bank', name: 'Bank transfer', needSlip: pay.bankSlip !== false }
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
      const out = body.what ? { error: 'not_sold', message: 'This cannot be bought right now.' }   // single days of one part: an old app only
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
    const method = methods.find((m) => m.id === String(body.method || '')) || methods[0] || { id: 'bank', name: 'Bank transfer', needSlip: pay.bankSlip !== false }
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

  // a picture the admin sent with an app notification: public, so every phone can load it
  if (p === '/api/notice/img') {   // open to everybody, so only the pictures of notifications: never a slip or a photo of the help chat
    const name = url.searchParams.get('name') || ''
    return /^notice-[a-z0-9]+\.(jpg|png|webp)$/i.test(name) ? sendPicture(res, name) : send(res, 404, { error: 'not_found' }), true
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
  const isMine = (t) => shown(t) && (acc ? t.acc === acc : !t.acc && t.device === dev)
  const mine = (id) => sup.threads.find((t) => t.id === String(id || '') && isMine(t))
  if (p === '/api/support/subjects') return send(res, 200, { subjects: SUBJECTS }), true
  if (p === '/api/support/list') {
    return send(res, 200, { threads: sup.threads.filter(isMine).sort((a, b) => b.updated - a.updated).map((t) => userThread(t)) }), true
  }
  if (p === '/api/support/new' && req.method === 'POST') {
    const type = body.type === 'help' ? 'help' : 'report'
    const text = String(body.text || '').trim()
    if (!text && !body.image) return send(res, 400, { error: 'empty', message: 'Write your message.' }), true
    if (chatFast(acc || dev, !!body.image)) return send(res, 429, SLOW), true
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
      id: id8(), no: chatNo(), type, device: dev, ...(acc ? { acc } : {}), number: C.cleanNumber(body.number || ''),
      subject: type === 'help' ? 'Help' : (SUBJECTS.includes(body.subject) ? body.subject : 'Other'),
      info: String(body.info || '').slice(0, 300), lang: ['en', 'si', 'singlish', 'ta', 'tanglish'].includes(body.lang) ? body.lang : '', status: 'open', created: now(), updated: now(), messages: []
    }
    if (type === 'help') t.bot = true   // the first answer says that it is an AI
    addMsg(t, 'user', text, img)
    sup.threads.push(t)
    if (sup.threads.length > 3000) sup.threads.splice(0, sup.threads.length - 3000)
    saveSup()
    if (type === 'report') Promise.resolve(C.mailReport?.({ subject: t.subject, text, from: C.accountEmail(acc || dev) || '', number: t.number, info: t.info, no: t.no })).catch(() => {})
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
  if (p === '/api/support/rate' && req.method === 'POST') {
    const t = mine(body.id), stars = Math.round(+body.stars)
    if (!t || !t.helped || t.rated !== false || !(stars >= 1 && stars <= 5)) return send(res, 400, { error: 'no_rating' }), true
    t.rated = true; saveSup()
    rate(t.helped, stars)
    return send(res, 200, { ok: true }), true
  }
  if (p === '/api/support/helper') {   // the photo of a helper, for the chat header
    const name = String(url.searchParams.get('name') || body.name || '')
    return /^helper-[a-z0-9-]+\.(jpg|png|webp)$/i.test(name) ? sendPicture(res, name) : send(res, 404, { error: 'not_found' }), true
  }
  if (p === '/api/support/typing' && req.method === 'POST') {
    const t = mine(body.id)
    if (t && t.status !== 'closed') setTyping(t.id, 'user')
    return send(res, 200, { ok: true }), true
  }
  if (p === '/api/support/send' && req.method === 'POST') {
    const t = mine(body.id)
    if (!t) return send(res, 404, { error: 'not_found' }), true
    if (chatFast(acc || dev, !!body.image)) return send(res, 429, SLOW), true
    const text = String(body.text || '').trim()
    let img = ''
    if (body.image) { const r = savePicture(body.image, 'sup'); if (r.error) return send(res, 400, BAD_PIC), true; img = r.name }
    if (!text && !img) return send(res, 400, { error: 'empty' }), true
    if (t.status === 'closed' && t.bye) { t.status = 'open'; t.bye = false }   // the helper closed it after a goodbye: writing opens it again
    if (t.status === 'closed') return send(res, 403, { error: 'closed', message: 'The Shamzzz team closed this chat. Start a new message if you need more help.' }), true
    addMsg(t, 'user', text, img)
    typingAt.delete(t.id + ':user')
    saveSup()
    answerSoon(t)
    return send(res, 200, { ok: true, thread: userThread(t, true) }), true
  }
  // the "talk to the team" button of older apps
  if (p === '/api/support/human' && req.method === 'POST') {
    const t = mine(body.id)
    if (!t) return send(res, 404, { error: 'not_found' }), true
    needPerson(t)
    return send(res, 200, { ok: true, thread: userThread(t, true) }), true
  }
  if (p === '/api/support/voice') {
    const t = mine(body.id)
    if (!t || !t.messages.some((m) => m.snd && m.snd === body.name)) return send(res, 404, { error: 'not_found' }), true
    return sendVoice(res, body.name), true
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

/** The message that stands over the whole page in the app, or null. */
export const noteNow = () => (sup.note && now() - sup.note.at < 7 * 86400_000 ? sup.note : null)

/** Admin routes (the admin key is already checked). Returns true when handled. */
export async function adminExtra(req, res, url) {
  const p = url.pathname
  const send = C.send
  const mineRoute = p === '/admin/paycfg' || p === '/admin/logo' || p === '/admin/sales' || p === '/admin/notify' || p.startsWith('/admin/payments') || p.startsWith('/admin/support') || p === '/admin/wallet' || p === '/admin/wallet/adjust' || p === '/admin/device/free' || p === '/admin/device/resets'
  if (!mineRoute) return false
  const q = Object.fromEntries(url.searchParams)
  const body = req.method === 'POST' ? await C.readBody(req, ['/admin/logo', '/admin/notify', '/admin/support/helpers'].includes(p) ? 4_200_000 : 40_000) : q

  if (p === '/admin/notify') {
    if (req.method === 'POST' && body.stop === true) { sup.note = null; saveSup() } else if (req.method === 'POST') {
      const title = String(body.title || '').trim().slice(0, 80), text = String(body.body || '').trim().slice(0, 500)
      if (!title || !text) return send(res, 400, { error: 'empty', message: 'Write a title and a message.' }), true
      let img = ''
      if (body.image) { const r = savePicture(body.image, 'notice'); if (r.error) return send(res, 400, { error: r.error, message: 'That photo cannot be used. Send a JPG, PNG or WebP picture.' }), true; img = r.name }
      const link = String(body.url || '').trim().slice(0, 300)
      const good = /^https?:\/\//.test(link), full = body.full === true
      const data = { type: 'notice', title, body: text, open: full ? 'note' : '', at: String(now()) }
      if (good) data.url = link
      if (img) data.img = `${NOTICE_BASE}/api/notice/img?name=${encodeURIComponent(img)}`
      Promise.resolve(C.sendFcmTopic?.('msbot', data)).catch(() => {})
      sup.notice = { title, at: now(), img }
      // over the whole page in the app, once on each phone, for a week
      if (full) sup.note = { id: id8(), at: now(), title, text, img, act: body.act === 'update' ? 'update' : good ? 'link' : '', url: good ? link : '', btn: String(body.btn || '').replace(/\s+/g, ' ').trim().slice(0, 24) }
      saveSup()
    }
    return send(res, 200, { ok: true, ready: C.fcmReady ? C.fcmReady() : true, last: sup.notice || null, note: noteNow() }), true
  }
  if (p === '/admin/paycfg') {
    if (req.method === 'POST') {
      for (const k of ['holder', 'account', 'bank', 'branch', 'note']) if (body[k] != null) pay.bank[k] = String(body[k]).slice(0, k === 'note' ? 300 : 80)
      if (body.bankOn != null) pay.bankOn = !!body.bankOn
      if (body.bankSlip != null) pay.bankSlip = !!body.bankSlip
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
    return send(res, 200, { ok: true, bank: pay.bank, bankOn: pay.bankOn !== false, bankSlip: pay.bankSlip !== false, methods: pay.methods || [], offers: C.getOffers() }), true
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
    // by number, email or phone number: every chat, also the closed ones
    const find = String(q.q || '').trim().toLowerCase().replace(/^#/, ''), digits = find.replace(/\D/g, '')
    const hit = (t) => t.no === find || ((t.acc && C.accountEmail?.(t.acc)) || '').includes(find) || (digits.length >= 5 && digits.length === find.replace(/[\s+-]/g, '').length && (t.number || '').includes(digits.replace(/^0/, '')))
    const list = sup.threads.filter((t) => find ? hit(t) : q.kind === 'report' ? inReports(t) : !st || t.status === st).sort((a, b) => b.updated - a.updated).slice(0, 500).map((t) => ({ ...pubThread(t), email: (t.acc && C.accountEmail?.(t.acc)) || '', auto: !!t.auto, report: lastReport(t) }))
    const unread = sup.threads.reduce((a, t) => a + (t.unreadAdmin ? 1 : 0), 0)
    // the developer names used before, newest first, so the app can offer them again
    const devs = []
    for (const t of [...sup.threads].sort((a, b) => b.updated - a.updated)) { const nm = (t.assignee || '').trim(); if (nm && !devs.includes(nm)) devs.push(nm); if (devs.length >= 20) break }
    return send(res, 200, { threads: list, unread, subjects: SUBJECTS, agent: agentState(), devs }), true
  }
  if (p === '/admin/support/helpers') {
    const [code, o] = deskAdmin(req, body)
    return send(res, code, o), true
  }
  // online / offline, and the next one in line
  if (p === '/admin/support/agent') {
    if (req.method === 'POST' && typeof body.on === 'boolean') {
      sup.agentOn = body.on
      saveSup()
      const next = inLine()[0]
      if (body.on && !talking().length && next) connect(next)   // the first one in line comes in right away
    }
    return send(res, 200, { ok: true, agent: agentState() }), true
  }
  if (p === '/admin/support/take' && req.method === 'POST') {
    const t = body.id ? sup.threads.find((x) => x.id === String(body.id)) : inLine()[0]
    if (!t || !isHelp(t)) return send(res, 404, { error: 'not_found', message: body.id ? 'This chat is not here any more.' : 'Nobody is waiting.' }), true
    if (!t.live || t.agent) {
      if (talking().length) return send(res, 409, { error: 'talking', message: 'Close the chat you are in first.' }), true
      connect(t)
    }
    return send(res, 200, { ok: true, id: t.id, agent: agentState() }), true
  }
  // an answer of the team that the AI may use from now on
  if (p === '/admin/support/learned') {
    sup.learned ||= []
    if (req.method === 'POST') {
      if (body.remove) sup.learned = sup.learned.filter((x) => x.id !== String(body.remove))
      else {
        const qq = forAll(body.q).slice(0, 300), a = forAll(body.a).slice(0, 700)
        if (qq.length < 3 || a.length < 3) return send(res, 400, { error: 'empty', message: 'Write the question and the answer.' }), true
        sup.learned.push({ id: id8(), q: qq, a, at: now() })
        if (sup.learned.length > 60) sup.learned.shift()
      }
      saveSup()
    }
    return send(res, 200, { ok: true, learned: [...sup.learned].reverse() }), true
  }
  // what the team teaches the AI helper, and a question to try it with
  if (p === '/admin/support/notes') {
    if (req.method === 'POST') { sup.notes = String(body.notes || '').replace(/\r/g, '').trim().slice(0, 6000); saveSup() }
    return send(res, 200, { ok: true, notes: sup.notes || '', max: 6000, ai: aiReady(), use: await aiUsed() }), true
  }
  if (p === '/admin/support/try' && req.method === 'POST') {
    const text = String(body.text || '').trim().slice(0, 1000)
    if (!text) return send(res, 400, { error: 'empty', message: 'Write a question.' }), true
    if (!aiReady()) return send(res, 409, { error: 'off', message: 'The AI helper has no working key on the server.' }), true
    try {
      const slow = new Promise((_, no) => setTimeout(() => no(new Error('slow')), 70_000).unref())
      const r = await Promise.race([slow, supportAnswer({ who: 'team-try', messages: [{ from: 'user', text }], offers: pubOffers(), methods: pubMethods().map((m) => m.name), mine: 'App: Android\nPlan: paid plan active, about 12 days left\nWhatsApp bot: connected and running now', notes: String(body.notes ?? sup.notes ?? '').slice(0, 6000), learned: sup.learned || [], lang: '', readImg: () => null })])
      return send(res, 200, { ok: true, ...r }), true
    } catch (e) { return send(res, 502, { error: 'failed', message: e?.message === 'limit' ? 'No more answers today (daily limit).' : e?.message === 'slow' ? 'The AI is slow right now. Try again in a minute.' : 'The AI did not answer. Try again.' }), true }
  }
  if (p === '/admin/support/thread') {
    const t = sup.threads.find((x) => x.id === q.id)
    if (!t) return send(res, 404, { error: 'not_found' }), true
    if (t.unreadAdmin || t.reportNew) { t.unreadAdmin = 0; t.reportNew = false; saveSup() }
    return send(res, 200, { thread: { ...agentRow(t), messages: t.messages, info: t.info || '', typing: isTyping(t.id, 'user') }, agent: agentState() }), true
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
  if (p === '/admin/support/assign' && req.method === 'POST') {
    const t = sup.threads.find((x) => x.id === String(body.id || ''))
    if (!t) return send(res, 404, { error: 'not_found' }), true
    const name = String(body.name || '').replace(/[\r\n]/g, ' ').trim().slice(0, 40)
    if (name) t.assignee = name; else delete t.assignee
    saveSup()
    return send(res, 200, { ok: true, assignee: t.assignee || '' }), true
  }
  if ((p === '/admin/support/reply' || p === '/admin/support/close' || p === '/admin/support/delete') && req.method === 'POST') {
    const i = sup.threads.findIndex((x) => x.id === String(body.id || ''))
    if (i < 0) return send(res, 404, { error: 'not_found' }), true
    const t = sup.threads[i]
    if (p.endsWith('/reply')) {
      const text = String(body.text || '').trim()
      if (!text) return send(res, 400, { error: 'empty', message: 'Write a reply.' }), true
      if (isHelp(t) && (!t.live || t.agent)) {   // answering is taking it, and only one at a time
        if (talking().length) return send(res, 409, { error: 'talking', message: 'Close the chat you are in first.' }), true
        connect(t)
      }
      addMsg(t, 'admin', text)
      typingAt.delete(t.id + ':admin')
      if (body.close) { shut(t); t.bye = false }
      // push a background notification to this phone, even if the app is closed
      notify(whose(t), 'Shamzzz team replied', text, 'support')
    } else if (p.endsWith('/close')) { shut(t); t.bye = false }
    else sup.threads.splice(i, 1)
    saveSup()
    return send(res, 200, { ok: true, agent: agentState() }), true
  }
  if (p === '/admin/device/resets' && req.method === 'POST') {
    // gives one phone ONE more "change number" (each press +1, max 3), whether or not it has a number or a plan
    const dev = String(body.device || '').slice(0, 80)
    if (!dev) return send(res, 400, { error: 'no_device' }), true
    C.clearDeviceResets(dev)
    // the answer also lands in the phone's Help chat (latest help thread, reopened), plus a notification that opens it
    const msg = '✅ The Shamzzz team gave you one more number change. You can change your number now.'
    const th = sup.threads.filter((t) => (t.acc ? t.acc === C.holderOf(dev) : t.device === dev) && t.type === 'help' && shown(t)).sort((a, b) => b.updated - a.updated)[0]
    if (th) { addMsg(th, 'admin', msg); th.status = 'open'; saveSup() }
    notify(dev, 'Shamzzz team replied', msg, 'support')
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
      const msg = '✅ The Shamzzz team reset your phone. You can now link a different WhatsApp number.'
      const th = sup.threads.filter((t) => (t.acc ? t.acc === C.holderOf(dev) : t.device === dev) && t.type === 'help' && shown(t)).sort((a, b) => b.updated - a.updated)[0]
      if (th) { addMsg(th, 'admin', msg); th.status = 'open'; saveSup() }
      notify(dev, 'Shamzzz team', msg, 'support')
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
