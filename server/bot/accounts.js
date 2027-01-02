// =====================================================================
//  Zanebot: email + password accounts (separate from the WhatsApp-number plan in plans.js).
//  Email/password login, Google sign-in, forgot-password by OTP (capped at 3 self-service
//  resets, then admin only), self-service account delete, and an admin-granted Pro/Premium
//  badge for the account itself.
//
//  OTP email delivery is fail-closed: a real provider must be configured on the VPS.
//  OTP codes are HMAC-hashed at rest and are never returned by admin APIs or process logs.
// =====================================================================
import { hereNow } from './here.js'
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { addPart, givePart, partsOf, raiseNumber, setPro, setProOwner, tierOf, planOf, TIER_RANK, accId, isAcc, numberOwner, planOfDevice, paidBefore, holderOf, expireNow, endOwner, raiseOwner, lowerOwner, claimNumber, leftOver, walletOf, WALLET_CURRENCY, hasProDevice, packageOfDevice } from './plans.js'
import { zenForget } from './zenchat.js'
import { musicForget } from './music.js'
import { mailForget } from './mailer.js'
import { createLogins, deviceLabel, linkEmailHtml } from './logins.js'

// server.js sets this so an admin change on an account can push a notice to that account's phones
let changeHook = null
export function setAccountHook(f) { changeHook = f }

/** server.js sets this: "another device is logging in" for the phones that are logged in with the account */
let askHook = null
export function setAskHook(f) { askHook = f }

let C = null   // helpers from server.js (see initAccounts)
let db = { byEmail: {}, trialDevices: {}, trialIps: {}, deviceTrials: {}, pendingSignups: {} }

const file = () => path.join(C.dataDir, 'accounts.json')
function load() {
  try { db = { ...db, ...JSON.parse(fs.readFileSync(file(), 'utf8')) } } catch {}
  // abandoned sign-ups (code never entered) would otherwise stay in accounts.json forever
  const cut = Date.now() - 24 * 3600_000
  for (const [e, p] of Object.entries(db.pendingSignups || {})) if ((p?.created || 0) < cut) delete db.pendingSignups[e]
}
function save() {
  fs.mkdirSync(C.dataDir, { recursive: true })
  fs.writeFileSync(file() + '.tmp', JSON.stringify(db))
  fs.renameSync(file() + '.tmp', file())
}

export function initAccounts(ctx) {
  C = ctx
  load()
  for (const a of Object.values(db.byEmail)) for (const g of a.gone || []) goneIdx.set(g.h, a.email)
  // Pro taken away by an older server left the days on the email: end them once
  for (const a of Object.values(db.byEmail)) if (a.proRemoved && !proNow(a) && leftOver(accId(a.email))) endOwner(accId(a.email))
}

const cleanEmail = (e) => String(e || '').trim().toLowerCase().slice(0, 120)
const isEmail = (e) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e)
// ---------------- passwords (scrypt, built into Node — no extra package needed) ----------------
function hashPassword(pw) {
  const salt = crypto.randomBytes(16).toString('hex')
  const hash = crypto.scryptSync(pw, salt, 64).toString('hex')
  return `${salt}:${hash}`
}
function checkPassword(pw, stored) {
  const [salt, hash] = String(stored || '').split(':')
  if (!salt || !hash) return false
  const got = crypto.scryptSync(pw, salt, 64)
  const want = Buffer.from(hash, 'hex')
  return got.length === want.length && crypto.timingSafeEqual(got, want)
}

// ---------------- sessions (opaque token per logged-in device) ----------------
// Only a SHA-256 hash of each token is stored (entry = "<hash>.<issuedMs>"), so a leaked accounts file
// cannot be used to log in. Tokens expire after TOKEN_TTL_MS; a token in use is renewed (sliding) once it is a week old.
// Old raw-hex tokens (48 chars) are still accepted once and upgraded in place, so nobody is logged out by this update.
const TOKEN_TTL_MS = (+process.env.TOKEN_TTL_DAYS || 90) * 86400000
/** The phones this account logged in on (last 5). Used to send a Pro notice to the phone itself, even when no WhatsApp number is tied to it. */
const cleanDevId = (d) => String(d || '').replace(/[^A-Za-z0-9_-]/g, '').slice(0, 80)
function rememberDevice(a, device) {
  const d = cleanDevId(device)
  if (!a || !d) return
  const list = (a.devs || []).filter((x) => x !== d)
  a.devs = [...list, d].slice(-5)
  // a phone is logged in with ONE account: the one before it sends no more notices here, also when its log out never reached us
  for (const o of Object.values(db.byEmail)) if (o !== a && o.devs?.includes(d)) o.devs = o.devs.filter((x) => x !== d)
  // a notice that came while this account was logged in nowhere is shown now
  const p = a.waiting
  if (p) {
    delete a.waiting
    if (Date.now() - p.at < 30 * 86400000) try { changeHook?.([d], p) } catch {}
  }
}
const byAcc = new Map()
/** The email behind an account id of plans.js ('' = not known). */
export function accountEmail(acc) {
  if (!isAcc(acc)) return ''
  if (!byAcc.has(acc)) for (const e of Object.keys(db.byEmail)) byAcc.set(accId(e), e)
  const e = byAcc.get(acc)
  return e && db.byEmail[e] ? e : ''
}
/** Accounts whose email has these letters, or that hold this WhatsApp number (Zonara Support looks a customer up): ten at most. */
export function findAccounts(q) {
  q = String(q || '').trim().toLowerCase()
  const digits = /^[+\d\s-]+$/.test(q) ? q.replace(/\D/g, '').replace(/^0/, '') : ''
  if (q.length < 3) return []
  return Object.values(db.byEmail).filter((a) => a.email.includes(q) || (digits.length >= 6 && linkedNumbers(a).some((n) => String(n?.number || n).includes(digits))))
    .sort((x, y) => y.email.startsWith(q) - x.email.startsWith(q) || y.created - x.created).slice(0, 10).map((a) => ({ email: a.email, id: accId(a.email) }))
}
/** The phones that are logged in with this account. */
export const accountPhones = (acc) => accountDevices(accountEmail(acc)).filter((d) => holderOf(d) === acc || !isAcc(holderOf(d)))
/** The one free day of a new account counts for its number only on the phone it was given on. */
export const accountTrialOn = (email, phone) => db.byEmail[email]?.trialDevice === phone
/** The Pro an account got by itself (sign-up day, or given in Shamar): { tier, until } */
export function accountOwnPlan(email) {
  const a = db.byEmail[email]
  return a && a.tier && (a.tierUntil || 0) > Date.now() ? { tier: a.tier, until: a.tierUntil } : null
}
/** Shamar changed the time of a number: ms < 0 takes the same time off what the account itself was given, no ms = all of it. */
export function cutAccountPlan(acc, ms) {
  const a = db.byEmail[accountEmail(acc)]
  if (!a?.tier) return
  a.tierUntil = ms ? (a.tierUntil || 0) + ms : 0
  if (a.tierUntil <= Date.now()) { a.tier = null; a.tierUntil = 0 }
  save()
}
/** Time on top of everything this account has now, wherever it is written (the account, its plan record, a number that is still on a phone). */
function giveTime(a, ms, tier) {
  const e = effective(a), acc = accId(a.email)
  const best = [proNow(a) ? a.tier : null, tier || e.tier || 'pro'].sort((x, y) => (TIER_RANK[y || ''] || 0) - (TIER_RANK[x || ''] || 0))[0]
  a.tierUntil = Math.max(Date.now(), e.tier ? e.until : 0) + ms
  a.tier = best
  raiseOwner(acc, a.tierUntil, best, ms)
}
/** The account that holds number n: the one its bot was linked with, else the one its plan is on ('' = none). */
const holderAcc = (n, acc) => [acc, numberOwner(n)].find((x) => isAcc(x) && accountEmail(x)) || ''
/** Shamar gives (ms > 0) or takes (ms < 0) time of a number: it goes to the plan of the account that holds it, so the days that are shown
 *  move by exactly that much. false = no account, or only a package: the number's own record is changed instead. */
export function moveNumberTime(n, acc, ms, tier) {
  const h = holderAcc(n, acc), a = h && db.byEmail[accountEmail(h)]
  if (!a) return false
  claimNumber(n, h)
  const e = effective(a)
  if (ms > 0) {
    if (!tier && !e.tier && Object.keys(packageOfDevice(h)).length) return false
    delete a.proRemoved
    setProOwner(h, true); setPro(n, true)
    giveTime(a, ms, tier)
  } else {
    if (!e.tier) return false
    const until = e.until + ms
    if (until > Date.now()) { a.tier ||= e.tier; a.tierUntil = until } else { a.tier = null; a.tierUntil = 0 }
    lowerOwner(h, until)
  }
  save()
  return true
}
/** The same as Pro (the package with WhatsApp), not as Premium. */
export function addNumberPart(n, acc, ms) {
  const h = holderAcc(n, acc)
  if (h) { claimNumber(n, h); const a = db.byEmail[accountEmail(h)]; if (a?.proRemoved) { delete a.proRemoved; save() } }
  addPart(h || n, ms)
}
/** The plan of a number as its owner sees it: the account's end when that is later. */
export function shownPlan(n, acc) {
  const p = planOf(n), h = holderAcc(n, acc), e = h ? effective(db.byEmail[accountEmail(h)]) : null
  return e?.tier && e.until > Math.max(Date.now(), p.until || 0) ? { type: 'paid', active: true, tier: e.tier, until: e.until } : p
}
export function accountDevices(email) { return [...(db.byEmail[cleanEmail(email)]?.devs || [])] }
/** Call with a request that carries the account token and the phone id, so the phone is known for notices. */
export function noteAccountDevice(req, device) {
  const email = accountByToken(req?.headers?.['x-account-token'])
  const a = email && db.byEmail[email]
  const d = cleanDevId(device)
  if (!a || !d) return
  const known = (a.devs || []).includes(d)
  if (known && Date.now() - (a.seenAt || 0) < 10 * 60_000) return
  a.seenAt = Date.now()
  if (!known) rememberDevice(a, d)
  save()
}
/** For Shamar: the WhatsApp numbers this account has linked now: [{ number, status }] */
const linkedNumbers = (a) => (a.numbers || []).filter((n) => numberOwner(n) === accId(a.email)).map((n) => ({ number: n, status: C.waState?.(n) || '' })).filter((x) => x.status)
/** For Shamar: is this account signed in somewhere right now, on what, and when was it last used. */
function signedIn(a) {
  const live = (a.tokens || []).some((x) => { const at = +String(x).split('.')[1]; return !at || Date.now() - at < TOKEN_TTL_MS })
  const on = live ? accountPhones(accId(a.email)).filter((d) => process.env.WEB_APP === '1' || !d.startsWith('web-')).map((d) => (d.startsWith('ios-') ? 'iPhone' : d.startsWith('web-') ? 'Web' : 'Android')) : []
  return { signedIn: on.length > 0, signedOn: on, seenAt: a.seenAt || 0, now: hereNow(accId(a.email)) }
}
const tokHash = (t) => crypto.createHash('sha256').update(String(t)).digest('hex')
function eqHex(a, b) {
  const x = Buffer.from(String(a)), y = Buffer.from(String(b))
  return x.length === y.length && crypto.timingSafeEqual(x, y)
}
/** Does this stored entry belong to the raw token? Returns 'legacy', 'ok', or '' */
function tokenEntryMatch(entry, token) {
  const e = String(entry)
  const dot = e.indexOf('.')
  if (dot < 0) return eqHex(e, token) ? 'legacy' : ''
  return eqHex(e.slice(0, dot), tokHash(token)) ? 'ok' : ''
}
// Only ONE device is logged in: a new session ends all others (see logins.js for the question that comes first).
const goneIdx = new Map()   // hash of an ended token -> email, so that device is told why it was logged out
const hashOf = (entry) => String(entry).split('.')[0]
/** Ends the sessions of an account, all but the one of [keep] (a raw token, or a test of the stored entry). */
function endSessions(a, keep = '') {
  const stay = [], now = Date.now(), stays = typeof keep === 'function' ? keep : (x) => keep && tokenEntryMatch(x, keep)
  for (const x of a.tokens || []) {
    if (stays(x)) { stay.push(x); continue }
    if (!String(x).includes('.')) continue   // very old raw token: never keep it readable in a list
    const h = hashOf(x)
    a.gone = [...(a.gone || []).filter((g) => now - g.at < TOKEN_TTL_MS && g.h !== h), { h, at: now }].slice(-20)
    goneIdx.set(h, a.email)
    tokIdx.delete(h)
  }
  a.tokens = stay
  const left = new Set(stay.map(hashOf))
  for (const h of Object.keys(a.sess || {})) if (!left.has(h)) delete a.sess[h]
}
/** Was the token of this request ended because another device logged in (or the password was changed)? */
export function accountGone(req) {
  const t = req?.headers?.['x-account-token']
  return typeof t === 'string' && t.length > 20 && t.length <= 200 && goneIdx.has(tokHash(t))
}
/** The web app is closed: everybody who is logged in there is logged out. Logins from before logins had a kind are web logins when
 *  the account was never used on a phone; the others end when that browser asks again (see endToken). */
export function endWebSessions() {
  let n = 0
  for (const a of Object.values(db.byEmail)) {
    if (!a.tokens?.length) continue
    const phones = accountPhones(accId(a.email)), webOnly = phones.length > 0 && phones.every((d) => d.startsWith('web-')), had = a.tokens.length
    endSessions(a, (x) => { const kind = a.sess?.[hashOf(x)]?.kind; return kind ? kind !== 'web' : !webOnly })
    n += had - a.tokens.length
  }
  if (n) save()
  return n
}
/** Ends the login of one browser. */
export function endToken(token) {
  const email = accountByToken(token)
  if (!email) return false
  endSessions(db.byEmail[email], (x) => !tokenEntryMatch(x, token))
  save()
  return true
}
/** d = who logs in: { who, kind, label, ask, device } */
function newToken(email, d) {
  const t = crypto.randomBytes(32).toString('hex')
  const a = db.byEmail[email], h = tokHash(t)
  endSessions(a)
  a.devs = []                      // notices go to the new device only
  rememberDevice(a, d.device)
  a.tokens = [`${h}.${Date.now()}`]
  a.sess = { [h]: { who: d.who, kind: d.kind, ask: d.ask ? 1 : 0, seen: Date.now() } }
  delete a.last
  save()
  return t
}
/** The sessions that work now: [{ hash, who, ask, seen }] */
function liveSessions(a) {
  const now = Date.now()
  return (a?.tokens || []).flatMap((x) => {
    const at = +String(x).split('.')[1] || 0
    if (at && now - at > TOKEN_TTL_MS) return []
    const m = a.sess?.[hashOf(x)] || {}
    return [{ hash: hashOf(x), who: m.who || '', ask: !!m.ask, seen: m.seen || at }]
  })
}
/** Which device a request comes from. A browser sends an id it made itself, an app its phone id. */
function deviceOf(req, body) {
  const kind = body[Symbol.for('kind')] || 'android'
  const id = kind === 'web' ? (/^[a-f0-9]{32}$/.test(String(body.browser || '')) ? 'web:' + body.browser : '') : cleanDevId(body.phone || body.device)
  return { who: id, kind, label: deviceLabel(req, body, kind), ask: +body.ask === 1, device: kind === 'web' ? '' : id }
}
// token hash -> email, so a request does not have to scan every account (rebuilt on a miss, never trusted without re-checking the account)
const tokIdx = new Map()
function checkAccountToken(email, token, now) {
  const a = db.byEmail[email]
  const list = a?.tokens || []
  for (let i = 0; i < list.length; i++) {
    const m = tokenEntryMatch(list[i], token)
    if (!m) continue
    if (m === 'legacy') { list[i] = `${tokHash(token)}.${now}`; save(); return email }   // upgrade old raw token
    const issued = +String(list[i]).slice(String(list[i]).indexOf('.') + 1) || 0
    if (now - issued > TOKEN_TTL_MS) { list.splice(i, 1); save(); return null }          // expired
    if (now - issued > 7 * 86400000) { list[i] = `${tokHash(token)}.${now}`; save() }   // sliding renewal
    return email
  }
  return undefined   // not in this account
}
function accountByToken(token) {
  if (!token || typeof token !== 'string' || token.length > 200) return null
  const now = Date.now()
  const h = tokHash(token)
  const hit = tokIdx.get(h)
  if (hit && db.byEmail[hit]) {
    const r = checkAccountToken(hit, token, now)
    if (r !== undefined) { if (!r) tokIdx.delete(h); return r }
  }
  tokIdx.delete(h)
  for (const email of Object.keys(db.byEmail)) {
    if (email === hit) continue
    const r = checkAccountToken(email, token, now)
    if (r === undefined) continue
    if (r) tokIdx.set(h, email)
    return r
  }
  return null
}
function auth(body, req) {
  const t = body.accountToken || req?.headers?.['x-account-token']
  const email = accountByToken(t)
  return email ? { email, a: db.byEmail[email] } : null
}

const proNow = (a) => !!a?.tier && (a.tierUntil || 0) > Date.now()
/** Is the account this request is logged in with on Pro / Premium right now? (the app sends its account token with every bot call) */
export function accountPro(req) {
  const email = accountByToken(req?.headers?.['x-account-token'])
  return !!email && proNow(db.byEmail[email])
}
/** Every email account that has this WhatsApp number linked — so Shamar can see, on the number's own
 * page, which account's Pro is unlocking its tools, and take that Pro away right there. */
export function accountsForNumber(n) {
  n = String(n || '').replace(/[^0-9]/g, '')
  if (!n) return []
  return Object.values(db.byEmail)
    .filter((a) => (a.numbers || []).includes(n))
    .map((a) => ({ email: a.email, tier: proNow(a) ? a.tier : null, pro: proNow(a), tierUntil: a.tierUntil || 0, ...signedIn(a) }))
}
/** Pro given to an email account counts for the number that runs on it (planOf asks this before a bot is locked). */
export const numberAccountPro = (n) => {
  const o = numberOwner(n)
  return Object.values(db.byEmail).some((a) => proNow(a) && (a.numbers || []).includes(n) && (!isAcc(o) || o === accId(a.email)))
}
/** Does this account (its id) have the WhatsApp bot open: Pro it was given, Pro it bought, or a package with WhatsApp? */
export const holderPro = (acc) => !!acc && isAcc(acc) && (!!accountOwnPlan(accountEmail(acc)) || hasProDevice(acc) || 'wa' in packageOfDevice(acc))
/** Remembers which WhatsApp numbers belong to the account (n was already checked with the bot's own token). */
export function linkAccountNumber(req, n) {
  const email = accountByToken(req?.headers?.['x-account-token'])
  const a = email && db.byEmail[email]
  if (!a || !n || (a.numbers || []).includes(n)) return
  a.numbers = [...(a.numbers || []).slice(-4), n]
  save()
}

// ---------------- log in on one device at a time ----------------
const logins = createLogins({
  db: () => db, save, live: liveSessions,
  linked: (a) => (C.botsOf?.(a.email) || []).length > 0,
  grant: (email, d) => { const accountToken = newToken(email, d); return { ok: true, accountToken, account: pubAccount(db.byEmail[email]) } },
  notify: (a) => { try { askHook?.(accountPhones(accId(a.email))) } catch {} },
  mail: (email, label, link) => sendMail(email, 'Log in to Zonara?', linkEmailHtml(label, link)),
})
export const loginPage = (req, res, url) => logins.page(req, res, url)
/** The password, the code or Google was right: let the device in, or answer that it has to wait. */
async function enter(req, res, body, email, more = {}, how = {}) {
  const a = db.byEmail[email], d = deviceOf(req, body)
  const stop = await logins.start(email, d, how)
  if (!stop) return C.send(res, 200, { ok: true, ...more, accountToken: newToken(email, d), account: pubAccount(a) })
  const [code, j] = stop
  if (code !== 200 || d.ask) return C.send(res, code, j)
  // an app that does not know the waiting page yet: it says what to do, and the next try goes through
  return C.send(res, 403, { error: 'verify', message: j.wait === 'device' ? 'Accept this log in on your other device, then log in again here.' : j.emailFailed ? EMAIL_FAIL_MSG : 'We sent a link to your email. Open it, then log in again here.' })
}

const MAX_RESETS = 3
const OTP_TTL = 10 * 60_000

// ---------------- 6-digit codes: one set of rules for sign-up, log in and forgot password ----------------
// - 5 wrong tries kill the code and lock that email for OTP_LOCK. After the lock a NEW code has to be requested.
// - locked again on the same day: 15 minutes, then an hour each time, so codes cannot be guessed one after the other
// - going back and starting again does not get around the lock, and does not give 5 more tries
// - a new code is sent at most once every OTP_RESEND
const OTP_TRIES = 5
const OTP_LOCK = Math.max(1, +(process.env.OTP_LOCK_MINUTES || 5)) * 60_000
const OTP_RESEND = 60_000
const lockFor = (n) => n <= 1 ? OTP_LOCK : Math.max(OTP_LOCK, n === 2 ? 15 * 60_000 : 60 * 60_000)
const secs = (ms) => Math.max(1, Math.ceil(ms / 1000))
const waitText = (ms) => { const s = secs(ms); return s < 60 ? `${s} seconds` : `${Math.ceil(s / 60)} minute${s > 60 ? 's' : ''}` }
const lockLeft = (o) => Math.max(0, (o?.lockedUntil || 0) - Date.now())
const resendLeft = (o) => Math.max(0, (o?.sentAt || 0) + OTP_RESEND - Date.now())
const otpLive = (o) => !!o?.codeHash && Date.now() < o.expires
// HMAC uses the server-only Brevo API key as a pepper. The raw 6-digit OTP is never persisted.
const otpHash = (code) => crypto.createHmac('sha256', EMAIL_API_KEY).update(String(code)).digest('hex')
const newOtp = (prev) => {
  const code = String(crypto.randomInt(100000, 1000000))
  const otp = { codeHash: otpHash(code), expires: Date.now() + OTP_TTL, tries: otpLive(prev) ? prev.tries || 0 : 0, sentAt: Date.now(), ...(prev?.locks && Date.now() - (prev.lockAt || 0) < DAY_MS ? { locks: prev.locks, lockAt: prev.lockAt } : {}) }
  Object.defineProperty(otp, 'deliveryCode', { value: code, enumerable: false })
  return otp
}
// Every code is a real email and there are only so many of those in a day: one address cannot use them all up.
const codeHits = new Map()
function codesLimited(ip, email) {
  const over = C.sharedLimited('otp', ip, email), t = Date.now()
  if (/^(::ffff:)?127\.|^::1$/.test(ip)) return over   // this machine itself
  const l = (codeHits.get(ip) || []).filter((x) => t - x < DAY_MS)
  if (codeHits.size > 5000) for (const [k, v] of codeHits) if (t - (v[v.length - 1] || 0) > DAY_MS) codeHits.delete(k)
  if (over || l.length >= 90 || l.filter((x) => t - x < 3600_000).length >= 35) return true
  codeHits.set(ip, [...l, t])
  return false
}
const lockedAnswer = (o) => [429, { error: 'locked', wait: secs(lockLeft(o)), triesLeft: 0, message: `Too many wrong codes. Wait ${waitText(lockLeft(o))}, then request a new code.` }]
/** May a new code be sent now? null = yes, otherwise the [status, body] to answer. */
function otpBlocked(o) {
  if (lockLeft(o)) return lockedAnswer(o)
  if (resendLeft(o)) return [429, { error: 'wait', wait: secs(resendLeft(o)), message: `Wait ${waitText(resendLeft(o))} before requesting another code.` }]
  return null
}
/** Checks a typed code and counts wrong tries (changes o: save afterwards). null = right. */
function otpWrong(o, typed) {
  if (lockLeft(o)) return lockedAnswer(o)
  if (!otpLive(o)) return [400, { error: 'expired', message: 'This code expired. Request a new one.' }]
  const code = String(typed || '').trim()
  if (!/^\d{6}$/.test(code)) return [400, { error: 'bad_code', triesLeft: OTP_TRIES - (o.tries || 0), message: 'Enter all 6 digits.' }]
  if (eqHex(otpHash(code), o.codeHash || '')) return null
  o.tries = (o.tries || 0) + 1
  if (o.tries >= OTP_TRIES) {
    o.codeHash = null
    o.locks = Date.now() - (o.lockAt || 0) < DAY_MS ? (o.locks || 0) + 1 : 1
    o.lockAt = Date.now()
    o.lockedUntil = Date.now() + lockFor(o.locks)
    return lockedAnswer(o)
  }
  const left = OTP_TRIES - o.tries
  return [400, { error: 'bad_code', triesLeft: left, message: `Wrong code. ${left} ${left === 1 ? 'try' : 'tries'} left.` }]
}
// Fake code state for emails that have no password account: same tries / lock / resend rules as a real code,
// but nothing is emailed and the code can never match (it is not 6 digits). Kept in memory only.
const ghostOtps = new Map()
function ghostOtp(email) {
  let g = ghostOtps.get(email)
  if (!g || (!otpLive(g) && !lockLeft(g))) {
    g = { codeHash: otpHash('ghost'), expires: Date.now() + OTP_TTL, tries: 0, sentAt: g?.sentAt || 0, ...(g?.locks ? { locks: g.locks, lockAt: g.lockAt } : {}) }
    ghostOtps.set(email, g)
    if (ghostOtps.size > 5000) ghostOtps.delete(ghostOtps.keys().next().value)
  }
  return g
}
// ---------------- OTP email ----------------
// EMAIL_PROVIDER=brevo + EMAIL_API_KEY (your Brevo API key, kept only in the VPS's env — never
// in code or chat) + EMAIL_FROM (a sender address on your verified domain) send a real email.
// OTP delivery is fail-closed: never create a usable OTP unless a real email provider is configured.
const EMAIL_PROVIDER = process.env.EMAIL_PROVIDER || ''
const EMAIL_API_KEY = process.env.EMAIL_API_KEY || ''
const EMAIL_FROM = process.env.EMAIL_FROM || ''
const EMAIL_FROM_NAME = process.env.EMAIL_FROM_NAME || 'Zonara'
const EMAIL_CONFIGURED = EMAIL_PROVIDER === 'brevo' && !!EMAIL_API_KEY && isEmail(EMAIL_FROM)

// Branded HTML for the OTP email (used for both forgot-password and sign-up verification —
// the wording stays generic ("verification code") so one template fits both).
const otpEmailHtml = (code) => `
<div style="font-family:-apple-system,Segoe UI,Roboto,Arial,sans-serif;max-width:420px;margin:0 auto;padding:32px 24px;background:#F4F1EA;">
  <div style="text-align:center;margin-bottom:22px;">
    <div style="display:inline-block;width:52px;height:52px;line-height:52px;border-radius:50%;background:#203429;color:#ffffff;font-size:20px;font-weight:800;font-family:Arial,sans-serif;">Z</div>
    <div style="margin-top:10px;font-size:19px;font-weight:800;color:#18231F;">Zonara</div>
  </div>
  <div style="background:#ffffff;border-radius:16px;padding:26px 20px;text-align:center;">
    <p style="color:#6D736F;font-size:14px;margin:0 0 14px;">Your verification code</p>
    <div style="font-size:32px;font-weight:800;letter-spacing:8px;color:#1B7F5A;font-family:Arial,sans-serif;">${code}</div>
    <p style="color:#6D736F;font-size:13px;margin:16px 0 0;">This code expires in 10 minutes.</p>
  </div>
  <p style="color:#A3AEA5;font-size:12px;text-align:center;margin-top:20px;">If you didn't request this, you can safely ignore this email.</p>
</div>`.trim()

// Returns true only when the provider accepted the message. OTPs are never exposed through admin APIs
// or server logs. A timeout prevents a slow provider from tying up an API request indefinitely.
const sendOtpEmail = (email, code) => sendMail(email, 'Your Zonara verification code', otpEmailHtml(code))
const esc = (s) => String(s ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c])
/** A problem somebody reported in the app, as an email to the team ([to] is set in Shamar). An answer to it goes to the person. */
export const reportMail = (to, { subject, text, from = '', number = '', info = '', no = '' }) => sendMail(to, `[Zonara] ${subject}${no ? ' #' + no : ''}`.replace(/[\r\n]+/g, ' ').slice(0, 150), `
<div style="font-family:-apple-system,Segoe UI,Roboto,Arial,sans-serif;font-size:15px;color:#18231F;">
  <p style="white-space:pre-wrap;margin:0 0 18px;">${esc(text) || '(photo)'}</p>
  <p style="color:#6D736F;font-size:13px;margin:0;">${[from, number && '+' + number, info, no && 'Help ID ' + no].filter(Boolean).map(esc).join('<br>')}</p>
</div>`.trim(), isEmail(from) ? from : '')
/** The login code of a helper (Zonara Support). */
export async function helperCodeMail(email, code) {
  return (await sendMail(email, 'Zonara Support login code', otpEmailHtml(code))) === 'sent'
}
async function sendMail(email, subject, htmlContent, replyTo = '') {
  if (!EMAIL_CONFIGURED) return 'failed'
  try {
    const r = await fetch(process.env.EMAIL_TEST_URL || 'https://api.brevo.com/v3/smtp/email', {
      method: 'POST',
      headers: { 'api-key': EMAIL_API_KEY, 'Content-Type': 'application/json', accept: 'application/json' },
      signal: AbortSignal.timeout(10000),
      body: JSON.stringify({ sender: { email: EMAIL_FROM, name: EMAIL_FROM_NAME }, to: [{ email }], ...(replyTo ? { replyTo: { email: replyTo } } : {}), subject, htmlContent }),
    })
    if (r.ok) return 'sent'
    console.warn(`[account email] Email provider rejected the send (HTTP ${r.status}).`)
    return 'failed'
  } catch (e) {
    console.warn(`[account email] Email provider request failed (${e?.name || 'Error'}).`)
    return 'failed'
  }
}
const EMAIL_FAIL_MSG = 'Could not send the email right now. Please wait a moment and tap Resend, or contact the Shamzzz team if this keeps happening.'

// The plan of an account: its own Pro, or the Pro of a WhatsApp number linked to it (time added to the number in Shamar
// counts too) - whichever is higher.
function effective(a) {
  let tier = a.tierUntil && a.tierUntil > Date.now() ? a.tier : null
  let until = a.tierUntil || 0
  const me = accId(a.email), own = planOfDevice(me)
  if (own.type === 'paid' && own.tier) {
    if ((TIER_RANK[own.tier] || 0) > (TIER_RANK[tier || ''] || 0)) tier = own.tier
    if (own.until > until) until = own.until
  }
  for (const n of a.numbers || []) {
    const o = numberOwner(n)
    if (isAcc(o) && o !== me) continue   // this number runs on another account now
    const t = tierOf(n)
    if (!t) continue
    if ((TIER_RANK[t] || 0) > (TIER_RANK[tier || ''] || 0)) tier = t
    const u = planOf(n)?.until || 0
    if (u > until) until = u
  }
  return { tier, until }
}
/** Only WhatsApp / only Telegram, and until when. */
const partsNow = (a) => { const p = packageOfDevice(accId(a.email)), parts = partsOf(accId(a.email)); return { parts, partsUntil: Object.fromEntries(parts.map((k) => [k, p[k]])) } }
const pubAccount = (a) => {
  const e = effective(a)
  return { email: a.email, provider: a.provider, tier: e.tier, tierUntil: e.until, resetsLeft: Math.max(0, MAX_RESETS - (a.resetsUsed || 0)), created: a.created }
}
/** The emails of a group, for the news of the team: everybody, who has Pro now, or whose Pro is over. */
export function mailPeople(group) {
  return Object.values(db.byEmail).filter((a) => {
    if (group === 'all') return true
    const e = effective(a)
    return group === 'pro' ? !!e.tier : !e.tier && (a.tierUntil > 0 || !!a.proRemoved || paidBefore(accId(a.email)) || (a.numbers || []).some((n) => paidBefore(n, true)))
  }).map((a) => a.email)
}
/** When this account was created (0 = unknown). */
export const accountMade = (email) => db.byEmail[email]?.created || 0
/** The email this request is logged in with ('' = none). */
export function accountEmailOf(req) { return accountByToken(req?.headers?.['x-account-token']) || '' }
/** Is this email's account on Pro / Premium right now (its own plan or a linked number's)? */
export function emailPro(email) {
  const a = email && db.byEmail[String(email).toLowerCase()]
  return !!a && !!effective(a).tier
}

// ---------------- 1-day free Pro trial on signup ----------------
// Given free once per new account, gated by the device (so one phone can't farm it by making
// several accounts) with a soft per-IP-per-day cap as a backstop. Grants the account itself a
// 24h Pro badge, and — via deviceTrials — also reaches the WhatsApp number that device links
// next (see applyDeviceTrialToNumber, called from server.js when a bot first connects), so the
// trial actually unlocks the Pro+ tools, not just the Settings badge.
const DAY_MS = 24 * 60 * 60 * 1000
const TRIAL_MS = 24 * 60 * 60 * 1000   // 1 day
const MAX_TRIAL_PER_IP_PER_DAY = 3

function grantSignupTrial(a, device, ip) {
  device = String(device || '').slice(0, 128)
  if (!device) return false
  db.trialDevices ||= {}
  db.trialIps ||= {}
  db.deviceTrials ||= {}
  if (db.trialDevices[device]) return false   // this device already used its one free trial
  const now = Date.now()
  const today = Math.floor(now / DAY_MS)
  const ipRec = db.trialIps[ip] && db.trialIps[ip].day === today ? db.trialIps[ip] : { day: today, count: 0 }
  if (ipRec.count >= MAX_TRIAL_PER_IP_PER_DAY) return false   // too many new trials from this IP today
  ipRec.count++
  db.trialIps[ip] = ipRec
  db.trialDevices[device] = now
  a.tier = 'pro'
  a.tierUntil = Math.max(a.tierUntil || 0, now) + TRIAL_MS
  a.trialGranted = now
  a.trialDevice = device
  db.deviceTrials[device] = { tierUntil: a.tierUntil, appliedTo: '' }
  return true
}

/** Called from server.js when a WhatsApp number first connects on a device. If that device has
 *  an unused, still-active signup trial, the same Pro tier is extended to the number too. */
export function applyDeviceTrialToNumber(device, number) {
  device = String(device || '')
  const t = db.deviceTrials?.[device]
  if (!t || t.appliedTo || Date.now() > t.tierUntil) return false
  raiseNumber(number, t.tierUntil)
  t.appliedTo = number
  save()
  return true
}

/** User-facing /api/account/* routes. Returns true when handled. */
export async function accountsApp(req, res, url, body, ip) {
  const p = url.pathname
  const send = C.send
  if (!p.startsWith('/api/account/')) return false

  // Never fall back to admin-readable codes or pretend an email was sent.
  const otpIssuingRoute = new Set([
    '/api/account/signup/start', '/api/account/signup/resend',
    '/api/account/login/start', '/api/account/login/resend',
    '/api/account/forgot/start',
  ])
  if (otpIssuingRoute.has(p) && !EMAIL_CONFIGURED) {
    return send(res, 503, { error: 'email_unavailable', message: 'Email verification is temporarily unavailable. Please try again later.' }), true
  }

  if (p === '/api/account/register') {
    // Closed: this route created an account (and a free trial) for ANY email with no code check, which skips
    // the email verification of /signup/start + /signup/verify. Every current app build uses the verified flow.
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    return send(res, 426, { error: 'update_required', message: 'Please update the app to create an account.' }), true
  }

  // ---- sign-up with email verification (6-digit code), used by the "Create account" flow ----
  // (the old one-step /register is closed above: every sign-up must prove the email with a code.)
  if (p === '/api/account/signup/start') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    const pw = String(body.password || '')
    if (!isEmail(email)) return send(res, 400, { error: 'bad_email', message: 'Enter a valid email.' }), true
    if (pw.length < 6) return send(res, 400, { error: 'bad_password', message: 'Password must be at least 6 characters.' }), true
    if (db.byEmail[email]) return send(res, 409, { error: 'exists', message: 'An account with this email already exists.' }), true
    if (C.rateLimited('signup:' + ip + ':' + email, 15)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    db.pendingSignups ||= {}
    const old = db.pendingSignups[email]
    if (lockLeft(old?.otp)) { const [c, j] = lockedAnswer(old.otp); return send(res, c, j), true }
    // went back and pressed "Create account" again: the code just sent still counts (and so do its wrong tries)
    if (old && otpLive(old.otp) && resendLeft(old.otp) && checkPassword(pw, old.passHash)) return send(res, 200, { ok: true, resendIn: secs(resendLeft(old.otp)) }), true
    // same email again with a different password inside the resend window: do not send another mail (email-bombing a victim)
    if (old && resendLeft(old.otp)) return send(res, ...otpBlocked(old.otp)), true
    if (codesLimited(ip, email)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    db.pendingSignups[email] = {
      passHash: hashPassword(pw),
      device: String(body.device || '').slice(0, 128),
      otp: newOtp(old?.otp),
      created: Date.now(),
    }
    save()
    const sent1 = await sendOtpEmail(email, db.pendingSignups[email].otp.deliveryCode)
    if (sent1 === 'failed') return send(res, 200, { ok: true, emailFailed: true, message: EMAIL_FAIL_MSG }), true
    return send(res, 200, { ok: true, message: 'Enter the code sent to your email to finish creating your account.' }), true
  }

  if (p === '/api/account/signup/resend') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    const pend = db.pendingSignups?.[email]
    if (!pend) return send(res, 400, { error: 'no_pending', message: 'Start creating your account again.' }), true
    const no = otpBlocked(pend.otp)
    if (no) return send(res, ...no), true
    if (codesLimited(ip, email)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    pend.otp = newOtp(pend.otp)
    save()
    const sent2 = await sendOtpEmail(email, pend.otp.deliveryCode)
    if (sent2 === 'failed') return send(res, 200, { ok: true, emailFailed: true, resendIn: secs(OTP_RESEND), message: EMAIL_FAIL_MSG }), true
    return send(res, 200, { ok: true, resendIn: secs(OTP_RESEND) }), true
  }

  if (p === '/api/account/signup/verify') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    const pend = db.pendingSignups?.[email]
    if (!pend) return send(res, 400, { error: 'no_pending', message: 'Start creating your account again.' }), true
    const no = otpWrong(pend.otp, body.code)
    if (no) { save(); return send(res, ...no), true }
    if (db.byEmail[email]) { delete db.pendingSignups[email]; save(); return send(res, 409, { error: 'exists', message: 'An account with this email already exists.' }), true }
    db.byEmail[email] = { email, provider: 'password', passHash: pend.passHash, tier: null, tierUntil: 0, resetsUsed: 0, created: Date.now(), tokens: [] }
    // See the comment in /api/account/register: no client-claimed number is trusted here either —
    // applyDeviceTrialToNumber (server.js) grants the number once this device actually pairs it.
    const trial = grantSignupTrial(db.byEmail[email], pend.device, ip)
    delete db.pendingSignups[email]
    save()
    return send(res, 200, { ok: true, trial, accountToken: newToken(email, deviceOf(req, body)), account: pubAccount(db.byEmail[email]) }), true
  }

  // while an email is typed: is there an account with it? (Sign up and Forgot password say the same.)
  if (p === '/api/account/exists') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    if (!isEmail(email)) return send(res, 400, { error: 'bad_email', message: 'Enter a valid email.' }), true
    if (C.rateLimited('exists:' + (String(body.device || '').slice(0, 80) || ip), 25) || C.rateLimited('existsip:' + ip, 150)) return send(res, 429, { error: 'too_many' }), true
    const a = db.byEmail[email]
    return send(res, 200, { ok: true, exists: !!a, google: !!a && a.provider !== 'password' }), true
  }

  // ---- log in with email + password, then a 6-digit email code (2 steps) ----
  // The old one-step /api/account/login no longer hands out a session: otherwise it would skip the code.
  if (p === '/api/account/login') {
    return send(res, 426, { error: 'update_required', message: 'Please update the app to log in.' }), true
  }

  if (p === '/api/account/login/start') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    if (C.rateLimited('login:' + ip + ':' + cleanEmail(body.email))) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    const email = cleanEmail(body.email)
    const a = db.byEmail[email]
    if (!a || a.provider !== 'password' || !checkPassword(String(body.password || ''), a.passHash)) {
      return send(res, 401, { error: 'bad_credentials', message: 'Wrong email or password.' }), true
    }
    { const w = deviceOf(req, body).who; if (logins.closed(a) && !(w && (a.last === w || liveSessions(a).some((s) => s.who === w)))) return send(res, ...logins.CLOSED), true }
    if (lockLeft(a.loginOtp)) { const [c, j] = lockedAnswer(a.loginOtp); return send(res, c, j), true }
    // logged in again within a minute: the code just sent still counts (and so do its wrong tries)
    if (otpLive(a.loginOtp) && resendLeft(a.loginOtp)) return send(res, 200, { ok: true, resendIn: secs(resendLeft(a.loginOtp)) }), true
    if (codesLimited(ip, email)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    a.loginOtp = newOtp(a.loginOtp)
    save()
    const sent3 = await sendOtpEmail(email, a.loginOtp.deliveryCode)
    if (sent3 === 'failed') return send(res, 200, { ok: true, emailFailed: true, message: EMAIL_FAIL_MSG }), true
    return send(res, 200, { ok: true, message: 'Enter the code sent to your email to finish logging in.' }), true
  }

  if (p === '/api/account/login/resend') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    const a = db.byEmail[email]
    if (!a?.loginOtp) return send(res, 400, { error: 'no_pending', message: 'Log in again to get a new code.' }), true
    const no = otpBlocked(a.loginOtp)
    if (no) return send(res, ...no), true
    if (codesLimited(ip, email)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    a.loginOtp = newOtp(a.loginOtp)
    save()
    const sent4 = await sendOtpEmail(email, a.loginOtp.deliveryCode)
    if (sent4 === 'failed') return send(res, 200, { ok: true, emailFailed: true, resendIn: secs(OTP_RESEND), message: EMAIL_FAIL_MSG }), true
    return send(res, 200, { ok: true, resendIn: secs(OTP_RESEND) }), true
  }

  if (p === '/api/account/login/verify') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    const a = db.byEmail[email]
    if (!a?.loginOtp) return send(res, 400, { error: 'no_pending', message: 'Log in again to get a new code.' }), true
    const no = otpWrong(a.loginOtp, body.code)
    if (no) { save(); return send(res, ...no), true }
    delete a.loginOtp
    save()
    await enter(req, res, body, email, {}, { proven: true })
    return true
  }

  // ---- the new device waits, the device that is logged in answers (see logins.js) ----
  if (p === '/api/account/login/wait' || p === '/api/account/login/cancel') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    if (p.endsWith('cancel')) { logins.cancel(body.poll); return send(res, 200, { ok: true }), true }
    return send(res, ...await logins.wait(body.poll, body.again === true)), true
  }
  if (p === '/api/account/asks' || p === '/api/account/answer') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const au = auth(body, req)
    if (!au) return send(res, 401, { error: 'bad_token' }), true
    if (p.endsWith('answer')) {
      if (!logins.answer(au.email, body.id, body.yes === true)) return send(res, 410, { error: 'gone', message: 'This log in request has ended.' }), true
      return send(res, 200, { ok: true }), true
    }
    const h = tokHash(body.accountToken || req.headers['x-account-token']), m = (au.a.sess ||= {})[h] ||= {}
    // now known: this session has the Accept / Decline window. Written once an hour, not on every question.
    if (!m.ask || !m.who || Date.now() - (m.seen || 0) > 3600_000) { const d = deviceOf(req, body); Object.assign(m, { who: d.who || m.who || '', kind: d.kind, ask: 1, seen: Date.now() }); save() }
    return send(res, 200, { ok: true, ask: logins.pending(au.email) }), true
  }

  if (p === '/api/account/google') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const clientId = process.env.GOOGLE_CLIENT_ID || ''
    if (!clientId) return send(res, 503, { error: 'not_configured', message: 'Google sign-in is not set up on the server yet.' }), true
    let info
    try {
      const r = await fetch(`${process.env.GOOGLE_TEST_URL || 'https://oauth2.googleapis.com/tokeninfo'}?id_token=${encodeURIComponent(String(body.idToken || '').slice(0, 4000))}`, { signal: AbortSignal.timeout(10_000) })
      info = await r.json()
    } catch {
      return send(res, 502, { error: 'google', message: "Couldn't reach Google. Try again." }), true
    }
    // tokeninfo returns email_verified as the STRING "true"/"false": a plain truthiness check accepts "false" too.
    if (!info?.email || String(info.email_verified) !== 'true' || info.aud !== clientId || !/^(https:\/\/)?accounts\.google\.com$/.test(String(info.iss || ''))) {
      return send(res, 400, { error: 'bad_token', message: 'Google sign-in failed. Try again.' }), true
    }
    const email = cleanEmail(info.email)
    let isNew = false
    if (!db.byEmail[email]) {
      db.byEmail[email] = { email, provider: 'google', googleId: info.sub, tier: null, tierUntil: 0, resetsUsed: 0, created: Date.now(), tokens: [] }
      isNew = true
    }
    let trial = false
    if (isNew) {
      // Same as /api/account/register: body.number is unverified client input, never trusted
      // for an instant Pro grant — applyDeviceTrialToNumber applies it once the device pairs for real.
      trial = grantSignupTrial(db.byEmail[email], body.device, ip)
    }
    save()
    if (isNew) return send(res, 200, { ok: true, trial, accountToken: newToken(email, deviceOf(req, body)), account: pubAccount(db.byEmail[email]) }), true
    await enter(req, res, body, email, { trial: false })
    return true
  }

  if (p === '/api/account/me') {
    const au = auth(body, req)
    if (!au) return send(res, 401, { error: 'bad_token' }), true
    noteAccountDevice(req, body.device)
    return send(res, 200, { ok: true, account: pubAccount(au.a) }), true
  }

  // Log out: the server forgets this device's token. The app waits for this answer before it leaves the app screens.
  if (p === '/api/account/logout') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const t = body.accountToken || req?.headers?.['x-account-token']
    const email = accountByToken(t)
    // a bot must not go on running for an account that nobody is logged in with
    const bots = email ? C.botsOf?.(email) || [] : []
    if (bots.length) return send(res, 409, { error: 'bot_linked', message: `A ${bots.join(' and ')} bot is still linked. Unlink it in the Bots tab first, then log out.` }), true
    if (email) {
      const a = db.byEmail[email]
      const h = tokHash(t)
      a.last = a.sess?.[h]?.who || deviceOf(req, body).who   // see logins.js: 'back'
      a.tokens = (a.tokens || []).filter((x) => !tokenEntryMatch(x, t))
      if (a.sess) delete a.sess[h]
      a.devs = (a.devs || []).filter((x) => x !== cleanDevId(body.device))   // no more notices of this account on this phone
      save()
    }
    // a token the server no longer knows is already logged out: that is a success too
    return send(res, 200, { ok: true, loggedOut: true, already: !email }), true
  }

  if (p === '/api/account/change-password') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const au = auth(body, req)
    if (!au) return send(res, 401, { error: 'bad_token' }), true
    if (au.a.provider !== 'password') return send(res, 400, { error: 'no_password', message: 'This account signs in with Google — there is no password to change.' }), true
    if (C.rateLimited('chpass:' + au.email, 10)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    if (!checkPassword(String(body.oldPassword || ''), au.a.passHash)) return send(res, 401, { error: 'bad_password', message: 'Current password is wrong.' }), true
    const pw = String(body.newPassword || '')
    if (pw.length < 6) return send(res, 400, { error: 'bad_password', message: 'New password must be at least 6 characters.' }), true
    au.a.passHash = hashPassword(pw)
    // a password change logs every OTHER device out (same as a reset); this phone keeps its session
    const keep = body.accountToken || req?.headers?.['x-account-token']
    endSessions(au.a, keep)
    save()
    return send(res, 200, { ok: true }), true
  }

  if (p === '/api/account/delete') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const au = auth(body, req)
    if (!au) return send(res, 401, { error: 'bad_token' }), true
    // Deleting needs more than the session token: the password (password accounts) or the typed word DELETE (Google accounts).
    if (C.rateLimited('delacc:' + ip + ':' + au.email)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    if (au.a.provider === 'password') {
      if (!checkPassword(String(body.password || ''), au.a.passHash)) return send(res, 401, { error: 'bad_password', message: 'Wrong password. Your account was NOT deleted.' }), true
    } else if (String(body.confirm || '').trim().toUpperCase() !== 'DELETE') {
      return send(res, 400, { error: 'confirm', message: 'Type DELETE to confirm. Your account was NOT deleted.' }), true
    }
    const bots = C.botsOf?.(au.email) || []
    if (bots.length) return send(res, 409, { error: 'bot_linked', message: `A ${bots.join(' and ')} bot is still linked. Unlink it in the Bots tab first, then delete the account.` }), true
    delete db.byEmail[au.email]
    save()
    mailForget(au.email)
    try { musicForget(accId(au.email)) } catch (e) { console.log('[music] forget: ' + (e?.name || 'Error')) }
    try { zenForget(accId(au.email)) } catch (e) { console.log('[zen] forget: ' + (e?.name || 'Error')) }
    return send(res, 200, { ok: true, deleted: true }), true
  }

  // ---- forgot password (OTP) ----
  // By request: tell the user straight away if the email isn't registered, rather than the more
  // cautious "if that email has an account" wording (which hides this on purpose, to stop someone
  // probing emails one at a time) — clearer for real users, at the cost of that protection.
  if (p === '/api/account/forgot/start') {   // also "Resend code"
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    if (!isEmail(email)) return send(res, 400, { error: 'bad_email', message: 'Enter a valid email.' }), true
    const a = db.byEmail[email]
    // Works for ANY email and answers the same way, so it cannot be used to find out who has an account.
    // A code is only really emailed when the email belongs to a password account (see ghostOtp below).
    if (!a || a.provider !== 'password') {
      const g = ghostOtp(email)
      const gno = otpBlocked(g)
      if (gno) return send(res, ...gno), true
      if (codesLimited(ip, email)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
      const ng = { ...newOtp(g), codeHash: otpHash('ghost') }   // never a real code
      ghostOtps.set(email, ng)
      return send(res, 200, { ok: true, resendIn: secs(OTP_RESEND), message: 'A code was sent to your email.' }), true
    }
    const no = otpBlocked(a.otp)
    if (no) return send(res, ...no), true
    if (codesLimited(ip, email)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    a.otp = newOtp(a.otp?.verified ? null : a.otp)
    save()
    const sent5 = await sendOtpEmail(email, a.otp.deliveryCode)
    if (sent5 === 'failed') return send(res, 200, { ok: true, emailFailed: true, resendIn: secs(OTP_RESEND), message: EMAIL_FAIL_MSG }), true
    return send(res, 200, { ok: true, resendIn: secs(OTP_RESEND), message: 'A code was sent to your email.' }), true
  }

  if (p === '/api/account/forgot/verify') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    const a = db.byEmail[email]
    if (!a || a.provider !== 'password') {
      // no real code exists: behave like a wrong code (same tries counter and lock as a real account), never "not registered"
      const g = ghostOtp(email)
      const gno = otpWrong(g, body.code)
      return send(res, ...(gno || [400, { error: 'bad_code', message: 'Wrong code.' }])), true
    }
    if (!a.otp) return send(res, 400, { error: 'expired', message: 'This code expired. Request a new one.' }), true
    const no = otpWrong(a.otp, body.code)
    if (no) { save(); return send(res, ...no), true }
    const resetToken = crypto.randomBytes(16).toString('hex')
    a.otp.verified = resetToken
    a.otp.verifiedExpires = Date.now() + 10 * 60_000
    save()
    return send(res, 200, { ok: true, resetToken }), true
  }

  if (p === '/api/account/forgot/reset') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    const a = db.byEmail[email]
    if (!a?.otp?.verified || !eqHex(a.otp.verified, String(body.resetToken || '')) || Date.now() > (a.otp.verifiedExpires || 0)) {
      return send(res, 400, { error: 'bad_reset_token', message: 'Verify the code again.' }), true
    }
    if ((a.resetsUsed || 0) >= MAX_RESETS) {
      return send(res, 403, { error: 'limit', message: "You've used all 3 self-service resets for this account. Contact Help Center so the Shamzzz team can reset it." }), true
    }
    const pw = String(body.newPassword || '')
    if (pw.length < 6) return send(res, 400, { error: 'bad_password', message: 'New password must be at least 6 characters.' }), true
    a.passHash = hashPassword(pw)
    a.provider = 'password'
    a.resetsUsed = (a.resetsUsed || 0) + 1
    delete a.otp
    // The code proved that the email is theirs: straight in, and every other device is logged out (also a stolen phone that keeps declining).
    delete a.denied
    return send(res, 200, { ok: true, accountToken: newToken(email, deviceOf(req, body)), account: pubAccount(a) }), true
  }

  return false
}

/** Admin-facing /admin/account/* routes. Returns true when handled. */
export async function accountsAdmin(req, res, url, body) {
  const p = url.pathname
  const send = C.send
  if (!p.startsWith('/admin/account/')) return false

  if (p === '/admin/account/list') {
    const q = (url.searchParams.get('q') || '').toLowerCase()
    const list = Object.values(db.byEmail)
      .filter((a) => (!q || a.email.includes(q)) && (url.searchParams.get('now') !== '1' || hereNow(accId(a.email))))
      .sort((x, y) => y.created - x.created)
      .slice(0, 200)
      .map((a) => ({ ...pubAccount(a), ...signedIn(a), numbers: linkedNumbers(a), ...partsNow(a), otpPending: otpLive(a.otp), locked: logins.closed(a), balance: walletOf(accId(a.email)).balance }))
    return send(res, 200, { ok: true, currency: WALLET_CURRENCY, accounts: list }), true
  }

  if (p === '/admin/account/reset-password') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    const a = db.byEmail[email]
    if (!a) return send(res, 404, { error: 'not_found' }), true
    const pw = String(body.newPassword || '')
    if (pw.length < 6) return send(res, 400, { error: 'bad_password', message: 'Password must be at least 6 characters.' }), true
    a.passHash = hashPassword(pw)
    a.provider = 'password'
    a.resetsUsed = 0   // the admin resetting it gives the user a fresh set of self-service resets too
    delete a.otp
    endSessions(a); a.devs = []; delete a.last
    save()
    return send(res, 200, { ok: true }), true
  }

  // Lost or stolen phone: ends every session, and takes a "declined 3 times" lock of today away
  if (p === '/admin/account/logout-all') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const a = db.byEmail[cleanEmail(body.email)]
    if (!a) return send(res, 404, { error: 'not_found' }), true
    logins.reopen(a)
    if (body.only !== 'lock') { endSessions(a); a.devs = []; delete a.last }
    save()
    return send(res, 200, { ok: true }), true
  }

  if (p === '/admin/account/set-tier') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    const a = db.byEmail[email]
    if (!a) return send(res, 404, { error: 'not_found' }), true
    const part = ['wa', 'tg'].includes(body.what) ? body.what : ''
    if (part) {   // only WhatsApp or only Telegram
      const e = effective(a)
      givePart(accId(email), part, body.days, e.tier ? e.until : 0)
      return send(res, 200, { ok: true, account: { ...pubAccount(a), ...partsNow(a) } }), true
    }
    const tier = body.tier === 'premium' ? 'premium' : body.tier === 'pro' ? 'pro' : null
    if (!tier) {
      // the sign-up day and paid plans are also written on the WhatsApp number: take Pro away there too
      a.tier = null; a.tierUntil = 0; a.proRemoved = Date.now()
      // the days go too: nothing stays "remaining" on this email
      for (const n of a.numbers || []) if (!isAcc(numberOwner(n)) || numberOwner(n) === accId(email)) { setPro(n, false); expireNow(n) }
      endOwner(accId(email))
      if (a.trialDevice && db.deviceTrials) delete db.deviceTrials[a.trialDevice]
    } else {
      delete a.proRemoved
      setProOwner(accId(email), true)
      for (const n of a.numbers || []) if (!isAcc(numberOwner(n)) || numberOwner(n) === accId(email)) setPro(n, true)
      const days = Math.max(1, Math.min(3650, Math.floor(+body.days || 30)))
      giveTime(a, days * 24 * 3600_000, tier)   // on top of whatever is left, also when it was bought: "30 days" always adds 30
    }
    const note = { tier, days: Math.max(1, Math.min(3650, Math.floor(+body.days || 30))), at: Date.now() }, to = accountPhones(accId(email))
    delete a.waiting
    if (to.length) { try { changeHook?.(to, note) } catch {} } else a.waiting = note   // logged in nowhere: told at the next log in
    save()
    return send(res, 200, { ok: true, account: pubAccount(a) }), true
  }

  if (p === '/admin/account/delete') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    if (!db.byEmail[email]) return send(res, 404, { error: 'not_found' }), true
    delete db.byEmail[email]
    save()
    mailForget(email)
    return send(res, 200, { ok: true }), true
  }

  return false
}
