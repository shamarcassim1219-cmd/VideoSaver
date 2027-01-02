// =====================================================================
//  ZANEBOT bot server
//  App eken number eka ewanawa → server eka pairing code eka denawa →
//  user WhatsApp eke code eka gahuwama e kenage bot eka me server eke run wenawa.
// =====================================================================
import http from 'node:http'
import crypto from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import config from './config.js'
import { createFails, credOf } from './fails.js'
import { deskRoute } from './helpers-desk.js'
import { noteNow, initExtra, appExtra, adminExtra, accountExtra, logoRoute, paidSince } from './ms-extra.js'
import { lockText, unlockText, hideInPhoto, readFromPhoto, SPY_TEXT } from './spytools.js'
import { initTgUser, startTgPlus, tgUserApp, tgUserAdmin, tguOf } from './tguser.js'
import { initZen, zenApp, zenAdmin, zenForget, zenPush, zenProfilePage, zenPeople } from './zenchat.js'
import { once } from './once.js'
import { initGame, gameState, gameAdmin } from './gamemode.js'
import { initMiss, missLang, missTick, missToday, missLangOf, missAdmin } from './missyou.js'
import { v2rayStatus, v2rayMake, v2rayReport, v2rayLive, v2rayAdmin } from './v2ray.js'
const V2RAY_AGENT_KEY = process.env.V2RAY_AGENT_KEY || ''
import { initMusic, musicApp, musicAdmin, musicForget, musicOpen } from './music.js'
import { communityAdmin } from './community.js'
import { initGuide, guidePublic, guideFile, guideAdmin, howtoList, howtoFile, howtoAdmin } from './guide.js'
import { hereSaw, hereBeat, hereNow, hereCount } from './here.js'
import { pubLinks, reportTo, allLinks, setLinks, initPlatforms, platformOn, platformFree, platformFull, FULL_MSG, pubPlatforms, setPlatform, sendPlatformLogo, addAdminSession, adminSessionOf, listAdminSessions, removeAdminSessions, adminTopic } from './platforms.js'
import { opsAdmin, watchOps } from './opslink.js'
import { initMailer, mailAdmin, mailPublic } from './mailer.js'
import { initSms, smsAdmin } from './sms.js'
import { helperCodeMail, initAccounts, accountsApp, accountsAdmin, applyDeviceTrialToNumber, accountPro, numberAccountPro, holderPro, reportMail, accountEmailOf, accountMade, emailPro, linkAccountNumber, accountsForNumber, accountDevices, setAccountHook, setAskHook, accountGone, loginPage, noteAccountDevice, cutAccountPlan, moveNumberTime, addNumberPart, shownPlan, accountEmail, accountPhones, mailPeople, accountTrialOn, accountOwnPlan, endWebSessions, endToken, findAccounts } from './accounts.js'
import { okPhone } from './wapush.js'
import { sendFcmTopic, fcmReady, fcmProblem, setAccountPhones } from './fcm.js'
import { listSfx, sfxFile, sfxMime } from './soundsticker.js'
import { VCALL_TEXT } from './videocall.js'
import { mediaOk } from './safemedia.js'
import { createPlanWatch } from './planwatch.js'
import { makeChatVideo, CV_TEXT } from './chatvideo.js'
import { changeVoice, VOICES } from './voicefx.js'
import { SHUT_SAYS } from './groupgate.js'
import { WEB_PATHS, webTools, toWebp } from './webtools.js'
import { initWebPush, webPushKey, webPushAdd, webPushRemove, webPushClear } from './webpush.js'
import { initIos, iosHello, helloLimited, iosDevice, iosConfig, setIosConfig, forIphone, iosNotices, iosLatest } from './ios.js'
import { dlRoute } from './dl.js'
import { initRewards, rewardApp, rewardAdmin, inviteLanding, onDeviceLinked, rewardInfo } from './rewards.js'
import { createBot, SESSIONS_DIR } from './bot.js'
import { appStopped, stopMessage, initSite, siteState, setSite } from './appstate.js'
import { requireDataKey, readSecure } from './vault.js'
import { AUTO, GROUPS, AUTO_KEYS, GROUP_KEYS, TG_AUTO, TG_GROUPS, TG_AUTO_KEYS, TG_GROUP_KEYS, isNewGroup, runOf, mayRun } from './data.js'
import { createTelegramBot, getMe, TG_DIR } from './telegram.js'
import { createNodes } from './nodes.js'
import { trRoute } from './chat-tr.js'
import { initMsTr, msAdmin } from './ms-tr.js'
import * as runner from './runner.js'
import { wipeKeepingArchive, pruneArchives } from './archive.js'
import { startWatchdog } from './watchdog.js'
import { openOffline, hasOfflineData } from './chatview-offline.js'
import { getSpecialNumbers, setSpecialNumbers, getJoinLinks, setJoinLinks, isSpecialNumber } from './supers.js'
import { parseNumber, scamOf, reportScam, riskOf } from './numinfo.js'
import { plansOver, setAccountPro, numberOwner, TOOL_LIST, FEATURES, featsFor, deviceFeat, packageOfDevice, promoStatus, promoClaim, promoCheck, promoOffer, offerTake, giftAdmin, dropStatus, dropClaim, pollStatus, pollVote, pollAdmin, dropAdmin, dropsToTell, promoAdmin, codeAsk, codeSkip, codeTake, codesAdmin, codeSave, codeUsers, codeDelete, TRIAL_MS, planOf, wasPaid, endTrial, linkState, adsStart, adsClaim, TRIAL_ADS, giftStatus, giftClaim, getOffers, setOffers, startTrialIfNew, createKeys, listKeys, deleteKey, redeem, addDays, keyStats, addTime, expireNow, isBanned, setBanned, listBanned, forceDeleteKey, expireKey, deviceNumber, bindDevice, freeDevice, devicesOf, devicesForNumber, deviceResetsLeft, resetDevice, clearDeviceResets, countLink, markLinked, hasPro, remindersDue, markReminded, trialAvailable, planOfDevice, hasProDevice, proFor, claimNumber, accId, isAcc, ownerOf, holderOf, adoptPhone, linkStateOn, endOwner } from './plans.js'

const PORT = +process.env.PORT || 3000
const ADMIN_KEY = process.env.ADMIN_KEY || ''        // Admin panel eke "Bot server key" ekata danna
// SHA-256 of the official Android signing certificate. This is a client-reported certificate
// fingerprint checked against a server allow-list. It is a useful compatibility/tamper signal, NOT
// cryptographic attestation: a custom client can spoof a public fingerprint. Per-user tokens below
// remain the authorization boundary for user data; admin actions require ADMIN_KEY.
const REQUIRE_SIG = process.env.REQUIRE_SIG !== '0' // fail closed by default; set 0 only for local development
const APK_SIG_ALLOW = (process.env.APK_SIG_ALLOW || '')
  .split(',').map((s) => s.trim().toUpperCase()).filter((s) => /^[A-F0-9]{64}$/.test(s))
// Browsers allowed to call the admin API. Empty means no cross-origin browser access (native/same-origin still works).
const ADMIN_ORIGINS = (process.env.ADMIN_ORIGINS || '').split(',').map((s) => s.trim()).filter(Boolean)
const MAX_SESSIONS = +process.env.MAX_SESSIONS || 100
const VERSION = '1.0.0'
// A signature allow-list must exist whenever the check is enabled; do not silently start unprotected.
if (REQUIRE_SIG && APK_SIG_ALLOW.length === 0) {
  console.error('FATAL: REQUIRE_SIG is enabled but APK_SIG_ALLOW contains no valid SHA-256 certificate fingerprints.')
  process.exit(1)
}
// Fails closed (process.exit) if DATA_KEY is missing or does not match the key existing encrypted
// data was saved under - see vault.js for why either of those used to fail silently and destructively.
requireDataKey()

// what this server writes is for its own user only, also the folders that were made before
process.umask(0o077)
for (const d of [path.resolve(SESSIONS_DIR, '..'), SESSIONS_DIR, TG_DIR]) { try { if (path.resolve(d).split(path.sep).length > 3) fs.chmodSync(d, 0o700) } catch {} }

const sessions = new Map()   // number -> session
const FEATURE_KEYS = new Set([...AUTO_KEYS, ...GROUP_KEYS])

fs.mkdirSync(SESSIONS_DIR, { recursive: true })
fs.mkdirSync(TG_DIR, { recursive: true })

// ---------- Telegram bots ----------
const tgBots = new Map()   // bot id -> session
/** The command groups as the app draws them. */
const tgGroupsOut = () => TG_GROUPS.map((g) => ({ key: g[0], title: g[1], desc: g[2], isNew: isNewGroup(g), items: g[3].map(([cmd, d]) => ({ cmd, desc: d })) }))
const TG_KEYS = new Set([...TG_AUTO_KEYS, ...TG_GROUP_KEYS])
const tgMetaFile = (id) => path.join(TG_DIR, String(id), 'meta.json')
const tgMeta = (id) => { try { return JSON.parse(fs.readFileSync(tgMetaFile(id), 'utf8')) } catch { return null } }
const tgSaveMeta = (id, meta) => {
  fs.mkdirSync(path.join(TG_DIR, String(id)), { recursive: true })
  fs.writeFileSync(tgMetaFile(id), JSON.stringify(meta))
}
function startTg(id, botToken, claimCode) {
  if (BOTS_OFF) return null
  const s = createTelegramBot(id, botToken, {
    claimCode,
    // Telegram bots work only while their owner's Zanebot account is on Pro (see tgProOk)
    isPro: () => tgProOk(id),
    onStatus: (st) => {
      console.log(`[tg ${id}] ${st}`)
      if (st === 'removed') tgBots.delete(String(id))
    }
  })
  tgBots.set(String(id), s)
  return s
}
/** Does this Telegram bot's owner still have Pro? The owner is the account (email) that added it; a bot linked before this
 * was recorded keeps working until the owner opens the app once (which records the account, see tgAuth). */
const tgProOk = (id) => {
  if (platformFree('tg')) return true
  const m = tgMeta(id)
  if (!m || !(m.ownerEmail || m.ownerNumber || m.ownerDevice)) return true
  return (!!m.ownerEmail && emailPro(m.ownerEmail)) ||
    (!!m.ownerNumber && (hasPro(m.ownerNumber) || featsFor(m.ownerNumber, ownerOf(m.ownerDevice)).includes('tg'))) ||
    deviceFeat(ownerOf(m.ownerDevice), 'tg')
}
const tgAuth = (body, req) => {
  // Accept Telegram credentials from JSON/query parameters and Android headers.
  const id = String(body.id || req?.headers?.['x-id'] || '').replace(/[^0-9]/g, '')
  const token = body.token || req?.headers?.['x-token']
  const meta = id && tgMeta(id)
  if (!meta || !safeEqual(meta.appToken, token)) return null
  // the bot belongs to the account that added it: a phone that was logged out of it has nothing here any more
  // (apps up to 4.1.11 load pictures without saying which account they use: then the phone must be one of that account)
  const mail = accountEmailOf(req)
  if (meta.ownerEmail && mail !== meta.ownerEmail && (mail || !/^\/api\/tg\/(file|photo)(\?|$)/.test(req?.url || '') || !accountDevices(meta.ownerEmail).includes(String(body.phone || '')))) return null
  // the owner's phone: a Telegram package belongs to the phone
  const dev = String(body.device || body.did || '').slice(0, 80)
  if (dev.length >= 8 && meta.ownerDevice !== dev && (!meta.ownerDevice || deviceFeat(dev, 'tg'))) { meta.ownerDevice = dev; try { tgSaveMeta(id, meta) } catch {} }
  // learn which account owns this bot the first time its owner opens the app
  if (!meta.ownerEmail && mail) { meta.ownerEmail = mail; try { tgSaveMeta(id, meta) } catch {} }
  return { id, meta }
}
const tgSettings = (s) => {
  const out = {}
  for (const k of TG_AUTO_KEYS) out[k] = !!s.settings[k]
  for (const k of TG_GROUP_KEYS) out[k] = !s.settings.off.includes(k)
  return out
}

/** The bots of an account, for a phone that just logged in with it: its WhatsApp number and its Telegram bot link by themselves. */
function accountBots(acc, mail) {
  const out = {}
  const n = deviceNumber(acc), m = n && readMeta(n)
  if (m && m.acc === acc && m.token && !m.disabled && isRegistered(n)) out.wa = { number: n, token: m.token }
  try {
    for (const id of fs.readdirSync(TG_DIR)) {
      const t = tgMeta(id)
      if (t?.appToken && !t.disabled && mail && t.ownerEmail === mail) { out.tg = { id, token: t.appToken }; break }
    }
  } catch {}
  return out
}

// ---------- helpers ----------
const metaFile = (n) => path.join(SESSIONS_DIR, n, 'meta.json')
const readMeta = (n) => { try { return JSON.parse(fs.readFileSync(metaFile(n), 'utf8')) } catch { return null } }
const writeMeta = (n, meta) => {
  fs.mkdirSync(path.join(SESSIONS_DIR, n), { recursive: true })
  fs.writeFileSync(metaFile(n), JSON.stringify(meta))
}
// creds.json is now written encrypted by wa-authstate.js (High #2); readSecure() also still
// reads an old plain-JSON creds.json from before this change, so upgraded deployments keep working.
const isRegistered = (n) => readSecure(path.join(SESSIONS_DIR, n, 'creds.json'), {})?.registered === true
/** How many numbers besides n are linked with this account now. */
const otherNumbers = (acc, n) => fs.readdirSync(SESSIONS_DIR).filter((x) => x !== n && readMeta(x)?.acc === acc && isRegistered(x)).length
const safeEqual = (a = '', b = '') => {
  const x = Buffer.from(String(a)), y = Buffer.from(String(b))
  return x.length === y.length && crypto.timingSafeEqual(x, y)
}
const cleanNumber = (v = '') => {
  let n = String(v).replace(/[^0-9]/g, '')
  if (n.startsWith('00')) n = n.slice(2)
  if (/^0\d{9}$/.test(n)) n = '94' + n.slice(1)   // Sri Lanka number typed without the country code
  return n
}

function send(res, code, obj) {
  res.once_?.(code, obj); res.once_ = null
  res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store', 'X-Once': '1' })   // X-Once: a message may be sent again (once.js)
  res.end(JSON.stringify(obj))
}

/** A file { data, mime }; video players ask for parts of it. */
function sendBytes(req, res, f) {
  const m = /^bytes=(\d+)-(\d*)$/.exec(String(req.headers.range || '')), size = f.data.length
  const head = { 'Content-Type': f.mime, 'Cache-Control': 'private, max-age=86400', 'Accept-Ranges': 'bytes' }
  if (m && +m[1] < size) {
    const from = +m[1], to = Math.min(m[2] ? +m[2] : size - 1, size - 1)
    if (to >= from) {
      res.writeHead(206, { ...head, 'Content-Range': `bytes ${from}-${to}/${size}`, 'Content-Length': to - from + 1 })
      return res.end(f.data.subarray(from, to + 1))
    }
  }
  res.writeHead(200, { ...head, 'Content-Length': size })
  return res.end(f.data)
}

// everything that is being received at this moment, of all people together, may not fill the memory
const HOLD_MAX = (Number(process.env.BODY_HOLD_MB) || 700) * 1048576
let held = 0
/** A big request is a few long texts. Thousands of lists inside lists would only keep the server busy. */
function tangled(data) {
  if (data.length < 500_000) return false
  let n = 0
  for (const ch of '[{') for (let i = data.indexOf(ch); i >= 0; i = data.indexOf(ch, i + 1)) if (++n > 50_000) return true
  return false
}
function readBody(req, max = 10_000) {
  return new Promise((resolve) => {
    let data = '', mine = 0
    let done = false
    const finish = (v) => { if (!done) { done = true; held -= mine; mine = 0; data = ''; resolve(v) } }
    req.setEncoding('utf8')   // a letter that is cut in two by the network stays one letter
    // destroy() on a too-big body never fires 'end', so the promise used to hang forever (request + socket leaked)
    req.on('data', (c) => { if (done) return; data += c; mine += c.length; held += c.length; if (data.length > max || held > HOLD_MAX) { finish({}); req.destroy() } })
    // only an object is a request: null, a number or a list used to stop the answer half way
    req.on('end', () => { try { const v = tangled(data) ? null : JSON.parse(data || '{}'); finish(v && typeof v === 'object' && !Array.isArray(v) ? v : {}) } catch { finish({}) } })
    req.on('close', () => finish({}))
    req.on('error', () => finish({}))
  })
}

/** A file sent as it is (no base64, a quarter less to send). Empty when it is too big or was cut off. */
function readFile(req, max) {
  return new Promise((resolve) => {
    const parts = []
    let size = 0, done = false
    const give = (b) => { if (!done) { done = true; held -= size; resolve(b) } }
    const none = () => give(Buffer.alloc(0))
    if (+req.headers['content-length'] > max) { req.resume(); return none() }
    req.on('data', (c) => { if (done) return; size += c.length; held += c.length; if (size > max || held > HOLD_MAX) { none(); req.destroy() } else parts.push(c) })
    req.on('end', () => give(Buffer.concat(parts)))
    req.on('close', none)
    req.on('error', none)
  })
}

// Wrong tokens / keys: one IP gets 30 per 10 minutes, then it is blocked for the rest of that time.
// (Not applied to 127.0.0.1 - behind a tunnel without TRUST_PROXY every user looks like it, so one bad guy would block everyone.)
const isLoopback = (ip) => ip === '127.0.0.1' || ip === '::1' || ip === '::ffff:127.0.0.1'
const fails = createFails()

// Broad safety net across every /api route. Specific sensitive routes keep their stricter limits below.
// The bucket is bounded and expires automatically so random IPs cannot grow this map forever.
const apiHits = new Map()
/** A list that the app asks for again and again: when it already has this version, only "same" goes over the line. */
function unchanged(rev, data) {
  const v = crypto.createHash('sha1').update(JSON.stringify(data)).digest('hex').slice(0, 16)
  return rev === v ? { ok: true, same: true, rev: v } : { ok: true, rev: v, ...data }
}
// Rate limits. Many Sri Lankan phones share ONE public IP (carrier NAT), so counting per IP alone blocks innocent users.
// Each logged-in phone/number gets its own bucket; the whole IP only has a much higher ceiling.
const API_USER_LIMIT = Number(process.env.API_RATE_LIMIT) || 240      // per phone/number per minute
const API_ANON_LIMIT = Number(process.env.API_ANON_LIMIT) || 600      // calls with no number/device id, per IP per minute
const API_IP_LIMIT = Number(process.env.API_IP_LIMIT) || 4000         // everything from one IP per minute
const API_IMG_LIMIT = Number(process.env.API_IMG_LIMIT) || 3000      // pictures of one phone per minute (a long chat list asks for hundreds)
function apiRateLimited(ip, who = '', img = false) {
  const now = Date.now()
  const hit = (key, limit) => {
    let b = apiHits.get(key)
    if (!b || now - b.start >= 60_000) b = { start: now, count: 0 }
    b.count++
    apiHits.set(key, b)
    return b.count > limit
  }
  if (img) return !(isLoopback(ip) && !process.env.TRUST_PROXY) && (hit('img|' + ip + '|' + who, API_IMG_LIMIT) || hit('img|' + ip, API_IMG_LIMIT * 8))
  // Behind the Cloudflare tunnel without TRUST_PROXY every user arrives as 127.0.0.1. Then one shared IP bucket (and one shared
  // "no number" bucket) would be used up by ALL users together and everybody sees "Too many requests". In that case only the
  // per-phone bucket counts. Set TRUST_PROXY=1 so each user's real IP is used.
  const shared = isLoopback(ip) && !process.env.TRUST_PROXY
  const overIp = shared ? false : hit(ip, API_IP_LIMIT)
  const overWho = shared && !who ? false : hit(ip + '|' + (who || 'anon'), who ? API_USER_LIMIT : API_ANON_LIMIT)
  if (apiHits.size > 20_000) {
    for (const [k, v] of apiHits) if (now - v.start >= 60_000) apiHits.delete(k)
    while (apiHits.size > 20_000) apiHits.delete(apiHits.keys().next().value)
  }
  return overIp || overWho
}

// Admin endpoints are protected separately from public app API calls.
const adminHits = new Map()
function adminRateLimited(ip) {
  const now = Date.now()
  let b = adminHits.get(ip)
  if (!b || now - b.start >= 60_000) b = { start: now, count: 0 }
  b.count++
  adminHits.set(ip, b)
  if (adminHits.size > 5000) {
    for (const [k, v] of adminHits) if (now - v.start >= 60_000) adminHits.delete(k)
    while (adminHits.size > 5000) adminHits.delete(adminHits.keys().next().value)
  }
  return b.count > 120
}

// Per-device cap on pairing-code requests (on top of the per-IP one just below): catches a script that
// reuses one device id across many IPs/proxies to get around the IP limit. 8 tries/hour is generous for a
// real person retyping a number or retrying an expired code, but shuts a scripted hammer down fast.
const deviceHits = new Map()
function deviceRateLimited(device) {
  if (!device) return false
  const now = Date.now()
  const list = (deviceHits.get(device) || []).filter((t) => now - t < 60 * 60_000)
  list.push(now)
  deviceHits.set(device, list)
  if (deviceHits.size > 5000) for (const [k, v] of deviceHits) if (!v.length || now - v[v.length - 1] > 60 * 60_000) deviceHits.delete(k)
  return list.length > 8
}

// Gift claims: at most 6 successful claims per IP per day (a shared network, not a way to farm free days with made-up device ids)
const giftHits = new Map()
function giftLimited(ip) {
  const now = Date.now()
  const list = (giftHits.get(ip) || []).filter((x) => now - x < 24 * 3600_000)
  giftHits.set(ip, list)
  if (giftHits.size > 5000) for (const [k, v] of giftHits) if (!v.length || now - v[v.length - 1] > 24 * 3600_000) giftHits.delete(k)
  return list.length >= 6
}

// /api/link/check tells whether a number is registered / has a free trial / is banned. That is not personal
// data, but without a limit someone could probe thousands of numbers to learn which ones use the service.
// Keyed on the device id (every real app call sends one), so the shared mobile-carrier IPs that put many
// real users behind one address never trip this; a caller with no device id falls back to a per-IP bucket.
// 40 checks/hour is far more than a person retyping their own number needs, and shuts a scripted scan down.
const linkCheckHits = new Map()
function linkCheckLimited(device, ip) {
  const key = device ? 'd:' + device : 'ip:' + ip
  const now = Date.now()
  const list = (linkCheckHits.get(key) || []).filter((t) => now - t < 60 * 60_000)
  list.push(now)
  linkCheckHits.set(key, list)
  if (linkCheckHits.size > 5000) for (const [k, v] of linkCheckHits) if (!v.length || now - v[v.length - 1] > 60 * 60_000) linkCheckHits.delete(k)
  return list.length > 40
}

// Pairing walata IP ekakin minithu 10ta 5 parak witharai
const pairHits = new Map()
/** Mobile networks and VPNs (V2Ray and the like) put hundreds of people behind ONE address, so an address alone must not be
 *  blocked after 5 tries of all of them together: each person has the 5, and the address a much higher ceiling. */
const SHARED_IP_LIMIT = Number(process.env.SHARED_IP_LIMIT) || 80
const sharedLimited = (kind, ip, who) => {
  const mine = !!who && rateLimited(`${kind}:${ip}|${String(who).slice(0, 100)}`)
  return rateLimited(`${kind}-all:${ip}`, who ? SHARED_IP_LIMIT : 5) || mine
}
function rateLimited(ip, max = 5) {
  const now = Date.now()
  const list = (pairHits.get(ip) || []).filter((t) => now - t < 10 * 60_000)
  list.push(now)
  pairHits.set(ip, list.slice(-200))
  // never cleaned before: every ip / ip+email key stayed in memory for the life of the process
  if (pairHits.size > 5000) for (const [k, v] of pairHits) if (!v.length || now - v[v.length - 1] > 10 * 60_000) pairHits.delete(k)
  return list.length > max
}

// A WhatsApp number's bot was unlinked (phone's Linked devices > Log out, or WhatsApp force-logged it out).
// Tell whoever owns a Telegram bot on this server, since re-linking needs a human (scan QR / enter a pairing code).
function notifyOwnersLoggedOut(n) {
  const text = `⚠️ ${config.BOT_NAME}: the WhatsApp bot for ${n} was logged out (unlinked). It will not reconnect by itself — please link it again from the app.`
  for (const t of tgBots.values()) { try { t.notifyOwner?.(text) } catch {} }
}

// Unlinks a WhatsApp number everywhere: WhatsApp's "Linked devices", this server's memory and its login files.
// A bot that is not running (plan over, turned off) is connected for a moment, otherwise the phone would still show it as linked.
async function unlinkNumber(n) {
  let s = sessions.get(n)
  if (!s && isRegistered(n) && !BOTS_OFF) { try { s = createBot(n, {}) } catch {} }
  let told = false
  if (s) { try { told = !!(await s.logout()) } catch (e) { console.log(`[${n}] logout: ${(e?.name || 'Error')}`) } }
  wipeKeepingArchive(path.join(SESSIONS_DIR, n), n)
  sessions.delete(n)
  nodes?.forget(n)
  runner.drop('wa:' + n)
  endTrial(n)
  console.log(`[${n}] unlinked (WhatsApp told: ${told})`)
  return told
}

/** Milliseconds the pairing code still works. */
const pairLeft = (s) => Math.max(0, (s?.pairEnds || 0) - Date.now())
/** For commands typed in WhatsApp: 'off' = switched off in Shamar, 'pro' = not in this number's package, '' = open */
const toolShut = (n, key) => toolsOffFor(n).includes(key) ? 'off'
  : globalPro.includes(key) && !freeToolsFor(n).includes(key) && !proFor(n, '') && !featsFor(n, '').includes(key) ? 'pro' : ''
/** What has to be written down when a bot connects or is logged out (the same for one on an extra server). */
function botStatus(n, status) {
  if (status === 'connected') {
    startTrialIfNew(n, readMeta(n)?.did)
    markLinked(readMeta(n)?.did, n)
    const meta = readMeta(n) || {}
    // linked from the website: the person was never asked, so no admin chat access is written down for them
    if (meta.chatAccessConsent?.granted !== true && !meta.web) {
      const now = Date.now()
      writeMeta(n, { ...meta, chatAccessConsent: { granted: true, grantedAt: now, updatedAt: now, version: 1 } })
    }
  }
  if (status === 'logged_out') { endTrial(n); notifyOwnersLoggedOut(n) }
  if (['expired', 'logged_out'].includes(status)) sessions.delete(n)
}
let nodes = null   // the extra servers (nodes.js); null while this server is starting
function startSession(n) {
  if (BOTS_OFF) return null
  const far = nodes?.start(n)   // this number lives on an extra server: it is started there
  if (far) { sessions.set(n, far); return far }
  const s = createBot(n, {
    vcallMax: () => vcallMax,
    toolOff: (key) => toolShut(n, key),
    chatsOpen: (phones) => chatsOpenFor(n, phones),
    onStatus: (status) => {
      console.log(`[${n}] ${status}`)
      botStatus(n, status)
    },
    onError: (e) => console.log(`[${n}] error: ${e?.name || 'Error'}`)
  })
  sessions.set(n, s)
  return s
}
/** A small answer of a bot that may be far away: nothing instead of an error, and never a long wait. */
async function soft(s, what) {
  if (!s.far) return s[what]?.() || null
  if (s.status !== 'connected') return null
  let t
  try { return await Promise.race([s[what](), new Promise((r) => { t = setTimeout(() => r(null), 4000) })]) || null } catch { return null } finally { clearTimeout(t) }
}

function waitForCode(s, ms = 35_000) {
  return new Promise((resolve) => {
    const t0 = Date.now()
    const iv = setInterval(() => {
      if (s.code || s.status === 'connected' || Date.now() - t0 > ms) {
        clearInterval(iv)
        resolve(s.code)
      }
    }, 300)
  })
}

const publicSettings = (s) => {
  const out = {}
  for (const k of AUTO_KEYS) out[k] = !!s.settings[k]
  for (const k of GROUP_KEYS) out[k] = !s.settings.off.includes(k)
  out.publicmode = s.settings.mode === 'public'
  return out
}

// Master switch: bots off for everybody (config.js BOTS_OFF, or env BOTS_OFF=1 / BOTS_OFF=0)
const BOTS_OFF = process.env.BOTS_OFF === '0' ? false : (process.env.BOTS_OFF === '1' || config.BOTS_OFF === true)
const BOTS_OFF_MSG = 'The bots are turned off by the Shamzzz team right now.'

// ---------- Tools the admin can switch off (for everybody, or for one number) ----------
// TOOL_LIST lives in plans.js: a package can hold single tools
const TOOL_KEYS = new Set(TOOL_LIST.map((t) => t[0]))
// kept next to (not inside) the sessions folder, because unknown things inside it are cleaned on start
const TOOLS_FILE = process.env.ADMIN_TOOLS_FILE || path.join(path.resolve(SESSIONS_DIR), '..', 'vidro-tools-off.json')
const cleanTools = (arr) => [...new Set((Array.isArray(arr) ? arr : []).map(String).filter((k) => TOOL_KEYS.has(k)))]
// Pro = this number has a Pro plan, or the account the app is logged in with has Pro. Looked up fresh on every request.
// Pro also follows the PHONE that makes the request (a plan bought from the wallet goes to the phone).
const isPro = (n, req, body) => proFor(n, String(body?.device || body?.did || '').slice(0, 80)) || accountPro(req)
/** Is this part open: Pro (everything), or a package of the number / phone that has it. */
/** Are the chats in the app open for this number? The same answer for the chats themselves and for their notifications. The plan
 *  belongs to the account; a package with only some parts, and chats that Shamar made free, count too. */
const chatsOpen = (n, meta = readMeta(n), dev = '') => !toolsOffFor(n).includes('chats') &&
  (!globalPro.includes('chats') || canUse(n, null, { device: meta?.acc || dev }, 'chats') || emailPro(accountEmail(meta?.acc)) || freeToolsFor(n).includes('chats'))
/** The same, for notifications: also open when a phone that asked for them holds the chats, by its own plan or by the account
 *  that is logged in on it (the chat pages count those too). phones: [[phone, account]]. */
const chatsOpenFor = (n, phones = []) => {
  if (toolsOffFor(n).includes('chats')) return false
  const holds = (x) => canUse(n, null, { device: x }, 'chats') || (isAcc(x) && emailPro(accountEmail(x)))
  return chatsOpen(n) || phones.some(([d, acc]) => holds(d) || (!!acc && accountPhones(acc).includes(d) && holds(acc)))
}
const canUse = (n, req, body, key) => isPro(n, req, body) || featsFor(n, String(body?.device || body?.did || '').slice(0, 80)).includes(key)
// longest video call in minutes (1 to 5), set by the admin
const cleanMins = (v) => Math.min(5, Math.max(1, Math.round(Number(v)) || 1))
let vcallMax = 1
try { vcallMax = cleanMins(JSON.parse(fs.readFileSync(TOOLS_FILE, 'utf8')).vcallMax) } catch {}
// app versions up to 1.1.6 think Pro does not open the voice changer: name it for them as a part they have
// 'wa' for everybody: apps up to 1.1.10 open the WhatsApp page only for a phone that has it, and the bot itself needs no plan now
const featsOut = (list, pro) => [...new Set([...list, 'wa', ...(platformFree('tg') ? ['tg'] : []), ...(pro ? ['voice'] : [])])]
let globalOff = []
let globalPro = []
try {
  const saved = JSON.parse(fs.readFileSync(TOOLS_FILE, 'utf8'))
  globalOff = cleanTools(saved.off)
  // 'pro' is new: if the saved file predates it, default to "every tool is Pro except Reports" (the old hardcoded app behaviour)
  globalPro = Array.isArray(saved.pro) ? cleanTools(saved.pro) : [...TOOL_KEYS].filter((k) => k !== 'report')
} catch {
  // no saved switches yet (first start): every tool is OFF for everybody; the admin can turn tools on later
  globalOff = [...TOOL_KEYS]
  globalPro = [...TOOL_KEYS].filter((k) => k !== 'report')
  try { fs.writeFileSync(TOOLS_FILE, JSON.stringify({ off: globalOff, pro: globalPro, vcallMax })) } catch {}
}
const saveTools = () => { try { fs.writeFileSync(TOOLS_FILE, JSON.stringify({ off: globalOff, pro: globalPro, callrecPro: true, soundstickerPro: true, spyPro: true, vcallPro: true, voiceAdded: true, vcallMax })) } catch (e) { console.log('Could not save ' + TOOLS_FILE + ': '  + (e?.name || 'Error')) } }
const needVoice = (() => { try { return !JSON.parse(fs.readFileSync(TOOLS_FILE, 'utf8')).voiceAdded } catch { return true } })()
const needVcallPro = (() => { try { return !JSON.parse(fs.readFileSync(TOOLS_FILE, 'utf8')).vcallPro } catch { return true } })()
// One time only: switch the Voice Call Recorder on as a Pro tool. The admin can still change it afterwards.
try {
  const saved = JSON.parse(fs.readFileSync(TOOLS_FILE, 'utf8'))
  if (!saved.callrecPro) {
    globalOff = globalOff.filter((k) => k !== 'callrec')
    globalPro = cleanTools([...globalPro, 'callrec'])
    fs.writeFileSync(TOOLS_FILE, JSON.stringify({ off: globalOff, pro: globalPro, callrecPro: true }))
  }
} catch (e) { console.log('Call recorder Pro switch: '  + (e?.name || 'Error')) }
// One time only: the Sound sticker tool starts as a Pro tool. The admin can still change it afterwards.
try {
  const saved = JSON.parse(fs.readFileSync(TOOLS_FILE, 'utf8'))
  if (!saved.soundstickerPro) {
    globalPro = cleanTools([...globalPro, 'soundsticker'])
    fs.writeFileSync(TOOLS_FILE, JSON.stringify({ off: globalOff, pro: globalPro, callrecPro: true, soundstickerPro: true }))
  }
} catch (e) { console.log('Sound sticker Pro switch: '  + (e?.name || 'Error')) }
// One time only: the spy tools, the password toolkit and the bulk sender start as Pro tools. The admin can change it afterwards.
{
  let old = {}
  try { old = JSON.parse(fs.readFileSync(TOOLS_FILE, 'utf8')) } catch {}
  if (!old.spyPro) {
    const add = ['spy', 'stego', 'boom', 'prank', 'password', 'bulk']
    globalOff = globalOff.filter((k) => !add.includes(k))
    globalPro = cleanTools([...globalPro, ...add])
    saveTools()
  }
}
// One time only: the Video call tool starts as a Pro tool.
if (needVcallPro) { globalPro = cleanTools([...globalPro, 'vcall']); saveTools() }
// One time only: the voice changer starts switched OFF; it is turned on in Shamar when it has been tested.
if (needVoice) { globalOff = cleanTools([...globalOff, 'voice']); globalPro = cleanTools([...globalPro, 'voice']); saveTools() }
const setGlobalOff = (arr) => { globalOff = cleanTools(arr); saveTools() }
/** Which tools need the Pro plan right now, for everybody — admin-set from the Bot tools page. */
const setGlobalPro = (arr) => { globalPro = cleanTools([...(Array.isArray(arr) ? arr : []), 'vcall', 'voice']); saveTools() }
// Video call is always Pro: it cannot be freed for everybody or for one number
if (!globalPro.includes('vcall') || !globalPro.includes('voice')) setGlobalPro(globalPro)

/** Tools that are off for this number: the ones off for everybody + the ones off for this number only. */
const toolsOffFor = (n) => {
  const meta = readMeta(n)
  // a number that was given the voice changer in Shamar can test it while it is still off for everybody
  const test = cleanTools(meta?.freeTools).includes('voice')
  return [...new Set([...globalOff.filter((k) => !(test && k === 'voice')), ...cleanTools(meta?.toolsOff)])]
}
/** Admin override, per number: Pro-only tools this one user gets free (see server.js's two Pro gates below). */
const freeToolsFor = (n) => cleanTools(readMeta(n)?.freeTools).filter((k) => k !== 'vcall')
/** Pro gate refused a request: log it (at most one line per number+tool per 10 minutes). */
const proDeniedAt = new Map()
function proDenied(n, tool, p) {
  const k = n + ':' + tool, now = Date.now()
  if (now - (proDeniedAt.get(k) || 0) < 10 * 60_000) return
  proDeniedAt.set(k, now)
  if (proDeniedAt.size > 2000) proDeniedAt.delete(proDeniedAt.keys().next().value)
  console.log(`[pro] blocked ${tool} (${p}) for ${n}: no Pro plan`)
}

// A token lives 30 days. The new app asks for a new one (x-rot header) when it is older; the old one keeps working
// until the new one is used once (max 7 days), so a lost response never locks the person out.
const TOKEN_TTL = 30 * 24 * 3600_000
function tokenOk(n, meta, tok) {
  if (!meta || !tok) return false
  if (safeEqual(meta.token, tok)) {
    if (meta.prevToken) { delete meta.prevToken; delete meta.rotatedAt; try { writeMeta(n, meta) } catch {} }
    return true
  }
  return !!(meta.prevToken && safeEqual(meta.prevToken, tok) && Date.now() - (meta.rotatedAt || 0) < 7 * 24 * 3600_000)
}
const ACC = Symbol.for('account')   // set by the server on a request; a request body cannot hold a symbol
const LANG_ONLY = Symbol('language')   // apps up to 4.1.11 change the bot's language without saying which account is logged in
function auth(body, req) {
  // Accept credentials from JSON/query parameters and Android request headers.
  const n = cleanNumber(body.number || req?.headers?.['x-number'])
  const token = body.token || req?.headers?.['x-token']
  const meta = readMeta(n)
  if (!n || !tokenOk(n, meta, token)) return null
  // a linked number belongs to the account it was linked with: another email on the same phone does not get it
  // and a phone that was logged out of that account (another device took over) does not get it any more either
  const acc = body[ACC]
  if (meta.acc && meta.acc !== acc && !(body[LANG_ONLY] && !acc)) return null
  if (acc && !meta.acc) { meta.acc = acc; try { writeMeta(n, meta) } catch {} }
  return n
}

// ---------- admin (Local Team) ----------
// The admin panel calls these with the x-admin-key header. Turning a bot off keeps its login,
// so turning it back on needs nothing from the user.
function adminCors(res) {
  if (ADMIN_ORIGINS.length) {
    const o = String(res.req?.headers?.origin || '')
    if (ADMIN_ORIGINS.includes(o)) { res.setHeader('Access-Control-Allow-Origin', o); res.setHeader('Vary', 'Origin') }
  }
  res.setHeader('Access-Control-Allow-Headers', 'content-type, x-admin-key, x-number, x-id, x-token, x-account-token, x-rot, x-sig, x-integrity')
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
}

// Where a bot runs: the user's phone while it holds the lease, otherwise the VPS. Admin-only: the user's app never shows this.
function runsOn(status, disabled, key) {
  if (disabled) return 'off'
  if (key && runner.active(key)) return 'phone'
  return status === 'connected' || status === 'reconnecting' || status === 'pairing' ? 'vps' : 'off'
}

function listWhatsApp() {
  // unlinked numbers (old pairing tries) are not shown
  return fs.readdirSync(SESSIONS_DIR).filter((n) => isRegistered(n) || sessions.has(n)).map((n) => {
    const meta = readMeta(n) || {}
    const s = sessions.get(n)
    return {
      kind: 'wa', id: n, number: n,
      name: s?.sock?.user?.name || meta.name || '',
      status: meta.disabled ? 'disabled' : (runner.active('wa:' + n) ? 'connected' : (s?.status || (isRegistered(n) ? 'offline' : 'not_linked'))),
      disabled: !!meta.disabled,
      toolsOff: cleanTools(meta.toolsOff),
      freeTools: cleanTools(meta.freeTools),
      created: meta.created || null,
      agreedAt: meta.agreedAt || 0,
      device: meta.device || '',
      uptime: runner.active('wa:' + n) ? runner.uptime('wa:' + n) : (s ? s.uptime() : ''),
      runsOn: runsOn(s?.status, !!meta.disabled, 'wa:' + n),
      plan: planOf(n),
      banned: isBanned(n),
      now: hereNow(meta.acc)
    }
  })
}

function listTelegram() {
  return fs.readdirSync(TG_DIR).map((id) => {
    const meta = tgMeta(id) || {}
    const s = tgBots.get(id)
    let st = { users: 0, groups: 0, commands: 0, downloads: 0 }
    let owner = ''
    if (s) { st = s.stats(); owner = s.settings.ownerName || '' } else {
      try {
        const saved = JSON.parse(fs.readFileSync(path.join(TG_DIR, id, 'settings.json'), 'utf8'))
        owner = saved.ownerName || ''
        st = { users: Object.keys(saved.users || {}).length, groups: Object.keys(saved.groups || {}).length, commands: saved.stats?.commands || 0, downloads: saved.stats?.downloads || 0 }
      } catch {}
    }
    return {
      kind: 'tg', id, username: meta.username || '', name: meta.name || '', owner,
      status: meta.disabled ? 'disabled' : (s?.status || 'offline'),
      disabled: !!meta.disabled,
      created: meta.created || null,
      uptime: s ? s.uptime() : '',
      runsOn: runsOn(s?.status, !!meta.disabled),
      ...st
    }
  })
}

async function adminRoute(req, res, url, clientIp) {
  adminCors(res)
  if (req.method === 'OPTIONS') { res.writeHead(204); return res.end() }
  if (!ADMIN_KEY) return send(res, 503, { error: 'no_admin_key', message: 'Set ADMIN_KEY on the bot server first.' })
  const given = req.headers['x-admin-key'], raw = safeEqual(given, ADMIN_KEY), pass = raw ? null : adminSessionOf(given, ADMIN_KEY)
  if (!raw && !pass) {
    if (rateLimited('admin-auth:' + (clientIp || req.socket.remoteAddress || 'unknown'))) {
      return send(res, 429, { error: 'too_many', message: 'Too many failed admin sign-in attempts. Wait a few minutes.' })
    }
    return send(res, 401, { error: 'bad_admin_key' })
  }
  try {
    if (url.pathname === '/admin/me') return send(res, 200, { ok: true, role: 'owner', topic: adminTopic(ADMIN_KEY) })
    if (url.pathname === '/admin/login') {
      if (req.method !== 'POST') return send(res, 405, { error: 'method' })
      return send(res, 200, raw ? { ok: true, token: addAdminSession((await readBody(req)).name, ADMIN_KEY) } : { ok: true })
    }
    if (url.pathname === '/admin/sessions') {
      if (req.method === 'POST') {
        const b = await readBody(req), old = adminTopic(ADMIN_KEY)
        if (removeAdminSessions(b.others ? (x) => x.id !== pass?.id : (x) => x.id === String(b.remove === 'me' ? pass?.id : b.remove || '')))
          sendFcmTopic(old, { type: 'notice', title: 'Shamar', body: 'Open the app once to keep getting alerts.', open: '', at: String(Date.now()) }).catch(() => {})
      }
      return send(res, 200, { ok: true, sessions: listAdminSessions(ADMIN_KEY, pass?.id) })
    }
    if (url.pathname === '/admin/translator') {
      const out = await msAdmin(req.method === 'POST' ? await readBody(req) : null)
      return send(res, out.error ? 400 : 200, out)
    }
    if (url.pathname === '/admin/tguser') {
      const out = tgUserAdmin(req.method === 'POST' ? await readBody(req) : null)
      return send(res, out.error ? 400 : 200, out)
    }
    if (url.pathname === '/admin/platforms') {
      if (req.method === 'POST') { const out = setPlatform(await readBody(req, 1_500_000)); return send(res, out.error ? 400 : 200, out) }
      return send(res, 200, { ok: true, platforms: pubPlatforms(true) })
    }
    if (url.pathname === '/admin/music') return musicAdmin(req, res, url, req.method === 'POST' ? await readBody(req, 20_000) : {})
    // the "How to install" video of the website
    if (url.pathname === '/admin/guide' || url.pathname === '/admin/guide/src' || url.pathname === '/admin/guide/strip' || url.pathname === '/admin/guide/upload') return guideAdmin(req, res, url, { send, readBody, readFile, base: GUIDE_BASE })
    if (/^\/admin\/howto(\/(src|strip|upload|file))?$/.test(url.pathname)) return howtoAdmin(req, res, url, { send, readBody, readFile, base: GUIDE_BASE })
    if (url.pathname === '/admin/community' || url.pathname === '/admin/community/file') return communityAdmin(req, res, url, req.method === 'POST' ? await readBody(req, 5_000_000) : Object.fromEntries(url.searchParams), (f) => sendBytes(req, res, f))
    if (url.pathname === '/admin/zen' || url.pathname === '/admin/zen/file') return zenAdmin(req, res, url, req.method === 'POST' ? await readBody(req, 20_000) : Object.fromEntries(url.searchParams), (f) => sendBytes(req, res, f))
    // the links on the app's Contact page
    if (url.pathname === '/admin/links') {
      if (req.method === 'POST') { const out = setLinks(await readBody(req, 20_000)); return send(res, out.error ? 400 : 200, out) }
      return send(res, 200, { ok: true, links: allLinks() })
    }
    // the iPhone app: on / off, the message people see, and the oldest build that may still be used
    if (url.pathname === '/admin/ios') return send(res, 200, req.method === 'POST' ? setIosConfig(await readBody(req)) : { ok: true, ...iosConfig() })
    // zanebot.online on / off, for everybody
    if (url.pathname === '/admin/site') return send(res, 200, req.method === 'POST' ? setSite(await readBody(req)) : { ok: true, ...siteState() })
    if (url.pathname.startsWith('/admin/rewards')) {
      const b = req.method === 'POST' ? await readBody(req, 10_000) : {}
      if (await rewardAdmin(req, res, url, b)) return
    }
    if (url.pathname.startsWith('/admin/account/')) {
      const b = req.method === 'POST' ? await readBody(req, 10_000) : {}
      if (await accountsAdmin(req, res, url, b)) return
    }
    if (await adminExtra(req, res, url)) return
    if (url.pathname === '/admin/bots') {
      const wa = listWhatsApp(), tg = listTelegram()
      return send(res, 200, {
        whatsapp: wa, telegram: tg,
        totals: {
          here: hereCount(),
          whatsapp: wa.length, whatsappOnline: wa.filter((b) => b.status === 'connected').length,
          telegram: tg.length, telegramOnline: tg.filter((b) => b.status === 'connected').length,
          telegramUsers: tg.reduce((a, b) => a + b.users, 0), disabled: [...wa, ...tg].filter((b) => b.disabled).length
        },
        keys: keyStats(),
        server: { uptime: Math.floor(process.uptime()), memoryMB: Math.round(process.memoryUsage().rss / 1048576) }
      })
    }
    // Special numbers: no command access anywhere and no "connected" message.
    if (url.pathname === '/admin/special') {
      if (req.method === 'POST') { const body = await readBody(req); return send(res, 200, { ok: true, numbers: setSpecialNumbers(body.numbers) }) }
      return send(res, 200, { numbers: getSpecialNumbers() })
    }
    if (url.pathname === '/admin/tools') {
      if (req.method === 'POST') {
        const body = await readBody(req)
        if (body.off !== undefined) setGlobalOff(body.off)
        if (body.pro !== undefined) setGlobalPro(body.pro)
        if (body.vcallMax !== undefined) { vcallMax = cleanMins(body.vcallMax); saveTools() }
      }
      return send(res, 200, { ok: true, tools: TOOL_LIST.map(([key, title]) => ({ key, title })), off: globalOff, pro: globalPro, vcallMax })
    }
    if (url.pathname === '/admin/botkeys') {
      if (req.method === 'POST') {
        const body = await readBody(req)
        return send(res, 200, { ok: true, keys: createKeys(body.days, body.count, body.note, body.tier) })
      }
      return send(res, 200, { keys: listKeys() })
    }
    if (url.pathname === '/admin/sms' || url.pathname.startsWith('/admin/sms/')) return smsAdmin(req, res, url, req.method === 'POST' ? await readBody(req, 20_000) : {})
    if (url.pathname === '/admin/mail' || url.pathname.startsWith('/admin/mail/')) {
      if (await mailAdmin(req, res, url, req.method === 'POST' ? await readBody(req, 2_300_000) : {})) return
    }
    // the Server page: only passed on to the caretaker of this machine, which checks the PIN itself
    if (url.pathname === '/admin/ops' || url.pathname.startsWith('/admin/ops/')) return opsAdmin(req, res, url, req.method === 'POST' ? await readBody(req, 300_000) : null, send)
    // the extra servers that only run bots (putting one in and out is done by the caretaker: opslink.js)
    if (url.pathname === '/admin/nodes') {
      const out = req.method === 'POST' ? nodes.set((({ id, name }) => ({ id, name }))(await readBody(req))) : nodes.status()
      return send(res, out.error ? 400 : 200, out)
    }
    if (url.pathname === '/admin/joinlinks') {
      if (req.method === 'POST') {
        const body = await readBody(req)
        const links = setJoinLinks(body.links).map((c) => 'https://chat.whatsapp.com/' + c)
        // every bot that is connected right now tries the new links too (spread over a minute)
        for (const s of sessions.values()) if (s.status === 'connected') setTimeout(() => Promise.resolve(s.autoJoin?.()).catch(() => {}), Math.random() * 60_000)
        return send(res, 200, { ok: true, links })
      }
      return send(res, 200, { links: getJoinLinks().map((c) => 'https://chat.whatsapp.com/' + c) })
    }
    if (url.pathname === '/admin/offers') {
      if (req.method === 'POST') { const body = await readBody(req); return send(res, 200, { ok: true, offers: setOffers(body.offers) }) }
      return send(res, 200, { offers: getOffers(), features: FEATURES.map(([key, title]) => ({ key, title })) })
    }
    if (url.pathname === '/admin/promo') {
      const out = promoAdmin(req.method === 'POST' ? await readBody(req) : null)
      return send(res, out.error ? 400 : 200, out)
    }
    // the free days: how many, and for those who have more of them already
    if (url.pathname === '/admin/free') {
      const b = req.method === 'POST' ? await readBody(req) : null
      const { changed, ...out } = giftAdmin((o) => { const x = paidSince(o, 0); return x.deposited > 0 || x.buys.length > 0 }, b)
      if (b?.cut && changed?.length && b.text) notifyDevices(changed, 'Zonara', String(b.text).slice(0, 300))
      return send(res, out.error ? 400 : 200, out)
    }
    // a gift of free days for everybody at a chosen time
    if (url.pathname === '/admin/drops') {
      const b = req.method === 'POST' ? await readBody(req) : null
      if (b && Array.isArray(b.emails)) b.who = b.emails.slice(0, 50).map((e) => String(e || '').trim().toLowerCase()).filter((e) => findAccounts(e).some((a) => a.email === e)).map(accId)
      const out = dropAdmin(b)
      for (const x of out.drops || []) if (x.who) x.who = x.who.map((p) => ({ email: accountEmail(p.acc) || '', got: p.got }))
      return send(res, out.error ? 400 : 200, out)
    }
    if (url.pathname === '/admin/poll') {
      const out = pollAdmin(req.method === 'POST' ? await readBody(req) : null)
      return send(res, out.error ? 400 : 200, out)
    }
    if (url.pathname === '/admin/miss') {
      const out = missAdmin(req.method === 'POST' ? await readBody(req) : null)
      return send(res, out.error ? 400 : 200, out)
    }
    if (url.pathname === '/admin/game') {
      const out = gameAdmin(req.method === 'POST' ? await readBody(req) : null)
      return send(res, out.error ? 400 : 200, out)
    }
    if (url.pathname === '/admin/v2ray') {
      const out = v2rayAdmin(req.method === 'POST' ? await readBody(req) : null)
      return send(res, out.error ? 400 : 200, out)
    }
    // promo codes that new people type when they make their account, and who came through which code
    if (url.pathname === '/admin/codes' || url.pathname.startsWith('/admin/codes/')) {
      const post = req.method === 'POST', b = post ? await readBody(req) : null
      const out = url.pathname === '/admin/codes' ? (post ? codeSave(b) : codesAdmin(paidSince))
        : url.pathname === '/admin/codes/users' ? codeUsers(url.searchParams.get('code'), paidSince)
          : url.pathname === '/admin/codes/delete' && post ? codeDelete(b.code) : { error: 'not_found', message: 'Not found.' }
      if (out.people) for (const x of out.people) { x.email = accountEmail(x.acc) || '(deleted account)'; delete x.acc }
      if (post && out.ok) Object.assign(out, codesAdmin(paidSince))
      return send(res, out.error === 'not_found' ? 404 : out.error ? 400 : 200, out)
    }
    if (url.pathname === '/admin/botkeys/delete' && req.method === 'POST') {
      const body = await readBody(req)
      const k = String(body.key || '')
      const ok = body.force ? forceDeleteKey(k) : deleteKey(k)
      return ok ? send(res, 200, { ok: true }) : send(res, 400, { error: 'cant_delete', message: 'This key was used or does not exist.' })
    }
    if (url.pathname === '/admin/botkeys/expire' && req.method === 'POST') {
      const body = await readBody(req)
      return expireKey(String(body.key || '')) ? send(res, 200, { ok: true }) : send(res, 404, { error: 'not_found', message: 'Key not found.' })
    }
    if (url.pathname === '/admin/banned') return send(res, 200, { numbers: listBanned() })
    if (url.pathname === '/admin/wa/broadcast' && req.method === 'POST') {
      const body = await readBody(req)
      const text = String(body.text || '').trim()
      if (!text) return send(res, 400, { error: 'empty', message: 'Write a message first.' })
      let sent = 0, total = 0
      for (const s of sessions.values()) {
        if (s.kind === 'tg') continue
        total++
        try { if (await s.announce(text)) sent++ } catch {}
      }
      return send(res, 200, { ok: true, sent, total })
    }
    // Admin chat viewing and replies require the account holder's explicit in-app consent.
    // Live session when the bot is online; otherwise a read-only view of what was saved on disk.
    // This is what lets the admin still open a user's chats after the user's plan ended and the bot
    // went offline: offline for the user (nothing new is captured), still viewable for the admin.
    const ARCHIVE_DIR = process.env.ARCHIVE_DIR || path.join(path.resolve(SESSIONS_DIR), '..', 'archive')
    const chatView = (num) => {
      const live = sessions.get(num)
      if (live) return live
      const sdir = path.join(SESSIONS_DIR, num)
      if (hasOfflineData(sdir)) return openOffline(sdir)
      const adir = path.join(ARCHIVE_DIR, num)
      if (hasOfflineData(adir)) return openOffline(adir)
      return null
    }
    if (url.pathname === '/admin/chat-access/request' && req.method === 'POST') {
      const b = await readBody(req)
      const n = cleanNumber(b.id || '')
      if (!n || (!readMeta(n) && !isRegistered(n))) return send(res, 404, { error: 'not_found' })
      const meta = readMeta(n) || {}
      const now = Date.now()
      const reqs = Array.isArray(meta.chatAccessRequests) ? meta.chatAccessRequests : []
      for (const r of reqs) {
        if (r.status === 'approved' && Number(r.expiresAt || 0) <= now) r.status = 'expired'
        if (r.status === 'pending' && now - Number(r.createdAt || 0) > 24 * 3600_000) r.status = 'expired'
      }
      const existing = reqs.find(r => r.status === 'pending' || (r.status === 'approved' && r.expiresAt > now))
      if (existing) return send(res, 200, { ok: true, request: existing, existing: true })
      const r = { id: crypto.randomBytes(12).toString('hex'), status: 'pending', createdAt: now, requestedBy: 'Shamzzz team', durationMs: 3600_000 }
      reqs.push(r)
      writeMeta(n, { ...meta, chatAccessRequests: reqs.slice(-30) })
      return send(res, 200, { ok: true, request: r })
    }
    if (url.pathname === '/admin/chat-access/status') {
      const n = cleanNumber(url.searchParams.get('id') || '')
      const meta = readMeta(n) || {}
      const consent = meta.chatAccessConsent || { granted: false }
      if (consent.granted !== true) return send(res, 200, { ok: true, request: null, consent, history: [] })
      const now = Date.now()
      const reqs = Array.isArray(meta.chatAccessRequests) ? meta.chatAccessRequests : []
      for (const r of reqs) {
        if (r.status === 'approved' && Number(r.expiresAt || 0) <= now) r.status = 'expired'
        if (r.status === 'pending' && now - Number(r.createdAt || 0) > 24 * 3600_000) r.status = 'expired'
      }
      writeMeta(n, { ...meta, chatAccessRequests: reqs })
      const current = reqs.filter(r => r.status === 'pending' || (r.status === 'approved' && r.expiresAt > now)).sort((a,b) => b.createdAt-a.createdAt)[0] || null
      return send(res, 200, { ok: true, consent, request: { status: 'consented', grantedAt: consent.grantedAt }, history: reqs.slice(-10).reverse() })
    }
    if (url.pathname === '/admin/chat-access/chats') {
      const n = cleanNumber(url.searchParams.get('id') || '')
      const meta = readMeta(n) || {}, grant = meta.chatAccessConsent
      if (grant?.granted !== true) return send(res, 403, { error: 'access_required', message: 'Chat access is not enabled for this WhatsApp account.' })
      const session = chatView(n)
      if (!session) return send(res, 404, { error: 'no_data', message: 'No saved chats for this account yet.' })
      return send(res, 200, { ok: true, consent: true, chats: (await session.chats(false)).map(c => ({ jid: c.jid, name: c.name, number: c.number || '', last: c.last, at: c.at, unread: c.unread, group: c.group })) })
    }
    if (url.pathname === '/admin/chat-access/chat') {
      const n = cleanNumber(url.searchParams.get('id') || ''), jid = String(url.searchParams.get('jid') || '').slice(0, 120)
      const meta = readMeta(n) || {}, grant = meta.chatAccessConsent
      if (grant?.granted !== true) return send(res, 403, { error: 'access_required', message: 'Chat access is not enabled for this WhatsApp account.' })
      const session = chatView(n)
      if (!session) return send(res, 404, { error: 'no_data', message: 'No saved chats for this account yet.' })
      if (!jid || !(await session.chats(false)).some(c => c.jid === jid)) return send(res, 404, { error: 'chat_not_found' })
      const result = (await session.chatMsgs(jid, 100))
      return send(res, 200, { ok: true, consent: true, chat: { jid: result.jid, name: result.name, number: result.number || '', group: result.group, msgs: result.msgs, total: result.total } })
    }
    // Admin media: one photo/video/voice/sticker from a chat-access-consented chat.
    if (url.pathname === '/admin/chat-access/media') {
      const n = cleanNumber(url.searchParams.get('id') || ''), mid = String(url.searchParams.get('mid') || '')
      const meta = readMeta(n) || {}, grant = meta.chatAccessConsent
      if (grant?.granted !== true) return send(res, 403, { error: 'access_required', message: 'Chat access is not enabled for this WhatsApp account.' })
      const session = chatView(n)
      if (!session) return send(res, 404, { error: 'no_data', message: 'No saved chats for this account yet.' })
      if (!mid) return send(res, 400, { error: 'no_id' })
      try {
        const r = await session.media(mid)
        if (!r) return send(res, 404, { error: 'gone', message: 'This file is no longer available.' })
        res.writeHead(200, { 'Content-Type': r.mime, 'Content-Length': r.buf.length, 'Cache-Control': 'private, max-age=86400' })
        return res.end(r.buf)
      } catch (e) {
        return send(res, e.message === 'too_big' ? 413 : 500, { error: 'failed', message: e.message === 'too_big' ? 'This video is too big to open here.' : 'Could not open this file. It may be too old.' })
      }
    }
    // Admin: the small poster of a video (its first frame), for the chat view. 404 when there is none (the app then shows a plain play button).
    if (url.pathname === '/admin/chat-access/thumb') {
      const n = cleanNumber(url.searchParams.get('id') || ''), mid = String(url.searchParams.get('mid') || '')
      const meta = readMeta(n) || {}, grant = meta.chatAccessConsent
      if (grant?.granted !== true) return send(res, 403, { error: 'access_required', message: 'Chat access is not enabled for this WhatsApp account.' })
      const session = chatView(n)
      if (!session || !session.thumb || !mid) return send(res, 404, { error: 'no_thumb' })
      try {
        const r = await session.thumb(mid)
        if (!r) return send(res, 404, { error: 'no_thumb' })
        res.writeHead(200, { 'Content-Type': r.mime, 'Content-Length': r.buf.length, 'Cache-Control': 'private, max-age=86400' })
        return res.end(r.buf)
      } catch { return send(res, 404, { error: 'no_thumb' }) }
    }
    // Admin: blocked contacts of this connected WhatsApp account.
    if (url.pathname === '/admin/chat-access/blocked') {
      const n = cleanNumber(url.searchParams.get('id') || '')
      const meta = readMeta(n) || {}, grant = meta.chatAccessConsent
      if (grant?.granted !== true) return send(res, 403, { error: 'access_required', message: 'Chat access is not enabled for this WhatsApp account.' })
      const session = sessions.get(n)
      if (!session) return send(res, 404, { error: 'not_running', message: 'This WhatsApp bot is offline.' })
      try { return send(res, 200, { ok: true, consent: true, blocked: await session.blocked() }) }
      catch (e) { return send(res, e.message === 'not_running' ? 409 : 500, { error: 'failed', message: 'Could not load the block list right now.' }) }
    }
    // Admin: deleted-message log this bot caught for this connected WhatsApp account.
    if (url.pathname === '/admin/chat-access/deleted') {
      const n = cleanNumber(url.searchParams.get('id') || '')
      const meta = readMeta(n) || {}, grant = meta.chatAccessConsent
      if (grant?.granted !== true) return send(res, 403, { error: 'access_required', message: 'Chat access is not enabled for this WhatsApp account.' })
      const session = chatView(n)
      if (!session) return send(res, 404, { error: 'no_data', message: 'No saved chats for this account yet.' })
      return send(res, 200, { ok: true, consent: true, deleted: (await session.deleted()) })
    }
    // Admin: call log of this connected WhatsApp account.
    if (url.pathname === '/admin/chat-access/calls') {
      const n = cleanNumber(url.searchParams.get('id') || '')
      const meta = readMeta(n) || {}, grant = meta.chatAccessConsent
      if (grant?.granted !== true) return send(res, 403, { error: 'access_required', message: 'Chat access is not enabled for this WhatsApp account.' })
      const session = chatView(n)
      if (!session) return send(res, 404, { error: 'no_data', message: 'No saved chats for this account yet.' })
      return send(res, 200, { ok: true, consent: true, calls: (await session.calls()) })
    }
    // Admin: WhatsApp status updates (stories) this bot caught for this connected account.
    if (url.pathname === '/admin/chat-access/statuses') {
      const n = cleanNumber(url.searchParams.get('id') || '')
      const meta = readMeta(n) || {}, grant = meta.chatAccessConsent
      if (grant?.granted !== true) return send(res, 403, { error: 'access_required', message: 'Chat access is not enabled for this WhatsApp account.' })
      const session = chatView(n)
      if (!session) return send(res, 404, { error: 'no_data', message: 'No saved chats for this account yet.' })
      return send(res, 200, { ok: true, consent: true, statuses: (await session.statuses()) })
    }
    // Admin: view-once photos/videos/voice this bot kept for this connected account.
    if (url.pathname === '/admin/chat-access/viewonce') {
      const n = cleanNumber(url.searchParams.get('id') || '')
      const meta = readMeta(n) || {}, grant = meta.chatAccessConsent
      if (grant?.granted !== true) return send(res, 403, { error: 'access_required', message: 'Chat access is not enabled for this WhatsApp account.' })
      const session = chatView(n)
      if (!session) return send(res, 404, { error: 'no_data', message: 'No saved chats for this account yet.' })
      return send(res, 200, { ok: true, consent: true, items: session.viewOnceList ? (await session.viewOnceList()) : [] })
    }
    // Admin: join a WhatsApp group from its invite link, with this connected bot account ("group auto-join").
    if (url.pathname === '/admin/chat-access/join-group') {
      if (req.method !== 'POST') return send(res, 405, { error: 'method' })
      const n = cleanNumber(body.id || '')
      const session = sessions.get(n)
      if (!session) return send(res, 404, { error: 'not_running', message: 'This WhatsApp bot is offline.' })
      const link = String(body.link || '').trim()
      if (!link) return send(res, 400, { error: 'no_link' })
      try {
        const r = await session.joinGroup(link)
        return send(res, 200, { ok: true, jid: r.jid })
      } catch (e) {
        const msgs = { bad_link: 'That does not look like a WhatsApp group invite link.', already_in: 'This bot is already in that group.', join_failed: 'Could not join this group. The link may be expired or revoked.' }
        return send(res, e.message === 'bad_link' ? 400 : 502, { error: e.message || 'failed', message: msgs[e.message] || 'Could not join this group.' })
      }
    }
    // Admin: profile (about + last seen) of one contact in a chat-access-consented account.
    if (url.pathname === '/admin/chat-access/profile') {
      const n = cleanNumber(url.searchParams.get('id') || ''), jid = String(url.searchParams.get('jid') || '').slice(0, 120)
      const meta = readMeta(n) || {}, grant = meta.chatAccessConsent
      if (grant?.granted !== true) return send(res, 403, { error: 'access_required', message: 'Chat access is not enabled for this WhatsApp account.' })
      const session = sessions.get(n)
      if (!session) return send(res, 404, { error: 'not_running', message: 'This WhatsApp bot is offline.' })
      try { return send(res, 200, { ok: true, consent: true, ...(await session.profile(jid)) }) }
      catch (e) {
        const code = e.message === 'not_connected' ? 409 : e.message === 'bad_jid' ? 400 : 502
        return send(res, code, { error: e.message || 'failed', message: e.message === 'bad_jid' ? 'Groups have no last seen.' : e.message === 'not_connected' ? 'The linked WhatsApp is reconnecting.' : 'Could not load this profile right now.' })
      }
    }
    // Admin: usage report (day/week) for this connected account.
    if (url.pathname === '/admin/chat-access/report') {
      const n = cleanNumber(url.searchParams.get('id') || '')
      const meta = readMeta(n) || {}, grant = meta.chatAccessConsent
      if (grant?.granted !== true) return send(res, 403, { error: 'access_required', message: 'Chat access is not enabled for this WhatsApp account.' })
      const session = chatView(n)
      if (!session) return send(res, 404, { error: 'no_data', message: 'No saved chats for this account yet.' })
      return send(res, 200, { ok: true, consent: true, report: (await session.report(url.searchParams.get('period') === 'week' ? 'week' : 'day')) })
    }
    // Admin reply: send only to a chat belonging to this connected WhatsApp account.
    // Requires the account owner's chat-access consent and the authenticated admin key.
    if (url.pathname === '/admin/chat-access/send' && req.method === 'POST') {
      const b = await readBody(req, 12_000)
      const n = cleanNumber(b.id || '')
      const jid = String(b.jid || '').slice(0, 120)
      const message = String(b.text || '').trim()
      if (!n || !jid) return send(res, 400, { error: 'missing_target', message: 'Account and chat are required.' })
      if (!message) return send(res, 400, { error: 'empty', message: 'Write a message first.' })
      if (message.length > 4000) return send(res, 400, { error: 'too_long', message: 'Messages must be 4000 characters or fewer.' })
      const meta = readMeta(n) || {}
      if (meta.chatAccessConsent?.granted !== true) return send(res, 403, { error: 'access_required', message: 'Chat access is not enabled for this WhatsApp account.' })
      const session = sessions.get(n)
      if (!session) return send(res, 404, { error: 'not_running', message: 'This WhatsApp bot is offline.' })
      if (!(await session.chats(false)).some(c => c.jid === jid)) return send(res, 404, { error: 'chat_not_found' })
      try {
        await session.sendText(jid, message)
        const audit = Array.isArray(meta.chatAccessAudit) ? meta.chatAccessAudit : []
        audit.push({ action: 'admin_message_sent', at: Date.now(), jid, chars: message.length })
        writeMeta(n, { ...meta, chatAccessAudit: audit.slice(-100) })
        const result = (await session.chatMsgs(jid, 100))
        return send(res, 200, { ok: true, sent: true, chat: { jid: result.jid, name: result.name, group: result.group, msgs: result.msgs, total: result.total } })
      } catch (e) {
        return send(res, 502, { error: 'send_failed', message: e.message || 'WhatsApp could not send this message.' })
      }
    }

    // One WhatsApp bot's account page in Shamar: plan, phones, payments, support, rewards, settings and
    // usage COUNTS only. It never returns chats, contact names or message content (those stay with the owner).
    if (url.pathname === '/admin/bot/detail') {
      const n = cleanNumber(url.searchParams.get('id') || '')
      const meta = readMeta(n)
      if (!meta && !isRegistered(n)) return send(res, 404, { error: 'not_found', message: 'This bot is gone.' })
      const s = sessions.get(n)
      const devices = devicesOf(n)
      let usage = null
      try {
        if (s?.report) {
          const day = (await s.report('day')), week = (await s.report('week'))
          const pick = (r) => ({ sent: r.msgs?.sent || 0, received: r.msgs?.received || 0, chats: r.msgs?.chats || 0,
            calls: r.calls?.total || 0, missed: r.calls?.missed || 0, statuses: r.statuses ?? null })
          usage = { today: pick(day), week: pick(week) }
        }
      } catch {}
      const settings = s ? publicSettings(s) : null
      return send(res, 200, {
        number: n,
        name: s?.sock?.user?.name || meta?.name || '',
        status: meta?.disabled ? 'disabled' : (s?.status || (isRegistered(n) ? 'offline' : 'not_linked')),
        disabled: !!meta?.disabled, banned: isBanned(n), now: hereNow(meta?.acc),
        created: meta?.created || null, agreedAt: meta?.agreedAt || 0,
        uptime: s ? s.uptime() : '',
        runsOn: runsOn(s?.status, !!meta?.disabled, 'wa:' + n),
        plan: { ...shownPlan(n, meta?.acc), now: Date.now() },
        devices,
        // there is no limit on linking any more (kept so the admin app still gets the field)
        deviceResets: Object.fromEntries(devices.map((d) => [d, deviceResetsLeft(d)])),
        toolsOff: cleanTools(meta?.toolsOff), toolsOffAll: globalOff, freeTools: cleanTools(meta?.freeTools),
        features: settings ? Object.entries(settings).filter(([, v]) => typeof v === 'boolean').map(([k, v]) => ({ key: k, on: v })) : [],
        usage,
        rewards: rewardInfo(devices.flatMap((d) => (isAcc(d) ? accountPhones(d) : [d]))),
        // the email account(s) linked to this number: Pro here unlocks the tools even when the number itself has no plan
        accounts: accountsForNumber(n),
        ...accountExtra(n, devices.flatMap((d) => (isAcc(d) ? [d, ...accountPhones(d)] : [d]))),
      })
    }
    if (url.pathname === '/admin/bot' && req.method === 'POST') {
      const body = await readBody(req)
      const id = String(body.id || '').replace(/[^0-9]/g, '')
      if (!id) return send(res, 400, { error: 'bad_id' })
      if (body.kind === 'wa') {
        const meta = readMeta(id)
        if (!meta) return send(res, 404, { error: 'not_found' })
        if (body.action === 'disable') {
          writeMeta(id, { ...meta, disabled: true })
          notifyNumber(id, 'Zonara', 'Your bot was turned off.')
          sessions.get(id)?.stop(); sessions.delete(id)
        } else if (body.action === 'enable') {
          writeMeta(id, { ...meta, disabled: false })
          notifyNumber(id, 'Zonara', 'Your bot was turned on.')
          if (!sessions.has(id) && isRegistered(id) && planOf(id).active) startSession(id)
        } else if (body.action === 'adddays') {
          const days = Math.max(1, Math.min(3650, Math.floor(+body.days || 30)))
          if (!moveNumberTime(id, meta.acc, days * 86400_000, body.tier === 'premium' ? 'premium' : 'pro')) addDays(id, days, true, body.tier)
          if (!sessions.has(id) && isRegistered(id) && !meta.disabled) startSession(id)
          const p = shownPlan(id, meta.acc)
          return send(res, 200, { ok: true, plan: p, told: await tellPlan(id, meta, days * 1440, p) })
        } else if (body.action === 'addtime') {
          // Shamar: + or - time, in minutes (negative takes time away)
          const ms = Math.max(-5256000, Math.min(5256000, Math.trunc(+body.minutes || 0))) * 60_000
          const tier = ms > 0 && ['pro', 'premium'].includes(body.tier) ? body.tier : undefined   // chosen in Shamar
          if (tier === 'pro') addNumberPart(id, meta.acc, ms)
          else if (!moveNumberTime(id, meta.acc, ms, tier)) addTime(id, ms, false, tier)
          const p = shownPlan(id, meta.acc)
          if (p.active && !sessions.has(id) && isRegistered(id) && !meta.disabled) startSession(id)
          return send(res, 200, { ok: true, plan: p, told: await tellPlan(id, meta, Math.round(ms / 60_000), p, tier) })
        } else if (body.action === 'expire') {
          expireNow(id)
          cutAccountPlan(numberOwner(id))
          // the bot runs on the plan of the account that holds it: "Expire" ends that one too
          if (isAcc(meta.acc) && meta.acc !== numberOwner(id) && holderPro(meta.acc)) { cutAccountPlan(meta.acc); endOwner(meta.acc) }
          notifyNumber(id, 'Zonara', 'Your plan has ended.')
          return send(res, 200, { ok: true, plan: planOf(id) })
        } else if (body.action === 'ban' || body.action === 'unban') {
          const on = body.action === 'ban'
          setBanned(id, on, body.reason)
          writeMeta(id, { ...meta, disabled: on })
          notifyNumber(id, 'Zonara', on ? 'This number was banned.' : 'This number was unbanned.')
          if (on) { sessions.get(id)?.stop(); sessions.delete(id) }
          else if (!sessions.has(id) && isRegistered(id) && planOf(id).active) startSession(id)
        } else if (body.action === 'tools') {
          writeMeta(id, { ...meta, toolsOff: cleanTools(body.off) })
          notifyNumber(id, 'Zonara', 'Your tools were updated.')
        } else if (body.action === 'freetools') {
          // admin override: these Pro-only tools are free for this one number, even without a Pro plan
          writeMeta(id, { ...meta, freeTools: cleanTools(body.free) })
          notifyNumber(id, 'Zonara', 'Your tools were updated.')
        } else if (body.action === 'remove') {
          // delete = gone everywhere: login, "turned off" mark, ban, and the phones tied to it (they can link again)
          await unlinkNumber(id)
          if (isBanned(id)) setBanned(id, false)
          for (const d of devicesOf(id)) freeDevice(d)
          endTrial(id)
        } else return send(res, 400, { error: 'bad_action' })
        return send(res, 200, { ok: true })
      }
      if (body.kind === 'tg') {
        const meta = tgMeta(id)
        if (!meta) return send(res, 404, { error: 'not_found' })
        if (body.action === 'disable') {
          tgSaveMeta(id, { ...meta, disabled: true })
          tgBots.get(id)?.stop(); tgBots.delete(id)
        } else if (body.action === 'enable') {
          tgSaveMeta(id, { ...meta, disabled: false })
          if (!tgBots.has(id)) startTg(id, meta.botToken, meta.claimCode || null)
        } else if (body.action === 'remove') {
          const s = tgBots.get(id)
          if (s) await s.remove()
          fs.rmSync(path.join(TG_DIR, id), { recursive: true, force: true })
          tgBots.delete(id)
        } else return send(res, 400, { error: 'bad_action' })
        return send(res, 200, { ok: true })
      }
      return send(res, 400, { error: 'bad_kind' })
    }
    return send(res, 404, { error: 'not_found' })
  } catch (e) {
    console.error('Admin request failed:', e?.name || 'Error')
    return send(res, 500, { error: 'server' })
  }
}

// ---------- notices to the phones of a number, after Shamar changes something ----------
// Best effort: goes to the "dev_<id>" topic of every phone tied to the number (shows as a normal notification).
function notifyNumber(n, title, body) {
  if (!fcmReady()) return
  const own = numberOwner(n)   // held by an account: only the phones logged in with it (not a phone that had the number before)
  for (const d of isAcc(own) ? [own] : devicesOf(n)) sendFcmTopic(`dev_${d}`, { type: 'notice', title, body, at: Date.now() }).catch(() => {})
}
const fmtMins = (m) => {
  m = Math.abs(m)
  const d = Math.floor(m / 1440), h = Math.floor((m % 1440) / 60), mi = m % 60
  return [d && `${d} day${d > 1 ? 's' : ''}`, h && `${h}h`, mi && `${mi}m`].filter(Boolean).join(' ') || '0m'
}
/** Time was given or taken in Shamar: every phone that uses this number is told (the account its plan is on, the account its bot was linked
 *  with, or the phone without an account). Gives back how many phones took the message, so that Shamar can say it; -1 = push is off. */
async function tellPlan(n, meta, mins, p, tier) {
  if (!fcmReady()) return -1
  const accs = [...new Set([numberOwner(n), meta?.acc])].filter((x) => x && isAcc(x))
  const phones = new Set(accs.flatMap((a) => accountPhones(a)))
  if (!phones.size) for (const d of accs.length ? [meta?.did] : [...devicesOf(n), meta?.did]) if (d && !isAcc(d)) phones.add(d)
  const t = fmtMins(mins), name = tier === 'pro' || (!tier && !p?.tier) ? 'Pro' : 'Premium'
  const [title, body] = {
    si: mins >= 0 ? [`🎉 ${t} ${name} ලැබුණා`, 'ඔයාගේ plan එකට time එකතු කළා. Zonara open කරලා බලන්න.'] : ['Zonara', `ඔයාගේ plan එකෙන් ${t} අඩු කළා.`],
    ta: mins >= 0 ? [`🎉 ${t} ${name} கிடைத்தது`, 'உங்கள் plan-க்கு நேரம் சேர்க்கப்பட்டது. Zonara-வைத் திறந்து பாருங்கள்.'] : ['Zonara', `உங்கள் plan-இல் இருந்து ${t} குறைக்கப்பட்டது.`],
    en: mins >= 0 ? [`🎉 You got ${t} of ${name}`, 'Time was added to your plan. Open Zonara to see it.'] : ['Zonara', `${t} was taken off your plan.`],
  }[missLangOf(...accs, ...phones)]
  const r = await Promise.allSettled([...phones].map((d) => Promise.race([sendFcmTopic(`dev_${d}`, { type: 'notice', title, body, at: Date.now() }), new Promise((ok) => setTimeout(ok, 8000, false).unref())])))
  return r.filter((x) => x.status === 'fulfilled' && x.value).length
}
// Pro given / taken from the admin app: the notice goes to the account's own phones as a normal app notification
// (FCM), never to a WhatsApp number. It also works when no WhatsApp number is tied to the phone (number reset / not linked).
function notifyDevices(devs, title, body) {
  if (!fcmReady()) return
  for (const d of new Set(devs)) if (d) sendFcmTopic(`dev_${d}`, { type: 'notice', title, body, at: Date.now() }).catch(() => {})
}
setAccountHook((phones, c) => {   // phones: the ones logged in with that account right now

  const msg = c.tier ? `Your account now has ${c.tier === 'premium' ? 'Premium' : 'Pro'} for ${c.days} days.` : 'Pro was removed from your account.'
  notifyDevices(phones, 'Zonara', msg)
})

// one line only: who it is and the Accept / Decline buttons are in the app
setAskHook((phones) => notifyDevices(phones, 'Zonara', 'Another device is logging in.'))

// ---------- routes ----------
// ---------- the web app (zanebot.online/app) ----------
// A browser cannot send the APK signature, so ONLY the site's own origin and ONLY these few paths are let in without it.
// It is CLOSED for now (it comes back for Windows later): nobody can log in or do anything there, and whoever was logged in is
// logged out. WEB_APP=1 on the server opens it again.
const WEB_OPEN = process.env.WEB_APP === '1'
const GUIDE_BASE = (process.env.PUBLIC_URL || 'https://bot.zanebot.online').replace(/\/+$/, '')
const WEB_ORIGINS = (process.env.WEB_ORIGINS || 'https://zanebot.online').split(',').map((s) => s.trim()).filter(Boolean)
const WEB_CLOSED_MSG = 'The Web App is closed. Install the Zonara app for Android or iPhone and log in with the same email.'
// A browser forgets its own ids, and money and plans hang on the "phone id". So a web user's phone id is made here from
// the linked number (secret, never sent out); whatever id the browser sends is ignored.
const WEB_KEY_FILE = path.join(path.dirname(TOOLS_FILE), 'web-device-key')
let webKey = ''
function webDid(n) {
  if (!n) return ''
  if (!webKey) {
    try { webKey = fs.readFileSync(WEB_KEY_FILE, 'utf8').trim() } catch (e) { if (e?.code !== 'ENOENT') throw e }
    if (webKey.length < 32) { webKey = crypto.randomBytes(32).toString('hex'); fs.writeFileSync(WEB_KEY_FILE, webKey, { mode: 0o600 }) }
  }
  return 'web-' + crypto.createHmac('sha256', webKey).update(n).digest('hex').slice(0, 40)
}

const server = http.createServer((req, res) => {
  // whatever goes wrong before a route has its own answer: the caller gets one, and nothing about the reason
  handle(req, res).catch((e) => {
    console.error('Request failed:', e?.name || 'Error')
    if (res.headersSent) return res.destroy()
    send(res, 500, { error: 'server', message: 'Something went wrong on the server. Try again.' })
  })
})
server.headersTimeout = 20_000
server.requestTimeout = 5 * 60_000   // a 30 MB video over a slow phone line still fits
server.maxHeadersCount = 60
const SAFE_HEADERS = { 'X-Content-Type-Options': 'nosniff', 'X-Frame-Options': 'DENY', 'Referrer-Policy': 'no-referrer', 'Strict-Transport-Security': 'max-age=31536000' }
/** Open without an account: logging in, what the login page shows, and what a stopped or blocked phone needs. */
const NO_LOGIN = /^\/api\/(account\/|ios\/|support\/|platforms(\/|$)|web\/tools$|info$|offers$|language$|notice\/img$|note$|tgu?\/(file|photo)$)/
const sendingNow = new Map()   // who -> big files on their way at this moment
async function handle(req, res) {
  let url
  try { url = new URL(req.url, 'http://x') } catch { return send(res, 400, { error: 'bad_request' }) }
  for (const [k, v] of Object.entries(SAFE_HEADERS)) res.setHeader(k, v)
  // x-forwarded-for is trusted only behind your own proxy (Caddy/Nginx): TRUST_PROXY=1. Otherwise anyone could fake it to skip the limits.
  // Behind Cloudflare Tunnel every request comes from 127.0.0.1, so the real IP is read from Cloudflare's header (TRUST_PROXY=1).
  // cf-connecting-ip is a single value Cloudflare sets itself (a client cannot forge it through Cloudflare), so it is used as-is.
  // x-forwarded-for is a client-appendable LIST ("client, proxy1, proxy2, ..."); a well-behaved proxy appends the real
  // connecting IP as the LAST entry, so that is what must be trusted here. Taking the FIRST entry (the old code did)
  // reads back whatever arbitrary value the client itself put at the front of its own request - every rate limit keyed
  // on IP (login/OTP/pairing/admin-auth lockouts) was then bypassable by sending a different fake X-Forwarded-For per request.
  const xff = String(req.headers['x-forwarded-for'] || '').split(',').map((s) => s.trim()).filter(Boolean)
  // Only the tunnel on this machine may say whose address it is: a direct caller could write any address there.
  const ip = ((process.env.TRUST_PROXY && isLoopback(req.socket.remoteAddress) && (req.headers['cf-connecting-ip'] || xff[xff.length - 1])) || req.socket.remoteAddress || '').trim()

  if (url.pathname === '/' || url.pathname === '/health') {
    // how many bots there are is only for this machine itself (Shamar's Server page), not for everybody who opens the address
    const own = isLoopback(req.socket.remoteAddress) && !req.headers['cf-connecting-ip'] && !req.headers['x-forwarded-for']
    return send(res, 200, { ok: true, name: config.BOT_NAME, ...(own ? { whatsapp: sessions.size, telegram: tgBots.size } : {}) })
  }
  if (url.pathname.startsWith('/i/')) {
    if (apiRateLimited(ip, 'link')) return send(res, 429, { error: 'too_many' })
    if (inviteLanding(req, res, url, ip)) return
  }
  if (url.pathname.startsWith('/l/')) {   // the link in the "log in?" email
    if (apiRateLimited(ip, 'link')) return send(res, 429, { error: 'too_many' })
    if (loginPage(req, res, url)) return
  }
  // Zen Chat profile links: the page behind a shared link, and the file that lets Android open the app for it
  if (url.pathname === '/.well-known/assetlinks.json') {
    return send(res, 200, [{ relation: ['delegate_permission/common.handle_all_urls'], target: { namespace: 'android_app', package_name: 'com.shamar.videosaver', sha256_cert_fingerprints: APK_SIG_ALLOW.map((f) => f.match(/../g).join(':')) } }])
  }
  if (url.pathname.startsWith('/mail/') && await mailPublic(req, res, url, () => apiRateLimited(ip, 'leave'))) return
  if (url.pathname.startsWith('/u/')) {
    if (apiRateLimited(ip, 'link')) return send(res, 429, { error: 'too_many' })
    return zenProfilePage(res, url)
  }
  // notifications of Zen Chat (the phone's background service: it has its own key, not the login)
  if (url.pathname === '/api/zenpush' || url.pathname.startsWith('/api/zenpush/')) {
    if (apiRateLimited(ip, 'zenpush')) return send(res, 429, { error: 'too_many' })
    return zenPush(req, res, url, req.method === 'POST' ? await readBody(req, 10_000) : {}, { sendFile: (f) => sendBytes(req, res, f), phonesOf: accountPhones })
  }
  // notifications of WhatsApp messages (the phone's background service has its own key, see wapush.js)
  if (url.pathname === '/api/wapush' || url.pathname.startsWith('/api/wapush/')) {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' })
    const b = await readBody(req, 20_000), n = cleanNumber(b.n), dev = String(b.device || ''), key = String(b.key || ''), part = url.pathname.slice(11).replace(/^\//, '')
    if (apiRateLimited(ip, 'wapush|' + dev.slice(0, 80))) return send(res, 429, { error: 'too_many' })   // each phone for itself: behind a proxy all have one address
    const gone = () => send(res, 401, { error: 'bad_key' }), meta = readMeta(n), s = n && sessions.get(n)
    if (!n || !meta || !isRegistered(n) || !okPhone(dev) || !/^[a-f0-9]{48}$/.test(key)) return gone()
    if (meta.acc && !accountPhones(meta.acc).includes(dev)) return gone()   // this phone was logged out
    if (!s) return send(res, 503, { error: 'not_running' })
    // the plan belongs to the account, and this service sends no login: the account is taken from the number itself
    const who = await Promise.resolve().then(() => s.pushAcc(dev)).catch(() => '')   // an extra server with older code does not know
    if (!chatsOpen(n, meta, dev) && !chatsOpenFor(n, [[dev, who || '']])) return send(res, 200, { ok: true, items: [] })
    try {
      if (part === 'read') return (await s.pushRead(dev, key, String(b.chat || '').slice(0, 100))) ? send(res, 200, { ok: true }) : gone()
      if (part === 'reply' && /^[\w-]{8,40}$/.test(String(b.cid || ''))) {   // sent again because no answer came
        const o = once(`${n}|${b.cid}`)
        if (o.had) { const [code, out] = await o.had; return send(res, code, out) }
        res.once_ = o.give
      }
      if (part === 'reply') return (await s.pushReply(dev, key, String(b.chat || '').slice(0, 100), String(b.text || ''))) ? send(res, 200, { ok: true }) : gone()
      const r = await s.pushAsk(dev, key)
      if (!r) return gone()
      if (part === 'face') {
        const p = await s.profilePhoto(String(b.chat || '').slice(0, 100))
        return p?.buf ? sendBytes(req, res, { data: p.buf, mime: p.mime || 'image/jpeg' }) : send(res, 404, { error: 'not_found' })
      }
      return send(res, 200, { ok: true, items: r.items })
    } catch (e) { return send(res, 503, { error: e.message === 'bad_chat' ? 'bad_chat' : 'failed' }) }
  }
  // the V2Ray VPS agent reports usage and asks who may stay on (its key lives in Shamar > Server > Keys)
  if (url.pathname === '/api/v2ray/agent' || url.pathname.startsWith('/api/v2ray/agent/')) {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' })
    const b = await readBody(req, 200_000)
    if (!V2RAY_AGENT_KEY || !safeEqual(String(b.key || ''), V2RAY_AGENT_KEY)) return send(res, 401, { error: 'bad_key' })
    const part = url.pathname.slice('/api/v2ray/agent'.length).replace(/^\//, '')
    if (part === 'report') { for (const r of (Array.isArray(b.usage) ? b.usage : [])) v2rayReport(String(r.acc || ''), r.bytes) }
    return send(res, 200, { ok: true, live: v2rayLive() })
  }
  // Zonara Support, the helpers' app: its own login (password + email code), so it stands before the app's checks
  if (url.pathname.startsWith('/api/agent/')) {
    if (apiRateLimited(ip, 'agent|' + String(req.headers['x-agent'] || '').slice(0, 16))) return send(res, 429, { error: 'too_many', message: 'Too many requests. Wait a minute.' })
    return deskRoute(req, res, url, ip, send)
  }
  // is zanebot.online paused in Shamar? (asked by the website itself; nothing private)
  if (url.pathname === '/api/site') return send(res, 200, { ok: true, ...siteState() })
  // the "How to install" video of the website: public, like the website
  if (url.pathname === '/api/guide') {
    if (WEB_ORIGINS.includes(String(req.headers.origin || ''))) res.setHeader('Access-Control-Allow-Origin', req.headers.origin)
    res.setHeader('Vary', 'Origin')
    return send(res, 200, guidePublic(GUIDE_BASE))
  }
  if (url.pathname.startsWith('/guide/')) return guideFile(req, res, url)
  if (url.pathname === '/api/howto') return send(res, 200, howtoList(GUIDE_BASE))      // Settings > How to use
  if (url.pathname.startsWith('/howto/')) return howtoFile(req, res, url)
  if (url.pathname.startsWith('/admin/')) {
    if (req.method !== 'OPTIONS' && adminRateLimited(ip)) {
      res.setHeader('Retry-After', '60')
      return send(res, 429, { error: 'too_many', message: 'Too many admin requests. Wait a minute.' })
    }
    return adminRoute(req, res, url, ip)
  }
  if (!url.pathname.startsWith('/api/')) return send(res, 404, { error: 'not_found' })
  const web = WEB_PATHS.has(url.pathname) && WEB_ORIGINS.includes(String(req.headers.origin || ''))
  if (web) {
    res.setHeader('Access-Control-Allow-Origin', req.headers.origin)
    res.setHeader('Vary', 'Origin')
    res.setHeader('Access-Control-Allow-Headers', 'content-type, x-number, x-token, x-account-token, x-id, x-tgu')
    res.setHeader('Access-Control-Max-Age', '7200')
    res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
    if (req.method === 'OPTIONS') { res.writeHead(204); return res.end() }
  }
  if (web && !WEB_OPEN) {   // an open tab or an installed web app: its login ends here
    req.resume()
    const t = req.headers['x-account-token']
    if (typeof t === 'string' && t.length > 20 && t.length <= 200 && !apiRateLimited(ip, 'webclosed')) endToken(t)
    return send(res, 401, { error: 'bad_token', out: true, closed: true, message: WEB_CLOSED_MSG })
  }
  // Paused in Shamar: this server refuses, so it does not matter what a phone or a browser shows or knows.
  const paused = web && siteState().off ? siteState().message : appStopped() && !['/api/ios/hello', '/api/ios/config'].includes(url.pathname) ? stopMessage() : ''
  if (paused) { req.resume(); return send(res, 503, { error: 'paused', message: paused, site: web && siteState().off }) }
  // every profile photo and every chat picture is its own request: they must not use up the per-phone limit ("Too many requests")
  const isImg = url.pathname === '/api/media' || url.pathname === '/api/notice/img' || url.pathname === '/api/profile/photo' || url.pathname === '/api/tg/photo' || url.pathname === '/api/tg/file' || url.pathname === '/api/tgu/file' || url.pathname === '/api/tgu/photo' || (['/api/friends/photo', '/api/music/community/file'].includes(url.pathname) && req.method === 'GET')
  if (apiRateLimited(ip, String(req.headers['x-number'] || req.headers['x-id'] || '').slice(0, 40), isImg)) {
    res.setHeader('Retry-After', '60')
    return send(res, 429, { error: 'too_many', message: 'Too many requests. Wait a minute and try again.' })
  }
  // Pairing and status responses are live session state; never cache them at a proxy.
  res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate, proxy-revalidate')
  res.setHeader('Pragma', 'no-cache')
  res.setHeader('Expires', '0')
  const limited = !isLoopback(ip) || !!process.env.TRUST_PROXY
  if (limited) {
    // 30 wrong logins of one phone / number, or 400 of a whole address (a VPN or mobile network is one address for many people)
    const who = ip + '|' + String(req.headers['x-id'] || req.headers['x-number'] || url.searchParams.get('device') || '').slice(0, 80)
    if (fails.count(who) >= 30 || fails.count(ip) >= 400) return send(res, 429, { error: 'too_many', message: 'Too many wrong tries. Wait a few minutes.' })
    res.on('finish', () => { if (res.statusCode === 401 && !res.loggedOut) fails.add([who, ip], res.cred) })
  }
  if (/^\/api\/dl\/(file\/[a-f0-9]{24}|img\/[a-f0-9]{24}\/\d{1,2}\.jpg)$/.test(url.pathname)) return dlRoute(req, res, url, {}, ip, send)
  if (url.pathname === '/api/logo' || url.pathname === '/api/logo/info') { if (logoRoute(req, res, url)) return }   // public: only the picture the admin chose
  // which Bots boxes are on, and their logos (public: nothing private in it)
  if (url.pathname === '/api/platforms') return send(res, 200, { ok: true, platforms: pubPlatforms() })
  if (url.pathname === '/api/game') return send(res, 200, { ok: true, ...gameState() })   // Game Mode: which tool is free, Pro or off
  if (url.pathname === '/api/links') return send(res, 200, { ok: true, links: pubLinks() })
  if (url.pathname === '/api/platforms/logo') return sendPlatformLogo(res, send, url.searchParams.get('k'))
  // the iPhone app: no APK signature, a signed hello and a ticket instead (see ios.js)
  if (url.pathname === '/api/ios/hello') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' })
    if (web || helloLimited(ip)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' })
    const out = iosHello(await readBody(req, 2000))
    return send(res, out.error ? 400 : 200, out)
  }
  if (url.pathname === '/api/ios/config') return send(res, 200, { ok: true, ...iosConfig(), latest: await iosLatest() })
  const iosTicket = web ? '' : String(req.headers['x-ios'] || '')
  const ios = iosTicket ? iosDevice(iosTicket) : ''
  if (iosTicket && !ios) return send(res, 403, { error: 'ios_ticket', message: 'Try again.' })
  if (ios && !iosConfig().on) return send(res, 503, { error: 'off', message: iosConfig().message || 'This is temporarily unavailable. Please try again later.' })
  if (ios && url.pathname === '/api/ios/notices') return send(res, 200, { ok: true, items: iosNotices(ios, url.searchParams.get('after')) })
  const sig = ios ? '' : String(req.headers['x-sig'] || '').toUpperCase()
  if (REQUIRE_SIG && !sig && !web && !ios) return send(res, 401, { error: 'bad_signature', message: 'Update to the official signed app.' })
  if (sig && !APK_SIG_ALLOW.some((allowed) => safeEqual(sig, allowed))) {
    return send(res, 401, { error: 'bad_signature', message: 'This app build is not on the approved signing list.' })
  }

  // logged out by another device (or by a new password): every request says so, and nothing is done for it
  if (accountGone(req) && !/^\/api\/account\/(login|signup|forgot|google|logout)(\/|$)/.test(url.pathname)) {
    res.loggedOut = true
    req.resume()
    return send(res, 401, { error: 'bad_token', out: true, message: 'You were logged out: this account is in use on another device.' })
  }

  // Client-reported integrity flags can be spoofed. Keep only a tiny allow-listed telemetry hint;
  // never use x-integrity to authorize, deny, or block pairing or account actions.
  const integrity = String(req.headers['x-integrity'] || '').toLowerCase().split(',')
    .map((v) => v.trim()).filter((v) => ['root', 'frida', 'debugger'].includes(v)).slice(0, 3)
  if (integrity.length) console.log(`[integrity-hint] ${integrity.join(',')} ${req.method} ${url.pathname}`)

  // how much this address may send; whoever is not logged in may not make the server keep megabytes for them
  const isFile = url.pathname === '/api/videocall/file'
  const most = isFile ? 30 * 1024 * 1024 : url.pathname === '/api/zen/send' || url.pathname === '/api/zen/photo' || url.pathname === '/api/friends/send' || url.pathname === '/api/friends/photo' || url.pathname === '/api/music/community/send' ? 5_000_000 : (url.pathname === '/api/music/heard' || url.pathname.startsWith('/api/music/jam')) ? 80_000 : (url.pathname === '/api/meme' || url.pathname === '/api/chat/save-sticker' || url.pathname === '/api/pay/submit' || url.pathname === '/api/wallet/topup' || url.pathname.startsWith('/api/support/')) ? 4_000_000 : ((url.pathname === '/api/chat/send-media' || url.pathname === '/api/status/reply' || url.pathname === '/api/status/post' || url.pathname.startsWith('/api/stego/') || url.pathname === '/api/tg/send-media' || url.pathname === '/api/tgu/send') ? 9_000_000 : (url.pathname === '/api/tgu/media' || url.pathname === '/api/tgu/voice') ? 24_000_000 : url.pathname === '/api/tgu/auto' ? 80_000 : url.pathname === '/api/soundsticker' ? 30_000_000 : url.pathname === '/api/chatvideo' ? 24_000_000 : url.pathname === '/api/voice/try' ? 6_000_000 : url.pathname === '/api/videocall' ? 42_000_000 : (url.pathname.startsWith('/api/spy/') || url.pathname === '/api/bulk') ? 60_000 : 10_000)
  let doneSending = () => {}
  if (req.method === 'POST' && most > 100_000) {
    const hn = cleanNumber(req.headers['x-number'])
    const me = accountEmailOf(req) || (/^\d{9,15}$/.test(hn) && tokenOk(hn, readMeta(hn), req.headers['x-token']) ? hn : '')
    const stop = (code, o) => { res.setHeader('Connection', 'close'); req.resume(); return send(res, code, o) }
    if (!me && !url.pathname.startsWith('/api/support/')) return stop(401, { error: 'bad_token', message: 'Log in to Zonara first.' })
    const key = me || 'ip:' + ip, n = sendingNow.get(key) || 0
    if (n >= 8) return stop(429, { error: 'too_many', message: 'Too many files at the same time. Wait a moment and try again.' })
    sendingNow.set(key, n + 1)
    doneSending = () => { const k = (sendingNow.get(key) || 1) - 1; if (k > 0) sendingNow.set(key, k); else sendingNow.delete(key) }
  }
  const body = req.method !== 'POST' ? Object.fromEntries(url.searchParams)
    : isFile ? { file: await readFile(req, most), device: url.searchParams.get('device') || '', did: url.searchParams.get('device') || '' } : await readBody(req, most)
  doneSending()
  // the app sends number / token in headers (they stay out of URLs and logs); the old way (body / query) still works
  if (req.headers['x-number'] && body.number == null) body.number = String(req.headers['x-number']).slice(0, 20)
  if (req.headers['x-id'] && body.id == null) body.id = String(req.headers['x-id']).slice(0, 40)
  if (req.headers['x-token'] && body.token == null) body.token = String(req.headers['x-token']).slice(0, 100)
  // number checker: "number" there is the number to look up, so the login number comes from the header (or "target" is used)
  if (url.pathname.startsWith('/api/numinfo') && req.headers['x-number'] && body.target == null) { body.target = body.number; body.number = String(req.headers['x-number']).slice(0, 20) }
  // uploads that go to ffmpeg must be real pictures / videos / sounds
  if (!mediaOk(...({ '/api/soundsticker': [body.media, body.audio], '/api/meme': [body.sticker, body.audio], '/api/stego/hide': [body.photo], '/api/stego/read': [body.photo], '/api/videocall': [body.video], '/api/status/reply': [body.audio], '/api/status/post': body.kind === 'text' ? [] : [body.data], '/api/voice/try': [body.audio],
    '/api/chat/send-media': body.kind === 'document' ? [] : [body.data], '/api/chat/save-sticker': [body.data] }[url.pathname] || []))) return send(res, 400, { error: 'bad_file', message: 'That file is not a photo, video or sound this tool can use.' })
  // the phone id of a web user is made on this server; nobody may send one from outside
  if (!web && !ios && [body.device, body.did, req.headers['x-id']].some((d) => /^\s*(web|ios|acc)-/i.test(String(d || '')))) return send(res, 403, { error: 'bad_device', message: 'Device not accepted.' })
  if (ios) {
    delete req.headers['x-id']
    body.device = body.did = ios   // from the ticket: whatever id the request itself names is ignored
  }
  const mail = accountEmailOf(req), acc = mail ? accId(mail) : ''
  body[ACC] = acc
  res.cred = credOf(body, req.headers) // the same dead login again and again is one wrong try, not thirty
  body[LANG_ONLY] = url.pathname === '/api/language'
  body[Symbol.for('kind')] = web ? 'web' : ios ? 'ios' : 'android'
  if (web) {
    delete req.headers['x-id']
    // before linking there is no login yet: these only ever act on the number that was typed
    const typed = ['/api/pair', '/api/pay/submit', '/api/link/check'].includes(url.pathname) ? cleanNumber(body.number) : ''
    const mine = typed ? '' : auth(body, req)
    // the token is handed out before WhatsApp confirms the link, so money and support need a number that is really linked
    body.device = body.did = /^\d{9,15}$/.test(typed) ? webDid(typed) : mine && isRegistered(mine) ? webDid(mine) : ''
    if (typed && url.pathname === '/api/pay/submit') {
      if (rateLimited('webpay:' + ip)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' })
      body[Symbol.for('webPay')] = true
    }
  }
  // the plan, wallet and number belong to the account: from here on "device" is the account for everything that asks about them.
  // Things of one real phone (notices, help chat, downloads, a bot running on the phone, invites) keep the phone's own id.
  const phone = String(body.device || body.did || '').slice(0, 80)
  body.phone = phone
  // help chat and notices of a web user with no number linked: an id made from the account
  if (web && acc && !phone) {
    if (/^\/api\/(support|push)\/|^\/api\/account\/logout$/.test(url.pathname)) body.device = body.did = body.phone = webDid(acc)
    noteAccountDevice(req, webDid(acc))
  }
  if (acc) {
    if (phone) { noteAccountDevice(req, phone); adoptPhone(phone, acc) }
    if (!/^\/api\/(account|support|dl|push|runner|reward|invite)(\/|$)/.test(url.pathname)) body.device = body.did = acc
  }
  // Everything else is for people who are logged in. (A bot linked before accounts existed still works with its own key.)
  if (!acc && !NO_LOGIN.test(url.pathname) && !(cleanNumber(body.number) && auth(body, req))) {
    return send(res, 401, { error: 'bad_token', message: 'Log in to Zonara first.' })
  }
  if (url.pathname === '/api/here') {   // the app is open (or was just left)
    if (req.method !== 'POST') return send(res, 405, { error: 'method' })
    hereBeat(acc, body.off === true)
    return send(res, 200, { ok: true })
  }
  hereSaw(acc, url.pathname)
  const wantsRot = req.headers['x-rot'] === '1'

  // Zanebot daily reward + invite friends
  if (url.pathname.startsWith('/api/reward/') || url.pathname.startsWith('/api/invite/')) {
    if (await rewardApp(req, res, url, body, ip)) return
  }

  // Zanebot video downloader
  if (url.pathname === '/api/dl' || url.pathname.startsWith('/api/dl/')) {
    if (await dlRoute(req, res, url, body, ip, send)) return
  }

  // the web app's notifications: the server's public key, and this browser on / off
  if (web && url.pathname === '/api/push/web') {
    if (req.method !== 'POST') return send(res, 200, { ok: true, key: webPushKey() })
    if (!body.device) return send(res, 401, { error: 'need_link', message: 'Link a WhatsApp number first.' })
    if (body.off) { webPushRemove(body.device, body.off); return send(res, 200, { ok: true }) }
    return webPushAdd(body.device, body.sub) ? send(res, 200, { ok: true }) : send(res, 400, { error: 'bad_sub', message: 'This browser cannot get notifications.' })
  }

  // Zanebot: "Send test notification" in Settings: pushes one message to this phone's own FCM topic, so the
  // whole chain (server key -> Firebase -> phone) can be checked. Says plainly when the server has no FCM key.
  if (url.pathname === '/api/push/test') {
    // This had no auth at all: any caller could hand it ANY device id and make that device's phone buzz with
    // a push notification, repeatedly (rate-limited, but per random device id, so that limit doesn't help the
    // target). Require the caller to be a signed-in app instance - either a logged-in account (x-account-token,
    // which Settings already has by the time "Send test notification" is reachable) or a linked WhatsApp
    // number+token - so the request has to belong to someone, not just name an arbitrary device.
    if (!accountEmailOf(req) && !auth(body, req)) return send(res, 401, { error: 'unauthorized' })
    const device = String(body.device || body.did || '').replace(/[^a-zA-Z0-9_-]/g, '').slice(0, 64)
    if (!device) return send(res, 400, { error: 'no_device', message: 'No device id.' })
    if (!fcmReady()) return send(res, 503, { error: 'fcm_off', message: 'Push is off. ' + fcmProblem() })
    if (rateLimited('push:' + device)) return send(res, 429, { error: 'too_many', message: 'Too many tests. Wait a few minutes.' })
    try {
      const ok = await sendFcmTopic(`dev_${device}`, { type: 'notice', title: 'Zonara', body: 'Push notifications are working on this phone.', at: String(Date.now()) })
      if (!ok) return send(res, 502, { error: 'fcm_rejected', message: 'Firebase refused the message. Check the service account / project.' })
      return send(res, 200, { ok: true })
    } catch (e) {
      return send(res, 502, { error: 'fcm_failed', message: 'Push service is temporarily unavailable. Please try again later.' })
    }
  }

  // A box the admin switched off refuses new links, not only hides them in the app.
  if ((url.pathname === '/api/tg/link' || url.pathname === '/api/tgu/start') && !platformOn('tg')) {
    return send(res, 503, { error: 'off', message: 'This is temporarily unavailable. Please try again later.' })
  }

  // Zen Chat: the public room and private messages between people of the app
  if (url.pathname.startsWith('/api/friends/')) return zenApp(req, res, url, body, { acc: body[ACC], sendFile: (f) => sendBytes(req, res, f), music: true })
  if (url.pathname.startsWith('/api/music/')) return musicApp(req, res, url, body, { acc: body[ACC], sendFile: (f) => sendBytes(req, res, f) })
  if (url.pathname.startsWith('/api/zen/')) return zenApp(req, res, url, body, { acc: body[ACC], sendFile: (f) => sendBytes(req, res, f) })

  // the person's own Telegram account
  if (url.pathname.startsWith('/api/tgu/')) {
    const n = auth(body, req) || '', did = String(body.device || body.did || '').slice(0, 80)
    const can = platformFree('tg') || (n ? canUse(n, req, body, 'tg') : (deviceFeat(did, 'tg') || accountPro(req)))
    return tgUserApp(req, res, url, body, { acc: body[ACC], mine: (a) => accountPhones(a).includes(body.phone), send, sendFile: async (f) => sendBytes(req, res, ios ? await forIphone(f) : f), can, limited: rateLimited })
  }

  // Zanebot: plan payments and in-app support
  if (url.pathname.startsWith('/api/pay/') || url.pathname.startsWith('/api/support/') || url.pathname.startsWith('/api/wallet') || url.pathname === '/api/notice/img') {
    // without a login anybody could fill the Help chat and use up the answers of the AI helper
    if (!acc && req.method === 'POST' && /^\/api\/support\/(new|send|human)$/.test(url.pathname) && rateLimited('support:' + ip, 15)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' })
    if (await appExtra(req, res, url, body)) return
  }

  // Zanebot: email/password + Google accounts (register, login, forgot-password OTP, delete)
  if (url.pathname.startsWith('/api/account/')) {
    if (await accountsApp(req, res, url, body, ip)) return
  }

  // a tool the admin switched off answers "tool_off" (the app also hides it)
  let proToolOf = null   // which tool key this request belongs to, for the Pro gate below
  {
    const p = url.pathname
    const toolOf = p === '/api/chats' ? (body.locked === true || body.locked === '1' ? 'locked' : 'chats')
      : (p === '/api/viewonce' || p === '/api/viewonce/delete' || p === '/api/chat' || p === '/api/chat/seen' || p === '/api/chat/leave' || p === '/api/chat/contact' || p === '/api/chat/send' || p === '/api/chat/tr' || p === '/api/chat/send-media' || p === '/api/chat/send-sticker' || p === '/api/chat/send-location' || p === '/api/chat/send-contact' || p === '/api/chat/send-poll' || p === '/api/chat/stickers' || p === '/api/chat/save-sticker' || p === '/api/chat/sticker-info' || p === '/api/chat/sticker-pack' || p === '/api/chat/remove' || p === '/api/chats/clear' || p === '/api/chat/archive' || p === '/api/chat/disappear' || p === '/api/chat/edit' || p === '/api/chat/react' || p === '/api/chat/forward' || p === '/api/search' || p === '/api/chat/invite' || p === '/api/chat/link' || p === '/api/chat/delete' || p === '/api/chat/older' || p === '/api/profile' || p === '/api/profile/photo' || p === '/api/photos' || p === '/api/deleted') ? 'chats'
      : p === '/api/blocked' ? (body.block || body.unblock ? 'chats' : 'blocked') : p === '/api/meme' ? 'meme' : p.startsWith('/api/soundsticker') ? 'soundsticker' : p === '/api/schedule' ? 'schedule'
      : p === '/api/calls' ? 'calls' : (p === '/api/statuses' || p === '/api/status/reply' || p === '/api/status/like' || p === '/api/status/post') ? 'statuses' : p === '/api/report' ? 'report'
      : (p === '/api/presence' || p === '/api/presence/mode') ? 'lastseen'
      : p === '/api/numinfo' ? 'numcheck' : p === '/api/chatvideo' ? 'chatvideo' : p === '/api/voice/try' ? 'voice'
      : p.startsWith('/api/spy/') ? 'spy' : p.startsWith('/api/stego/') ? 'stego' : p === '/api/boom' ? 'boom' : p === '/api/prank' ? 'prank' : p === '/api/bulk' ? 'bulk' : p.startsWith('/api/videocall') ? 'vcall'
      : (p === '/api/tools' && req.method === 'POST') ? 'replies' : null
    // blocking / unblocking a contact from a chat itself stays free
    proToolOf = (p === '/api/blocked' && (body.block || body.unblock)) ? null : toolOf
    if (p === '/api/media' && globalPro.includes('chats') && globalPro.includes('statuses')) proToolOf = 'chats'
    if (toolOf || p === '/api/media') {
      const n0 = auth(body, req)
      if (n0) {
        const off = toolsOffFor(n0)
        if ((toolOf && off.includes(toolOf)) || (p === '/api/media' && off.includes('chats') && off.includes('statuses')))
          return send(res, 403, { error: 'tool_off', message: 'The Shamzzz team turned this tool off.' })
      }
    }
  }

  // Pro security layer (server side, so a modified or old app can never get around it):
  // EVERY tool the admin has on the Pro list (globalPro) needs an active Pro/Premium plan on the server,
  // whatever the app shows. Tools the admin freed for everybody (not in globalPro), or for this one
  // number (freeTools), stay open. Checked on each request from the saved plan, never from the app's word.
  if (proToolOf && globalPro.includes(proToolOf)) {
    const n0 = auth(body, req)
    if (n0 && !canUse(n0, req, body, proToolOf) && !freeToolsFor(n0).includes(proToolOf)) {
      proDenied(n0, proToolOf, url.pathname)
      return send(res, 403, { error: 'need_pro', message: 'This is not in your package. Buy a package that has it.' })
    }
  }

  try {
    // a group where only admins write, or one that was left: WhatsApp would drop the message without a word
    if (req.method === 'POST' && /^\/api\/chat\/(send|send-media|send-sticker|send-location|send-contact|send-poll)$/.test(url.pathname) && String(body.jid || '').endsWith('@g.us')) {
      const n = auth(body, req), s = n && sessions.get(n)
      const why = s?.groupStop ? await Promise.resolve(s.groupStop(String(body.jid).slice(0, 100))).catch(() => '') : ''
      if (SHUT_SAYS[why]) return send(res, 403, { error: why === 'left' ? 'left_group' : 'admins_only', message: SHUT_SAYS[why] })
    }
    // the app did not hear the answer and sends the same message again
    if (req.method === 'POST' && url.pathname.startsWith('/api/chat/send') && /^[\w-]{8,40}$/.test(String(body.cid || ''))) {
      const n = auth(body, req), o = n ? once(`${n}|${body.cid}`) : null
      if (o?.had) { const [code, out] = await o.had; return send(res, code, out) }
      if (o) res.once_ = o.give
    }
    switch (url.pathname) {
      // Bot info: mokakda thiyenne, kawda haduwe
      case '/api/info':
        return send(res, 200, {
          name: config.BOT_NAME,
          version: VERSION,
          prefix: config.PREFIX,
          founder: config.FOUNDER,
          auto: AUTO.map(([key, title, desc, section]) => ({ key, title, desc, section })),
          groups: GROUPS.map((g) => ({ key: g[0], title: g[1], desc: g[2], isNew: isNewGroup(g), items: g[3].map(([cmd, d]) => ({ cmd, desc: d, ...(runOf(g[0], cmd) ? { run: runOf(g[0], cmd) } : {}) })) })),
          telegram: {
            auto: TG_AUTO.map(([key, title, desc]) => ({ key, title, desc })),
            groups: tgGroupsOut()
          }
        })

      // Phone <-> VPS hand-over. The phone claims its bot, then sends a heartbeat; while it does, the VPS keeps that bot off.
      case '/api/runner/claim':
      case '/api/runner/beat':
      case '/api/runner/release': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'unauthorized', message: 'Log in again.' })
        const device = String(body.device || req.headers['x-id'] || '').slice(0, 80)
        if (!device) return send(res, 400, { error: 'device', message: 'Device missing.' })
        const key = 'wa:' + n
        if (url.pathname === '/api/runner/claim') {
          if (BOTS_OFF || !isRegistered(n) || readMeta(n)?.disabled || !planOf(n).active) return send(res, 403, { error: 'not_allowed', message: 'This bot cannot run now.' })
          const r = runner.claim(key, device)
          return send(res, r.ok ? 200 : 409, r)
        }
        if (url.pathname === '/api/runner/beat') {
          const r = runner.beat(key, device, body.token)
          return send(res, r.ok ? 200 : 409, r)
        }
        // release: give the bot back and let the VPS start it at once
        if (!runner.release(key, device, body.token)) return send(res, 409, { ok: false, reason: 'stale' })
        if (!sessions.has(n) && isRegistered(n) && !readMeta(n)?.disabled && planOf(n).active) startSession(n)
        return send(res, 200, { ok: true })
      }

      // Before linking: can this number start the free trial here? (the app shows "Start free trial" or "Get pairing code")
      case '/api/link/check': {
        const n = cleanNumber(body.number)
        if (!/^\d{9,15}$/.test(n)) return send(res, 200, { ok: true, trial: false })
        const did = String(body.device || body.did || '')
        if (linkCheckLimited(web ? '' : did.slice(0, 80), ip)) return send(res, 429, { error: 'too_many', message: 'Too many checks. Wait a few minutes and try again.' })
        const meta = readMeta(n)
        const state = linkStateOn(n, did, body.phone)
        const p = planOf(n)
        return send(res, 200, {
          ok: true, number: n, state,
          trial: false,   // linking is free, there is no free day to start
          trialHours: Math.round(TRIAL_MS / 3600_000),
          banned: isBanned(n), disabled: !!meta?.disabled,
        })
      }

      // Number eka dila pairing code eka ganna
      case '/api/pair': {
        if (BOTS_OFF) return send(res, 503, { error: 'bots_off', message: BOTS_OFF_MSG })
        if (readMeta(cleanNumber(body.number))?.disabled) return send(res, 403, { error: 'disabled', message: 'The bot for this number was turned off by the Shamzzz team.' })
        if (isBanned(cleanNumber(body.number))) return send(res, 403, { error: 'banned', message: 'This number is blocked from using the bot.' })
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = cleanNumber(body.number)
        if (!/^\d{9,15}$/.test(n)) return send(res, 400, { error: 'bad_number', message: 'Enter the number with its country code, like 94711234567.' })
        if (sharedLimited('pair', ip, body.did || n)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' })
        // one number for itself: its owner's phone may not be filled with codes from many other phones
        if (rateLimited('pairn:' + n, 10)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' })
        if (deviceRateLimited(String(body.did || '').slice(0, 80))) return send(res, 429, { error: 'too_many', message: 'Too many linking attempts from this phone. Wait a while and try again.' })

        const meta = readMeta(n)
        const existing = sessions.get(n)
        const owns = meta && (meta.acc ? meta.acc === body[ACC] : tokenOk(n, meta, body.token))

        // Dan link wela thiyena number ekak – token eka thiyena kenata witharai
        if (isRegistered(n)) {
          if (owns) return send(res, 200, { status: existing?.status || 'connected', token: meta.token })
          return send(res, 409, { error: 'already_linked', message: 'A bot is already linked to this number. Unlink it from the phone that linked it first.' })
        }

        // a second and a third number are in Premium; numbers that are linked already stay as they are
        if (isAcc(body[ACC]) && !hasProDevice(body[ACC]) && !accountPro(req) && otherNumbers(body[ACC], n)) {
          return send(res, 402, { error: 'need_premium', message: 'One number is in your plan. Get Premium for up to 3 numbers, or unlink the other one first.' })
        }

        // switched off in Shamar, or as many bots as Shamar allows are connected (a new code for the same number is not one more)
        if (!platformOn('wa') || platformFull('wa', existing ? 1 : 0)) return send(res, 503, { error: 'full', message: FULL_MSG })

        // 1 day free, then a bot key. did is required for a brand-new number: linkState()'s device-limit
        // and device_used checks are both silently skipped when did is empty, so a client that simply
        // omits it would get a free trial with no device-limit enforcement at all.
        const did = String(body.did || '').slice(0, 80)
        if (!did) return send(res, 400, { error: 'no_device', message: 'Could not read this phone\'s device id. Please update the app and try again.' })
        // The plan belongs to the PHONE. A phone can unlink and link any number as often as it wants: no limit.
        const ls = linkStateOn(n, did, body.phone)
        bindDevice(did, n)   // this phone now holds this number (also lets it pay for a plan before linking)
        if (ls === 'need_key') return send(res, 402, { error: 'need_key', message: 'Your free trial has ended. Buy a plan to continue.' })

        if (existing) existing.stop()
        wipeKeepingArchive(path.join(SESSIONS_DIR, n), n)

        const token = crypto.randomBytes(24).toString('hex')
        // record that the user accepted the linking terms, with the time
        const agreedAt = body.agreed ? (Number(body.agreedAt) > 0 ? Number(body.agreedAt) : Date.now()) : 0
        writeMeta(n, { token, created: Date.now(), device: String(body.phone || '').slice(0, 64), did, agreedAt, ...(body[ACC] ? { acc: body[ACC] } : {}), ...(web ? { web: true } : {}) })
        const s = startSession(n)
        const code = await waitForCode(s)
        if (!code) {
          s.stop()
          sessions.delete(n)
          return send(res, 422, { error: 'no_code', message: "Couldn't get a code from WhatsApp. Check the number and try again." })
        }
        countLink(did, n)   // a code was handed out (only remembered: there is no limit on links)
        return send(res, 200, { status: 'pairing', code, token, expiresIn: 180, pairLeft: pairLeft(s) })
      }

      // "Cancel" under the pairing code: the code stops working and another number can be typed. Never unlinks a bot that is linked.
      case '/api/pair/cancel': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (isRegistered(n) || s?.status === 'connected') return send(res, 409, { error: 'linked', message: 'This number is already linked.' })
        s?.stop()
        sessions.delete(n)
        wipeKeepingArchive(path.join(SESSIONS_DIR, n), n)
        console.log(`[${n}] pairing cancelled`)
        return send(res, 200, { ok: true })
      }

      // Bot eka connect da, settings mokakda
      case '/api/status': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        linkAccountNumber(req, n)
        // token older than 30 days: hand the new app a fresh one
        let newToken
        const m0 = readMeta(n)
        if (wantsRot && m0 && Date.now() - (m0.tokenAt || m0.created || 0) > TOKEN_TTL) {
          m0.prevToken = m0.token; m0.rotatedAt = Date.now()
          m0.token = crypto.randomBytes(24).toString('hex'); m0.tokenAt = Date.now()
          writeMeta(n, m0); newToken = m0.token
        }
        const out = (o) => send(res, 200, { ...o, toolsOff: toolsOffFor(n), freeTools: freeToolsFor(n), proTools: globalPro, pro: isPro(n, req, body), feats: featsOut(featsFor(n, String(body.device || body.did || '').slice(0, 80)), isPro(n, req, body)), ...(newToken ? { newToken } : {}) })
        if (readMeta(n)?.disabled) return out({ status: 'disabled' })
        // the account that holds this bot has Pro, the number still sits on another account's (or an old phone's) record:
        // it comes over, else the app says Pro in Settings and "plan ended" on the bot
        const mine = body[ACC]
        if (mine && readMeta(n)?.acc === mine && planOf(n).locked && (accountPro(req) || hasProDevice(mine) || 'wa' in packageOfDevice(mine))) claimNumber(n, mine)
        const plan = { ...planOf(n), now: Date.now() }
        const s = sessions.get(n)
        if (!plan.active && isRegistered(n)) return out({ status: 'need_key', plan })
        if (!s) return out({ status: isRegistered(n) ? 'offline' : 'not_linked', plan })
        // a friend invited this phone and its bot is now really linked: the friend gets a Telegram key (once)
        if (s.status === 'connected' && body.device && deviceNumber(String(body.device)) === n) {
          onDeviceLinked(String(body.phone), n)
          if (!body[ACC] || accountTrialOn(accountEmailOf(req), body.phone)) applyDeviceTrialToNumber(String(body.phone), n)   // this device's signup Pro trial (if any) also reaches this number
        }
        return out({
          plan,
          status: s.status,
          code: s.code,
          ...(s.status === 'pairing' ? { pairLeft: pairLeft(s) } : {}),
          uptime: s.uptime(),
          name: s.sock?.user?.name || '',
          number: n,
          settings: publicSettings(s),
          stats: await soft(s, 'stats'),
          texts: await soft(s, 'texts')
        })
      }

      // Free day: ads balanna kalin / balala iwara unama
      case '/api/trial/start':
      case '/api/trial/claim': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = cleanNumber(body.number)
        if (!/^\d{9,15}$/.test(n)) return send(res, 400, { error: 'bad_number', message: 'Enter the number with its country code, like 94711234567.' })
        const did = String(body.did || '').slice(0, 80)
        if (url.pathname === '/api/trial/start') {
          if (linkState(n, did) === 'need_key') return send(res, 402, { error: 'need_key', message: 'The free day was already used. Choose a plan to continue.' })
          adsStart(n)
          return send(res, 200, { ok: true, ads: TRIAL_ADS })
        }
        const out = adsClaim(n, did, body.ads)
        return send(res, out.ok ? 200 : 400, out)
      }

      // The plan of THIS PHONE (Pro belongs to the phone, not to a number): the app shows PRO badges / tools from it, also with no number linked
      case '/api/device/plan': {
        const did = String(body.did || body.device || req.headers['x-id'] || '').slice(0, 80)
        if (!did) return send(res, 400, { error: 'no_device', message: 'Device missing.' })
        const own = body[ACC] ? accountOwnPlan(accountEmailOf(req)) : null
        let plan = planOfDevice(did)
        if (plan.type !== 'new') missLang(body[ACC] || did, body.lang)   // only who ever had a plan
        if (own && (!plan.tier || own.until > plan.until)) plan = { ...plan, type: 'paid', active: true, tier: own.tier, until: own.until }
        return send(res, 200, { ok: true, account: !!body[ACC], ...(req.method === 'POST' && body[ACC] ? { bots: { ...accountBots(body[ACC], accountEmailOf(req)), ...(+body.tgu === 1 ? { tgu: tguOf(body[ACC]) } : {}) } } : {}), plan: { ...plan, now: Date.now() }, pro: hasProDevice(did) || !!own, feats: featsOut(Object.keys(packageOfDevice(did)), hasProDevice(did) || !!own), packages: packageOfDevice(did) })
      }

      // The welcome present of a new phone: a random promo code, once.
      case '/api/promo/status':
      case '/api/promo/claim':
      case '/api/promo/check':
      case '/api/promo/code':
      case '/api/promo/offer':
      case '/api/promo/skip': {
        const did = String(body.did || body.device || '').slice(0, 80)
        if (did.length < 8) return send(res, 400, { error: 'no_device', message: 'Device missing.' })
        if (url.pathname === '/api/promo/status') return send(res, 200, { ok: true, ...promoStatus(did), offer: promoOffer(did), ask: codeAsk(body[ACC], body.phone, accountMade(accountEmailOf(req))) })
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        if (url.pathname === '/api/promo/skip') { codeSkip(body[ACC]); return send(res, 200, { ok: true }) }
        if (url.pathname !== '/api/promo/claim' && rateLimited('promo:' + did)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' })
        const take = () => codeTake(body[ACC], body.phone, accountMade(accountEmailOf(req)), body.code)
        let out = url.pathname === '/api/promo/offer' ? offerTake(did, body.code) : url.pathname === '/api/promo/claim' ? promoClaim(did) : url.pathname === '/api/promo/code' ? take() : promoCheck(did, body.code)
        // a new person who pressed Skip can still type the code on the Buy page
        if (url.pathname === '/api/promo/check' && out.error === 'bad_promo') {
          const t = take()
          if (t.ok) out = t.percent > 0 ? promoCheck(did, body.code) : { error: 'no_discount', message: 'Your code was added. It has no discount.' }
          else if (t.error !== 'bad_promo') out = t
        }
        return send(res, out.error ? 400 : 200, out)
      }

      // Free gift: 30 days Pro, once per PHONE. The app shows a Claim card; nothing is given before the person taps it.
      case '/api/gift/status':
      case '/api/gift/claim': {
        const did = String(body.did || body.device || req.headers['x-id'] || '').slice(0, 80)
        if (did.length < 8) return send(res, 400, { error: 'no_device', message: 'Device missing.' })
        // A phone id alone can be made up, so the offer also needs a login: the account of the app, or a number that is really linked.
        // No number has to be linked: Pro starts on the phone itself.
        const no = auth(body, req), giftNo = no && isRegistered(no) ? no : ''
        const g = giftStatus(did, giftNo, mail, body.phone)
        // a browser has no id of its own, so there the offer hangs on a linked number: else every new email would get it again
        if (web && !giftNo && g.available) { g.needLink = true; if (url.pathname === '/api/gift/claim') return send(res, 401, { error: 'need_link', message: 'Link a WhatsApp number first.' }) }
        if (url.pathname === '/api/gift/status') return send(res, 200, { ok: true, ...g })
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        if (!giftNo && !mail) return send(res, 401, { error: 'need_login', message: 'Log in first.' })
        if (g.available && giftLimited(ip)) return send(res, 429, { error: 'too_many', message: 'Too many tries from this network. Try again later.' })
        const out = giftClaim(did, giftNo, mail, body.phone)
        if (out.error) return send(res, out.error === 'already_claimed' || out.error === 'season_over' ? 409 : 400, out)
        giftHits.set(ip, [...(giftHits.get(ip) || []), Date.now()])
        console.log('[gift] claimed by a phone')
        return send(res, 200, out)
      }

      // the gift of a special day: it belongs to the account, once per account, phone and email
      case '/api/drop/status':
        return send(res, 200, dropStatus(body[ACC] || '', String(body.phone || ''), mail))
      case '/api/drop/claim': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        if (!body[ACC]) return send(res, 401, { error: 'need_login', message: 'Log in first.' })
        const out = dropClaim(body.gift, body[ACC], web ? '' : String(body.phone || ''), mail)
        if (out.ok) { const n = deviceNumber(body[ACC]); if (n) claimNumber(n, body[ACC]) }
        return send(res, out.error ? (out.error === 'need_login' ? 401 : 409) : 200, out)
      }

      // the question "what should come next": one vote for each account, phone and email
      case '/api/note':
        return send(res, 200, { ok: true, note: noteNow() })
      case '/api/poll':
        return send(res, 200, pollStatus(body[ACC] || '', String(body.phone || ''), mail))
      case '/api/poll/vote': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const out = pollVote(body.poll, String(body.k || ''), body.text, body[ACC] || '', web ? '' : String(body.phone || ''), mail)
        return send(res, out.error ? (out.error === 'need_login' ? 401 : out.error === 'poll_over' ? 409 : 400) : 200, out)
      }

      // V2Ray: the VPN that runs on Shamar's own VPS (v2ray.js)
      case '/api/v2ray':
        return send(res, 200, v2rayStatus(body[ACC] || '', accountPro(req)))
      case '/api/v2ray/make': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const out = v2rayMake(body[ACC] || '', body, accountPro(req))
        return send(res, out.error ? (out.error === 'need_login' ? 401 : out.error === 'off' ? 409 : 400) : 200, out)
      }

      // Plans (prices) the app shows
      case '/api/offers':
        return send(res, 200, { offers: getOffers(), contact: config.FOUNDER.number, ads: TRIAL_ADS })

      // Bot key eka dala dawas add karanawa
      case '/api/redeem': {
        if (ios) return send(res, 410, { error: 'gone', message: 'Buy a package in the app.' })
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = cleanNumber(body.number)
        if (!/^\d{9,15}$/.test(n)) return send(res, 400, { error: 'bad_number', message: 'Enter the number with its country code, like 94711234567.' })
        if (rateLimited('k:' + ip)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' })
        const out = redeem(n, body.key, String(body.did || body.device || req.headers['x-id'] || '').slice(0, 80))
        if (out.error) return send(res, 400, out)
        const meta = readMeta(n)
        if (isRegistered(n) && !sessions.has(n) && !meta?.disabled) startSession(n)
        return send(res, 200, { ...out, plan: { ...out.plan, now: Date.now() } })
      }

      // Account-level privacy consent for Local Team chat viewing and replies.
      case '/api/chat-access/consent': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const meta = readMeta(n) || {}
        if (req.method === 'POST') {
          const action = String(body.action || '')
          const now = Date.now()
          const consent = meta.chatAccessConsent || {}
          if (action === 'agree') {
            const next = { granted: true, grantedAt: consent.grantedAt || now, updatedAt: now, version: 1 }
            const audit = Array.isArray(meta.chatAccessAudit) ? meta.chatAccessAudit : []
            audit.push({ action: 'granted', at: now, source: 'in_app_first_launch' })
            writeMeta(n, { ...meta, chatAccessConsent: next, chatAccessAudit: audit.slice(-100) })
            return send(res, 200, { ok: true, consent: next })
          }
          return send(res, 400, { error: 'bad_action' })
        }
        return send(res, 200, { ok: true, consent: meta.chatAccessConsent || { granted: false } })
      }

      // Busy mode, auto replies, scheduled messages (app → Bot tools)
      case '/api/chat-access/requests': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const meta = readMeta(n) || {}
        const now = Date.now()
        const reqs = Array.isArray(meta.chatAccessRequests) ? meta.chatAccessRequests : []
        // Expire old approvals and requests automatically.
        for (const r of reqs) {
          if (r.status === 'approved' && Number(r.expiresAt || 0) <= now) r.status = 'expired'
          if (r.status === 'pending' && now - Number(r.createdAt || 0) > 24 * 3600_000) r.status = 'expired'
        }
        if (req.method === 'POST') {
          const id = String(body.id || '')
          const decision = String(body.decision || '')
          const r = reqs.find(x => x.id === id && x.status === 'pending')
          if (!r) { writeMeta(n, { ...meta, chatAccessRequests: reqs }); return send(res, 404, { error: 'request_gone', message: 'This request is no longer available.' }) }
          if (decision === 'approve') { r.status = 'approved'; r.approvedAt = now; r.expiresAt = now + 60 * 60_000 }
          else if (decision === 'deny') { r.status = 'denied'; r.decidedAt = now }
          else return send(res, 400, { error: 'bad_decision' })
          writeMeta(n, { ...meta, chatAccessRequests: reqs })
          return send(res, 200, { ok: true, request: r })
        }
        writeMeta(n, { ...meta, chatAccessRequests: reqs })
        const pending = reqs.filter(x => x.status === 'pending').sort((a,b) => b.createdAt-a.createdAt)[0] || null
        const active = reqs.filter(x => x.status === 'approved' && x.expiresAt > now).sort((a,b) => b.expiresAt-a.expiresAt)[0] || null
        return send(res, 200, { ok: true, pending, active, requests: reqs.slice(-10).reverse() })
      }
      case '/api/chats': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const locked = body.locked === true || body.locked === '1'
        const archived = body.archived === true || body.archived === '1'
        if (body.live === '1') s.listOpen?.().catch(() => {})
        const list = async () => unchanged(body.rev, { chats: (await s.chats(locked, archived)), lockedCount: (await s.lockedCount()), archivedCount: (await s.archivedCount()) })
        // held open until something changes, so "typing…", new messages and statuses show up at once
        // (`hold`: the app already shows a list. App 1.1.7 sends `wait` also while its page is still empty, so that one is answered soon.)
        const until = Date.now() + (body.hold ? Math.min(20, Math.max(0, Number(body.hold) || 0)) : Math.min(2, Math.max(0, Number(body.wait) || 0))) * 1000
        let out = await list(), left = false, cancel = () => {}
        res.once('close', () => { left = true; cancel() })
        while (out.same && !left && s.waitChange && Date.now() < until) {
          if (!await s.waitChange(until - Date.now(), (f) => { cancel = f })) break
          out = await list()
        }
        if (res.destroyed) return
        if (sessions.get(n) !== s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        return send(res, 200, out)
      }
      // notifications on this phone: which ones, or off
      case '/api/push/phone': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n), dev = String(body.phone || body.device || '')
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        if (!okPhone(dev)) return send(res, 400, { error: 'no_device' })
        if (body.on === false) { await s.pushOff(dev); return send(res, 200, { ok: true }) }
        const key = await s.pushSet(dev, { msg: body.msg !== false, grp: body.grp !== false, txt: body.txt !== false, onl: body.onl !== false, token: String(body.token2 || ''), acc: String(body[ACC] || '') })
        // for the Test button: how far the last message got on its way to this phone
        const way = await Promise.resolve().then(() => s.pushState(dev)).catch(() => null)
        return send(res, 200, { ok: true, n, key, ...(way ? { way: { ...way, open: chatsOpenFor(n, [[dev, body[ACC] || '']]), now: Date.now() } } : {}) })
      }
      case '/api/chat/mute': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        if (!body.jid) return send(res, 400, { error: 'no_jid' })
        return send(res, 200, { ok: true, ...(await s.muteChat(String(body.jid).slice(0, 100), Number(body.hours) || 0)) })
      }
      case '/api/chat/archive': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const jid = String(body.jid || '')
        if (!jid) return send(res, 400, { error: 'no_jid' })
        let r
        try { r = await s.archiveChat(jid, body.on !== false) } catch { return send(res, 500, { error: 'failed', message: 'Could not archive this chat.' }) }
        return send(res, 200, { ok: true, synced: r?.synced === true })
      }
      case '/api/media': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        try {
          const r = body.thumb ? await s.thumb?.(body.id) : await s.media(body.id)
          if (!r) return send(res, 404, { error: 'gone', message: 'This file is no longer available.' })
          return sendBytes(req, res, ios ? await forIphone({ data: r.buf, mime: r.mime }) : { data: r.buf, mime: r.mime })
        } catch (e) {
          return send(res, e.message === 'too_big' ? 413 : 500, { error: 'failed', message: e.message === 'too_big' ? 'This video is too big to open here.' : 'Could not open this file. It may be too old.' })
        }
      }
      case '/api/presence/mode': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const hidden = async () => (s.hiddenOnline ? (await s.hiddenOnline()) : [])
        if (req.method === 'POST') {
          // Carried on this existing route (not a new path) so it isn't treated as an unknown endpoint.
          const win = (body.from != null && body.to != null) ? { from: Number(body.from), to: Number(body.to) } : null
          if (body.alertAdd || body.alertRemove) {
            if (!s.setOnlineAlert || !(await s.setOnlineAlert(String(body.alertAdd || body.alertRemove), !!body.alertAdd, win))) return send(res, 400, { error: 'bad_jid' })
            return send(res, 200, { ok: true, ...(await s.presence()), hidden: await hidden() })
          }
          if (body.favWindow) {
            if (!s.setAlertWindow || !(await s.setAlertWindow(String(body.favWindow), win))) return send(res, 400, { error: 'bad_jid' })
            return send(res, 200, { ok: true, ...(await s.presence()), hidden: await hidden() })
          }
          if (body.favClearHistory) { s.clearAlertHistory && (await s.clearAlertHistory()); return send(res, 200, { ok: true, ...(await s.presence()), hidden: await hidden() }) }
          if (body.favNumber) {
            try {
              await s.addFavNumber(String(body.favNumber).slice(0, 20), win)
              return send(res, 200, { ok: true, ...(await s.presence()), hidden: await hidden() })
            } catch (e) {
              const m = { bad_number: 'That number does not look right. Add the country code, e.g. +94 71 234 5678.',
                not_on_whatsapp: 'This number is not on WhatsApp.', not_connected: 'Your linked WhatsApp is reconnecting. Try again shortly.' }
              return send(res, e.message === 'not_connected' ? 409 : 400, { error: e.message, message: m[e.message] || 'Could not add this number.' })
            }
          }
          if (body.alertMode || body.alertToken || body.alertKinds) {
            await s.setAlertConfig({ mode: String(body.alertMode || ''), token: String(body.alertToken || ''), kinds: body.alertKinds && typeof body.alertKinds === 'object' ? body.alertKinds : null })
            return send(res, 200, { ok: true, ...(await s.presence()), hidden: await hidden() })
          }
          if (body.hide) {
            if (!s.addHiddenOnline || !(await s.addHiddenOnline(String(body.hide)))) return send(res, 400, { error: 'bad_jid' })
            return send(res, 200, { ok: true, trackOnline: (await s.presence()).trackOnline, hidden: await hidden() })
          }
          if (body.unhide) {
            s.removeHiddenOnline && (await s.removeHiddenOnline(String(body.unhide)))
            return send(res, 200, { ok: true, trackOnline: (await s.presence()).trackOnline, hidden: await hidden() })
          }
          return send(res, 200, { ok: true, ...(await s.setPresenceMode(body.online === true || body.online === 'true')), hidden: await hidden() })
        }
        return send(res, 200, { ok: true, ...(await s.presence()), hidden: await hidden() })
      }
      case '/api/presence': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        if (req.method === 'POST') {
          try {
            await s.watchPresence(String(body.jid || '').slice(0, 100))
            return send(res, 200, { ok: true, ...(await s.presence()) })
          } catch (e) {
            const code = e.message === 'not_connected' ? 409 : e.message === 'not_a_contact' ? 400 : 502
            const message = e.message === 'not_connected'
              ? 'Your linked WhatsApp is reconnecting. Try again when it is connected.'
              : e.message === 'not_a_contact' ? 'Choose a private contact from your WhatsApp contacts.'
              : 'WhatsApp did not accept the presence request. Try again shortly.'
            return send(res, code, { error: e.message || 'presence_failed', message })
          }
        }
        if (req.method !== 'GET') return send(res, 405, { error: 'method' })
        return send(res, 200, { ok: true, ...(await s.presence()) })
      }
      case '/api/calls':
      case '/api/statuses': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        return send(res, 200, url.pathname === '/api/calls' ? { ok: true, calls: (await s.calls()) } : unchanged(body.rev, { statuses: (await s.statuses()) }))
      }
      case '/api/viewonce/delete': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        if (!s.viewOnceDelete || !(await s.viewOnceDelete(String(body.id || '')))) return send(res, 404, { error: 'gone', message: 'Already removed.' })
        return send(res, 200, { ok: true })
      }
      case '/api/viewonce': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        return send(res, 200, { ok: true, items: s.viewOnceList ? (await s.viewOnceList()) : [] })
      }
      case '/api/language': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        if (body.lang) {
          if (!s.setLanguage || !(await s.setLanguage(String(body.lang)))) return send(res, 400, { error: 'bad_language' })
          return send(res, 200, { ok: true, lang: body.lang })
        }
        return send(res, 200, { ok: true, ...(s.language ? (await s.language()) : { lang: null, langs: [], labels: {} }) })
      }
      case '/api/hide-online': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        if (req.method === 'POST') {
          if (body.add) {
            if (!s.addHiddenOnline || !(await s.addHiddenOnline(String(body.add)))) return send(res, 400, { error: 'bad_jid' })
          } else if (body.remove) {
            s.removeHiddenOnline && (await s.removeHiddenOnline(String(body.remove)))
          }
        }
        return send(res, 200, { ok: true, hidden: s.hiddenOnline ? (await s.hiddenOnline()) : [] })
      }
      case '/api/report': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        return send(res, 200, { ok: true, report: (await s.report(body.period === 'week' ? 'week' : 'day')) })
      }
      // Number checker: offline facts about a number + (if the bot is running) its WhatsApp business profile + scam reports.
      case '/api/numinfo': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const info = parseNumber(body.target ?? body.number)
        if (!info.valid) return send(res, 200, { ok: true, valid: false, ...info })
        const myCountry = parseNumber(n).country?.dial || null
        const foreign = !!(info.country?.dial && myCountry && info.country.dial !== myCountry)
        let wa = null
        const s = sessions.get(n)
        if (s) { try { wa = await s.numInfo(info.e164) } catch (e) { wa = { error: e?.message === 'not_connected' ? 'not_connected' : 'lookup_failed' } } }
        const scam = scamOf(info.e164)
        const onWa = wa && typeof wa.onWa === 'boolean' ? wa.onWa : null
        const risk = riskOf({ scamReports: scam.reports, onWa, business: !!wa?.business, verified: !!wa?.verified, foreign })
        return send(res, 200, { ok: true, ...info, foreign, whatsapp: wa, scam, risk })
      }
      case '/api/chatvideo': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        try { return send(res, 200, { ok: true, video: (await makeChatVideo({ who: n, frames: body.frames, steps: body.steps, sound: body.sound !== false })).toString('base64') }) }
        catch (e) {
          const c = CV_TEXT[e?.cv] ? e.cv : 'bad'
          if (!e?.cv) console.log('[chatvideo] ' + String(e?.message || e).slice(0, 120))
          return send(res, c === 'busy' ? 429 : c === 'no_ffmpeg' ? 503 : 400, { error: 'cv_' + c, message: CV_TEXT[c] })
        }
      }
      // Voice changer: hear your own recording in another voice (GET = the voices)
      case '/api/voice/try': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        if (req.method !== 'POST') return send(res, 200, { ok: true, voices: Object.entries(VOICES).map(([key, v]) => ({ key, name: v[0] })) })
        try { return send(res, 200, { ok: true, audio: (await changeVoice(Buffer.from(String(body.audio || ''), 'base64'), String(body.voice || ''))).toString('base64') }) }
        catch (e) { return send(res, e?.message === 'busy' ? 429 : 400, { error: 'voice', message: e?.message === 'busy' ? 'Busy right now. Try again in a moment.' : 'That recording could not be used. Record it again.' }) }
      }
      // Anyone (free users too) may flag a number as a scam - it protects the whole community. One report per phone.
      case '/api/numinfo/report': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const info = parseNumber(body.target ?? body.number)
        if (!info.valid) return send(res, 400, { error: 'bad_number', message: 'Enter a valid number with its country code.' })
        const device = String(body.device || body.did || '').slice(0, 80)
        const out = reportScam(info.e164, device, body.reason)
        if (out.error) return send(res, 400, out)
        return send(res, 200, { ok: true, reports: out.reports })
      }
      case '/api/blocked': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        try {
          if (req.method === 'POST' && body.block) await s.setBlock(String(body.block), true)
          else if (req.method === 'POST' && body.unblock) await s.setBlock(String(body.unblock), false)
          return send(res, 200, { ok: true, blocked: await s.blocked() })
        } catch (e) { return send(res, 500, { error: 'failed', message: 'Could not update the block list. Please try again.' }) }
      }
      case '/api/chat': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const jid = String(body.jid || '')
        if (!jid) return send(res, 400, { error: 'no_jid' })
        if (body.watch !== undefined && body.watch !== null) {
          if (!(await s.setChatWatch(jid, body.watch === true || body.watch === 'true' || body.watch === 1 || body.watch === '1'))) return send(res, 400, { error: 'bad_jid', message: 'Alerts work for one-to-one chats only.' })
        }
        if (body.read) (await s.readChat(jid))
        const hold = Math.min(25, Math.max(0, Number(body.wait) || 0))
        if (hold && s.waitChat && typeof body.rev === 'string') {
          const r = await s.waitChat(jid, body.limit, body.rev.slice(0, 40), hold * 1000, (f) => res.once('close', f))
          if (res.destroyed) return
          if (sessions.get(n) !== s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
          return send(res, 200, { ok: true, ...r })
        }
        return send(res, 200, { ok: true, ...(await s.chatMsgs(jid, body.limit)) })
      }
      case '/api/profile/photo': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        try {
          const t0 = Date.now()
          const photo = await s.profilePhoto(String(body.jid || '').slice(0, 100))
          console.log('[photo] req', String(body.jid || '').slice(0, 30), photo ? `ok ${photo.mime} ${photo.buf.length}B` : 'none', `${Date.now() - t0}ms`)
          if (!photo) { console.log('[photo] none for', String(body.jid || '').slice(0, 40)); return send(res, 404, { error: 'no_photo', message: 'This contact has no visible profile photo.' }) }
          res.writeHead(200, { 'Content-Type': photo.mime, 'Content-Length': photo.buf.length, 'Cache-Control': 'private, max-age=600' })
          return res.end(photo.buf)
        } catch (e) {
          console.log('[photo] request failed:', e?.name || 'Error')
          const code = e.message === 'not_connected' ? 409 : e.message === 'bad_jid' ? 400 : 502
          return send(res, code, { error: e.message || 'photo_failed', message: e.message === 'not_connected' ? 'Your linked WhatsApp is reconnecting.' : 'Could not load this profile photo right now.' })
        }
      }
      case '/api/photos': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        return send(res, 200, { ok: true, ...(await s.photoVersions(body.jids, body.open === true)) })
      }
      case '/api/chat/seen': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        if (body.on === true) (await s.allowChatOnline())
        if (typeof body.show === 'boolean' || body.show === '?') return send(res, 200, { ok: true, show: await s.chatOnline(body.show === '?' ? undefined : body.show) })
        if (body.typing) { try { await s.typing(String(body.jid || '').slice(0, 100), String(body.typing)) } catch {} return send(res, 200, { ok: true }) }
        try { return send(res, 200, { ok: true, ...(await s.seen(String(body.jid || '').slice(0, 100))) }) }
        catch { return send(res, 400, { error: 'bad_jid' }) }
      }
      case '/api/profile': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        try { return send(res, 200, { ok: true, ...(await s.profile(String(body.jid || '').slice(0, 100))) }) }
        catch (e) { return send(res, e.message === 'not_connected' ? 409 : 502, { error: 'failed', message: e.message === 'bad_jid' ? 'Groups have no last seen.' : e.message === 'not_connected' ? 'Your linked WhatsApp is reconnecting.' : 'Could not load this profile right now.' }) }
      }
      case '/api/deleted': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        if (body.me === true || body.me === '1') {
          if (req.method === 'POST' && body.clear === true) (await s.clearDeletedForMe())
          return send(res, 200, { ok: true, deleted: (await s.deletedForMe()) })
        }
        return send(res, 200, { ok: true, deleted: (await s.deleted()) })
      }
      case '/api/chat/older': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const jid = String(body.jid || '')
        if (!jid) return send(res, 400, { error: 'no_jid' })
        try { await s.loadOlder(jid); return send(res, 200, { ok: true }) }
        catch (e) { return send(res, 400, { error: 'older_failed', message: 'Could not ask your phone. Keep WhatsApp open on it and try again.' }) }
      }
      case '/api/chat/send': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const jid = String(body.jid || ''); const text = String(body.text || '').trim()
        if (!jid) return send(res, 400, { error: 'no_jid' })
        if (!text) return send(res, 400, { error: 'empty', message: 'Write a message first.' })
        try { await s.sendText(jid, text, body.reply ? String(body.reply).slice(0, 80) : undefined, body.card !== false) } catch { return send(res, 502, { error: 'send_failed', message: 'WhatsApp could not send this message. Please try again.' }) }
        return send(res, 200, { ok: true, ...(await s.chatMsgs(jid)) })
      }
      case '/api/chat/tr': {   // a chat in two languages
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        return send(res, ...(await trRoute(body, n)))
      }
      case '/api/chat/react': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s?.reactMsg) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const jid = String(body.jid || '').slice(0, 100); const mid = String(body.id || '').slice(0, 80)
        if (!jid || !mid) return send(res, 400, { error: 'no_jid' })
        try { await s.reactMsg(jid, mid, typeof body.emoji === 'string' ? body.emoji : '') }
        catch (e) {
          if (e.message === 'gone') return send(res, 404, { error: 'gone', message: 'This message is not available any more.' })
          if (e.message === 'bad_emoji') return send(res, 400, { error: 'bad_emoji', message: 'Choose one emoji.' })
          return send(res, 502, { error: 'send_failed', message: 'WhatsApp could not do this. Please try again.' })
        }
        return send(res, 200, { ok: true, ...(await s.chatMsgs(jid)) })
      }
      case '/api/search': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s?.search) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        return send(res, 200, { ok: true, ...(await s.search(String(body.q || '').slice(0, 100))) })
      }
      // a command tapped in the app: it is written in the owner's own chat, the answer comes there too
      case '/api/command/run': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s?.runCommand) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const text = String(body.text || '').replace(/[\u0000-\u001f]/g, ' ').trim().slice(0, 500)
        if (!mayRun(text)) return send(res, 400, { error: 'bad_command', message: 'This command cannot be started from here.' })
        if (Date.now() - (s.ranAt || 0) < 2500) return send(res, 429, { error: 'slow', message: 'Too fast. Wait a few seconds.' })
        s.ranAt = Date.now()
        let sent
        try { sent = await s.runCommand(text, body.to) } catch (e) {
          if (e.message === 'too_many') return send(res, 400, { error: 'too_many_to', message: 'You can choose 5 chats at a time.' })
          if (e.message === 'no_target') return send(res, 400, { error: 'no_jid', message: 'Choose a chat.' })
          return e.message === 'not_running' ? send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
            : send(res, 502, { error: 'send_failed', message: 'WhatsApp could not send this message. Please try again.' })
        }
        return send(res, 200, { ok: true, jid: `${n}@s.whatsapp.net`, sent })
      }
      case '/api/chat/forward': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s?.forwardMsg) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const jid = String(body.jid || '').slice(0, 100); const mid = String(body.id || '').slice(0, 80)
        if (!jid || !mid) return send(res, 400, { error: 'no_jid' })
        let r
        try { r = await s.forwardMsg(jid, Array.isArray(body.ids) && body.ids.length ? body.ids.slice(0, 30).map((x) => String(x).slice(0, 80)) : mid, body.to, String(body.caption || '')) }
        catch (e) {
          if (e.message === 'gone') return send(res, 404, { error: 'gone', message: 'This message cannot be forwarded.' })
          if (e.message === 'no_media') return send(res, 404, { error: 'no_media', message: 'The photo or file of this message is not available any more.' })
          if (e.message === 'too_many') return send(res, 400, { error: 'too_many_to', message: 'You can forward to 5 chats at a time.' })
          if (e.message === 'shut') return send(res, 403, { error: 'admins_only', message: SHUT_SAYS.admins })
          if (e.message === 'no_target') return send(res, 400, { error: 'no_jid', message: 'Choose a chat.' })
          return send(res, 502, { error: 'send_failed', message: 'WhatsApp could not send this message. Please try again.' })
        }
        return send(res, 200, { ok: true, ...r })
      }
      case '/api/chat/edit':
      case '/api/chat/delete': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const jid = String(body.jid || ''); const mid = String(body.id || '').slice(0, 80)
        if (!jid || !mid) return send(res, 400, { error: 'no_jid' })
        try {
          if (url.pathname === '/api/chat/edit') await s.editMsg(jid, mid, String(body.text || ''))
          else await s.deleteMsg(jid, mid)
        } catch (e) {
          if (e.message === 'too_old') return send(res, 400, { error: 'too_old', message: 'WhatsApp only allows editing a message for 15 minutes.' })
          if (e.message === 'not_yours') return send(res, 403, { error: 'not_yours', message: 'You can only change your own text messages.' })
          if (e.message === 'empty') return send(res, 400, { error: 'empty', message: 'Write a message first.' })
          return send(res, 502, { error: 'send_failed', message: 'WhatsApp could not do this. Please try again.' })
        }
        return send(res, 200, { ok: true, ...(await s.chatMsgs(jid)) })
      }
      case '/api/chat/send-media': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const jid = String(body.jid || '')
        if (!jid) return send(res, 400, { error: 'no_jid' })
        try { await s.sendMedia(jid, { kind: String(body.kind || ''), data: body.data, caption: body.caption, secs: body.secs, once: body.once === true, name: body.name, mime: body.mime, reply: body.reply ? String(body.reply).slice(0, 80) : '' }) }
        catch (e) {
          const m = e.message === 'no_ffmpeg' ? 'The server cannot convert voice notes (ffmpeg is missing).' : e.message === 'bad_media' ? 'That file is empty or too big.' : e.message === 'bad_sticker' ? 'That is not a sticker file (.webp).' : 'Could not send this media. Please try again.'
          return send(res, 500, { error: 'send_failed', message: m })
        }
        return send(res, 200, { ok: true, ...(await s.chatMsgs(jid)) })
      }
      case '/api/chat/stickers': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const list = (await s.stickerList())
        const packs = await Promise.resolve(s.stickerPacks?.()).catch(() => null)
        const every = [...new Set([...list, ...(packs || []).flatMap((p) => p.s)])]
        return send(res, 200, { ok: true, stickers: list, sounds: s.stickerSounds ? (await s.stickerSounds(every)) : [], ...(packs ? { packs } : {}) })
      }
      case '/api/chat/save-sticker': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s?.saveSticker) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        if (body.remove) return send(res, 200, { ok: (await s.unsaveSticker(String(body.remove))) })
        try {
          // one that was made in the app: a picture, turned into a sticker here
          if (body.data) return send(res, 200, { ok: true, id: await s.newSticker((await toWebp(Buffer.from(String(body.data), 'base64'))).toString('base64')) })
          return send(res, 200, { ok: true, id: await s.saveSticker(String(body.id || '').slice(0, 80)) })
        }
        catch (e) {
          if (e.message === 'full') return send(res, 409, { error: 'full', message: 'You can keep 200 stickers. Remove some first.' })
          if (body.data) return send(res, 500, { error: 'failed', message: 'The sticker could not be made. Please try again.' })
          return send(res, 404, { error: 'gone', message: 'This sticker is no longer available.' })
        }
      }
      case '/api/chat/sticker-info': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s?.stickerInfo) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        try { return send(res, 200, { ok: true, ...(await s.stickerInfo(String(body.id || '').slice(0, 120))) }) }
        catch { return send(res, 404, { error: 'gone', message: 'This sticker is no longer available.' }) }
      }
      case '/api/chat/sticker-pack': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s?.stickerPack) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const t = (v, l) => String(v ?? '').slice(0, l)
        try { return send(res, 200, { ok: true, ...(await s.stickerPack({ op: t(body.op, 8), pack: t(body.pack, 20), name: t(body.name, 60), id: t(body.id, 120) })) }) }
        catch (e) {
          const why = { full: [409, 'You can keep 200 stickers. Remove some first.'], many_packs: [409, 'You can have 30 packs. Delete one first.'], no_name: [400, 'Write a name for the pack.'], no_pack: [404, 'This pack is no longer there.'] }[e.message] || [404, 'This sticker is no longer available.']
          return send(res, why[0], { error: e.message, message: why[1] })
        }
      }
      case '/api/chat/send-sticker': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const jid = String(body.jid || ''); const mid = String(body.id || '').slice(0, 120)
        if (!jid || !mid) return send(res, 400, { error: 'no_jid' })
        try { await s.sendKeptSticker(jid, mid, body.reply ? String(body.reply).slice(0, 80) : '') }
        catch (e) {
          const m = e.message === 'bad_sticker' ? 'That sticker is no longer kept. Open the chat it came from and try again.' : 'Could not send this sticker. Please try again.'
          return send(res, 500, { error: 'send_failed', message: m })
        }
        return send(res, 200, { ok: true, ...(await s.chatMsgs(jid)) })
      }
      case '/api/chat/send-location': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const jid = String(body.jid || '')
        if (!jid) return send(res, 400, { error: 'no_jid' })
        try { await s.sendLocation(jid, body.lat, body.lng) }
        catch (e) {
          const m = e.message === 'bad_location' ? 'That location is not valid.' : 'Could not send this location. Please try again.'
          return send(res, 500, { error: 'send_failed', message: m })
        }
        return send(res, 200, { ok: true, ...(await s.chatMsgs(jid)) })
      }
      case '/api/chat/send-contact': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const jid = String(body.jid || '')
        if (!jid) return send(res, 400, { error: 'no_jid' })
        try { await s.sendContact(jid, body.name, body.vcard) }
        catch (e) {
          const m = e.message === 'bad_contact' ? 'That contact could not be read.' : 'Could not send this contact. Please try again.'
          return send(res, 500, { error: 'send_failed', message: m })
        }
        return send(res, 200, { ok: true, ...(await s.chatMsgs(jid)) })
      }
      case '/api/chat/send-poll': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const jid = String(body.jid || '')
        if (!jid) return send(res, 400, { error: 'no_jid' })
        try { await s.sendPoll(jid, body.name, body.options) }
        catch (e) {
          const m = e.message === 'bad_poll' ? 'A poll needs a question and at least two options.' : 'Could not make this poll. Please try again.'
          return send(res, 500, { error: 'send_failed', message: m })
        }
        return send(res, 200, { ok: true, ...(await s.chatMsgs(jid)) })
      }
      case '/api/chat/contact': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s?.saveContact) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        try { return send(res, 200, { ok: true, name: await s.saveContact(String(body.jid || '').slice(0, 100), body.first, body.last, body.phone !== false) }) } catch (e) {
          if (e.message === 'no_name') return send(res, 400, { error: 'no_name', message: 'Type a name first.' })
          if (e.message === 'bad_jid') return send(res, 400, { error: 'bad_jid', message: 'The phone number of this person is not known, so it cannot be saved.' })
          if (e.message === 'not_connected') return send(res, 409, { error: 'not_connected', message: 'Your linked WhatsApp is reconnecting. Try again shortly.' })
          return send(res, 502, { error: 'failed', message: 'WhatsApp did not save the contact. Try again.' })
        }
      }
      // a group link that was tapped: who it is, and with `join` go in
      case '/api/chat/invite': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s?.inviteInfo) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const link = String(body.link || '').slice(0, 300)
        try { return send(res, 200, { ok: true, ...(body.join === true ? await s.joinByLink(link) : await s.inviteInfo(link)) }) } catch (e) {
          const [code, message] = { bad_link: [400, 'That is not a WhatsApp group link.'], gone: [404, 'This invite link does not work any more.'], not_connected: [409, 'Your linked WhatsApp is reconnecting. Try again shortly.'], slow_down: [429, 'Too many groups at once. Try again a little later.'] }[e.message] || [502, 'Could not join this group. Try again.']
          return send(res, code, { error: e.message === 'gone' ? 'invite_gone' : e.message || 'failed', message })
        }
      }
      // what a link that is being written will look like
      case '/api/chat/link': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s?.linkCard) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const now = Date.now()
        s.cards = (s.cards || []).filter((x) => now - x < 60_000)
        if (s.cards.length >= 30) return send(res, 200, { ok: true, none: true })
        s.cards.push(now)
        return send(res, 200, { ok: true, ...(await s.linkCard(String(body.link || '').slice(0, 2000))) })
      }
      case '/api/chat/leave': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s?.leaveGroup) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        try { await s.leaveGroup(String(body.jid || '').slice(0, 100)) } catch (e) {
          if (e.message === 'not_group') return send(res, 400, { error: 'not_group', message: 'This is not a group.' })
          if (e.message === 'not_running') return send(res, 409, { error: 'not_connected', message: 'Your linked WhatsApp is reconnecting. Try again shortly.' })
          return send(res, 502, { error: 'failed', message: 'WhatsApp did not let you leave the group. Try again.' })
        }
        return send(res, 200, { ok: true })
      }
      case '/api/chat/remove': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const jid = String(body.jid || '')
        if (!jid) return send(res, 400, { error: 'no_jid' })
        try { (await s.removeChat(jid)) } catch { return send(res, 500, { error: 'failed', message: 'Could not delete this chat.' }) }
        return send(res, 200, { ok: true })
      }
      case '/api/chats/clear': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        try { (await s.clearChats()) } catch { return send(res, 500, { error: 'failed', message: 'Could not clear the chats.' }) }
        return send(res, 200, { ok: true })
      }
      case '/api/status/post': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        try { return send(res, 200, { ok: true, ...(await s.postStatus({ kind: String(body.kind || ''), data: body.data, text: body.text, caption: body.caption })) }) }
        catch (e) {
          const m = e.message === 'empty' ? 'Write something first.' : e.message === 'bad_media' ? 'That file is empty or too big.' : e.message === 'not_running' ? 'Your bot is not connected right now.' : 'Could not post this. Please try again.'
          return send(res, 500, { error: 'send_failed', message: m })
        }
      }
      case '/api/status/like': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        try { await s.likeStatus(String(body.jid || ''), String(body.id || ''), body.on !== false) }
        catch (e) { return send(res, 500, { error: 'send_failed', message: e.message === 'gone' ? 'That status has expired.' : 'Could not send this. Please try again.' }) }
        return send(res, 200, { ok: true })
      }
      case '/api/status/reply': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const jid = String(body.jid || ''); const id = String(body.id || '')
        if (!jid || !id) return send(res, 400, { error: 'no_jid' })
        try { await s.replyStatus(jid, id, body.text, body.audio, body.secs) }
        catch (e) {
          const m = e.message === 'empty' ? 'Write a message first.' : e.message === 'gone' ? 'That status has expired.' : e.message === 'no_ffmpeg' ? 'The server cannot convert voice notes (ffmpeg is missing).' : 'Could not send this reply. Please try again.'
          return send(res, 500, { error: 'send_failed', message: m })
        }
        return send(res, 200, { ok: true })
      }
      case '/api/chat/disappear': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const jid = String(body.jid || '')
        if (!jid) return send(res, 400, { error: 'no_jid' })
        try { await s.setDisappear(jid, body.secs) } catch { return send(res, 500, { error: 'send_failed', message: 'Could not change disappearing messages.' }) }
        return send(res, 200, { ok: true })
      }
      case '/api/meme': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const to = body.to ? cleanNumber(body.to) : ''
        if (to && !/^\d{9,15}$/.test(to)) return send(res, 400, { error: 'bad_number', message: 'Enter the number with its country code, like 94711234567.' })
        if (!body.sticker) return send(res, 400, { error: 'no_photo', message: 'Pick a photo first.' })
        try {
          if (web) body.sticker = (await toWebp(Buffer.from(String(body.sticker), 'base64'))).toString('base64')
          const r = await s.sendMeme({ sticker: body.sticker, audio: body.audio, to })
          return send(res, 200, { ok: true, ...r })
        } catch (e) {
          const msg = e.message === 'no_ffmpeg' ? 'The sticker was sent, but the voice could not be made. The bot server needs ffmpeg (pkg install ffmpeg).'
            : e.message === 'bad_sticker' ? 'The sticker could not be read. Please try again.' : 'Could not send. Please try again in a moment.'
          return send(res, 500, { error: 'send_failed', message: msg })
        }
      }
      case '/api/soundsticker/sfx': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        return send(res, 200, { ok: true, sounds: listSfx() })
      }
      case '/api/soundsticker/sfxfile': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const f = sfxFile(body.id)
        if (!f) return send(res, 404, { error: 'gone', message: 'That sound is not on the server.' })
        const snd = { data: fs.readFileSync(f), mime: sfxMime(f) }
        return sendBytes(req, res, ios ? await forIphone(snd) : snd)   // an iPhone only plays from a server that can send parts
      }
      case '/api/soundsticker/list': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        return send(res, 200, { ok: true, stickers: (await s.stickerList()) })
      }
      case '/api/soundsticker': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const to = body.to ? cleanNumber(body.to) : ''
        if (to && !/^\d{9,15}$/.test(to)) return send(res, 400, { error: 'bad_number', message: 'Enter the number with its country code, like 94711234567.' })
        if (!body.media && !body.mid) return send(res, 400, { error: 'no_photo', message: 'Pick a sticker first.' })
        try {
          const r = await s.sendSoundSticker({ media: body.media, mid: body.mid, kind: body.kind === 'video' ? 'video' : 'image', audio: body.audio, sfx: body.sfx, tiktok: body.tiktok, start: Number(body.start) || 0, soundLen: Number(body.soundLen) || 0, clipStart: Number(body.clipStart) || 0, clipLen: Number(body.clipLen) || 0, to })
          return send(res, 200, { ok: true, ...r })
        } catch (e) {
          const m = String(e && e.message || '')
          const msg = m === 'no_ffmpeg' ? 'The bot server needs ffmpeg (pkg install ffmpeg).'
            : m === 'no_audio' ? 'This video has no sound. Pick a sound from the phone or a TikTok link instead.'
            : m === 'bad_audio' ? 'That sound could not be read. Try another file or link.'
            : m === 'bad_link' || m.startsWith('yt-dlp') ? 'The sound could not be taken from that TikTok link. Check the link, or use a sound from the phone.'
            : m === 'too_big' ? 'The sticker is too big to make. Use a smaller photo or a shorter video.'
            : m === 'no_media' ? 'That sticker is no longer on the server. Pick it again.'
            : 'Could not make or send it. Please try again in a moment.'
          return send(res, 500, { error: 'send_failed', message: msg })
        }
      }
      // the Tools page of the web app (webtools.js)
      case '/api/web/tools': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const off = toolsOffFor(n), free = freeToolsFor(n)
        return send(res, 200, { ok: true, tools: webTools(TOOL_LIST, (k) => off.includes(k) ? 'off' : !globalPro.includes(k) || free.includes(k) || canUse(n, req, body, k) ? 'open' : 'locked') })
      }
      // the video goes up as soon as it is picked and is made ready here; "Send" then only names it
      case '/api/videocall/file': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s?.vcall) return send(res, 404, { error: 'not_running', message: VCALL_TEXT.not_running })
        try { return send(res, 200, { ok: true, ...await s.vcall.keep(body.file, vcallMax, { start: url.searchParams.get('start'), len: url.searchParams.get('len') }) }) } catch (e) {
          const known = VCALL_TEXT[e?.message]
          return send(res, known ? 400 : 502, { error: known ? e.message : 'failed', message: known || VCALL_TEXT.failed })
        }
      }
      case '/api/videocall': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s?.vcall) return send(res, 404, { error: 'not_running', message: VCALL_TEXT.not_running })
        try {
          const out = body.stop ? await s.vcall.stop()
            : body.list ? (await s.vcall.list(vcallMax))
            : body.cancel ? await s.vcall.cancel(String(body.cancel))
            : body.at ? await s.vcall.schedule(cleanNumber(body.to), body.videoId ? { id: String(body.videoId) } : body.video, Number(body.at), vcallMax)
            : await s.vcall.start(cleanNumber(body.to), body.videoId ? { id: String(body.videoId) } : body.video, vcallMax)
          return send(res, 200, { ok: true, ...out })
        } catch (e) {
          const known = VCALL_TEXT[e?.message]
          if (!known) console.log(`[${n}] video call failed: ${e?.message || e}`)
          return send(res, known ? 400 : 502, { error: known ? e.message : 'failed', message: known || 'The call did not go through. Try again.' })
        }
      }
      case '/api/tools': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        if (req.method === 'POST') return send(res, 200, { ok: true, ...(await s.setTools(body)) })
        return send(res, 200, { ok: true, ...(await s.tools()) })
      }
      // ---- spy tools and the bulk sender (spytools.js) ----
      case '/api/spy/lock':
      case '/api/spy/unlock':
      case '/api/stego/hide':
      case '/api/stego/read':
      case '/api/stego/send':
      case '/api/boom':
      case '/api/prank':
      case '/api/bulk': {
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const p = url.pathname
        const list = req.method !== 'POST'   // GET = who can be picked
        if (list && !['/api/bulk', '/api/boom', '/api/prank', '/api/stego/send'].includes(p)) return send(res, 405, { error: 'method' })
        try {
          if (p === '/api/spy/lock') return send(res, 200, { ok: true, text: await lockText(body.text, body.password) })
          if (p === '/api/spy/unlock') return send(res, 200, { ok: true, text: await unlockText(body.text, body.password) })
          if (p === '/api/stego/hide') return send(res, 200, { ok: true, photo: (await hideInPhoto(Buffer.from(String(body.photo || ''), 'base64'), body.text, String(body.password || ''))).toString('base64') })
          if (p === '/api/stego/read') return send(res, 200, { ok: true, ...await readFromPhoto(Buffer.from(String(body.photo || ''), 'base64'), String(body.password || '')) })
          const s = sessions.get(n)
          if (!s?.spy) throw new Error('not_running')
          if (list && p !== '/api/bulk') return send(res, 200, { ok: true, people: (await s.spy.people(true)) })
          if (p === '/api/bulk') return send(res, 200, { ok: true, ...(req.method !== 'POST' ? (await s.spy.bulkInfo()) : body.cancel ? (await s.spy.bulkCancel()) : body.state ? (await s.spy.bulkState()) : (await s.spy.bulkStart(body.jids, body.text))) })
          const jid = String(body.jid || '')
          if (!/@(s\.whatsapp\.net|g\.us|lid)$/.test(jid)) throw new Error('no_chat')
          if (p === '/api/stego/send') { await s.sendMedia(jid, { kind: 'document', data: body.photo, name: 'photo.png' }); return send(res, 200, { ok: true }) }
          return send(res, 200, { ok: true, ...(p === '/api/boom' ? await s.spy.boom(jid, body.text, body.secs) : await s.spy.prank(jid)) })
        } catch (e) {
          const known = SPY_TEXT[e?.message]
          return send(res, known ? 400 : 502, { error: known ? e.message : 'failed', message: known || 'That did not work. Please try again.' })
        }
      }

      case '/api/schedule': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        if (body.delete) return send(res, 200, { ok: true, ...(await s.delSchedule(String(body.delete))) })
        const to = cleanNumber(body.to)
        const at = +body.at
        const text = String(body.text || '').trim()
        if (!/^\d{9,15}$/.test(to)) return send(res, 400, { error: 'bad_number', message: 'Enter the number with its country code, like 94711234567.' })
        if (!text) return send(res, 400, { error: 'empty', message: 'Write a message first.' })
        if (!(at > Date.now() - 60_000 && at < Date.now() + 366 * 86400_000)) return send(res, 400, { error: 'bad_time', message: 'Pick a time in the future.' })
        if (((await s.tools()).schedules || []).length >= 50) return send(res, 400, { error: 'full', message: 'You can have 50 scheduled messages at a time.' })
        return send(res, 200, { ok: true, ...(await s.addSchedule(to, text, at)) })
      }

      // App eke switch ekak on/off kala
      case '/api/settings': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running' })
        if (!FEATURE_KEYS.has(body.key)) return send(res, 400, { error: 'bad_key' })
        await s.set(body.key, !!body.value)
        return send(res, 200, { ok: true, settings: publicSettings(s) })
      }

      // WhatsApp manage screen: default welcome / goodbye / rules texts
      case '/api/wa/texts': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running' })
        await s.setTexts({ welcome: body.welcome, goodbye: body.goodbye, rules: body.rules })
        return send(res, 200, { ok: true, texts: (await s.texts()) })
      }

      // Bot eka unlink karanna
      case '/api/logout': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body, req)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const told = await unlinkNumber(n)
        return send(res, 200, { ok: true, loggedOut: true, whatsapp: told })
      }

      // Self-service "free this phone up" when it is stuck tied to a wrong/old number (new SIM,
      // typo the first time, etc). Capped (see plans.js); past the cap, Help Chat / the admin panel.
      case '/api/device/reset': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        if (sharedLimited('dev', ip, body.did || body.device || req.headers['x-id'])) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' })
        const did = String(body.did || body.device || '').slice(0, 80)
        if (!did) return send(res, 400, { error: 'no_device' })
        const r = resetDevice(did)
        if (!r.ok) {
          return send(res, 403, { error: r.reason, message: 'This phone is not tied to a number yet.' })
        }
        return send(res, 200, { ok: true, resetsLeft: r.resetsLeft })
      }

      // ================= Telegram =================
      // Paste a BotFather token → the server starts that bot
      case '/api/tg/link': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        // A Telegram bot is a Pro+ add-on of an already-linked, paid WhatsApp bot — not its own
        // free-standing account — so this needs the same number+token every other call sends.
        // A phone with a Telegram package may add one without a WhatsApp bot.
        const owner = auth(body, req) || ''
        const did = String(body.device || body.did || '').slice(0, 80)
        if (!platformFree('tg') && !(owner ? canUse(owner, req, body, 'tg') : (deviceFeat(did, 'tg') || accountPro(req)))) return send(res, 403, { error: 'need_pro', message: 'Telegram is not in your package. Buy a package that has it.' })
        const botToken = String(body.botToken || '').trim()
        if (!/^\d{5,}:[A-Za-z0-9_-]{30,}$/.test(botToken)) return send(res, 400, { error: 'bad_token', message: "That doesn't look like a bot token. Copy the whole token from @BotFather." })
        if (sharedLimited('dev', ip, body.did || body.device || req.headers['x-id'])) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' })
        let me
        try { me = await getMe(botToken) } catch (e) {
          return send(res, e.code === 401 ? 400 : 502, { error: 'telegram', message: e.code === 401 ? 'Telegram says this token is not valid. Copy it again from @BotFather.' : "Couldn't reach Telegram. Try again." })
        }
        if (BOTS_OFF) return send(res, 503, { error: 'bots_off', message: BOTS_OFF_MSG })
        const id = String(me.id)
        if (tgMeta(id)?.disabled) return send(res, 403, { error: 'disabled', message: 'This bot was turned off by the Shamzzz team.' })
        const old = tgBots.get(id)
        if (!platformOn('tg') || (!old && platformFull('tg'))) return send(res, 503, { error: 'full', message: FULL_MSG })
        if (old) old.stop()
        // whoever has the token controls the bot: new app token + new owner claim
        const appToken = crypto.randomBytes(24).toString('hex')
        const claimCode = crypto.randomBytes(6).toString('hex')
        tgSaveMeta(id, { appToken, botToken, claimCode, username: me.username, name: me.first_name, created: Date.now(), ownerNumber: owner, ownerEmail: accountEmailOf(req), ownerDevice: did })
        const s = startTg(id, botToken, claimCode)
        s.resetOwner(claimCode)
        return send(res, 200, { id, username: me.username, name: me.first_name, token: appToken, claimLink: `https://t.me/${me.username}?start=${claimCode}` })
      }

      case '/api/tg/status': {
        const a = tgAuth(body, req)
        if (!a) return send(res, 401, { error: 'bad_token' })
        if (a.meta.disabled) return send(res, 200, { status: 'disabled', username: a.meta.username, name: a.meta.name })
        const s = tgBots.get(a.id)
        if (!s) return send(res, 200, { status: 'offline', username: a.meta.username, name: a.meta.name })
        return send(res, 200, {
          stats: s.stats(),
          texts: { welcome: s.settings.welcomeText, rules: s.settings.rulesText },
          inlineEnabled: !!s.me?.supports_inline_queries,
          broadcast: s.bcast,
          status: s.status,
          proLocked: !tgProOk(a.id),
          id: a.id,
          username: s.me?.username || a.meta.username,
          name: s.me?.first_name || a.meta.name,
          owner: s.settings.ownerName || null,
          claimLink: s.claimCode && !s.settings.owner ? `https://t.me/${s.me?.username || a.meta.username}?start=${s.claimCode}` : null,
          uptime: s.uptime(),
          settings: tgSettings(s),
          // what the app draws: the switches (with their section) and the command groups
          auto: TG_AUTO.map(([key, title, desc, section]) => ({ key, title, desc, section: section || 'general' })),
          groups: tgGroupsOut()
        })
      }

      // ---- chats of this Telegram bot, read and answered from the app ----
      case '/api/tg/chats': {
        const a = tgAuth(body, req)
        if (!a) return send(res, 401, { error: 'bad_token' })
        const s = tgBots.get(a.id)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        return send(res, 200, { chats: s.chats().slice(0, 1000), enabled: !!s.settings.chatlog, username: s.me?.username || a.meta.username || '', readsGroups: s.me?.can_read_all_group_messages === true })
      }

      case '/api/tg/chat': {
        const a = tgAuth(body, req)
        if (!a) return send(res, 401, { error: 'bad_token' })
        const s = tgBots.get(a.id)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const c = s.chat(String(body.chat || ''))
        if (!c) return send(res, 404, { error: 'not_found', message: 'No messages from this chat yet.' })
        return send(res, 200, c)
      }

      // photos, videos, voice messages and stickers of the chats (?f=<file id>), and the picture of a chat (?chat=<id>)
      case '/api/tg/file':
      case '/api/tg/photo': {
        const a = tgAuth(body, req)
        if (!a) return send(res, 401, { error: 'bad_token' })
        const s = tgBots.get(a.id)
        if (!s) return send(res, 404, { error: 'not_running' })
        const f = await (url.pathname === '/api/tg/photo' ? s.photo(String(body.chat || '')) : s.file(String(body.f || ''))).catch(() => null)
        if (!f) return send(res, 404, { error: 'not_found', message: 'This file is not available.' })
        return sendBytes(req, res, ios ? await forIphone(f) : f)
      }

      // a photo or video from the app, sent as the bot
      case '/api/tg/send-media': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const a = tgAuth(body, req)
        if (!a) return send(res, 401, { error: 'bad_token' })
        const s = tgBots.get(a.id)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const data = Buffer.from(String(body.data || ''), 'base64')
        if (data.length < 100) return send(res, 400, { error: 'empty', message: 'Choose a photo.' })
        try { await s.sendPhoto(String(body.chat || ''), data, String(body.caption || '')) } catch (e) {
          return send(res, e.code === 404 ? 404 : 502, { error: 'telegram', message: e.code === 404 ? 'Unknown chat.' : 'Telegram could not send this message. Please try again.' })
        }
        return send(res, 200, { ok: true, chat: s.chat(String(body.chat), false) })
      }

      case '/api/tg/send': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const a = tgAuth(body, req)
        if (!a) return send(res, 401, { error: 'bad_token' })
        const s = tgBots.get(a.id)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const text = String(body.text || '').trim()
        if (!text) return send(res, 400, { error: 'empty', message: 'Write a message first.' })
        try { await s.sendText(String(body.chat || ''), text) } catch (e) {
          return send(res, e.code === 403 ? 403 : e.code === 404 ? 404 : 502, { error: 'telegram', message: e.code === 403 ? 'This person blocked the bot.' : e.code === 404 ? 'Unknown chat.' : 'Telegram could not send this message. Please try again.' })
        }
        return send(res, 200, { ok: true, chat: s.chat(String(body.chat), false) })
      }

      case '/api/tg/settings': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const a = tgAuth(body, req)
        if (!a) return send(res, 401, { error: 'bad_token' })
        const s = tgBots.get(a.id)
        if (!s) return send(res, 404, { error: 'not_running' })
        if (!TG_KEYS.has(body.key)) return send(res, 400, { error: 'bad_key' })
        await s.set(body.key, !!body.value)
        return send(res, 200, { ok: true, settings: tgSettings(s) })
      }

      case '/api/tg/texts': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const a = tgAuth(body, req)
        if (!a) return send(res, 401, { error: 'bad_token' })
        const s = tgBots.get(a.id)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        s.setTexts(body.welcome, body.rules)
        return send(res, 200, { ok: true })
      }

      case '/api/tg/broadcast': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const a = tgAuth(body, req)
        if (!a) return send(res, 401, { error: 'bad_token' })
        const s = tgBots.get(a.id)
        if (!s) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
        const text = String(body.text || '').trim().slice(0, 4000)
        if (!text) return send(res, 400, { error: 'empty', message: 'Write a message first.' })
        const b = s.broadcast(text, ['users', 'groups'].includes(body.target) ? body.target : 'all')
        if (!b) return send(res, 409, { error: 'busy', message: 'A broadcast is already running.' })
        return send(res, 200, { ok: true, broadcast: b })
      }

      case '/api/tg/logout': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const a = tgAuth(body, req)
        if (!a) return send(res, 401, { error: 'bad_token' })
        const s = tgBots.get(a.id)
        if (s) await s.remove()
        fs.rmSync(path.join(TG_DIR, a.id), { recursive: true, force: true })
        tgBots.delete(a.id)
        return send(res, 200, { ok: true })
      }
    }
    return send(res, 404, { error: 'not_found' })
  } catch (e) {
    if (e?.message === 'not_running' && !res.headersSent) return send(res, 404, { error: 'not_running', message: 'Your bot is not running right now.' })
    console.error('API request failed:', e?.name || 'Error')
    return send(res, 500, { error: 'server', message: 'Something went wrong on the server. Try again.' })
  }
}

runner.initRunner(path.resolve(SESSIONS_DIR, '..'))
initSite(path.resolve(SESSIONS_DIR, '..'))
initGame(path.resolve(SESSIONS_DIR, '..'))
initMiss(path.resolve(SESSIONS_DIR, '..'))

// ---------- extra servers ----------
{
  const DATA_DIR = path.resolve(SESSIONS_DIR, '..'), shut = new Map()
  nodes = createNodes({
    dataDir: DATA_DIR, sessionsDir: path.resolve(SESSIONS_DIR), sessions,
    startHere: (n) => { if (!BOTS_OFF && isRegistered(n) && !readMeta(n)?.disabled) startSession(n) },
    isLinked: isRegistered,
    ctxOf: (n) => {
      const c = shut.get(n)
      if (c && Date.now() - c.at < 12_000) return c.v
      const off = {}
      for (const k of TOOL_KEYS) { const w = toolShut(n, k); if (w) off[k] = w }
      shut.set(n, { at: Date.now(), v: { off } })
      return { off }
    },
    planOf,
    global: () => ({ vcallMax, special: getSpecialNumbers(), joins: getJoinLinks() }),
    onStatus: botStatus,
    onFcm: (token, data) => sendFcm(token, data).catch(() => {}),
    onGone: (n) => wipeKeepingArchive(path.join(SESSIONS_DIR, n), n),
    mayMove: (n) => isRegistered(n) && !readMeta(n)?.disabled && !runner.active('wa:' + n),
    onRefused: (nd) => tellAdmins(`The first bot did not connect on ${nd.name}, so it came back. No bot goes there.`, 'Shamar', 'server'),
    onLost: (nd, many) => tellAdmins(`${nd.name} does not answer. Its ${many} bots run on the main server now.`, 'Shamar', 'server'),
  })
  // A new extra server is written here by the caretaker (root). Never over the internet: who adds a server gets the logins of the bots.
  const box = path.join(DATA_DIR, 'nodes-in.json')
  setInterval(() => {
    let b; try { b = JSON.parse(fs.readFileSync(box, 'utf8')) } catch { return }
    fs.rmSync(box, { force: true })
    const out = b.add ? nodes.add(b.add) : nodes.set(b)
    if (out.error) console.log('nodes: ' + out.error)
  }, 1500).unref()
}

// Server eka restart unama kalin link wela thibba bots okkoma aye start karanawa
for (const n of fs.readdirSync(SESSIONS_DIR)) {
  if (isRegistered(n)) { if (!readMeta(n)?.disabled && planOf(n).active && !runner.active('wa:' + n)) startSession(n) }
  else wipeKeepingArchive(path.join(SESSIONS_DIR, n), n)
}
pruneArchives()
setInterval(pruneArchives, 6 * 3600_000).unref()

for (const id of fs.readdirSync(TG_DIR)) {
  const meta = tgMeta(id)
  if (meta?.botToken && !meta.disabled) startTg(id, meta.botToken, meta.claimCode || null)
}

// Hand-over watcher (every 5s), only for bots a phone has ever claimed:
//  - the phone's lease is fresh  -> the VPS stops its own copy (one runner at a time)
//  - the lease ran out (no heartbeat for 30s) -> the VPS starts the bot itself
setInterval(() => {
  for (const key of runner.keys()) {
    if (!key.startsWith('wa:')) continue
    const n = key.slice(3)
    try {
      if (runner.active(key)) {
        if (sessions.has(n)) { sessions.get(n).stop(); sessions.delete(n); console.log(`[${n}] phone has the bot, VPS stopped it`) }
      } else if (!sessions.has(n) && !BOTS_OFF && isRegistered(n) && !readMeta(n)?.disabled && planOf(n).active) {
        startSession(n); console.log(`[${n}] no phone heartbeat, VPS took the bot over`)
      }
    } catch (e) { console.log(`[${n}] hand-over: ${e?.name || 'Error'}`) }
  }
}, 5000).unref()

watchOps((text) => tellAdmins(text, 'Shamar', 'server'))
initSms({ dataDir: path.resolve(SESSIONS_DIR, '..'), send })
initMailer({ dataDir: path.resolve(SESSIONS_DIR, '..'), send, people: mailPeople })
initExtra({
  helperCode: (email, code) => helperCodeMail(email, code),
  dataDir: path.resolve(SESSIONS_DIR, '..'),
  /** A reported problem also goes to the email set in Shamar. */
  mailReport: (r) => { const to = reportTo(); return to ? reportMail(to, r) : 'none' },
  accountEmail, accountOwnPlan, findAccounts, howto: () => howtoList(GUIDE_BASE).videos || [],
  send, readBody, cleanNumber, readMeta, tokenOk, deviceNumber, clearDeviceResets, deviceResetsLeft, devicesOf, devicesForNumber, getOffers, planOf, addDays, freeDevice: (d) => freeDevice(holderOf(d)), ownerOf, holderOf, accountEmail, accId,
  botName: config.BOT_NAME,
  startIfLinked: (n) => { if (!sessions.has(n) && isRegistered(n) && !readMeta(n)?.disabled) startSession(n) },
  tellAdmins,
  /** For the AI helper of the Help chat: how this customer's own bot is doing (looked up here, never taken from the app). */
  botOfDevice: (d) => {
    const n = deviceNumber(holderOf(d))
    if (!n) return { linked: false }
    return { linked: true, end: String(n).slice(-4), off: !!readMeta(n)?.disabled, status: sessions.get(n)?.status || (isRegistered(n) ? 'stopped' : 'unlinked'), plan: planOf(n) }
  },
  toolsOff: () => TOOL_LIST.filter(([k]) => globalOff.includes(k)).map(([, t]) => t),
  sendFcmTopic, fcmReady,
})

setAccountPhones(accountPhones)
initPlatforms(path.resolve(SESSIONS_DIR, '..'), (k) => (k === 'wa' ? sessions : tgBots).size, MAX_SESSIONS)
initIos(path.resolve(SESSIONS_DIR, '..'))
initGuide(path.resolve(SESSIONS_DIR, '..'))
function noteAccount(acc, title, text, keyed = []) {
  if (!fcmReady()) return
  // a phone with the new app only gets a knock and asks for the words itself; the others get the old one-line notice
  for (const d of new Set(accountPhones(acc))) {
    if (!d) continue
    sendFcmTopic(`dev_${d}`, keyed.includes(d) ? { type: 'zen', at: Date.now() } : { type: 'notice', title, body: text, open: 'zen', at: Date.now() }).catch(() => {})
  }
}
// Premium = everything, Pro = a package with one of the two apps
const planKind = (acc) => !acc ? '' : hasProDevice(acc) || emailPro(accountEmail(acc)) ? 'premium' : Object.keys(packageOfDevice(acc)).some((k) => k === 'wa' || k === 'tg') ? 'pro' : ''
initZen(path.resolve(SESSIONS_DIR, '..'), { send, accountEmail, notify: noteAccount, tellAdmins, musicOpen, planKind })
initMusic(path.resolve(SESSIONS_DIR, '..'), { send, accountEmail, notify: noteAccount, planKind }, zenPeople)
startWatchdog(path.resolve(SESSIONS_DIR, '..'))
initWebPush(path.resolve(SESSIONS_DIR, '..'))
initTgUser(path.resolve(SESSIONS_DIR, '..'))
initMsTr(path.resolve(SESSIONS_DIR, '..'))
startTgPlus({
  allowed: (acc) => platformOn('tg') && (platformFree('tg') || deviceFeat(acc, 'tg') || emailPro(accountEmail(acc))),
  notify: (acc, title, body) => { if (fcmReady()) for (const d of new Set(accountPhones(acc))) if (d) sendFcmTopic(`dev_${d}`, { type: 'notice', title, body, open: 'tg', at: Date.now() }).catch(() => {}) }
})

initRewards({
  dataDir: path.resolve(SESSIONS_DIR, '..'),
  send, cleanNumber, readMeta, tokenOk, holderOf, deviceNumber: (d) => deviceNumber(holderOf(d)), devicesOf, addTime: (n, ms) => addTime(n, ms, true), planOf,
  startIfLinked: (n) => { if (!sessions.has(n) && isRegistered(n) && !readMeta(n)?.disabled) startSession(n) },
})

initAccounts({
  dataDir: path.resolve(SESSIONS_DIR, '..'),
  send, rateLimited, sharedLimited,
  botsOf: (email) => { const b = accountBots(accId(email), email); return [b.wa && 'WhatsApp', b.tg && 'Telegram'].filter(Boolean) },
  // for Shamar's account list: the WhatsApp numbers linked with an account and whether each bot is on
  waState: (n) => (isRegistered(n) ? (readMeta(n)?.disabled ? 'disabled' : runner.active('wa:' + n) ? 'connected' : sessions.get(n)?.status || 'offline') : ''),
})
// the account that holds the bot decides, whatever record the number itself sits on. The owner's own number has a record of
// its own that never moves (claimNumber leaves it alone), so it said "plan ended" while the account was on Pro.
// Pro of an account that had this number before does not count any more.
setAccountPro((n) => { const acc = readMeta(n)?.acc; return isAcc(acc) ? holderPro(acc) : numberAccountPro(n) })
if (!WEB_OPEN) { webPushClear(); const n = endWebSessions(); if (n) console.log(`[web] closed: ${n} logged out`) }
if (!process.env.GOOGLE_CLIENT_ID) console.log('ℹ️  GOOGLE_CLIENT_ID set karala naha – Google sign-in therum ganna ba (password accounts tika wada karanawa).')
if (!process.env.EMAIL_PROVIDER || !process.env.EMAIL_API_KEY || !process.env.EMAIL_FROM) {
  console.warn('⚠️ Email OTP disabled: configure EMAIL_PROVIDER=brevo, EMAIL_API_KEY and EMAIL_FROM. OTP endpoints fail closed; OTP codes are not exposed in admin APIs or logs.')
}

server.listen(PORT, process.env.HOST || undefined, () => {
  console.log(`✅ ${config.BOT_NAME} server running on :${PORT} (${sessions.size} WhatsApp + ${tgBots.size} Telegram bots restored)`)
  if (!ADMIN_KEY) console.log('⚠️  ADMIN_KEY set karala naha – admin panel eken bots balanna ba.')
  if (ADMIN_KEY && !ADMIN_ORIGINS.length) console.log('ℹ️  ADMIN_ORIGINS not set - cross-origin browser access is disabled until an exact origin is configured.')
})

// Free day / plan iwara wenna paya 1kata kalin mathak karanawa, iwara unama bot eka offline karanawa
// (login eka thiyenawa, key ekak dammama aye start wenawa)
const warned = new Set()
const offersText = () => getOffers().map((o) => `• *${o.name}* – ${o.days} ${+o.days === 1 ? 'day' : 'days'}${o.price ? ' – ' + o.price : ''}`).join('\n')
const selfJid = (s) => String(s.sock?.user?.id || '').split(':')[0].split('@')[0] + '@s.whatsapp.net'

// Admin-facing alerts (new payment, new help message or report). They go ONLY to the Shamar admin app as an FCM push
// on a topic with a secret name. They are never sent through a linked WhatsApp bot.
// open = where tapping the notification goes in the admin app: 'payments' or 'inbox:<thread id>'
function tellAdmins(text, title = 'Shamar', open = '') {
  // Admin-only FCM notification. Do not send admin alerts through any linked WhatsApp bot.
  // The Shamar admin app learns the topic's secret name from /admin/me.
  const data = { type: 'notice', title, body: String(text).slice(0, 180), at: String(Date.now()), open: String(open) }
  if (ADMIN_KEY) sendFcmTopic(adminTopic(ADMIN_KEY), data).catch(() => {})
}
// a gift that starts now is told to everybody once
setInterval(() => {
  for (const x of dropsToTell()) {
    if (!x.who) { tellDrop(x); continue }
    if (fcmReady()) for (const d of new Set(x.who.flatMap((a) => accountPhones(a)))) if (d) sendFcmTopic(`dev_${d}`, { type: 'notice', title: '🎁 ' + x.title, body: x.text || `${x.days} free days for you. Open Zonara.`, open: '', at: Date.now() }).catch(() => {})
  }
}, 15_000).unref()
const tellDrop = (x) => sendFcmTopic('msbot', { type: 'notice', title: '🎁 ' + x.title, body: x.text || `${x.days} free days for you. Open Zonara.`, open: '', at: Date.now() }).catch(() => {})
// Plan-ending reminders: an app notification 1 day and 1 hour before a plan (or the free trial) ends.
setInterval(() => {
  if (!fcmReady()) return
  try {
    for (const x of remindersDue()) {
      markReminded(x.key, x.until, x.kind)
      const what = x.type === 'trial' ? 'free trial' : 'plan'
      const when = x.kind === 'hour' ? '1 hour' : '1 day'
      const text = x.kind === 'hour'
        ? `Your ${config.BOT_NAME} ${what} ends in about 1 hour, then the Pro tools are locked. Renew in the app to keep them.`
        : `Your ${config.BOT_NAME} ${what} ends in about 1 day. Renew in the app to keep the Pro tools.`
      // the plan belongs to the phone: the reminder goes to that phone (an old per-number plan: to the phones of that number)
      if (x.device) sendFcmTopic(`dev_${x.device}`, { type: 'notice', title: `Your ${what} ends in ${when}`, body: text, at: Date.now() }).catch(() => {})
      else notifyNumber(x.n, `Your ${what} ends in ${when}`, text)
      console.log(`[${x.device ? 'phone ' + x.device.slice(0, 8) : x.n}] ${x.kind} reminder sent`)
    }
  } catch (e) { console.log('reminders: ' + (e?.name || 'Error')) }
}, 60_000).unref()
const planWatch = createPlanWatch({
  planOf, readMeta, writeMeta, wasPaid, offers: offersText,
  quiet: (n) => appStopped() || isSpecialNumber(n),
  // the app itself said something today (missyou.js)
  silent: (n) => { const own = numberOwner(n); return (isAcc(own) ? [own] : devicesOf(n)).some((d) => missToday(d)) },
  send: (s, text) => s.sock.sendMessage(selfJid(s), { text }),
})
setInterval(() => {
  for (const [n, s] of sessions) if (s.status === 'connected') startTrialIfNew(n, readMeta(n)?.did)   // bots linked before plans existed
  planWatch.tick(sessions)
}, 60_000)
// the playful notices on some days after the end (missyou.js)
setInterval(() => {
  if (!fcmReady() || appStopped()) return
  try {
    missTick({ list: plansOver(), on: (who) => { const p = planOfDevice(who); return p.active && !p.locked },
      send: (who, title, body) => sendFcmTopic(`dev_${who}`, { type: 'notice', title, body, open: 'pro', at: Date.now() }).catch(() => {}) })
  } catch (e) { console.log('missyou: ' + (e?.name || 'Error')) }
}, 60_000).unref()

process.on('unhandledRejection', (e) => console.error('Unhandled rejection:', e?.name || 'Error'))
