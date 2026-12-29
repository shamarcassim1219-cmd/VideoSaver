// =====================================================================
//  The boxes of the app's Bots tab (WhatsApp, Telegram): the admin switches each one
//  on / off, can give it its own logo and can say how many bots may be connected.
//  Data: <data dir>/platforms.json, logos in <data dir>/platform-logos/.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'

const KEYS = ['wa', 'tg']
let dataDir = ''
let db = { off: [], free: [], logos: {}, limit: {}, links: [], admins: [], topicV: 1 }
let countOf = () => 0, most = 100   // bots connected now, and the most this server takes while no limit is set (MAX_SESSIONS)

const file = () => path.join(dataDir, 'platforms.json')
const logoDir = () => path.join(dataDir, 'platform-logos')
function save() {
  fs.mkdirSync(dataDir, { recursive: true })
  fs.writeFileSync(file() + '.tmp', JSON.stringify(db), { mode: 0o600 })
  fs.renameSync(file() + '.tmp', file())
}
export function initPlatforms(dir, count, max) {
  dataDir = dir
  if (count) countOf = count
  if (max) most = max
  try { db = { ...db, ...JSON.parse(fs.readFileSync(file(), 'utf8')) } } catch { /* first run: everything on */ }
}

export const platformOn = (k) => !db.off.includes(k)
/** Telegram for everybody, with no package (the switch in Shamar). */
export const platformFree = (k) => db.free.includes(k)
/** No room for one more bot. [mine] = one of the bots counted now is this person's own (a new code for the same number). */
export const platformFull = (k, mine = 0) => countOf(k) - mine >= (db.limit[k] || most)
export const FULL_MSG = 'Not available right now. Please try again later.'
// full: a box nobody new can link a bot in (people who have one keep it: the app and the website decide that).
// Apps from before Freefire and Discord were removed still draw their boxes: for them these are off.
export const pubPlatforms = (admin) => ({
  ...Object.fromEntries(KEYS.map((k) => [k, { on: platformOn(k), logo: db.logos[k]?.v || 0, full: platformFull(k), ...(admin ? { count: countOf(k), limit: db.limit[k] || 0, most, ...(k === 'tg' ? { free: platformFree(k) } : {}) } : {}) }])),
  ff: { on: false, logo: 0 }, discord: { on: false, logo: 0 }
})

export function sendPlatformLogo(res, send, key) {
  const l = db.logos[key]
  const p = l && path.join(logoDir(), path.basename(l.file))
  if (!p || !fs.existsSync(p)) return send(res, 404, { error: 'not_found' })
  res.writeHead(200, { 'Content-Type': p.endsWith('.png') ? 'image/png' : p.endsWith('.webp') ? 'image/webp' : 'image/jpeg', 'Cache-Control': 'public, max-age=86400' })
  fs.createReadStream(p).pipe(res)
}

/** body: {key, on?} | {key, limit: 0 = the server's own} | {key, logo: base64} | {key, removeLogo: true} */
export function setPlatform(body) {
  const k = String(body.key || '')
  if (!KEYS.includes(k)) return { error: 'bad_key', message: 'Unknown box.' }
  if (body.on != null) {
    db.off = db.off.filter((x) => x !== k)
    if (!body.on) db.off.push(k)
  }
  if (typeof body.free === 'boolean' && k === 'tg') db.free = body.free ? ['tg'] : []
  if (body.limit != null) {
    const n = Math.floor(Number(body.limit))
    if (!(n >= 0 && n <= 100_000)) return { error: 'bad_limit', message: 'Type a number.' }
    db.limit = { ...db.limit, [k]: n }
  }
  if (body.logo) {
    const buf = Buffer.from(String(body.logo).replace(/^data:image\/\w+;base64,/, ''), 'base64')
    const jpg = buf[0] === 0xff && buf[1] === 0xd8, png = buf[0] === 0x89 && buf[1] === 0x50
    const webp = buf.slice(0, 4).toString() === 'RIFF' && buf.slice(8, 12).toString() === 'WEBP'
    if ((!jpg && !png && !webp) || buf.length > 1_000_000) return { error: 'bad_picture', message: 'Choose a PNG or JPG picture under 1 MB.' }
    fs.mkdirSync(logoDir(), { recursive: true })
    const name = `${k}.${jpg ? 'jpg' : png ? 'png' : 'webp'}`
    fs.writeFileSync(path.join(logoDir(), name), buf)
    db.logos[k] = { file: name, v: Date.now() }
  } else if (body.removeLogo) delete db.logos[k]
  save()
  return { ok: true, platforms: pubPlatforms(true) }
}

// ---------------- the links on the app's Contact page ----------------
// Typed in Shamar; the kind (and so the icon) comes from the address itself, never from what was typed beside it.
const LINK_HOSTS = {
  whatsapp: ['whatsapp.com', 'wa.me'], youtube: ['youtube.com', 'youtu.be'], facebook: ['facebook.com', 'fb.com', 'fb.me', 'm.me'],
  instagram: ['instagram.com'], tiktok: ['tiktok.com'], telegram: ['t.me', 'telegram.me']
}
export const MAX_LINKS = 12
/** What was typed -> { kind, url }, or null when it is not a web address or an email. */
export function readLink(text) {
  const t = String(text || '').trim()
  if (!t || t.length > 300 || /[\s<>"'\\]/.test(t)) return null
  const mail = t.replace(/^mailto:/i, '')
  if (/^[\w.+-]{1,64}@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,24}$/i.test(mail)) return { kind: 'email', url: 'mailto:' + mail }
  let u
  try { u = new URL(/^[a-z][a-z0-9+.-]*:/i.test(t) && !/^[\w.-]+:\d/.test(t) ? t : 'https://' + t) } catch { return null }
  if (u.protocol === 'http:') u.protocol = 'https:'
  if (u.protocol !== 'https:' || u.username || u.password || u.port) return null
  const h = u.hostname.toLowerCase()
  if (!/^[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z][a-z0-9-]{1,23}$/.test(h)) return null
  const kind = Object.keys(LINK_HOSTS).find((k) => LINK_HOSTS[k].some((d) => h === d || h.endsWith('.' + d))) || 'web'
  return { kind, url: u.href }
}
/** Where the problems reported in the app go by email ('' = none is set). It is not shown in the app. */
export const reportTo = () => (db.links.find((l) => l.kind === 'email' && l.on !== false)?.url || '').replace(/^mailto:/, '')
/** For the app: only the ones that are on, without the email. */
export const pubLinks = () => db.links.filter((l) => l.on !== false && l.kind !== 'email').map(({ kind, url }) => ({ kind, url }))
export const allLinks = () => db.links.map((l) => ({ ...l }))
/** body: {links: [{url, on}]}: the whole list, in the order it is shown. */
export function setLinks(body) {
  if (!Array.isArray(body?.links)) return { error: 'bad_links', message: 'Type a link.' }
  if (body.links.length > MAX_LINKS) return { error: 'too_many', message: `${MAX_LINKS} links at most.` }
  const out = []
  for (const x of body.links) {
    const l = readLink(x?.url)
    if (!l) return { error: 'bad_link', message: 'This is not a web address or an email: ' + String(x?.url || '').slice(0, 60) }
    if (!out.some((o) => o.url === l.url)) out.push({ ...l, on: x.on !== false })
  }
  db.links = out
  save()
  return { ok: true, links: allLinks() }
}

// ---------------- phones logged in to Shamar ----------------
// ADMIN_KEY is typed once; the phone gets a pass of its own and keeps only that, so a lost phone is removed alone.
const PASS_DAYS = 60   // a pass that is not used for this long ends
const hash = (s) => crypto.createHash('sha256').update(String(s)).digest('hex')
const keyMark = (adminKey) => hash('pass|' + adminKey).slice(0, 16)   // a new ADMIN_KEY ends every pass
const livePass = (x, adminKey) => x.k === keyMark(adminKey) && Date.now() - x.last < PASS_DAYS * 86400_000
export function addAdminSession(name, adminKey) {
  const token = 'ad-' + crypto.randomBytes(32).toString('base64url'), t = Date.now()
  db.admins = [...db.admins.filter((x) => livePass(x, adminKey)).slice(-9),
    { id: crypto.randomBytes(5).toString('hex'), name: String(name || 'Phone').trim().slice(0, 60) || 'Phone', hash: hash(token), k: keyMark(adminKey), created: t, last: t }]
  save()
  return token
}
export function adminSessionOf(token, adminKey) {
  if (!String(token || '').startsWith('ad-')) return null
  const h = Buffer.from(hash(token)), x = db.admins.find((s) => crypto.timingSafeEqual(Buffer.from(s.hash), h))
  if (!x || !livePass(x, adminKey)) return null
  if (Date.now() - x.last > 3600_000) { x.last = Date.now(); save() }
  return x
}
export const listAdminSessions = (adminKey, me) => db.admins.filter((x) => livePass(x, adminKey)).map(({ id, name, created, last }) => ({ id, name, created, last, me: id === me }))
/** true = a phone was taken away: the alerts got a new address. */
export function removeAdminSessions(match) {
  const n = db.admins.length
  db.admins = db.admins.filter((x) => !match(x))
  if (db.admins.length === n) return false
  db.topicV++
  save()
  return true
}
/** The secret name of the push topic of Shamar: anybody who knows a topic's name can join it. */
export const adminTopic = (adminKey) => 'sh_owner_' + crypto.createHmac('sha256', String(adminKey)).update(`topic|owner|${db.topicV}`).digest('hex').slice(0, 40)
