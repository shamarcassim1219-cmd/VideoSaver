// =====================================================================
//  WhatsApp bot plans: 1 day free, then a paid bot key.
//  Saved outside the sessions folder, so unlinking a bot does NOT give a new free day.
//  Telegram bots are free and do not use this file.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import config from './config.js'

const FILE = process.env.PLANS_FILE || './plans.json'
const DAY = 24 * 60 * 60 * 1000
export const TRIAL_MS = (+process.env.TRIAL_HOURS || 48) * 60 * 60 * 1000   // 2-day free trial

// Numbers that never need a key (the owner). Add more with FREE_NUMBERS=9471...,9477...
const FREE = new Set([config.FOUNDER?.number, ...(process.env.FREE_NUMBERS || '').split(',')]
  .map((n) => String(n || '').replace(/[^0-9]/g, '')).filter(Boolean))

let db = { numbers: {}, devices: {}, deviceResets: {}, keys: {}, offers: [] }
try { db = { ...db, ...JSON.parse(fs.readFileSync(FILE, 'utf8')) } } catch {}
const save = () => {
  fs.mkdirSync(path.dirname(path.resolve(FILE)), { recursive: true })
  fs.writeFileSync(FILE + '.tmp', JSON.stringify(db))
  fs.renameSync(FILE + '.tmp', FILE)
}

const rec = (n) => db.numbers[n] || (db.numbers[n] = {})

// Two paid tiers, Pro and Premium (Premium is the higher one). Both unlock the same "Pro+"
// features today (view-once, deleted messages, call log, Telegram bots); Premium exists so a
// Premium-only feature can be added later without another migration. A paid number with no
// tier on file (bought before this existed) is treated as Pro, never silently downgraded.
export const TIER_RANK = { pro: 1, premium: 2 }
// The owner's own number (config FOUNDER) runs for free, but its Pro tools follow his account like everybody else's:
// otherwise "Remove plan" in Shamar could never lock them. FREE_NUMBERS keep Premium until it is taken away.
const OWNER = String(config.FOUNDER?.number || '').replace(/[^0-9]/g, '')
export function tierOf(n) {
  const r = db.numbers[n] || {}
  if (r.noPro) return null   // taken away in Shamar; a new plan, key or "Give Pro" brings it back
  if (FREE.has(n) && n !== OWNER) return 'premium'
  return (r.paidUntil || 0) > Date.now() ? (r.tier || 'pro') : null
}
/** Shamar takes Pro away from a number (the bot itself keeps running) or gives it back. */
export function setPro(n, on) {
  const r = rec(n)
  if (on) delete r.noPro; else r.noPro = true
  save()
}
/** True once a number is on an active paid plan, Pro or Premium (the free-plan allowlist always passes). */
export function hasPro(n) { return TIER_RANK[tierOf(n) || ''] >= TIER_RANK.pro }

/** { type: 'free' | 'paid' | 'trial' | 'expired' | 'new', until, active, tier } */
// ---------------- plan-ending reminders (push to the app: 1 day and 1 hour before) ----------------
const HOUR = 60 * 60 * 1000
/** Plans that need a reminder now: [{ n, until, kind: 'day' | 'hour', type }]. Each (number, end time, kind) is returned once. */
export function remindersDue() {
  const now = Date.now(), out = []
  for (const [n, r] of Object.entries(db.numbers)) {
    if (FREE.has(n)) continue
    const p = planOf(n)
    if (!p.active || !p.until || (p.type !== 'paid' && p.type !== 'trial')) continue
    const left = p.until - now
    const sent = r.remind && r.remind.until === p.until ? r.remind : { until: p.until, d: false, h: false }
    if (left <= HOUR) { if (!sent.h) out.push({ n, until: p.until, kind: 'hour', type: p.type }) }
    else if (left <= 24 * HOUR && !sent.d) out.push({ n, until: p.until, kind: 'day', type: p.type })
  }
  return out
}
/** Marked before sending, so a reminder is never sent twice (a plan that is extended gets new reminders). */
export function markReminded(n, until, kind) {
  const r = rec(n)
  const cur = r.remind && r.remind.until === until ? r.remind : { until, d: false, h: false }
  cur.d = true
  if (kind === 'hour') cur.h = true
  r.remind = cur
  save()
}

export function planOf(n) {
  const now = Date.now()
  if (FREE.has(n)) return { type: 'free', until: 0, active: true, tier: tierOf(n) }
  const r = db.numbers[n] || {}
  if ((r.paidUntil || 0) > now) return { type: 'paid', until: r.paidUntil, active: true, tier: tierOf(n) }
  if (r.trialStart) {
    const end = r.trialStart + TRIAL_MS
    return end > now ? { type: 'trial', until: end, active: true, tier: null } : { type: 'expired', until: r.paidUntil || end, active: false, tier: null }
  }
  return { type: 'new', until: 0, active: true, tier: null }
}

export const TRIAL_ADS = Math.max(1, Math.min(10, +process.env.TRIAL_ADS || 3))
const ADS_VALID_MS = 60 * 60 * 1000   // after the ads, the bot must be linked within 1 hour

/** 'ok' = can link now, 'device_used' = this phone already uses another number, 'need_key' = must buy a plan.
 *  One phone = one WhatsApp number for good (the admin can free a phone). The 2-day trial needs no ads. */
export function linkState(n, device) {
  if (device && !FREE.has(n) && deviceLinksUsed(device) >= MAX_DEVICE_LINKS) return 'link_limit'
  if (device && db.devices[device] && db.devices[device] !== n && !FREE.has(n)) return 'device_used'
  const p = planOf(n)
  if (p.type !== 'new') return p.active ? 'ok' : 'need_key'
  return 'ok'
}

/** The number this phone is tied to ('' = none yet). */
export function deviceNumber(device) { return (device && db.devices[device]) || '' }
/** Ties a phone to its first number. */
export function bindDevice(device, n) {
  if (!device || db.devices[device]) return
  db.devices[device] = n
  save()
}
/** Admin: lets this phone link a different number. Also gives it a fresh set of self-service resets. */
export function freeDevice(device) {
  if (!device) return false
  // works even when the phone already used all 3 links or was self-reset (no number tied any more): everything about it is cleared
  const had = !!(db.devices[device] || (db.deviceLinks || {})[device] || (db.deviceResets || {})[device] || (db.deviceLast || {})[device])
  if (!had) return false
  delete db.devices[device]
  if (db.deviceResets) delete db.deviceResets[device]
  if (db.deviceLinks) delete db.deviceLinks[device]
  if (db.deviceLast) delete db.deviceLast[device]
  save()
  return true
}
/** Admin "reset by old number": every phone that is tied to this number or last tried to link it, whatever format the
 *  number was typed in (0703327225 / 94703327225 / +94 70 332 7225 all match: last 9 digits). */
const tail9 = (x) => String(x || '').replace(/[^0-9]/g, '').slice(-9)
export function devicesForNumber(n) {
  const t = tail9(n)
  if (t.length < 9) return []
  const set = new Set()
  for (const d of Object.keys(db.devices)) if (tail9(db.devices[d]) === t) set.add(d)
  for (const d of Object.keys(db.deviceLast || {})) if (tail9(db.deviceLast[d]?.n) === t) set.add(d)
  return [...set]
}

// Self-service "this isn't my number anymore" for the person themselves: a genuine phone change,
// a wrong number typed the first time, etc. Capped so it cannot be used to farm free trials by
// repeatedly switching numbers on one phone; past the cap they go through Help Chat (admin can
// always free a device for free from the admin panel, which also resets this counter to 0).
// One phone may start linking a WhatsApp number only 3 times PER DAY (Sri Lanka day), even when it is the same number every
// time (link, unlink, link again ... each pairing counts). There is no total limit: the count starts again every day.
// Past 3 in one day the app tells the person to try tomorrow or send a reset request to the Local Team.
export const MAX_DEVICE_LINKS = 3
const linkDay = () => new Date(Date.now() + 5.5 * 3600_000).toISOString().slice(0, 10)
/** Pairings handed out to this phone today. (Old saved counters were plain numbers for the whole life of the phone: they count as 0.) */
export function deviceLinksUsed(device) {
  const e = (db.deviceLinks || {})[device]
  return e && typeof e === 'object' && e.day === linkDay() ? e.n || 0 : 0
}
/** A pairing code was really handed out to this phone: that is one use. A retry for the same number whose previous
 * code was never used (it ran out) is the same use, so a slow typist is not charged twice. */
export function countLink(device, n) {
  if (!device) return
  db.deviceLast ||= {}
  const last = db.deviceLast[device]
  if (last && last.n === n && !last.ok) return
  db.deviceLinks ||= {}
  db.deviceLinks[device] = { day: linkDay(), n: deviceLinksUsed(device) + 1 }
  db.deviceLast[device] = { n, ok: false }
  save()
}
/** The number really connected: the next pairing counts as a new use. */
export function markLinked(device, n) {
  if (!device || !db.deviceLast?.[device] || db.deviceLast[device].ok) return
  db.deviceLast[device].ok = true
  save()
}
/** Uses left on this phone today (shown in the app as "n left today"). */
export function deviceResetsLeft(device) { return Math.max(0, MAX_DEVICE_LINKS - deviceLinksUsed(device)) }
/** Self-service "this isn't my number anymore": frees the phone from its old number (allowed while it has uses left). */
export function resetDevice(device) {
  if (!device || !db.devices[device]) return { ok: false, reason: 'not_linked' }
  if (deviceLinksUsed(device) >= MAX_DEVICE_LINKS) return { ok: false, reason: 'limit' }
  delete db.devices[device]
  save()
  return { ok: true, resetsLeft: deviceResetsLeft(device) }
}
/** Admin: gives a phone ONE more number change today (each press takes one off today's count, never below 0). Works for
 * any phone, with or without a number or a plan, and does not unlink anything (unlike freeDevice). */
export function clearDeviceResets(device) {
  if (!device) return false
  db.deviceLinks ||= {}
  const used = deviceLinksUsed(device)
  if (used > 1) db.deviceLinks[device] = { day: linkDay(), n: used - 1 }
  else delete db.deviceLinks[device]
  save()
  return true
}
/** Phones tied to a number. */
export function devicesOf(n) { return Object.keys(db.devices).filter((d) => db.devices[d] === n) }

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
export function getOffers() { return db.offers?.length ? db.offers : DEFAULT_OFFERS }
export function setOffers(list) {
  db.offers = (Array.isArray(list) ? list : []).slice(0, 8).map((o) => ({
    name: String(o.name || '').slice(0, 30) || 'Plan',
    days: Math.max(1, Math.min(3650, Math.floor(+o.days || 30))),
    price: String(o.price || '').slice(0, 30),
    tier: cleanTier(o.tier)
  }))
  save()
  return getOffers()
}

/** Called when the bot connects. Starts the free day the first time. */
export function startTrialIfNew(n, device) {
  if (FREE.has(n)) return
  const r = rec(n)
  if (r.trialStart) return
  r.trialStart = Date.now()
  if (device && !db.devices[device]) db.devices[device] = n
  save()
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

export const KEY_MAX_NUMBERS = 3

/** Adds the key's days to this number. One key can be used on up to 3 different numbers (all end together). */
export function redeem(n, rawKey) {
  const c = cleanKey(rawKey)
  const key = Object.keys(db.keys).find((k) => cleanKey(k) === c)
  if (!key) return { error: 'bad_key', message: 'This bot key is not valid. Check it and try again.' }
  const k = db.keys[key]
  const now = Date.now()
  // keys used before this change: the one number that used it counts as the first
  if (!k.users) k.users = k.usedBy ? [k.usedBy] : []
  if (!k.end && k.usedBy) k.end = (k.usedAt || now) + k.days * DAY
  if (k.users.includes(n)) {
    // the same number again (for example after unlinking and linking it back): nothing is added twice
    if (k.end && k.end <= now) return { error: 'used_key', message: 'This bot key has already ended.' }
    return { ok: true, days: Math.max(1, Math.round(((k.end || now) - now) / DAY)), plan: planOf(n) }
  }
  if (k.users.length >= KEY_MAX_NUMBERS) {
    return { error: 'used_key', message: `This bot key was already used on ${KEY_MAX_NUMBERS} numbers.` }
  }
  if (!k.users.length) {
    // first number: the days are added from now (on top of any plan it still has)
    addDays(n, k.days, false, k.tier)
    k.end = db.numbers[n].paidUntil
    k.usedBy = n
    k.usedAt = now
  } else {
    if (k.end <= now) return { error: 'used_key', message: 'This bot key has already ended.' }
    // the other numbers end together with the first one
    const r = rec(n)
    r.paidUntil = Math.max(r.paidUntil || 0, k.end)
    r.tier = k.tier || r.tier || 'pro'
    delete r.noPro
    if (!r.trialStart) r.trialStart = now
  }
  k.users.push(n)
  save()
  return { ok: true, days: Math.max(1, Math.round((k.end - now) / DAY)), plan: planOf(n) }
}

export function addDays(n, days, store = true, tier) {
  const r = rec(n)
  r.paidUntil = Math.max(Date.now(), r.paidUntil || 0) + Math.floor(+days || 0) * DAY
  r.tier = tier ? cleanTier(tier) : (r.tier || 'pro')   // never silently downgrade an existing tier
  delete r.noPro
  if (!r.trialStart) r.trialStart = Date.now()   // a paid number does not get a free day later
  if (store) save()
  return planOf(n)
}

export function keyStats() {
  const all = Object.values(db.keys)
  return { keys: all.length, unused: all.filter((k) => !k.usedBy).length }
}

export const wasPaid = (n) => !!db.numbers[n]?.paidUntil

/** Unlinked (from the app, from WhatsApp or by the admin): the free day ends for good. A paid key keeps its days. */
export function endTrial(n) {
  if (FREE.has(n)) return
  const r = db.numbers[n]
  if (!r || !r.trialStart) return
  if ((r.paidUntil || 0) > Date.now()) return
  r.trialStart = Math.min(r.trialStart, Date.now() - TRIAL_MS - 1000)
  r.adsOk = 0
  save()
}

// ---------------- Shamar: change time, expire, ban ----------------
/** Adds (ms > 0) or takes away (ms < 0) time from a number's plan. The free day is shortened when there is no paid time. */
export function addTime(n, ms, bonus = false) {
  const now = Date.now()
  const r = rec(n)
  ms = Math.trunc(+ms || 0)
  if (ms > 0 && bonus && (r.paidUntil || 0) <= now) {
    // daily reward / invite on a bot without a plan: more free time for the bot, not a Pro plan
    r.trialStart = Math.max(now, (r.trialStart || now - TRIAL_MS) + TRIAL_MS) + ms - TRIAL_MS
  } else if (ms > 0) {
    if (!bonus) delete r.noPro
    r.paidUntil = Math.max(now, r.paidUntil || 0) + ms
    if (!r.trialStart) r.trialStart = now
  } else if (ms < 0) {
    if ((r.paidUntil || 0) > now) {
      r.paidUntil = r.paidUntil + ms
      // paid time used up: do not fall back to a free day
      if (r.paidUntil <= now) r.trialStart = Math.min(r.trialStart || now, now - TRIAL_MS - 1000)
    } else if (r.trialStart) r.trialStart = r.trialStart + ms
  }
  save()
  return planOf(n)   // the plan check (every minute) takes an ended bot offline and tells the owner on WhatsApp
}

/** Ends the plan now (paid time and free day). */
export function expireNow(n) {
  const now = Date.now()
  const r = rec(n)
  if ((r.paidUntil || 0) > now) r.paidUntil = now - 1000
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
  for (const n of users) {
    const r = db.numbers[n]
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
