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
export const TRIAL_MS = (+process.env.TRIAL_HOURS || 24) * 60 * 60 * 1000

// Numbers that never need a key (the owner). Add more with FREE_NUMBERS=9471...,9477...
const FREE = new Set([config.FOUNDER?.number, ...(process.env.FREE_NUMBERS || '').split(',')]
  .map((n) => String(n || '').replace(/[^0-9]/g, '')).filter(Boolean))

let db = { numbers: {}, devices: {}, keys: {} }
try { db = { ...db, ...JSON.parse(fs.readFileSync(FILE, 'utf8')) } } catch {}
const save = () => {
  fs.mkdirSync(path.dirname(path.resolve(FILE)), { recursive: true })
  fs.writeFileSync(FILE + '.tmp', JSON.stringify(db))
  fs.renameSync(FILE + '.tmp', FILE)
}

const rec = (n) => db.numbers[n] || (db.numbers[n] = {})

/** { type: 'free' | 'paid' | 'trial' | 'expired' | 'new', until, active } */
export function planOf(n) {
  const now = Date.now()
  if (FREE.has(n)) return { type: 'free', until: 0, active: true }
  const r = db.numbers[n] || {}
  if ((r.paidUntil || 0) > now) return { type: 'paid', until: r.paidUntil, active: true }
  if (r.trialStart) {
    const end = r.trialStart + TRIAL_MS
    return end > now ? { type: 'trial', until: end, active: true } : { type: 'expired', until: r.paidUntil || end, active: false }
  }
  return { type: 'new', until: 0, active: true }
}

/** Can this number (on this phone) link a bot right now? */
export function canLink(n, device) {
  const p = planOf(n)
  if (p.type !== 'new') return p.active
  // a phone that already used its free day does not get another one with a new number
  return !(device && db.devices[device])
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

export function createKeys(days, count = 1, note = '') {
  days = Math.max(1, Math.min(3650, Math.floor(+days || 30)))
  count = Math.max(1, Math.min(50, Math.floor(+count || 1)))
  const out = []
  for (let i = 0; i < count; i++) {
    let k
    do { k = newKey() } while (db.keys[k])
    db.keys[k] = { days, note: String(note).slice(0, 80), created: Date.now(), usedBy: '', usedAt: 0 }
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

/** Adds the key's days to this number. Returns the new plan, or an error string. */
export function redeem(n, rawKey) {
  const c = cleanKey(rawKey)
  const key = Object.keys(db.keys).find((k) => cleanKey(k) === c)
  if (!key) return { error: 'bad_key', message: 'This bot key is not valid. Check it and try again.' }
  const k = db.keys[key]
  if (k.usedBy) return { error: 'used_key', message: 'This bot key was already used.' }
  addDays(n, k.days, false)
  k.usedBy = n
  k.usedAt = Date.now()
  save()
  return { ok: true, days: k.days, plan: planOf(n) }
}

export function addDays(n, days, store = true) {
  const r = rec(n)
  r.paidUntil = Math.max(Date.now(), r.paidUntil || 0) + Math.floor(+days || 0) * DAY
  if (!r.trialStart) r.trialStart = Date.now()   // a paid number does not get a free day later
  if (store) save()
  return planOf(n)
}

export function keyStats() {
  const all = Object.values(db.keys)
  return { keys: all.length, unused: all.filter((k) => !k.usedBy).length }
}
