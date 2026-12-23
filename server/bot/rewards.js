// =====================================================================
//  Zanebot: Daily reward (7-day streak, adds bot time) and Invite friends (link → 12-hour Telegram key).
//  Everything is set from Shamar (Control > Rewards & invites). Data: <data dir>/rewards.json
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'

let C = null
const DEF_CFG = {
  reward: { enabled: true, hours: [2, 2, 2, 2, 2, 2, 24], ads: 1 },   // hours for day 1..7, rewarded ads to watch before claiming
  invite: { enabled: true, type: 'telegram', hours: 12 },             // type: 'telegram' (a Telegram key) or 'whatsapp' (WhatsApp bot time added to the inviter), once per friend phone
}
let R = { cfg: DEF_CFG, claims: {}, codes: {}, joins: {}, keys: [], hits: [], paid: {} }

const file = () => path.join(C.dataDir, 'rewards.json')
function save() {
  fs.mkdirSync(C.dataDir, { recursive: true })
  fs.writeFileSync(file() + '.tmp', JSON.stringify(R))
  fs.renameSync(file() + '.tmp', file())
}
const cfg = () => ({ reward: { ...DEF_CFG.reward, ...(R.cfg?.reward || {}) }, invite: { ...DEF_CFG.invite, ...(R.cfg?.invite || {}) } })
const OFFSET = (+process.env.TZ_OFFSET_MIN || 330) * 60_000          // Sri Lanka time for "today"
const dayKey = (t = Date.now()) => new Date(t + OFFSET).toISOString().slice(0, 10)
const prevDay = (k) => dayKey(Date.parse(k + 'T12:00:00Z') - OFFSET - 86400_000)
const cleanDev = (d) => String(d || '').replace(/[^A-Za-z0-9_-]/g, '').slice(0, 80)
const mask = (n) => (n && n.length > 6 ? '+' + n.slice(0, 4) + '•••' + n.slice(-3) : '')
const SITE = 'https://zanebot.online'
const PUBLIC = (process.env.PUBLIC_URL || 'https://bot.zanebot.online').replace(/\/+$/, '')

export function initRewards(ctx) {
  C = ctx
  try { R = { ...R, ...JSON.parse(fs.readFileSync(file(), 'utf8')) } } catch {}
}

// ---------- daily reward ----------
/** One reward a day for one person: the account and its bot count, not the phone. The newest claim of any of them is the one. */
function claimOf(dev, n = '') {
  const own = C.holderOf?.(dev) || dev
  let best = null
  for (const [k, c] of Object.entries(R.claims)) {
    if (k !== own && k !== dev && !(n && c.number === n)) continue
    if (!best || c.last > best.last || (c.last === best.last && c.day > best.day)) best = c
  }
  return best || { day: 0, last: '' }
}
function rewardState(dev, n = C.cleanNumber(C.deviceNumber(dev) || '')) {
  const c = cfg().reward
  const st = claimOf(dev, n)                                // day = days claimed in the current streak (0..7)
  const today = dayKey()
  const claimedToday = st.last === today
  const alive = st.last === today || st.last === prevDay(today)
  let streak = alive ? st.day : 0
  if (!claimedToday && streak >= 7) streak = 0              // a full week done: start again at day 1
  const next = claimedToday ? null : streak                // index of the day to claim (0..6)
  return { enabled: c.enabled, hours: c.hours.slice(0, 7), ads: c.ads, streak, claimedToday, next, today }
}

// ---------- invites ----------
function codeOf(dev) {
  for (const [code, d] of Object.entries(R.codes)) if (d === dev) return code
  let code
  do { code = crypto.randomBytes(5).toString('base64').replace(/[^A-Z0-9]/gi, '').toUpperCase().slice(0, 6) } while (!code || code.length < 6 || R.codes[code])
  R.codes[code] = dev
  save()
  return code
}
const newKey = () => 'TG-' + crypto.randomBytes(6).toString('hex').toUpperCase().replace(/(.{4})(.{4})(.{4})/, '$1-$2-$3').slice(0, 14)

const tail9 = (n) => String(n || '').replace(/[^0-9]/g, '').slice(-9)

/** WhatsApp time that was waiting for its owner to link a bot: added now. */
function flushPending(dev, number) {
  const n = C.cleanNumber(number)
  if (!n) return
  let changed = false
  for (const k of R.keys) {
    if (k.owner !== dev || k.kind !== 'wa' || k.used) continue
    C.addTime(n, k.hours * 3600_000)
    C.startIfLinked?.(n)
    k.used = true; k.usedAt = Date.now(); changed = true
  }
  if (changed) save()
}

/** Call when a phone links a WhatsApp bot: the friend who invited it is rewarded - once per friend phone and once per
 *  friend number, so installing again, or linking the same number from another phone, never pays twice. */
export function onDeviceLinked(dev, number) {
  dev = cleanDev(dev)
  flushPending(dev, number)                                   // this phone was an inviter too
  const j = R.joins[dev]
  const c = cfg().invite
  if (!j || j.rewarded || !c.enabled) return
  j.rewarded = true                                           // a phone is only ever checked once
  R.paid ||= {}
  const t = tail9(number)
  if (!t || R.paid[t]) { save(); return }                     // this number already earned a reward for someone
  const ownerNum = C.deviceNumber(j.by)
  if (ownerNum && tail9(ownerNum) === t) { save(); return }   // inviting yourself
  R.paid[t] = Date.now()
  if (c.type === 'whatsapp') {
    const e = { key: 'WA', kind: 'wa', hours: c.hours, owner: j.by, from: mask(number), at: Date.now(), used: false }
    if (ownerNum) {
      C.addTime(ownerNum, c.hours * 3600_000)
      C.startIfLinked?.(ownerNum)
      e.used = true; e.usedAt = Date.now()
    }
    R.keys.push(e)
  } else {
    R.keys.push({ key: newKey(), kind: 'tg', hours: c.hours, owner: j.by, from: mask(number), at: Date.now(), used: false })
  }
  if (R.keys.length > 20000) R.keys.splice(0, R.keys.length - 20000)
  save()
}

const IPA = SITE + '/get/Zanebot.ipa'
/** Which app the visitor's phone takes: 'ios', 'android', or 'both' for a computer. */
export const phoneOf = (ua) => (/iPhone|iPad|iPod/i.test(ua || '') ? 'ios' : /Android/i.test(ua || '') ? 'android' : 'both')

function landing(code, phone) {
  const safe = /^[A-Z0-9]{6}$/.test(code) ? code : ''
  return `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Zanebot invite</title><style>body{margin:0;font-family:system-ui,sans-serif;background:#F4F1EA;color:#18231F;display:flex;min-height:100vh;align-items:center;justify-content:center}
.c{background:#fff;border-radius:22px;padding:28px 22px;max-width:340px;margin:16px;text-align:center}
.l{width:72px;height:72px;border-radius:36px;background:#203429;color:#fff;font-weight:800;font-size:32px;display:flex;align-items:center;justify-content:center;margin:0 auto 14px}
a.b{display:block;background:#1B7F5A;color:#fff;text-decoration:none;font-weight:800;border-radius:14px;padding:15px;margin-top:18px;font-size:17px}
a.b.loading{opacity:.6;pointer-events:none}
p{color:#6D736F;line-height:1.5}.s{font-size:13.5px;margin:12px 0 0}.s a{color:#1B7F5A;font-weight:700}
/* an iPhone sees only the IPA, an Android phone only the APK, a computer both */
.ios .apk,.android .ipa{display:none}</style></head><body class="${phone}"><div class="c"><div class="l">Z</div>
<h2 style="margin:0">You're invited to Zanebot</h2><p>Get your own bot, with a free trial.</p>
<a class="b apk" id="d" href="#">Download for Android (APK)</a>
<a class="b ipa" id="i" href="${IPA}">Download for iPhone (IPA)</a>
<p class="s ipa">For iOS 15 or newer. <a href="${SITE}/iphone">How to install it</a></p>
<p style="font-size:12px;margin-top:14px">Made by Local Team</p></div>
<script>
// an iPad says it is a Mac, but a Mac has no touch screen
if (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1) document.body.className = 'ios'
function mark() { try { navigator.clipboard.writeText('ZANEBOT-INVITE:${safe}').catch(function () {}) } catch (e) {} }
document.getElementById('i').addEventListener('click', mark)
// The Worker needs a specific release-asset id to stream the APK (plain app=msbot alone 404s), so the real
// download URL is resolved here first, same as the in-app updater does.
document.getElementById('d').addEventListener('click', function (e) {
  e.preventDefault()
  mark()
  var btn = e.currentTarget, text = 'Download for Android (APK)'
  btn.classList.add('loading'); btn.textContent = 'Starting download…'
  location.href = '${SITE}/get/Zanebot.apk'
  setTimeout(function () { btn.classList.remove('loading'); btn.textContent = text }, 5000)
})
</script></body></html>`
}

/** Public invite page: /i/<code>. Returns true when handled. */
export function inviteLanding(req, res, url, ip) {
  const m = /^\/i\/([A-Za-z0-9]{6})$/.exec(url.pathname)
  if (!m) return false
  const code = m[1].toUpperCase()
  if (R.codes[code]) {
    R.hits.push({ ip, code, at: Date.now() })
    R.hits = R.hits.filter((h) => Date.now() - h.at < 48 * 3600_000).slice(-5000)
    save()
  }
  res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' })
  res.end(landing(code, phoneOf(req.headers['user-agent'])))
  return true
}

/** App routes. Returns true when handled. */
export async function rewardApp(req, res, url, body, ip) {
  const p = url.pathname
  const send = C.send
  if (!p.startsWith('/api/reward/') && !p.startsWith('/api/invite/')) return false
  const dev = cleanDev(body.device)
  if (!dev) return send(res, 400, { error: 'no_device' }), true

  if (p === '/api/reward/status') return send(res, 200, { ok: true, ...rewardState(dev) }), true

  if (p === '/api/reward/claim' && req.method === 'POST') {
    const st = rewardState(dev)
    if (!st.enabled) return send(res, 403, { error: 'off', message: 'Daily rewards are turned off right now.' }), true
    if (st.claimedToday) return send(res, 409, { error: 'claimed', message: 'Already claimed today. Come back tomorrow.' }), true
    // the reward is bot time: only for a phone with its own linked bot
    const n = C.cleanNumber(body.number)
    const meta = n && C.readMeta(n)
    if (!meta || !C.tokenOk(n, meta, body.token) || !(C.deviceNumber(dev) === n || C.devicesOf?.(n)?.includes(dev)))
      return send(res, 403, { error: 'no_bot', message: 'Link your WhatsApp bot first, then claim your reward.' }), true
    if ((+body.ads || 0) < st.ads) return send(res, 400, { error: 'ads', message: `Watch ${st.ads} ad(s) first.` }), true
    const hours = Math.max(0, Math.min(24 * 7, +st.hours[st.next] || 0))
    C.addTime(n, hours * 3600_000)
    C.startIfLinked?.(n)
    R.claims[C.holderOf?.(dev) || dev] = { day: st.next + 1, last: st.today, number: n }
    save()
    return send(res, 200, { ok: true, added: hours, ...rewardState(dev), plan: { ...C.planOf(n), now: Date.now() } }), true
  }

  if (p === '/api/invite/me') {
    const code = codeOf(dev)
    const c = cfg().invite
    const joins = Object.values(R.joins).filter((j) => j.by === dev)
    const keys = R.keys.filter((k) => k.owner === dev).sort((a, b) => b.at - a.at).slice(0, 100)
      .map((k) => ({ key: k.key, kind: k.kind || 'tg', hours: k.hours, from: k.from, at: k.at, used: !!k.used, usedAt: k.usedAt || 0 }))
    return send(res, 200, { ok: true, enabled: c.enabled, type: c.type, hours: c.hours, code, link: `${PUBLIC}/i/${code}`, joined: joins.length, linked: joins.filter((j) => j.rewarded).length, keys }), true
  }

  if (p === '/api/invite/join' && req.method === 'POST') {
    if (R.joins[dev] || C.deviceNumber(dev)) return send(res, 200, { ok: false }), true   // only a new phone
    let code = String(body.code || '').toUpperCase().replace(/[^A-Z0-9]/g, '')
    if (!R.codes[code]) {
      const h = [...R.hits].reverse().find((x) => x.ip === ip && Date.now() - x.at < 48 * 3600_000)
      code = h ? h.code : ''
    }
    const by = R.codes[code]
    if (!by || by === dev) return send(res, 200, { ok: false }), true
    R.joins[dev] = { by, at: Date.now(), rewarded: false }
    save()
    return send(res, 200, { ok: true }), true
  }
  return send(res, 404, { error: 'not_found' }), true
}

/** Admin routes (admin key already checked). */
export async function rewardAdmin(req, res, url, body) {
  const p = url.pathname
  if (p !== '/admin/rewards' && p !== '/admin/rewards/keys') return false
  const send = C.send
  if (p === '/admin/rewards/keys') {
    return send(res, 200, { keys: R.keys.slice(-300).reverse(), joins: Object.keys(R.joins).length, claimsToday: Object.values(R.claims).filter((c) => c.last === dayKey()).length }), true
  }
  if (req.method === 'POST') {
    const r = body.reward || {}, i = body.invite || {}
    const cur = cfg()
    R.cfg = {
      reward: {
        enabled: r.enabled != null ? !!r.enabled : cur.reward.enabled,
        hours: Array.isArray(r.hours) ? Array.from({ length: 7 }, (_, k) => Math.max(0, Math.min(168, +r.hours[k] || 0))) : cur.reward.hours,
        ads: r.ads != null ? Math.max(0, Math.min(5, Math.round(+r.ads) || 0)) : cur.reward.ads,
      },
      invite: {
        enabled: i.enabled != null ? !!i.enabled : cur.invite.enabled,
        type: i.type === 'whatsapp' ? 'whatsapp' : i.type === 'telegram' ? 'telegram' : cur.invite.type,
        hours: i.hours != null ? Math.max(1, Math.min(2160, Math.round(+i.hours) || 12)) : cur.invite.hours,
      },
    }
    save()
  }
  return send(res, 200, { ok: true, ...cfg() }), true
}

/** Admin: reward + invite activity of one account's phones. */
export function rewardInfo(devices) {
  const claims = devices.map((d) => ({ device: d, ...claimOf(d) }))
  const joins = Object.values(R.joins).filter((j) => devices.includes(j.by))
  const keys = R.keys.filter((k) => devices.includes(k.owner))
  const invitedBy = devices.map((d) => R.joins[d]?.by).find(Boolean) || ''
  return { claims, invited: joins.length, invitedLinked: joins.filter((j) => j.rewarded).length, keys: keys.length, keysUsed: keys.filter((k) => k.used).length, cameFromInvite: !!invitedBy }
}
