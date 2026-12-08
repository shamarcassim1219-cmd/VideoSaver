// =====================================================================
//  VIDRO-MD bot server
//  App eken number eka ewanawa → server eka pairing code eka denawa →
//  user WhatsApp eke code eka gahuwama e kenage bot eka me server eke run wenawa.
// =====================================================================
import http from 'node:http'
import crypto from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import config from './config.js'
import { createBot, SESSIONS_DIR } from './bot.js'
import { AUTO, GROUPS, AUTO_KEYS, GROUP_KEYS } from './data.js'

const PORT = +process.env.PORT || 3000
const APP_KEY = process.env.APP_KEY || ''            // App eke Bot.kt eke APP_KEY ekama
const MAX_SESSIONS = +process.env.MAX_SESSIONS || 100
const VERSION = '1.0.0'

const sessions = new Map()   // number -> session
const FEATURE_KEYS = new Set([...AUTO_KEYS, ...GROUP_KEYS])

fs.mkdirSync(SESSIONS_DIR, { recursive: true })

// ---------- helpers ----------
const metaFile = (n) => path.join(SESSIONS_DIR, n, 'meta.json')
const readMeta = (n) => { try { return JSON.parse(fs.readFileSync(metaFile(n), 'utf8')) } catch { return null } }
const writeMeta = (n, meta) => {
  fs.mkdirSync(path.join(SESSIONS_DIR, n), { recursive: true })
  fs.writeFileSync(metaFile(n), JSON.stringify(meta))
}
const isRegistered = (n) => {
  try { return JSON.parse(fs.readFileSync(path.join(SESSIONS_DIR, n, 'creds.json'), 'utf8')).registered === true } catch { return false }
}
const safeEqual = (a = '', b = '') => {
  const x = Buffer.from(String(a)), y = Buffer.from(String(b))
  return x.length === y.length && crypto.timingSafeEqual(x, y)
}
const cleanNumber = (v = '') => String(v).replace(/[^0-9]/g, '')

function send(res, code, obj) {
  res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' })
  res.end(JSON.stringify(obj))
}

function readBody(req) {
  return new Promise((resolve) => {
    let data = ''
    req.on('data', (c) => { data += c; if (data.length > 10_000) req.destroy() })
    req.on('end', () => { try { resolve(JSON.parse(data || '{}')) } catch { resolve({}) } })
  })
}

// Pairing walata IP ekakin minithu 10ta 5 parak witharai
const pairHits = new Map()
function rateLimited(ip) {
  const now = Date.now()
  const list = (pairHits.get(ip) || []).filter((t) => now - t < 10 * 60_000)
  list.push(now)
  pairHits.set(ip, list)
  return list.length > 5
}

function startSession(n) {
  const s = createBot(n, {
    onStatus: (status) => {
      console.log(`[${n}] ${status}`)
      if (['expired', 'logged_out'].includes(status)) sessions.delete(n)
    },
    onError: (e) => console.log(`[${n}] error: ${e.message}`)
  })
  sessions.set(n, s)
  return s
}

function waitForCode(s, ms = 25_000) {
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
  return out
}

function auth(body) {
  const n = cleanNumber(body.number)
  const meta = readMeta(n)
  if (!n || !meta || !safeEqual(meta.token, body.token)) return null
  return n
}

// ---------- routes ----------
const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://x')
  const ip = (req.headers['x-forwarded-for'] || req.socket.remoteAddress || '').split(',')[0].trim()

  if (url.pathname === '/' || url.pathname === '/health') {
    return send(res, 200, { ok: true, name: config.BOT_NAME, sessions: sessions.size })
  }
  if (!url.pathname.startsWith('/api/')) return send(res, 404, { error: 'not_found' })
  if (APP_KEY && !safeEqual(req.headers['x-app-key'], APP_KEY)) return send(res, 401, { error: 'bad_app_key' })

  const body = req.method === 'POST' ? await readBody(req) : Object.fromEntries(url.searchParams)

  try {
    switch (url.pathname) {
      // Bot info: mokakda thiyenne, kawda haduwe
      case '/api/info':
        return send(res, 200, {
          name: config.BOT_NAME,
          version: VERSION,
          prefix: config.PREFIX,
          founder: config.FOUNDER,
          auto: AUTO.map(([key, title, desc]) => ({ key, title, desc })),
          groups: GROUPS.map(([key, title, desc, items]) => ({ key, title, desc, items: items.map(([cmd, d]) => ({ cmd, desc: d })) }))
        })

      // Number eka dila pairing code eka ganna
      case '/api/pair': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = cleanNumber(body.number)
        if (!/^\d{9,15}$/.test(n)) return send(res, 400, { error: 'bad_number', message: 'Enter the number with its country code, like 94711234567.' })
        if (rateLimited(ip)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' })

        const meta = readMeta(n)
        const existing = sessions.get(n)
        const owns = meta && safeEqual(meta.token, body.token)

        // Dan link wela thiyena number ekak – token eka thiyena kenata witharai
        if (isRegistered(n)) {
          if (owns) return send(res, 200, { status: existing?.status || 'connected', token: meta.token })
          return send(res, 409, { error: 'already_linked', message: 'A bot is already linked to this number. Unlink it from the phone that linked it first.' })
        }

        if (existing) existing.stop()
        fs.rmSync(path.join(SESSIONS_DIR, n), { recursive: true, force: true })
        if (sessions.size >= MAX_SESSIONS) return send(res, 503, { error: 'full', message: 'The bot server is full right now. Try again later.' })

        const token = crypto.randomBytes(24).toString('hex')
        writeMeta(n, { token, created: Date.now(), device: String(body.device || '').slice(0, 64) })
        const s = startSession(n)
        const code = await waitForCode(s)
        if (!code) {
          s.stop()
          sessions.delete(n)
          return send(res, 502, { error: 'no_code', message: "Couldn't get a code from WhatsApp. Check the number and try again." })
        }
        return send(res, 200, { status: 'pairing', code, token, expiresIn: 180 })
      }

      // Bot eka connect da, settings mokakda
      case '/api/status': {
        const n = auth(body)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 200, { status: isRegistered(n) ? 'offline' : 'not_linked' })
        return send(res, 200, {
          status: s.status,
          code: s.code,
          uptime: s.uptime(),
          name: s.sock?.user?.name || '',
          number: n,
          settings: publicSettings(s)
        })
      }

      // App eke switch ekak on/off kala
      case '/api/settings': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (!s) return send(res, 404, { error: 'not_running' })
        if (!FEATURE_KEYS.has(body.key)) return send(res, 400, { error: 'bad_key' })
        await s.set(body.key, !!body.value)
        return send(res, 200, { ok: true, settings: publicSettings(s) })
      }

      // Bot eka unlink karanna
      case '/api/logout': {
        if (req.method !== 'POST') return send(res, 405, { error: 'method' })
        const n = auth(body)
        if (!n) return send(res, 401, { error: 'bad_token' })
        const s = sessions.get(n)
        if (s) await s.logout()
        fs.rmSync(path.join(SESSIONS_DIR, n), { recursive: true, force: true })
        sessions.delete(n)
        return send(res, 200, { ok: true })
      }
    }
    return send(res, 404, { error: 'not_found' })
  } catch (e) {
    console.log('API error:', e)
    return send(res, 500, { error: 'server', message: 'Something went wrong on the server. Try again.' })
  }
})

// Server eka restart unama kalin link wela thibba bots okkoma aye start karanawa
for (const n of fs.readdirSync(SESSIONS_DIR)) {
  if (isRegistered(n)) startSession(n)
  else fs.rmSync(path.join(SESSIONS_DIR, n), { recursive: true, force: true })
}

server.listen(PORT, () => {
  console.log(`✅ ${config.BOT_NAME} server running on :${PORT} (${sessions.size} bots restored)`)
  if (!APP_KEY) console.log('⚠️  APP_KEY set karala naha – kawuruth API eka use karanna puluwan.')
})

process.on('unhandledRejection', (e) => console.log('Unhandled:', e?.message || e))
