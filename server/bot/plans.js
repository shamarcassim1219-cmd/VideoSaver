// =====================================================================
//  WhatsApp bot plans: a free trial, then a paid bot key.
//  THE PLAN BELONGS TO THE PHONE (device), NOT TO THE NUMBER: Pro / the free trial are saved under "d:<device id>".
//  A phone can unlink and link any WhatsApp number as often as it likes (no limit); every number linked from it runs on the
//  phone's plan, until the days end. A number that no phone is tied to (not linked yet, or old data) keeps its own record.
//  Saved outside the sessions folder, so unlinking a bot does NOT give a new free day.
//  Telegram bots are free and do not use this file.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import config from './config.js'

const FILE = process.env.PLANS_FILE || './plans.json'
const DAY = 24 * 60 * 60 * 1000
export const TRIAL_MS = (+process.env.TRIAL_HOURS || 24) * 60 * 60 * 1000   // free trial after linking (a day); then WhatsApp locks until a plan is bought

// Numbers that never need a key (the owner). Add more with FREE_NUMBERS=9471...,9477...
const FREE = new Set([config.FOUNDER?.number, ...(process.env.FREE_NUMBERS || '').split(',')]
  .map((n) => String(n || '').replace(/[^0-9]/g, '')).filter(Boolean))

let db = { numbers: {}, devices: {}, numDev: {}, trialUsed: {}, deviceResets: {}, keys: {}, offers: [], gifts: {}, wallets: {} }
try { db = { ...db, ...JSON.parse(fs.readFileSync(FILE, 'utf8')) } } catch {}
const save = () => {
  fs.mkdirSync(path.dirname(path.resolve(FILE)), { recursive: true })
  fs.writeFileSync(FILE + '.tmp', JSON.stringify(db))
  fs.renameSync(FILE + '.tmp', FILE)
}

// ---- whose plan record is it? ----
const devKey = (d) => 'd:' + d
/** The record that holds the plan of number n: the phone it is linked from ("d:<id>"), else the number's own (old data / not linked yet). */
function keyOf(n) {
  if (FREE.has(n)) return n
  const d = db.numDev[n]
  return d ? devKey(d) : n
}
const R = (key) => db.numbers[key] || (db.numbers[key] = {})
const rec = (n) => R(keyOf(n))
const getRec = (n) => db.numbers[keyOf(n)] || {}
const RANK = { pro: 1, premium: 2 }

// ---- packages: a plan can unlock everything (Pro) or only the parts the admin picked for it ----
/** The tools inside the WhatsApp box. */
export const TOOL_LIST = [
  ['chats', 'Chats'], ['locked', 'Locked chats'], ['blocked', 'Blocked contacts'], ['meme', 'Meme sticker'],
  ['replies', 'Busy mode & auto replies'], ['schedule', 'Scheduled messages'], ['callrem', 'Call reminders'],
  ['calls', 'Calls'], ['statuses', 'Statuses'], ['report', 'Reports'], ['lastseen', 'Last seen'],
  ['callrec', 'Voice Call Recorder'], ['soundsticker', 'Sound sticker'], ['numcheck', 'Number checker'],
  ['spy', 'Secret message'], ['stego', 'Hidden message in photo'], ['boom', 'Self-destruct message'], ['prank', 'Hacker prank'],
  ['password', 'Password toolkit'], ['bulk', 'Bulk message'],
  ['vcall', 'Video call'], ['chatvideo', 'Chat to video'], ['voice', 'Voice changer']
]
/** Everything a package can hold: the two bots and the WhatsApp tools. */
export const FEATURES = [['wa', 'WhatsApp'], ['tg', 'Telegram'], ...TOOL_LIST]
const FEATURE_KEYS = FEATURES.map((f) => f[0])
/** null = everything. A tool needs the WhatsApp bot, so that comes along. */
function cleanFeats(list) {
  if (!Array.isArray(list)) return null
  const want = new Set(list.map(String).filter((k) => FEATURE_KEYS.includes(k)))
  if (!want.size) return list.length ? [] : null   // only parts that do not exist any more: nothing, never everything
  if ([...want].some((k) => k !== 'tg')) want.add('wa')
  return want.size === FEATURE_KEYS.length ? null : FEATURE_KEYS.filter((k) => want.has(k))
}
const liveFeats = (r) => { const t = Date.now(); return Object.fromEntries(Object.entries(r?.feat || {}).filter(([, end]) => end > t)) }
/** An old per-number plan moves to the phone it is linked from (the best of both; the number's record is then gone). */
function mergeLegacy(n, d) {
  if (FREE.has(n)) return
  const old = db.numbers[n]
  if (!old) return
  const t = R(devKey(d))
  if ((old.paidUntil || 0) > (t.paidUntil || 0)) { t.paidUntil = old.paidUntil; t.tier = old.tier || t.tier }
  else if ((RANK[old.tier] || 0) > (RANK[t.tier] || 0) && (old.paidUntil || 0) > Date.now()) t.tier = old.tier
  if (old.trialStart) t.trialStart = t.trialStart ? Math.min(t.trialStart, old.trialStart) : old.trialStart
  if (old.bonusUntil) t.bonusUntil = Math.max(t.bonusUntil || 0, old.bonusUntil)
  if (old.adsOk) t.adsOk = Math.max(t.adsOk || 0, old.adsOk)
  if (old.noPro && !(t.paidUntil > Date.now())) t.noPro = true
  for (const [k, end] of Object.entries(old.feat || {})) { t.feat ||= {}; t.feat[k] = Math.max(t.feat[k] || 0, end) }
  if (old.trialStart || old.paidUntil) db.trialUsed[n] ||= d   // this number's trial belongs to that phone
  delete db.numbers[n]
}
// once at start: tie every number to the phone that holds it, and move the old per-number plans to the phones
for (const [d, n] of Object.entries(db.devices)) if (!db.numDev[n] && !FREE.has(n)) db.numDev[n] = d
for (const [n, d] of Object.entries(db.numDev)) mergeLegacy(n, d)
// Linking a number gives no free day any more. Free time that was given on top of it (rewards, invites, Shamar) was kept in the same
// place: it moves to its own, once.
if (!db.bonusMoved) {
  for (const r of Object.values(db.numbers)) if (r.trialStart > Date.now() && !r.bonusUntil) { r.bonusUntil = r.trialStart + TRIAL_MS; r.trialStart = Date.now() }
  db.bonusMoved = true
}
try { save() } catch {}
/** Ties a number to the phone it is linked from. */
function bindNumber(n, device) {
  if (!device) return false
  let changed = false
  if (!FREE.has(n) && db.numDev[n] !== device) { db.numDev[n] = device; changed = true }
  // the phone's "latest number": set when it takes a new number (not on every check of a number it already holds)
  if (db.devices[device] !== n && (changed || !db.devices[device] || FREE.has(n))) { db.devices[device] = n; changed = true }
  return changed
}

// ---------------- the plan belongs to the EMAIL ACCOUNT ----------------
// An account is one more kind of owner next to a phone: its id "acc-<hash of the email>" stands where a phone id stood, so the
// plan, the wallet, the packages and the linked number of an account are the same on every phone it logs in on, and a phone
// that logs out has none of them. What a phone had before moves ONCE to the first account that opens the app on it.
export const accId = (email) => 'acc-' + crypto.createHash('sha256').update('zanebot-account|' + String(email).trim().toLowerCase()).digest('hex').slice(0, 40)
export const isAcc = (d) => String(d || '').startsWith('acc-')
/** Who holds what was bought on this phone: the account it moved to, else the phone itself. */
export const ownerOf = (d) => (d && db.moved?.[d]) || d
/** The account that used this phone last (for invites and rewards, which stay per phone). */
export const holderOf = (d) => (d && db.phoneAcc?.[d]) || d
/** The account (or phone) that holds number n, '' = nobody. */
export const numberOwner = (n) => db.numDev[n] || ''
/** Called on every request of a logged-in app. */
export function adoptPhone(phone, acc) {
  if (!phone || !isAcc(acc) || isAcc(phone)) return
  db.moved ||= {}; db.phoneAcc ||= {}
  let changed = false
  if (db.phoneAcc[phone] !== acc) { db.phoneAcc[phone] = acc; changed = true }
  if (!db.moved[phone]) { db.moved[phone] = acc; moveToAccount(phone, acc); changed = true }
  const promo = db.promo?.dev
  // the welcome present is for a new phone: another email on the same phone does not bring it back
  if (promo && !promo[acc] && promo[phone]) { promo[acc] = { at: 0 }; changed = true }
  // this phone now had a plan or a free day: the next email on it starts without a free trial
  if (!db.phoneUsed?.[phone] && planFrom(db.numbers[devKey(acc)] || {}).type !== 'new') { (db.phoneUsed ||= {})[phone] = acc; changed = true }
  if (changed) save()
}
function moveToAccount(phone, acc) {
  const now = Date.now(), old = db.numbers[devKey(phone)]
  if (old) {
    const t = R(devKey(acc)), left = Math.max(0, (old.paidUntil || 0) - now), had = Math.max(0, (t.paidUntil || 0) - now)
    // The free December days are for one person once: an account that has a plan, or had them already, gets nothing by logging in on
    // another phone that has them too. Bought days always come along.
    const free = db.gifts?.[phone] && (had > 0 || db.gifts[acc]) ? Math.min(left, 30 * DAY) : 0
    // one bot key can be used on three phones that all end together: when the account used it too, its days are there already
    const key = had > 0 ? Object.values(db.keys).filter((k) => k.end > now && k.users?.includes(devKey(phone)) && k.users.includes(devKey(acc))).reduce((m, k) => Math.max(m, k.end - now), 0) : 0
    const more = Math.max(0, left - free - Math.min(key, had))
    if (more > 0) {
      t.paidUntil = now + had + more   // days paid on two phones are both kept
      t.tier = (RANK[old.tier] || 1) >= (RANK[t.tier] || 1) ? (old.tier || 'pro') : t.tier
      if (old.noPro && !had) t.noPro = true; else if (!old.noPro) delete t.noPro
    } else if (old.paidUntil && !t.paidUntil && !free && !key) t.paidUntil = old.paidUntil
    if (old.trialStart) t.trialStart = t.trialStart ? Math.min(t.trialStart, old.trialStart) : old.trialStart
    if (old.bonusUntil) t.bonusUntil = Math.max(t.bonusUntil || 0, old.bonusUntil)
    for (const f of ['feat', 'featHeld']) for (const [k, end] of Object.entries(old[f] || {})) { t[f] ||= {}; t[f][k] = Math.max(t[f][k] || 0, end) }
    ;(db.phoneUsed ||= {})[phone] = acc
    delete db.numbers[devKey(phone)]
  }
  const w = db.wallets?.[phone]
  if (w) {
    const t = WL(acc)
    t.bal = money(t.bal + w.bal)
    t.log = [...t.log, ...w.log].sort((a, b) => a.at - b.at)
    delete db.wallets[phone]
  }
  for (const n of Object.keys(db.numDev)) if (db.numDev[n] === phone) db.numDev[n] = acc
  for (const n of Object.keys(db.trialUsed)) if (db.trialUsed[n] === phone) db.trialUsed[n] = acc
  if (db.devices[phone]) { db.devices[acc] ||= db.devices[phone]; delete db.devices[phone] }
  if (db.deviceLast?.[phone]) { db.deviceLast[acc] ||= db.deviceLast[phone]; delete db.deviceLast[phone] }
  if (db.gifts?.[phone]) db.gifts[acc] ||= db.gifts[phone]   // the phone's own mark stays: one offer per phone
  const p = db.promo?.dev
  if (p?.[phone]?.code && !p[acc]?.code) { p[acc] = p[phone]; p[phone] = { at: 0 } }
  for (const c of Object.values(db.dcCodes || {})) if (c.device === phone) c.device = acc
  for (const k of Object.values(db.keys)) if (k.users?.includes(devKey(phone))) k.users = [...new Set(k.users.map((u) => (u === devKey(phone) ? devKey(acc) : u)))]
}
/** Can this account link number n from this phone? Everybody can (see linkState). */
export function linkStateOn(n, owner, phone) {
  return linkState(n, owner)
}
/** Admin: Pro of an account taken away or given back, also when it has no number. */
export function setProOwner(owner, on) {
  const r = R(devKey(owner))
  if (on) { delete r.noPro; if (r.featHeld) { r.feat = { ...r.featHeld, ...r.feat }; delete r.featHeld } }
  else { r.noPro = true; if (r.feat) { r.featHeld = { ...r.featHeld, ...r.feat }; delete r.feat } }
  save()
}

/** Admin took Pro away from an account: the paid days, the packages and the free day end too, so nothing is "remaining". */
export function endOwner(owner) {
  const now = Date.now(), r = R(devKey(owner))
  if ((r.paidUntil || 0) > now) r.paidUntil = now - 1000
  delete r.feat
  delete r.featHeld
  delete r.bonusUntil
  r.trialStart = Math.min(r.trialStart || now, now - TRIAL_MS - 1000)
  r.adsOk = 0
  r.noPro = true
  save()
}
/** Admin gave an account Pro until `until`: its bots run on the plan record, so that lasts at least as long. */
export function raiseOwner(owner, until, tier, ms = 0) {
  const r = R(devKey(owner)), live = (r.paidUntil || 0) > Date.now()
  if (ms > 0) for (const k of Object.keys(liveFeats(r))) r.feat[k] += ms   // package days wait while Pro runs
  if (!live || (RANK[tier] || 0) > (RANK[r.tier || 'pro'] || 0)) r.tier = tier
  r.paidUntil = Math.max(r.paidUntil || 0, until)
  if (!r.trialStart) r.trialStart = Date.now()
  save()
}
/** Shamar took time off an account: its plan record ends at `until` too, and the packages that waited for the end of Pro move with it. */
export function lowerOwner(owner, until) {
  const r = R(devKey(owner)), now = Date.now(), had = r.paidUntil || 0
  if (had <= now || had <= until) return
  r.paidUntil = until > now ? until : now - 1000
  for (const k of Object.keys(liveFeats(r))) if (r.feat[k] > had) r.feat[k] -= had - Math.max(now, until)
  if (until <= now) r.trialStart = Math.min(r.trialStart || now, now - TRIAL_MS - 1000)
  save()
}
/** The Pro day of a new sign-up reaches the number it is linked with: Pro until that moment, never a day on top of other days. */
export function raiseNumber(n, until, tier = 'pro') {
  const r = rec(n)
  if ((r.paidUntil || 0) >= until || r.noPro) return false
  if (!((r.paidUntil || 0) > Date.now())) r.tier = tier
  r.paidUntil = until
  if (!r.trialStart) r.trialStart = Date.now()
  save()
  return true
}
/** Was Pro taken away from this account while days were still left on it? (done by an older server) */
export const leftOver = (owner) => { const r = db.numbers[devKey(owner)]; return !!r?.noPro && (r.paidUntil || 0) > Date.now() }

// Two paid tiers, Pro and Premium (Premium is the higher one). Both unlock the same "Pro+"
// features today (view-once, deleted messages, call log, Telegram bots); Premium exists so a
// Premium-only feature can be added later without another migration. A paid number with no
// tier on file (bought before this existed) is treated as Pro, never silently downgraded.
export const TIER_RANK = { pro: 1, premium: 2 }
// The owner's own number (config FOUNDER) runs for free, but its Pro tools follow his account like everybody else's:
// otherwise "Remove plan" in Shamar could never lock them. FREE_NUMBERS keep Premium until it is taken away.
const OWNER = String(config.FOUNDER?.number || '').replace(/[^0-9]/g, '')
export function tierOf(n) {
  const r = getRec(n)
  if (r.noPro) return null   // taken away in Shamar; a new plan, key or "Give Pro" brings it back
  if (FREE.has(n) && n !== OWNER) return 'premium'
  return (r.paidUntil || 0) > Date.now() ? (r.tier || 'pro') : null
}
/** Shamar takes Pro away from a number (the bot itself keeps running) or gives it back. */
export function setPro(n, on) {
  const r = rec(n)
  if (on) {
    delete r.noPro
    if (r.featHeld) { r.feat = { ...r.featHeld, ...r.feat }; delete r.featHeld }
  } else {
    r.noPro = true
    if (r.feat) { r.featHeld = { ...r.featHeld, ...r.feat }; delete r.feat }   // the packages go too, "Give Pro" brings them back
  }
  save()
}
/** True once a number is on an active paid plan, Pro or Premium (the free-plan allowlist always passes). */
export function hasPro(n) { return TIER_RANK[tierOf(n) || ''] >= TIER_RANK.pro }

/** { type: 'free' | 'paid' | 'basic' | 'new', until, active, tier }. 'basic' = no Pro (never bought, or it is over): the bot runs, the Pro tools
 *  are locked. It has no end; ended = when the last plan was over. */
// ---------------- plan-ending reminders (push to the app: 1 day and 1 hour before) ----------------
const HOUR = 60 * 60 * 1000
/** Plans that need a reminder now: [{ n, until, kind: 'day' | 'hour', type }]. Each (number, end time, kind) is returned once. */
export function remindersDue() {
  const now = Date.now(), out = []
  for (const [key, r] of Object.entries(db.numbers)) {
    if (FREE.has(key)) continue
    const p = planFrom(r)
    if (!p.active || !p.until || (p.type !== 'paid' && p.type !== 'trial')) continue
    const left = p.until - now
    const sent = r.remind && r.remind.until === p.until ? r.remind : { until: p.until, d: false, h: false }
    // a phone's plan ("d:<id>") is told to that phone; an old per-number plan to the number's phones
    const who = key.startsWith('d:') ? { device: key.slice(2) } : { n: key }
    if (left <= HOUR) { if (!sent.h) out.push({ key, ...who, until: p.until, kind: 'hour', type: p.type }) }
    else if (left <= 24 * HOUR && !sent.d) out.push({ key, ...who, until: p.until, kind: 'day', type: p.type })
  }
  return out
}
/** Marked before sending, so a reminder is never sent twice (a plan that is extended gets new reminders). */
export function markReminded(key, until, kind) {
  const r = R(key)
  const cur = r.remind && r.remind.until === until ? r.remind : { until, d: false, h: false }
  cur.d = true
  if (kind === 'hour') cur.h = true
  r.remind = cur
  save()
}

/** The plan stored in one record (a phone's or an old number's). */
function planFrom(r) {
  const now = Date.now()
  if ((r.paidUntil || 0) > now) return { type: 'paid', until: r.paidUntil, active: true, tier: r.noPro ? null : (r.tier || 'pro') }
  // a package with the WhatsApp bot in it keeps the bot running, but it is not Pro (tier null): only its own parts are open
  if ((r.feat?.wa || 0) > now) return { type: 'paid', until: r.feat.wa, active: true, tier: null, pkg: true }
  // free time that was given (daily reward, invited friends): WhatsApp works until it is over
  if ((r.bonusUntil || 0) > now && !r.noPro) return { type: 'trial', until: r.bonusUntil, active: true, tier: null }
  // No Pro: 'active' stays true, so the bot keeps connected (linking is free, and the admin's chat view needs the session); 'locked' is what
  // stops every command, tool and automatic feature.
  return { type: r.trialStart || r.paidUntil ? 'basic' : 'new', until: 0, active: true, locked: true, tier: null, ...(r.trialStart || r.paidUntil ? { ended: r.paidUntil || 0 } : {}) }
}
/** The plan a number runs on = the plan of the phone it is linked from. */
let planSource = null
let accountPro = null
/** f(number): is Pro on for the email account of this number? Then the bot is not locked. */
export function setAccountPro(f) { accountPro = f }
/** On an extra server the plan of a number comes from the main server. */
export function setPlanSource(f) { planSource = f }
export function planOf(n) {
  if (planSource) return planSource(n)
  if (FREE.has(n)) {
    // the owner's own number follows his account like everybody else's: without Pro it is locked too
    const p = { type: 'free', until: 0, active: true, tier: tierOf(n) }
    if (!p.tier && !accountPro?.(n) && !Object.entries(db.devices).some(([d, x]) => x === n && (hasProDevice(d) || 'wa' in packageOfDevice(d)))) p.locked = true
    return p
  }
  const p = planFrom(getRec(n))
  if (p.locked && accountPro?.(n)) delete p.locked
  return p
}
/** A phone's own plan (also when no number is linked): the app uses it for the PRO badges and tools. */
export function planOfDevice(device) {
  if (!device) return { type: 'new', until: 0, active: true, locked: true, tier: null }
  return planFrom(db.numbers[devKey(device)] || {})
}
/** Paid Pro once (it may be over): of an account or a phone, or of a number. */
export const paidBefore = (id, number = false) => ((number ? getRec(id) : db.numbers[devKey(id)])?.paidUntil || 0) > 0
/** Plans of phones and accounts that are over: [{ who, end }] (missyou.js). */
export const plansOver = () => Object.entries(db.numbers).filter(([k, r]) => k.startsWith('d:') && planFrom(r).locked).map(([k, r]) => ({ who: k.slice(2), end: Math.max(r.paidUntil || 0, r.feat?.wa || 0) })).filter((x) => x.end > 0)
export const hasProDevice = (device) => { const p = planOfDevice(device); return p.type === 'paid' && TIER_RANK[p.tier || ''] >= TIER_RANK.pro }
/** The parts a phone has from packages: { key: end time }. Pro (everything) is not listed here, see hasProDevice. */
export const packageOfDevice = (device) => (device ? liveFeats(db.numbers[devKey(device)]) : {})
/** Is part `key` open on this phone (Pro, or a package that has it)? */
export const deviceFeat = (device, key) => !!device && (hasProDevice(device) || key in packageOfDevice(device))
/** The parts open for number n when phone `device` asks (the number's phone and the asking phone). */
export const featsFor = (n, device) => [...new Set([...(n ? Object.keys(liveFeats(getRec(n))) : []), ...Object.keys(packageOfDevice(device))])]
/** The number now runs on THIS phone's plan (the phone it was just used or paid from). Old per-number data moves along. */
export function claimNumber(n, device) {
  if (!device || FREE.has(n) || !n) return false
  let changed = bindNumber(n, device)
  if (db.numbers[n]) { mergeLegacy(n, device); changed = true }
  if (changed) save()
  return changed
}
/** Pro for a request of number n from phone `device`. Pro belongs to the PHONE: when the number is still tied to another
 *  (or an old) phone id but THIS phone has a paid Pro plan (wallet, slip, key, gift), the number moves to this phone. */
export function proFor(n, device) {
  // iPhone and web: what was bought on one device works on that device only, also for the same number
  if (/^(ios|web)-/.test(device || '') && !FREE.has(n) && db.numDev[n] && db.numDev[n] !== device) return hasProDevice(device)
  if (hasPro(n)) return true
  if (!device || !hasProDevice(device)) return false
  // A free number (the owner's, FREE_NUMBERS) keeps its own record and is never moved to a phone, but a phone that
  // paid for Pro (wallet, slip, key, December offer) still unlocks the Pro tools for it. Before, a free number's Pro
  // only came from its own record / the account, so the owner's phone showed PRO locks even after buying a plan.
  if (FREE.has(n)) return true
  claimNumber(n, device)
  return hasPro(n)
}

export const TRIAL_ADS = Math.max(1, Math.min(10, +process.env.TRIAL_ADS || 3))
const ADS_VALID_MS = 60 * 60 * 1000   // after the ads, the bot must be linked within 1 hour

/** Linking is free for everybody, with or without Pro: Pro only opens the tools that are on the Pro list in Shamar. */
export function linkState(n, device) {
  return 'ok'
}
/** Can this phone start the free trial with this number right now? (the app shows "Start free trial") */
export function trialAvailable(n, device) {
  if (FREE.has(n)) return false
  return linkState(n, device) === 'ok' && (!device || planFrom(db.numbers[devKey(device)] || {}).type === 'new') && planFrom(db.numbers[n] || {}).type === 'new'
}

/** The number this phone linked last ('' = none). */
export function deviceNumber(device) { return (device && db.devices[device]) || '' }
/** The phone now holds this number (the pairing code was asked for). The phone's plan carries over to the number. */
export function bindDevice(device, n) {
  if (!device) return
  if (bindNumber(n, device)) save()
}
/** Admin: unties a phone from its numbers (its plan stays on the phone). A phone may link any number anyway, so this is only housekeeping. */
export function freeDevice(device) {
  if (!device) return false
  const had = !!(db.devices[device] || Object.values(db.numDev).includes(device) || (db.deviceLast || {})[device])
  if (!had) return false
  delete db.devices[device]
  for (const n of Object.keys(db.numDev)) if (db.numDev[n] === device) delete db.numDev[n]
  if (db.deviceLast) delete db.deviceLast[device]
  save()
  return true
}
/** Admin "by old number": every phone that holds this number or last tried to link it, whatever format the
 *  number was typed in (0703327225 / 94703327225 / +94 70 332 7225 all match: last 9 digits). */
const tail9 = (x) => String(x || '').replace(/[^0-9]/g, '').slice(-9)
export function devicesForNumber(n) {
  const t = tail9(n)
  if (t.length < 9) return []
  const set = new Set()
  for (const d of Object.keys(db.devices)) if (tail9(db.devices[d]) === t) set.add(d)
  for (const x of Object.keys(db.numDev)) if (tail9(x) === t) set.add(db.numDev[x])
  for (const d of Object.keys(db.deviceLast || {})) if (tail9(db.deviceLast[d]?.n) === t) set.add(d)
  return [...set]
}

// NO LIMIT on linking: a phone may unlink and link numbers as many times as it wants (the old "3 per day" is gone).
export const MAX_DEVICE_LINKS = Infinity
export function deviceLinksUsed() { return 0 }
/** A pairing code was handed out to this phone (only remembered, nothing is counted any more). */
export function countLink(device, n) {
  if (!device) return
  db.deviceLast ||= {}
  db.deviceLast[device] = { n, ok: false }
  save()
}
/** The number really connected. */
export function markLinked(device, n) {
  if (!device || !db.deviceLast?.[device] || db.deviceLast[device].ok) return
  db.deviceLast[device].ok = true
  save()
}
/** Kept for the apps that still show a counter: there is no limit, so it is always a big number. */
export function deviceResetsLeft() { return 999 }
/** "This isn't my number anymore": unties the phone from its numbers. No limit. The phone keeps its plan. */
export function resetDevice(device) {
  if (!device) return { ok: false, reason: 'not_linked' }
  if (!db.devices[device] && !Object.values(db.numDev).includes(device)) return { ok: false, reason: 'not_linked' }
  delete db.devices[device]
  for (const n of Object.keys(db.numDev)) if (db.numDev[n] === device) delete db.numDev[n]
  save()
  return { ok: true, resetsLeft: 999 }
}
/** Kept for the admin app ("give one more number change"): nothing to give, there is no limit. */
export function clearDeviceResets(device) { return !!device }
/** Phones that hold a number. */
export function devicesOf(n) {
  const set = new Set(Object.keys(db.devices).filter((d) => db.devices[d] === n))
  if (db.numDev[n]) set.add(db.numDev[n])
  return [...set]
}

// ads: the server measures the time between start and claim, so the free day cannot be taken without watching
const adsRun = new Map()   // number -> start time
export function adsStart(n) { adsRun.set(n, Date.now()) }
export function adsClaim(n, device, ads = TRIAL_ADS) {
  const st = linkState(n, device)
  if (st === 'need_key') return { error: 'need_key', message: 'The free day was already used. Choose a plan to continue.' }
  const t = adsRun.get(n)
  const count = Math.max(1, Math.min(10, Math.floor(+ads || TRIAL_ADS)))
  if (!t || Date.now() - t < count * 8_000) return { error: 'too_fast', message: 'Watch all the ads to get your free day.' }
  adsRun.delete(n)
  rec(n).adsOk = Date.now()
  save()
  return { ok: true }
}

const cleanTier = (t) => (t === 'premium' ? 'premium' : 'pro')
const DEFAULT_OFFERS = [
  { name: 'Weekly', days: 7, price: '', tier: 'pro' },
  { name: 'Monthly', days: 30, price: '', tier: 'pro' },
  { name: '3 Months', days: 90, price: '', tier: 'pro' }
]
/** Parts that do not exist any more (Discord) are left out. */
export function getOffers() {
  if (!db.offers?.length) return DEFAULT_OFFERS
  return db.offers.map((o) => (o.feats?.some((k) => !FEATURE_KEYS.includes(k)) ? { ...o, feats: o.feats.filter((k) => FEATURE_KEYS.includes(k)) } : o))
}
export function setOffers(list) {
  const ids = new Set()
  db.offers = (Array.isArray(list) ? list : []).slice(0, 20).map((o) => {
    let id = String(o.id || '').replace(/[^a-z0-9]/gi, '').slice(0, 12)
    if (!id || ids.has(id)) id = crypto.randomBytes(4).toString('hex')
    ids.add(id)
    return {
    id,
    name: String(o.name || '').slice(0, 30) || 'Plan',
    days: Math.max(1, Math.min(3650, Math.floor(+o.days || 30))),
    price: String(o.price || '').slice(0, 30),
    tier: cleanTier(o.tier),
    feats: cleanFeats(o.feats)
    }
  })
  save()
  return getOffers()
}

/** Called when the bot connects. Starts the free day the first time. */
export function startTrialIfNew(n, device) {
  if (FREE.has(n)) return
  let changed = false
  if (device) {   // the number now runs on this phone's plan
    changed = bindNumber(n, device)
    if (db.numbers[n]) { mergeLegacy(n, device); changed = true }
  }
  const r = rec(n)
  if (!r.trialStart) { r.trialStart = Date.now(); changed = true }
  if (!db.trialUsed[n]) { db.trialUsed[n] = device || '-'; changed = true }
  if (changed) save()
}

const ALPHA = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'
const newKey = () => 'BOT-' + Array.from(crypto.randomBytes(8), (b) => ALPHA[b % ALPHA.length]).join('').replace(/(.{4})(.{4})/, '$1-$2')
const cleanKey = (k = '') => String(k).toUpperCase().replace(/[^A-Z0-9]/g, '').replace(/^BOT/, '')

export function createKeys(days, count = 1, note = '', tier = 'pro') {
  days = Math.max(1, Math.min(3650, Math.floor(+days || 30)))
  count = Math.max(1, Math.min(50, Math.floor(+count || 1)))
  tier = cleanTier(tier)
  const out = []
  for (let i = 0; i < count; i++) {
    let k
    do { k = newKey() } while (db.keys[k])
    db.keys[k] = { days, tier, note: String(note).slice(0, 80), created: Date.now(), usedBy: '', usedAt: 0 }
    out.push(k)
  }
  save()
  return out
}

export function listKeys() {
  return Object.entries(db.keys).map(([key, k]) => ({ key, ...k })).sort((a, b) => b.created - a.created)
}

export function deleteKey(key) {
  if (!db.keys[key] || db.keys[key].usedBy) return false
  delete db.keys[key]
  save()
  return true
}

export const KEY_MAX_NUMBERS = 3   // one key can be shared by up to 3 phones (all end together)

/** Which record a purchase / key / admin change goes to: the phone the number is linked from, else the paying phone, else the number. */
const keyFor = (n, device) => (FREE.has(n) ? n : db.numDev[n] ? devKey(db.numDev[n]) : device ? devKey(device) : keyOf(n))
function addDaysKey(key, days, tier) {
  const r = R(key)
  r.paidUntil = Math.max(Date.now(), r.paidUntil || 0) + Math.floor(+days || 0) * DAY
  r.tier = tier ? cleanTier(tier) : (r.tier || 'pro')   // never silently downgrade an existing tier
  delete r.noPro
  if (!r.trialStart) r.trialStart = Date.now()   // a paid phone does not get a free trial later
  for (const k of Object.keys(liveFeats(r))) r.feat[k] += Math.floor(+days || 0) * DAY   // package days wait while Pro runs
}
/** Adds a bought plan: everything (feats = null) or only the parts of a package. */
function addPlanKey(key, days, tier, feats, from = 0) {
  if (!feats?.length) return addDaysKey(key, days, tier)
  const r = R(key), now = Date.now()
  const proEnd = r.noPro ? 0 : (r.paidUntil || 0)   // on Pro now: the package starts after it
  r.feat ||= {}
  for (const k of feats) r.feat[k] = Math.max(now, proEnd, from, r.feat[k] || 0) + Math.floor(+days || 0) * DAY
}
/** The offer the app means. The id wins, so a price list that changed meanwhile can never sell the wrong plan. */
export function findOffer(index, id) {
  const all = getOffers()
  return id ? all.find((o) => o.id === String(id)) : all[Math.trunc(+index)]
}

/** Adds the key's days to the PHONE (and so to every number it links). One key can be used on up to 3 phones (all end together). */
/** Shamar gives an account only WhatsApp or only Telegram. */
export function givePart(acc, what, days, from = 0) {   // from: the account has Pro until then, the part starts after it
  addPlanKey(devKey(acc), Math.max(1, Math.min(3650, Math.floor(+days || 30))), 'pro', dropFeats(what === 'tg' ? 'tg' : 'wa'), from)
  R(devKey(acc)).trialStart ||= Date.now()
  save()
}
/** Shamar adds time as "Pro": the WhatsApp package, as it is sold. Who has a package gets more of that one; while Premium runs it starts after it. */
export function addPart(key, ms) {
  const r = db.numbers[isAcc(key) ? devKey(key) : keyOf(key)] ||= {}, t = Date.now(), live = Object.keys(liveFeats(r)), full = r.noPro ? 0 : Math.max(t, r.paidUntil || 0)
  r.feat ||= {}
  for (const k of live.length ? live : dropFeats('wa')) r.feat[k] = Math.max(t, full, r.feat[k] || 0) + Math.trunc(+ms || 0)
  r.trialStart ||= t
  save()
}
/** Which of the two apps an account has from packages now. */
export const partsOf = (acc) => { const p = packageOfDevice(acc); return ['wa', 'tg'].filter((k) => k in p) }
export function redeem(n, rawKey, device) {
  const c = cleanKey(rawKey)
  const key = Object.keys(db.keys).find((k) => cleanKey(k) === c)
  if (!key) return { error: 'bad_key', message: 'This bot key is not valid. Check it and try again.' }
  const k = db.keys[key]
  const now = Date.now()
  const rk = keyFor(n, device)
  // keys used before this change listed numbers; those users are now found by their phone's record
  if (!k.users) k.users = k.usedBy ? [k.usedBy] : []
  if (!k.end && k.usedBy) k.end = (k.usedAt || now) + k.days * DAY
  const mine = k.users.includes(rk) || (!rk.startsWith('d:') && k.users.includes(n)) || k.users.some((u) => !u.startsWith('d:') && keyOf(u) === rk)
  if (mine) {
    // the same phone again (for example after unlinking and linking a number again): nothing is added twice
    if (k.end && k.end <= now) return { error: 'used_key', message: 'This bot key has already ended.' }
    return { ok: true, days: Math.max(1, Math.round(((k.end || now) - now) / DAY)), plan: planOf(n) }
  }
  if (k.users.length >= KEY_MAX_NUMBERS) {
    return { error: 'used_key', message: `This bot key was already used on ${KEY_MAX_NUMBERS} phones.` }
  }
  if (!k.users.length) {
    // first phone: the days are added from now (on top of any plan it still has)
    addDaysKey(rk, k.days, k.tier)
    k.end = R(rk).paidUntil
    k.usedBy = n
    k.usedAt = now
  } else {
    if (k.end <= now) return { error: 'used_key', message: 'This bot key has already ended.' }
    // the other phones end together with the first one
    const r = R(rk)
    r.paidUntil = Math.max(r.paidUntil || 0, k.end)
    r.tier = k.tier || r.tier || 'pro'
    delete r.noPro
    if (!r.trialStart) r.trialStart = now
  }
  k.users.push(rk)
  save()
  return { ok: true, days: Math.max(1, Math.round((k.end - now) / DAY)), plan: planOf(n) }
}

/** Adds paid days to the phone a number runs on (device = the paying phone, used when no phone holds the number yet). */
export function addDays(n, days, store = true, tier, device, feats = null) {
  addPlanKey(keyFor(n, device), days, tier, feats)
  if (store) save()
  return planOf(n)
}

export function keyStats() {
  const all = Object.values(db.keys)
  return { keys: all.length, unused: all.filter((k) => !k.usedBy).length }
}

export const wasPaid = (n) => !!getRec(n).paidUntil

/** A number was unlinked (from the app, from WhatsApp or by the admin): it lets go of the phone. The phone keeps its plan
 *  (Pro days, or what is left of its one free trial), so it can link any number again, as often as it wants. */
export function endTrial(n) {
  if (FREE.has(n)) return
  delete db.numDev[n]
  // an old per-number record that no phone holds: its free day ends for good, as before (paid days stay)
  const own = db.numbers[n]
  if (own && own.trialStart && !((own.paidUntil || 0) > Date.now())) {
    own.trialStart = Math.min(own.trialStart, Date.now() - TRIAL_MS - 1000)
    own.adsOk = 0
  }
  save()
}

// ---------------- Shamar: change time, expire, ban ----------------
/** Adds (ms > 0) or takes away (ms < 0) time from a number's plan. The free day is shortened when there is no paid time. */
export function addTime(n, ms, bonus = false, tier) {
  const now = Date.now()
  const r = rec(n)
  ms = Math.trunc(+ms || 0)
  if (ms > 0 && bonus && (r.paidUntil || 0) <= now) {
    // daily reward / invite on a bot without a plan: more free time for the bot, not a Pro plan
    r.bonusUntil = Math.max(now, r.feat?.wa || 0, r.bonusUntil || 0) + ms
  } else if (ms > 0 && !bonus && (r.paidUntil || 0) <= now && !tier && Object.keys(liveFeats(r)).length) {
    for (const k of Object.keys(liveFeats(r))) r.feat[k] += ms   // only WhatsApp or only Telegram: more time for that, not everything
  } else if (ms > 0) {
    if (!bonus) delete r.noPro
    if (tier && ((r.paidUntil || 0) <= now || (RANK[tier] || 0) > (RANK[r.tier || 'pro'] || 0))) r.tier = tier
    r.paidUntil = Math.max(now, r.paidUntil || 0) + ms
    if (!r.trialStart) r.trialStart = now
  } else if (ms < 0) {
    if ((r.paidUntil || 0) > now) {
      r.paidUntil = r.paidUntil + ms
      // paid time used up: do not fall back to a free day
      if (r.paidUntil <= now) r.trialStart = Math.min(r.trialStart || now, now - TRIAL_MS - 1000)
    } else if (Object.keys(liveFeats(r)).length) { for (const k of Object.keys(liveFeats(r))) r.feat[k] += ms }
    else if (r.bonusUntil) r.bonusUntil += ms
  }
  save()
  return planOf(n)   // the plan check (every minute) takes an ended bot offline and tells the owner on WhatsApp
}

/** Ends the plan now (paid time and free day). */
export function expireNow(n) {
  const now = Date.now()
  const r = rec(n)
  if ((r.paidUntil || 0) > now) r.paidUntil = now - 1000
  delete r.feat
  delete r.featHeld
  delete r.bonusUntil
  r.trialStart = Math.min(r.trialStart || now, now - TRIAL_MS - 1000)
  r.adsOk = 0
  if (FREE.has(n)) r.noPro = true   // a free number has no end date to change
  save()
  return planOf(n)
}

export function isBanned(n) { return !!db.banned?.[n] }
export function setBanned(n, on, reason = '') {
  db.banned = db.banned || {}
  if (on) db.banned[n] = { at: Date.now(), reason: String(reason).slice(0, 120) }
  else delete db.banned[n]
  save()
}
export function listBanned() { return Object.entries(db.banned || {}).map(([number, b]) => ({ number, ...b })) }

/** Deletes a bot key even when it was used. Numbers keep the days they already got. */
export function forceDeleteKey(key) {
  if (!db.keys[key]) return false
  delete db.keys[key]
  save()
  return true
}

/** Ends a bot key now: every number that used it loses the time that came from it. */
export function expireKey(key) {
  const k = db.keys[key]
  if (!k) return false
  const now = Date.now()
  const users = k.users || (k.usedBy ? [k.usedBy] : [])
  for (const u of users) {
    const r = db.numbers[u.startsWith('d:') ? u : keyOf(u)]
    if (r && (r.paidUntil || 0) > now && (!k.end || r.paidUntil <= k.end + 60_000)) {
      r.paidUntil = now - 1000
      r.trialStart = Math.min(r.trialStart || now, now - TRIAL_MS - 1000)
    }
  }
  k.end = now - 1000
  if (!k.usedBy) { k.usedBy = '-'; k.usedAt = now }   // an unused key can no longer be redeemed
  save()
  return true
}


// ---------------- December Season Offer: free days of Pro, once per PHONE (device id, never the SIM or the number), December only ----------------
/** How many free days the offer gives. Set in Shamar. */
export const giftDays = () => Math.max(1, Math.min(365, Math.floor(+db.giftCfg?.days) || +process.env.GIFT_DAYS || 7))
const goodDevice = (d) => typeof d === 'string' && d.length >= 8 && d.length <= 80
// December Season Offer: open only during December, Sri Lanka time (UTC+5:30), decided by the server clock —
// never by the phone's date. From 1 January the card stops showing and Claim is refused.
const LK_OFFSET_MS = 330 * 60 * 1000
export function giftSeason(t = Date.now()) {
  const d = new Date(t + LK_OFFSET_MS)   // read with getUTC* = Colombo wall clock
  if (d.getUTCMonth() !== 11) return { on: false, endsAt: 0 }
  return { on: true, endsAt: Date.UTC(d.getUTCFullYear() + 1, 0, 1) - LK_OFFSET_MS }   // 1 Jan 00:00 Colombo
}
/** One gift per phone, per account and per WhatsApp number: logging out and in, or another email, never brings it back. */
const numberHadGift = (n) => !!n && !!(db.gifts?.['n:' + n] || devicesForNumber(n).some((d) => db.gifts?.[d]))
const mailKey = (email) => 'e:' + crypto.createHash('sha256').update(String(email).trim().toLowerCase()).digest('hex').slice(0, 40)
const hadGift = (device, number, email) => !!(db.gifts?.[device] || numberHadGift(number) || (email && db.gifts?.[mailKey(email)]))
/** Can this phone still claim the offer? The app shows the offer card while available is true. */
export function giftStatus(device, number = '', email = '', phone = '') {
  const s = giftSeason()
  if (!goodDevice(device)) return { available: false, days: giftDays(), season: s.on, endsAt: s.endsAt }
  if (!db.gifts) db.gifts = {}
  return { available: s.on && !hadGift(device, number, email) && !db.gifts[phone], days: giftDays(), season: s.on, endsAt: s.endsAt, claimedAt: db.gifts[device] || 0 }
}
/** The phone taps Claim: Pro starts on THIS phone at once, with or without a linked number. Only once, only in December. */
export function giftClaim(device, number = '', email = '', phone = '') {
  if (!goodDevice(device)) return { error: 'no_device', message: 'Device missing.' }
  if (!giftSeason().on) return { error: 'season_over', message: 'The December Season Offer has ended.' }
  if (!db.gifts) db.gifts = {}
  if (hadGift(device, number, email) || db.gifts[phone]) return { error: 'already_claimed', message: 'This offer was already claimed.' }
  db.gifts[device] = Date.now()
  if (phone) db.gifts[phone] = Date.now()
  if (number) db.gifts['n:' + number] = Date.now()
  if (email) db.gifts[mailKey(email)] = Date.now()
  const days = giftDays()
  addDaysKey(devKey(device), days, 'pro')
  save()
  return { ok: true, days, plan: { ...planOfDevice(device), now: Date.now() } }
}


// ---------------- a gift for everybody on a day Shamar chooses (New Year's night, a birthday of the app, ...) ----------------
/** With `who` (accounts) a gift is only for these people. Until it is claimed the app shows it again every 30 minutes.
 *  db.drops: [{ id, title, text, days, what: 'all' | 'wa' | 'tg', look, from, to, on, told, got: { account: when }, phones: { phone / email mark: when } }] */
export const DROP_LOOKS = ['newyear', 'party', 'love', 'snow']
const WA_PART = () => FEATURE_KEYS.filter((k) => k !== 'tg')
const dropFeats = (w) => (w === 'wa' ? WA_PART() : w === 'tg' ? ['tg'] : null)
const dropPub = (x) => ({ id: x.id, title: x.title, text: x.text, days: x.days, what: x.what, look: x.look, from: x.from, to: x.to })
/** The app falls a gift once for each id that it sees, so the id gets a new end every 30 minutes (apps that are out already do it too). */
const DROP_AGAIN = 30 * 60_000, dropAsked = new Map()
function dropId(x, acc, t) {
  const k = x.id + '|' + acc
  let at = dropAsked.get(k) || 0
  if (t - at >= DROP_AGAIN) { at = t; if (dropAsked.size > 50_000) dropAsked.clear(); dropAsked.set(k, at) }
  return `${x.id}~${Math.floor(at / 1000).toString(36)}`
}
const dropFor = (x, acc) => !x.who || x.who.includes(acc)
const dropHad = (x, acc, phone, email) => !!(x.got?.[acc] || (phone && x.phones?.[phone]) || (email && x.phones?.[mailKey(email)]))
/** What the app shows now, and when the next one starts (so that it falls at that very moment while the app is open). */
export function dropStatus(acc, phone = '', email = '', t = Date.now()) {
  const mine = (db.drops || []).filter((x) => x.on && x.to > t && dropFor(x, acc) && !dropHad(x, acc, phone, email)).sort((a, b) => !!b.who - !!a.who || a.from - b.from)
  const open = mine.find((x) => x.from <= t), next = mine.find((x) => x.from > t)
  return { ok: true, now: t, drop: open ? { ...dropPub(open), id: dropId(open, acc, t), ...(open.who ? { own: true } : {}) } : null, next: next && next.from - t < DAY ? next.from : 0 }
}
export function dropClaim(id, acc, phone = '', email = '', t = Date.now()) {
  if (!isAcc(acc)) return { error: 'need_login', message: 'Log in first.' }
  const x = (db.drops || []).find((d) => d.id === String(id).split('~')[0] && d.on && dropFor(d, acc))
  if (!x || x.from > t || x.to <= t) return { error: 'season_over', message: 'This gift has ended.' }
  if (dropHad(x, acc, phone, email)) return { error: 'already_claimed', message: 'This gift was already claimed.' }
  x.got ||= {}; x.phones ||= {}
  x.got[acc] = t
  if (phone) x.phones[phone] = t
  if (email) x.phones[mailKey(email)] = t
  addPlanKey(devKey(acc), x.days, 'pro', dropFeats(x.what))
  const w = R(devKey(acc)); w.trialStart ||= t
  save()
  return { ok: true, days: x.days, what: x.what, plan: { ...planOfDevice(acc), now: t } }
}
/** Shamar: the list, a new one or a changed one, or { remove: id }. */
export function dropAdmin(body, t = Date.now()) {
  db.drops ||= []
  if (body?.remove) { db.drops = db.drops.filter((x) => x.id !== String(body.remove)); save() }
  else if (body) {
    const days = Math.floor(+body.days), from = Math.floor(+body.from), to = Math.floor(+body.to), title = String(body.title || '').trim().slice(0, 60), text = String(body.text || '').trim().slice(0, 300)
    const old = db.drops.find((x) => x.id === String(body.id || ''))
    // only for some people: their emails (the server turned them into accounts)
    const who = Array.isArray(body.who) ? [...new Set(body.who.filter(isAcc))].slice(0, 50) : null
    if (who && !who.length) return { error: 'nobody', message: 'Choose a person who has an account.' }
    if (!title) return { error: 'bad_title', message: 'Write a title.' }
    if (!(days >= 1 && days <= 60)) return { error: 'bad_days', message: 'Enter 1 to 60 days.' }
    if (!(from > 0) || !(to > from + 5 * 60_000) || to - from > 31 * DAY) return { error: 'bad_time', message: 'Check the start and the end.' }
    if (!old && to <= t) return { error: 'bad_time', message: 'The end is over already.' }
    if (!old && db.drops.length >= 30) return { error: 'full', message: 'Delete an old gift first.' }
    const x = old || { id: crypto.randomBytes(5).toString('hex'), got: {}, phones: {}, told: 0 }
    if (old && from > t) x.told = 0                       // moved to later: it is told again then
    Object.assign(x, { title, text, days, from, to, on: body.on !== false, push: body.push !== false, what: ['wa', 'tg'].includes(body.what) ? body.what : 'all', look: DROP_LOOKS.includes(body.look) ? body.look : 'party' })
    if (who) x.who = who
    if (!old) db.drops.push(x)
    save()
  }
  return { ok: true, now: t, drops: [...db.drops].sort((a, b) => b.from - a.from).map((x) => ({ ...dropPub(x), on: x.on, push: x.push !== false, claimed: Object.keys(x.got || {}).length, ...(x.who ? { who: x.who.map((a) => ({ acc: a, got: x.got?.[a] || 0 })) } : {}) })) }
}
// ---------------- a question to everybody: what should come next ----------------
/** db.polls: [{ id, q, options: [{ k, icon, text, sub }], other, on, from, to, votes: { account: { o, text, pro, at } }, marks: { phone / email mark: when } }]. The newest is the first. */
const POLL_ICONS = [['vpn', /v2ray|vpn|vless|vmess|net/i], ['theme', /theme|colou?r|look|design|පාට/i], ['chat', /chat|message|whatsapp|telegram/i], ['music', /music|song|සින්දු/i], ['game', /game/i], ['photo', /photo|video|status|camera/i], ['fast', /fast|speed|battery/i]]
const pollIcon = (t) => POLL_ICONS.find(([, re]) => re.test(t))?.[0] || 'star'
const pollOption = (text, i) => ({ k: 'o' + i, icon: pollIcon(text), text, sub: /^v2ray$/i.test(text) ? 'Your own fast VPN' : '' })
const newPoll = (q, texts, days, other, t) => ({ id: crypto.randomBytes(5).toString('hex'), q, options: texts.map(pollOption), other, on: true, from: t, to: t + days * DAY, votes: {}, marks: {} })
const polls = (t) => {
  if (!db.polls) { db.polls = [newPoll('What should come next?', ['V2Ray', 'New themes', 'More for chats'], 14, true, t)]; save() }
  return db.polls
}
const pollHad = (x, acc, phone, email) => !!(x.votes[acc] || (phone && x.marks[phone]) || (email && x.marks[mailKey(email)]))
/** What the app asks this person now. Never how many voted, or for what. The app keeps by the id that it asked: a new ending every three
 *  hours makes it ask again when it is opened, until there is an answer (also the versions that are out already). */
const POLL_AGAIN = 3 * 3600_000
export function pollStatus(acc, phone = '', email = '', t = Date.now()) {
  const x = isAcc(acc) ? polls(t).find((v) => v.on && v.to > t) : null
  return { ok: true, poll: x && !pollHad(x, acc, phone, email) ? { id: `${x.id}~${Math.floor(t / POLL_AGAIN)}`, q: x.q, options: x.options, other: x.other } : null }
}
export function pollVote(id, k, text, acc, phone = '', email = '', t = Date.now()) {
  if (!isAcc(acc)) return { error: 'need_login', message: 'Log in first.' }
  const x = polls(t).find((v) => v.id === String(id).split('~')[0])
  if (!x || !x.on || x.to <= t) return { error: 'poll_over', message: 'This poll has ended.' }
  if (pollHad(x, acc, phone, email)) return { ok: true, had: true }        // sent twice, or voted on another phone: one vote stays
  const words = String(text || '').replace(/\s+/g, ' ').trim().slice(0, 300)
  if (k === 'other' ? !x.other : !x.options.some((o) => o.k === k)) return { error: 'bad_vote', message: 'Choose one.' }
  if (k === 'other' && !words) return { error: 'bad_text', message: 'Write your idea.' }
  x.votes[acc] = { o: k, ...(k === 'other' ? { text: words } : {}), pro: planOfDevice(acc).type === 'paid', at: t }
  if (phone) x.marks[phone] = t
  if (email) x.marks[mailKey(email)] = t
  save()
  return { ok: true }
}
/** Shamar: all of them with the numbers; { q, options, days, other } = a new one (the one before stops), { stop: id }, { remove: id }. */
export function pollAdmin(body, t = Date.now()) {
  const list = polls(t)
  if (body?.remove) { db.polls = list.filter((x) => x.id !== String(body.remove)); save() }
  else if (body?.stop) { const x = list.find((v) => v.id === String(body.stop)); if (x?.on) { x.on = false; x.to = Math.min(x.to, t); save() } }
  else if (body) {
    const q = String(body.q || '').trim().slice(0, 80), days = Math.floor(+body.days), texts = [...new Set((Array.isArray(body.options) ? body.options : []).map((o) => String(o || '').trim().slice(0, 40)).filter(Boolean))]
    if (!q) return { error: 'bad_title', message: 'Write the question.' }
    if (texts.length < 2 || texts.length > 5) return { error: 'bad_options', message: 'Write 2 to 5 answers.' }
    if (!(days >= 1 && days <= 60)) return { error: 'bad_days', message: 'Enter 1 to 60 days.' }
    for (const x of list) if (x.on) { x.on = false; x.to = Math.min(x.to, t) }
    db.polls = [newPoll(q, texts, days, body.other !== false, t), ...list].slice(0, 20)
    save()
  }
  return { ok: true, now: t, polls: db.polls.map((x) => {
    const v = Object.values(x.votes), n = (k) => v.filter((y) => y.o === k).length
    return { id: x.id, q: x.q, from: x.from, to: x.to, live: x.on && x.to > t, votes: v.length, pro: v.filter((y) => y.pro).length,
      options: [...x.options.map((o) => ({ text: o.text, n: n(o.k) })), ...(x.other ? [{ text: 'Something else', n: n('other') }] : [])].sort((a, b) => b.n - a.n),
      ideas: v.filter((y) => y.text).sort((a, b) => b.at - a.at).slice(0, 500).map((y) => ({ text: y.text, pro: y.pro, at: y.at })) }
  }) }
}
/** The ones that just started and still have to be told to everybody (once). */
export function dropsToTell(t = Date.now()) {
  const l = (db.drops || []).filter((x) => x.on && x.push !== false && !x.told && x.from <= t && x.to > t)
  for (const x of l) x.told = t
  if (l.length) save()
  return l.map((x) => ({ ...dropPub(x), ...(x.who ? { who: x.who } : {}) }))
}

// ---- fewer free days for those who have the offer already ----
/** Who has only free days and more of them than now are given. Anybody who paid, used a key, or has days from somewhere else is left alone.
 *  paid(owner) = did this account ever put money in or buy something? */
function giftLong(paid, days = giftDays()) {
  const now = Date.now(), to = now + days * DAY, out = []
  const keyed = new Set(Object.values(db.keys || {}).flatMap((k) => k.users || (k.usedBy ? [k.usedBy] : [])))
  for (const [owner, at] of Object.entries(db.gifts || {})) {
    if (owner.startsWith('e:') || owner.startsWith('n:')) continue
    const key = devKey(owner), r = db.numbers[key]
    if (!r || r.noPro || !(r.paidUntil > to + 60_000) || r.paidUntil > at + 32 * DAY || r.tier === 'premium') continue
    if (keyed.has(key) || db.giftCut?.[key] || (db.drops || []).some((x) => x.got?.[owner]) || paid(owner)) continue
    out.push([key, owner, r])
  }
  return { to, list: out }
}
export function giftAdmin(paid, body) {
  if (body?.days != null) {
    const d = Math.floor(+body.days)
    if (!(d >= 1 && d <= 365)) return { error: 'bad_days', message: 'Enter 1 to 365 days.' }
    db.giftCfg = { ...db.giftCfg, days: d }; save()
  }
  let changed = []
  if (body?.cut) {
    const { to, list } = giftLong(paid)
    db.giftCut ||= {}
    for (const [key, owner, r] of list) { db.giftCut[key] = { was: r.paidUntil, to, at: Date.now() }; r.paidUntil = to; changed.push(owner) }
    save()
  }
  if (body?.undo) {   // the days that were taken come back, also when somebody bought more since then
    for (const [key, c] of Object.entries(db.giftCut || {})) { const r = db.numbers[key]; if (r) r.paidUntil = Math.max(Date.now(), r.paidUntil || 0) + Math.max(0, c.was - Math.max(c.to, Date.now())); changed.push(key.slice(2)) }
    db.giftCut = {}
    save()
  }
  return { ok: true, days: giftDays(), season: giftSeason().on, claimed: Object.keys(db.gifts || {}).filter((k) => isAcc(k)).length, longer: giftLong(paid).list.length, cut: Object.keys(db.giftCut || {}).length, changed }
}

// ---------------- Wallet: money kept for the PHONE (device id). Top up with a slip (the Local Team approves), pay for a plan from it. ----------------
export const WALLET_CURRENCY = process.env.WALLET_CURRENCY || 'Rs.'
export const WALLET_MIN_TOPUP = Math.max(1, +process.env.WALLET_MIN_TOPUP || 100)
export const WALLET_MAX_TOPUP = Math.max(WALLET_MIN_TOPUP, +process.env.WALLET_MAX_TOPUP || 100000)
const money = (x) => Math.round((+x || 0) * 100) / 100
/** The first number in a price text: "Rs. 1,500" -> 1500 (0 when the price has no number). */
export function priceAmount(text) {
  const m = String(text || '').replace(/,/g, '').match(/\d+(?:\.\d+)?/)
  return m ? money(+m[0]) : 0
}
const WL = (d) => { if (!db.wallets) db.wallets = {}; return db.wallets[d] || (db.wallets[d] = { bal: 0, log: [] }) }
/** { balance, log } of a phone; log = the wallet's own entries (top-ups that were approved, plan purchases), oldest first. */
export function walletOf(device) {
  if (!goodDevice(device)) return { balance: 0, log: [] }
  const w = (db.wallets || {})[device]
  return w ? { balance: money(w.bal), log: w.log } : { balance: 0, log: [] }
}
const walletLog = (w, e) => { w.log.push({ id: crypto.randomBytes(5).toString('hex'), at: Date.now(), ...e, bal: money(w.bal) }); if (w.log.length > 500) w.log.splice(0, w.log.length - 500) }
/** Money in (an approved top-up). payId makes it safe to call twice: the same payment is never added twice. */
export function walletCredit(device, amount, title = 'Wallet top-up', payId = '', ref = '') {
  amount = money(amount)
  if (!goodDevice(device) || !(amount > 0)) return { error: 'bad_amount' }
  const w = WL(device)
  if (payId && w.log.some((e) => e.payId === payId)) return { ok: true, balance: money(w.bal), again: true }
  w.bal = money(w.bal + amount)
  walletLog(w, { type: 'topup', title: String(title).slice(0, 60), amount, payId, ref: String(ref).slice(0, 40) })
  save()
  return { ok: true, balance: w.bal }
}
/** The most days a package can be taken for: up to the day before the next longer package with the same things in it.
 *  The least is the package's own days, so nobody gets the cheaper day of a long package for a few days. */
export function packMax(o) {
  if (!(priceAmount(o.price) > 0)) return o.days
  const same = (x) => (x.tier || 'pro') === (o.tier || 'pro') && JSON.stringify([...(x.feats || ['*'])].sort()) === JSON.stringify([...(o.feats || ['*'])].sort())
  const next = getOffers().filter((x) => x.days > o.days && priceAmount(x.price) > 0 && same(x)).map((x) => x.days)
  return next.length ? Math.min(...next) - 1 : Math.max(o.days, Math.min(365, Math.max(30, o.days * 3)))
}
/** Price of a package for that many days: the package's own price of one day, whole rupees from 100 up. */
export function packPrice(o, days) {
  const a = priceAmount(o.price)
  if (days === o.days || !(a > 0)) return a
  const v = a * days / o.days
  return v >= 100 ? Math.round(v) : Math.max(0.01, money(v))
}
/** The days the person chose for a package (nothing chosen = the package as it is), or null when that is not possible. */
export function packDays(o, days) {
  if (days === undefined || days === null || days === '') return o.days
  const n = Number(days)
  return Number.isInteger(n) && n >= o.days && n <= packMax(o) ? n : null
}
/** Buys offer #i with the wallet: takes the price, adds the days to the phone's plan right away. */
export function walletBuy(device, index, id = '', promo = '', chosen, shown) {
  if (!goodDevice(device)) return { error: 'no_device', message: 'Device missing.' }
  const o = findOffer(index, id)
  if (!o) return { error: 'bad_plan', message: 'Choose a plan.' }
  const days = packDays(o, chosen)
  if (!days) return { error: 'bad_days', message: `Choose ${o.days} to ${packMax(o)} days.` }
  let price = packPrice(o, days), off = null
  if (promo) {
    off = promoCheck(device, promo)
    if (off.error) return off
    price = promoPrice(price, off.percent)
  }
  if (!(price > 0)) return { error: 'no_price', message: 'This plan cannot be paid from the wallet. Pay with a slip instead.' }
  if (shown != null && Math.abs(Number(shown) - price) > 0.001) return { error: 'price_changed', message: 'The price has changed. Check it and try again.', price }
  const w = WL(device)
  if (w.bal + 0.0001 < price) return { error: 'low_balance', message: 'Not enough money in your wallet.', balance: money(w.bal), price, need: money(price - w.bal) }
  w.bal = money(w.bal - price)
  addPlanKey(devKey(device), days, o.tier, o.feats)
  if (off) promoUse(device, 'wallet')
  walletLog(w, { type: 'purchase', title: `${o.name} plan` + (days !== o.days ? ` (${days} days)` : '') + (off ? ` (-${off.percent}%)` : ''), amount: -price, days })
  save()
  return { ok: true, balance: w.bal, days, price, offer: o.name, plan: { ...planOfDevice(device), now: Date.now() } }
}
/** Admin: adds (amount > 0) or takes (amount < 0) money from a phone's wallet. The balance never goes below 0. */
export function walletAdjust(device, amount, note = '') {
  amount = money(amount)
  if (!goodDevice(device) || !amount) return { error: 'bad_amount', message: 'Enter an amount.' }
  const w = WL(device)
  if (w.bal + amount < -0.0001) return { error: 'too_much', message: 'The wallet only has ' + money(w.bal) + '.' }
  w.bal = money(Math.max(0, w.bal + amount))
  walletLog(w, { type: 'adjust', title: ('Shamzzz team' + (note ? ': ' + note : '')).slice(0, 60), amount })
  save()
  return { ok: true, balance: w.bal }
}
/** Admin: every phone that has a wallet (or one phone) with its balance. */
export function walletsAll() { return Object.entries(db.wallets || {}).map(([device, w]) => ({ device, balance: money(w.bal), entries: w.log.length, last: w.log.at(-1)?.at || 0 })) }

// ---------------- Promo codes: a phone that is new gets ONE present with a random code. The admin sets the discount. ----------------
const PROMO_NEW_MS = 7 * DAY   // a phone counts as new for a week after it was first seen
const promoDb = () => {
  if (!db.promo) {
    // the first time: every phone the server already knows is an old user, so only new ones get the present
    db.promo = { cfg: { on: false, percent: 0, days: 7 }, dev: {} }
    const known = [...Object.keys(db.numbers).filter((k) => k.startsWith('d:')).map((k) => k.slice(2)), ...Object.keys(db.devices),
      ...Object.values(db.numDev), ...Object.keys(db.wallets || {}), ...Object.keys(db.gifts || {}), ...Object.keys(db.deviceLast || {})]
    for (const d of known) db.promo.dev[d] = { at: 0 }
    save()
  }
  return db.promo
}
promoDb()
/** The price after a discount: whole rupees from 100 up, cents below that. */
export function promoPrice(amount, percent) {
  const v = amount * (100 - percent) / 100
  return amount >= 100 ? Math.max(1, Math.round(v)) : Math.max(0.01, money(v))
}
const pubPromo = (e) => (e?.code && !e.used ? { code: e.code, percent: e.percent, until: e.until, pending: !!e.pending, expired: !e.pending && e.until <= Date.now() } : null)
/** What the app shows: present = the falling gift, promo = this phone's own unused code. */
export function promoStatus(device) {
  if (!goodDevice(device)) return { present: false, promo: null }
  const p = promoDb()
  let e = p.dev[device]
  if (!e) { e = p.dev[device] = { at: Date.now() }; save() }
  const own = pubPromo(e)
  return { present: p.cfg.on && p.cfg.percent > 0 && !e.code && Date.now() - e.at < PROMO_NEW_MS, promo: own?.expired ? null : own }
}
/** The present was opened: makes this phone's random code (always the same one afterwards). */
export function promoClaim(device) {
  const st = promoStatus(device)
  if (st.promo) return { ok: true, promo: st.promo }
  if (!st.present) return { error: 'no_present', message: 'This present is not available any more.' }
  const p = promoDb(), e = p.dev[device]
  const taken = new Set(Object.values(p.dev).map((x) => x.code).filter(Boolean))
  let code
  do { code = 'ZANE-' + Array.from(crypto.randomBytes(6), (b) => ALPHA[b % ALPHA.length]).join('') } while (taken.has(code))
  Object.assign(e, { code, percent: p.cfg.percent, claimed: Date.now(), until: Date.now() + p.cfg.days * DAY })
  save()
  return { ok: true, promo: pubPromo(e) }
}
/** The offer for everybody that this account can still claim (the biggest discount first), or null. */
export function promoOffer(device) {
  if (!goodDevice(device)) return null
  const e = promoDb().dev[device], own = e?.code && !e.used && e.until > Date.now() ? e.percent : 0
  if (e?.pending) return null
  const c = Object.values(db.codes || {}).filter((x) => x.all && x.percent > own && liveCode(x) && !x.users.some((u) => u.acc === device)).sort((a, b) => b.percent - a.percent)[0]
  return c ? { code: c.code, title: c.title || '', percent: c.percent, until: c.until || 0 } : null
}
/** Claims an offer for everybody. */
export function offerTake(device, raw) {
  const key = plainCode(raw), c = Object.hasOwn(db.codes || {}, key) ? db.codes[key] : null
  if (!goodDevice(device) || !c?.all) return { error: 'bad_promo', message: 'This promo code is not valid for this account.' }
  const p = promoDb(), e = p.dev[device], now = Date.now()
  if (c.users.some((u) => u.acc === device)) return { error: 'used_promo', message: 'This promo code was already used.' }
  if (!liveCode(c)) return { error: 'old_promo', message: 'This promo code has ended.' }
  if (e?.pending) return { error: 'pending_promo', message: 'This promo code is in a payment that is still being checked.' }
  if (!(c.percent > 0)) return { error: 'no_discount', message: 'This code has no discount.' }
  c.users.push({ acc: device, at: now })
  p.dev[device] = { at: e?.at ?? now, code: c.code, percent: c.percent, claimed: now, until: Math.min(now + c.days * DAY, c.until || Infinity), shared: true }
  save()
  return { ok: true, code: c.code, percent: c.percent, until: p.dev[device].until }
}
/** A code works once, only on the phone that got it. */
export function promoCheck(device, raw) {
  const plain = (x) => String(x || '').toUpperCase().replace(/[^A-Z0-9]/g, '')
  const e = goodDevice(device) ? promoDb().dev[device] : null
  if (!plain(raw) || !e?.code || plain(e.code) !== plain(raw)) return { error: 'bad_promo', message: 'This promo code is not valid for this account.' }
  if (e.used) return { error: 'used_promo', message: 'This promo code was already used.' }
  if (e.pending) return { error: 'pending_promo', message: 'This promo code is in a payment that is still being checked.' }
  if (e.until <= Date.now()) return { error: 'old_promo', message: 'This promo code has ended.' }
  return { ok: true, code: e.code, percent: e.percent, until: e.until }
}
export function promoUse(device, how) { const e = promoDb().dev[device]; if (e?.code) { e.used = Date.now(); e.how = how; delete e.pending; save() } }
/** A slip payment holds the code until the admin decided; a rejected one gives it back. */
export function promoHold(device, on) { const e = promoDb().dev[device]; if (e?.code && !e.used) { if (on) e.pending = Date.now(); else delete e.pending; save() } }
/** Admin: reads / changes the discount. New values count for codes given from now on. */
export function promoAdmin(body) {
  const p = promoDb()
  if (body) {
    const percent = Math.floor(+(body.percent ?? p.cfg.percent)), days = Math.floor(+(body.days ?? p.cfg.days))
    const on = !!(body.on ?? p.cfg.on)
    if (!(percent >= (on ? 1 : 0) && percent <= 90)) return { error: 'bad_percent', message: 'The discount must be 1 to 90 percent.' }
    if (!(days >= 1 && days <= 365)) return { error: 'bad_days', message: 'The code must last 1 to 365 days.' }
    p.cfg = { on, percent, days }
    save()
  }
  const all = Object.entries(p.dev).filter(([, e]) => e.code && !e.shared).map(([device, e]) => ({ device, code: e.code, percent: e.percent, claimed: e.claimed, until: e.until, used: e.used || 0, pending: !!e.pending }))
  all.sort((a, b) => b.claimed - a.claimed)
  return { ok: true, ...p.cfg, given: all.length, used: all.filter((x) => x.used).length, codes: all.slice(0, 200) }
}

// ---------------- Codes made in Shamar (SALE2026, KASUN10 ...): a NEW account may type one, once. ----------------
// They show who came through which code, and can give a discount on the first package. One code per account and per phone.
const plainCode = (x) => String(x || '').toUpperCase().replace(/[^A-Z0-9]/g, '')
const liveCode = (c) => !!c?.on && (!c.until || c.until > Date.now()) && (!c.max || c.users.length < c.max)
const mayTakeCode = (acc, phone, made) => isAcc(acc) && goodDevice(phone) && Date.now() - (made || 0) < PROMO_NEW_MS && !db.codeDone?.[acc] && !db.codePhones?.[phone]
/** Shall the app ask this account for a code? Only when it is new, was not asked before, and there is a code to type. */
export const codeAsk = (acc, phone, made) => mayTakeCode(acc, phone, made) && !db.codeSkip?.[acc] && Object.values(db.codes || {}).some((c) => !c.all && liveCode(c))
export function codeSkip(acc) { if (isAcc(acc) && !db.codeSkip?.[acc] && !db.codeDone?.[acc]) { (db.codeSkip ||= {})[acc] = Date.now(); save() } }
/** made = when the account was created (from the server's own records). */
export function codeTake(acc, phone, made, raw) {
  const key = plainCode(raw), c = Object.hasOwn(db.codes || {}, key) ? db.codes[key] : null
  if (!key || !c) return { error: 'bad_promo', message: 'This promo code is not valid.' }
  if (c.all) { const o = offerTake(acc, raw); return o.ok ? { ...o, promo: pubPromo(promoDb().dev[acc]) } : o }
  if (db.codeDone?.[acc]) return { error: 'one_code', message: 'This account has already used a promo code.' }
  if (db.codePhones?.[phone]) return { error: 'one_code', message: 'A promo code was already used on this phone.' }
  if (!mayTakeCode(acc, phone, made)) return { error: 'not_new', message: 'This promo code is only for new accounts.' }
  if (!liveCode(c)) return { error: 'old_promo', message: 'This promo code has ended.' }
  const p = promoDb(), e = p.dev[acc]
  if (e?.pending || e?.used) return { error: 'not_new', message: 'This promo code is only for new accounts.' }
  const now = Date.now()
  c.users.push({ acc, at: now })
  ;(db.codeDone ||= {})[acc] = key
  ;(db.codePhones ||= {})[phone] = acc
  // a better discount that the account already has stays
  if (c.percent > 0 && !(e?.code && e.until > now && e.percent > c.percent)) p.dev[acc] = { at: e?.at ?? now, code: c.code, percent: c.percent, claimed: now, until: now + c.days * DAY, shared: true }
  save()
  return { ok: true, code: c.code, percent: c.percent, until: c.percent ? now + c.days * DAY : 0, promo: pubPromo(p.dev[acc]) }
}
const codeRow = (c, paid) => {
  const all = c.users.map((u) => paid(u.acc, u.at)), sum = (f) => money(all.reduce((a, x) => a + x[f], 0))
  return { code: c.code, note: c.note || '', percent: c.percent, days: c.days, max: c.max || 0, until: c.until || 0, on: !!c.on, live: liveCode(c), made: c.made, all: !!c.all, title: c.title || '',
  users: c.users.length, deposits: all.filter((x) => x.deposited > 0).length, bought: all.filter((x) => x.buys.length).length, deposited: sum('deposited'), spent: sum('spent'), last: c.users.at(-1)?.at || 0 }
}
/** Shamar: all codes. paid(acc, since) = { deposited, spent, buys } of that account since then. */
export const codesAdmin = (paid) => ({ ok: true, currency: WALLET_CURRENCY, codes: Object.values(db.codes || {}).sort((a, b) => b.made - a.made).map((c) => codeRow(c, paid)) })
/** Shamar: makes a code (isNew) or changes one. What people already have does not change. */
export function codeSave(b) {
  const code = String(b?.code || '').toUpperCase().trim(), key = plainCode(code)
  if (!/^[A-Z0-9][A-Z0-9-]{1,18}[A-Z0-9]$/.test(code) || key.length < 3) return { error: 'bad_code', message: 'The code needs 3 to 20 letters (A to Z) or numbers.' }
  const old = Object.hasOwn(db.codes || {}, key) ? db.codes[key] : null
  if (b.isNew && old) return { error: 'exists', message: 'This code already exists.' }
  if (!b.isNew && !old) return { error: 'not_found', message: 'This code does not exist any more.' }
  if (!old && Object.keys(db.codes || {}).length >= 500) return { error: 'too_many', message: 'There are already 500 codes. Delete old ones first.' }
  const num = (v, d) => (v === undefined || v === null || v === '' ? d : Number(v))
  const percent = num(b.percent, old?.percent ?? 0), days = num(b.days, old?.days ?? 30), max = num(b.max, old?.max ?? 0)
  if (!Number.isInteger(percent) || percent < 0 || percent > 90) return { error: 'bad_percent', message: 'The discount must be 0 to 90 percent.' }
  if (!Number.isInteger(days) || days < 1 || days > 365) return { error: 'bad_days', message: 'The discount must last 1 to 365 days.' }
  if (!Number.isInteger(max) || max < 0 || max > 1_000_000) return { error: 'bad_max', message: 'Enter how many people can use the code (0 = no limit).' }
  let until = old?.until || 0
  if (b.endDays !== undefined && b.endDays !== null && b.endDays !== '') {
    const n = Number(b.endDays)
    if (!Number.isInteger(n) || n < 0 || n > 3650) return { error: 'bad_end', message: 'Enter after how many days the code ends (0 = never).' }
    until = n ? Date.now() + n * DAY : 0
  }
  const note = String(b.note ?? old?.note ?? '').replace(/\s+/g, ' ').trim().slice(0, 80)
  const all = b.all === undefined ? !!old?.all : b.all === true, title = String(b.title ?? old?.title ?? '').replace(/\s+/g, ' ').trim().slice(0, 40)
  if (all && !percent) return { error: 'bad_percent', message: 'An offer for everybody needs a discount of 1 to 90 percent.' }
  ;(db.codes ||= {})[key] = { ...(old || { code, made: Date.now(), users: [] }), percent, days, max, until, note, all, title, on: b.on === undefined ? (old?.on ?? true) : b.on === true }
  save()
  return { ok: true }
}
export function codeUsers(raw, paid) {
  const key = plainCode(raw), c = Object.hasOwn(db.codes || {}, key) ? db.codes[key] : null
  if (!c) return { error: 'not_found', message: 'This code does not exist any more.' }
  return { ok: true, currency: WALLET_CURRENCY, ...codeRow(c, paid), people: c.users.slice(-1000).reverse().map((u) => { const e = promoDb().dev[u.acc]; return { acc: u.acc, at: u.at, ...paid(u.acc, u.at), discount: e?.shared && plainCode(e.code) === key ? (e.used ? 'used' : e.pending ? 'pending' : e.until > Date.now() ? 'open' : 'ended') : '' } }) }
}
/** The people keep what they got, and still cannot use a second code. */
export function codeDelete(raw) {
  const key = plainCode(raw)
  if (!Object.hasOwn(db.codes || {}, key)) return { error: 'not_found', message: 'This code does not exist any more.' }
  delete db.codes[key]; save()
  return { ok: true }
}
