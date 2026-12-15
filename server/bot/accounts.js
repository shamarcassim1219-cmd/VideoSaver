// =====================================================================
//  Zanebot: email + password accounts (separate from the WhatsApp-number plan in plans.js).
//  Email/password login, Google sign-in, forgot-password by OTP (capped at 3 self-service
//  resets, then admin only), self-service account delete, and an admin-granted Pro/Premium
//  badge for the account itself.
//
//  IMPORTANT — OTP email delivery is NOT wired up yet: there is no email-sending account
//  (SMTP / Resend / SendGrid, etc.) configured. Until EMAIL_PROVIDER + EMAIL_API_KEY are set,
//  sendOtpEmail() only logs the code and stores it so the admin panel can read it out to the
//  user manually. Plug in a real provider in sendOtpEmail() once credentials exist.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { addDays as addPlanDays } from './plans.js'

let C = null   // helpers from server.js (see initAccounts)
let db = { byEmail: {}, trialDevices: {}, trialIps: {}, deviceTrials: {}, pendingSignups: {} }

const file = () => path.join(C.dataDir, 'accounts.json')
function load() { try { db = { ...db, ...JSON.parse(fs.readFileSync(file(), 'utf8')) } } catch {} }
function save() {
  fs.mkdirSync(C.dataDir, { recursive: true })
  fs.writeFileSync(file() + '.tmp', JSON.stringify(db))
  fs.renameSync(file() + '.tmp', file())
}

export function initAccounts(ctx) {
  C = ctx
  load()
}

const cleanEmail = (e) => String(e || '').trim().toLowerCase().slice(0, 120)
const isEmail = (e) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e)
const id8 = () => crypto.randomBytes(8).toString('hex')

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
function newToken(email) {
  const t = crypto.randomBytes(24).toString('hex')
  const a = db.byEmail[email]
  a.tokens = [...(a.tokens || []).slice(-4), t]   // keep the last 5 devices logged in
  save()
  return t
}
function accountByToken(token) {
  if (!token) return null
  for (const email of Object.keys(db.byEmail)) {
    if ((db.byEmail[email].tokens || []).includes(token)) return email
  }
  return null
}
function auth(body, req) {
  const t = body.accountToken || req?.headers?.['x-account-token']
  const email = accountByToken(t)
  return email ? { email, a: db.byEmail[email] } : null
}

const MAX_RESETS = 3
const OTP_TTL = 10 * 60_000

// ---------------- OTP email ----------------
// EMAIL_PROVIDER=brevo + EMAIL_API_KEY (your Brevo API key, kept only in the VPS's env — never
// in code or chat) + EMAIL_FROM (a sender address on your verified domain) send a real email.
// With none of these set, the code is just logged + shown on the admin Accounts page.
const EMAIL_PROVIDER = process.env.EMAIL_PROVIDER || ''
const EMAIL_API_KEY = process.env.EMAIL_API_KEY || ''
const EMAIL_FROM = process.env.EMAIL_FROM || ''
const EMAIL_FROM_NAME = process.env.EMAIL_FROM_NAME || 'Zanebot'

// Branded HTML for the OTP email (used for both forgot-password and sign-up verification —
// the wording stays generic ("verification code") so one template fits both).
const otpEmailHtml = (code) => `
<div style="font-family:-apple-system,Segoe UI,Roboto,Arial,sans-serif;max-width:420px;margin:0 auto;padding:32px 24px;background:#F4F1EA;">
  <div style="text-align:center;margin-bottom:22px;">
    <div style="display:inline-block;width:52px;height:52px;line-height:52px;border-radius:50%;background:#203429;color:#ffffff;font-size:20px;font-weight:800;font-family:Arial,sans-serif;">Z</div>
    <div style="margin-top:10px;font-size:19px;font-weight:800;color:#18231F;">Zanebot</div>
  </div>
  <div style="background:#ffffff;border-radius:16px;padding:26px 20px;text-align:center;">
    <p style="color:#6D736F;font-size:14px;margin:0 0 14px;">Your verification code</p>
    <div style="font-size:32px;font-weight:800;letter-spacing:8px;color:#1B7F5A;font-family:Arial,sans-serif;">${code}</div>
    <p style="color:#6D736F;font-size:13px;margin:16px 0 0;">This code expires in 10 minutes.</p>
  </div>
  <p style="color:#A3AEA5;font-size:12px;text-align:center;margin-top:20px;">If you didn't request this, you can safely ignore this email.</p>
</div>`.trim()

async function sendOtpEmail(email, code) {
  if (EMAIL_PROVIDER === 'brevo' && EMAIL_API_KEY && EMAIL_FROM) {
    try {
      const r = await fetch('https://api.brevo.com/v3/smtp/email', {
        method: 'POST',
        headers: { 'api-key': EMAIL_API_KEY, 'Content-Type': 'application/json', accept: 'application/json' },
        body: JSON.stringify({
          sender: { email: EMAIL_FROM, name: EMAIL_FROM_NAME },
          to: [{ email }],
          subject: `${code} is your Zanebot verification code`,
          htmlContent: otpEmailHtml(code),
        }),
      })
      if (r.ok) return true
      console.log(`[account OTP] Brevo send failed (${r.status}): ${await r.text().catch(() => '')}`)
    } catch (e) {
      console.log(`[account OTP] Brevo send error: ${e.message}`)
    }
  } else if (!EMAIL_PROVIDER) {
    // Not wired up yet: log it, and keep it on the account so the admin panel can show it.
    console.log(`[account OTP — no EMAIL_PROVIDER set, not actually emailed] ${email}: ${code}`)
  }
  return false
}

const pubAccount = (a) => ({
  email: a.email, provider: a.provider, tier: a.tierUntil && a.tierUntil > Date.now() ? a.tier : null,
  tierUntil: a.tierUntil || 0, resetsLeft: Math.max(0, MAX_RESETS - (a.resetsUsed || 0)), created: a.created,
})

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
  db.deviceTrials[device] = { tierUntil: a.tierUntil, appliedTo: '' }
  return true
}

/** Called from server.js when a WhatsApp number first connects on a device. If that device has
 *  an unused, still-active signup trial, the same Pro tier is extended to the number too. */
export function applyDeviceTrialToNumber(device, number) {
  device = String(device || '')
  const t = db.deviceTrials?.[device]
  if (!t || t.appliedTo || Date.now() > t.tierUntil) return false
  const days = Math.max(1, Math.ceil((t.tierUntil - Date.now()) / DAY_MS))
  addPlanDays(number, days, true, 'pro')
  t.appliedTo = number
  save()
  return true
}

/** User-facing /api/account/* routes. Returns true when handled. */
export async function accountsApp(req, res, url, body, ip) {
  const p = url.pathname
  const send = C.send
  if (!p.startsWith('/api/account/')) return false

  if (p === '/api/account/register') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    const pw = String(body.password || '')
    if (!isEmail(email)) return send(res, 400, { error: 'bad_email', message: 'Enter a valid email.' }), true
    if (pw.length < 6) return send(res, 400, { error: 'bad_password', message: 'Password must be at least 6 characters.' }), true
    if (db.byEmail[email]) return send(res, 409, { error: 'exists', message: 'An account with this email already exists.' }), true
    db.byEmail[email] = { email, provider: 'password', passHash: hashPassword(pw), tier: null, tierUntil: 0, resetsUsed: 0, created: Date.now(), tokens: [] }
    const trial = grantSignupTrial(db.byEmail[email], body.device, ip)
    const number = String(body.number || '').replace(/[^0-9]/g, '').slice(0, 20)
    if (trial && number) addPlanDays(number, 1, true, 'pro')
    save()
    return send(res, 200, { ok: true, trial, accountToken: newToken(email), account: pubAccount(db.byEmail[email]) }), true
  }

  // ---- sign-up with email verification (6-digit code), used by the "Create account" flow ----
  // register (above) stays for older app builds mid-rollout; new sign-ups go through this instead.
  if (p === '/api/account/signup/start') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    if (C.rateLimited(ip)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    const email = cleanEmail(body.email)
    const pw = String(body.password || '')
    if (!isEmail(email)) return send(res, 400, { error: 'bad_email', message: 'Enter a valid email.' }), true
    if (pw.length < 6) return send(res, 400, { error: 'bad_password', message: 'Password must be at least 6 characters.' }), true
    if (db.byEmail[email]) return send(res, 409, { error: 'exists', message: 'An account with this email already exists.' }), true
    db.pendingSignups ||= {}
    db.pendingSignups[email] = {
      passHash: hashPassword(pw),
      device: String(body.device || '').slice(0, 128),
      number: String(body.number || '').replace(/[^0-9]/g, '').slice(0, 20),
      otp: { code: String(crypto.randomInt(100000, 999999)), expires: Date.now() + OTP_TTL, tries: 0 },
      created: Date.now(),
    }
    save()
    await sendOtpEmail(email, db.pendingSignups[email].otp.code)
    return send(res, 200, { ok: true, message: 'Enter the code sent to your email to finish creating your account.' }), true
  }

  if (p === '/api/account/signup/resend') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    if (C.rateLimited(ip)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    const email = cleanEmail(body.email)
    const pend = db.pendingSignups?.[email]
    if (!pend) return send(res, 400, { error: 'no_pending', message: 'Start creating your account again.' }), true
    pend.otp = { code: String(crypto.randomInt(100000, 999999)), expires: Date.now() + OTP_TTL, tries: 0 }
    save()
    await sendOtpEmail(email, pend.otp.code)
    return send(res, 200, { ok: true }), true
  }

  if (p === '/api/account/signup/verify') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    const code = String(body.code || '').trim()
    const pend = db.pendingSignups?.[email]
    if (!pend) return send(res, 400, { error: 'no_pending', message: 'Start creating your account again.' }), true
    if (Date.now() > pend.otp.expires) return send(res, 400, { error: 'expired', message: 'This code expired. Request a new one.' }), true
    if ((pend.otp.tries || 0) >= 5) return send(res, 429, { error: 'too_many', message: 'Too many wrong tries. Request a new code.' }), true
    if (code !== pend.otp.code) { pend.otp.tries = (pend.otp.tries || 0) + 1; save(); return send(res, 400, { error: 'bad_code', message: 'Wrong code.' }), true }
    if (db.byEmail[email]) { delete db.pendingSignups[email]; save(); return send(res, 409, { error: 'exists', message: 'An account with this email already exists.' }), true }
    db.byEmail[email] = { email, provider: 'password', passHash: pend.passHash, tier: null, tierUntil: 0, resetsUsed: 0, created: Date.now(), tokens: [] }
    const trial = grantSignupTrial(db.byEmail[email], pend.device, ip)
    if (trial && pend.number) addPlanDays(pend.number, 1, true, 'pro')
    delete db.pendingSignups[email]
    save()
    return send(res, 200, { ok: true, trial, accountToken: newToken(email), account: pubAccount(db.byEmail[email]) }), true
  }

  // ---- log in with email + password, then a 6-digit email code (2 steps) ----
  // The old one-step /api/account/login no longer hands out a session: otherwise it would skip the code.
  if (p === '/api/account/login') {
    return send(res, 426, { error: 'update_required', message: 'Please update the app to log in.' }), true
  }

  if (p === '/api/account/login/start') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    if (C.rateLimited(ip)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    const email = cleanEmail(body.email)
    const a = db.byEmail[email]
    if (!a || a.provider !== 'password' || !checkPassword(String(body.password || ''), a.passHash)) {
      return send(res, 401, { error: 'bad_credentials', message: 'Wrong email or password.' }), true
    }
    a.loginOtp = { code: String(crypto.randomInt(100000, 999999)), expires: Date.now() + OTP_TTL, tries: 0 }
    save()
    await sendOtpEmail(email, a.loginOtp.code)
    return send(res, 200, { ok: true, message: 'Enter the code sent to your email to finish logging in.' }), true
  }

  if (p === '/api/account/login/resend') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    if (C.rateLimited(ip)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    const email = cleanEmail(body.email)
    const a = db.byEmail[email]
    if (!a?.loginOtp) return send(res, 400, { error: 'no_pending', message: 'Log in again to get a new code.' }), true
    a.loginOtp = { code: String(crypto.randomInt(100000, 999999)), expires: Date.now() + OTP_TTL, tries: 0 }
    save()
    await sendOtpEmail(email, a.loginOtp.code)
    return send(res, 200, { ok: true }), true
  }

  if (p === '/api/account/login/verify') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    const a = db.byEmail[email]
    const code = String(body.code || '').trim()
    if (!a?.loginOtp) return send(res, 400, { error: 'no_pending', message: 'Log in again to get a new code.' }), true
    if (Date.now() > a.loginOtp.expires) return send(res, 400, { error: 'expired', message: 'This code expired. Request a new one.' }), true
    if ((a.loginOtp.tries || 0) >= 5) return send(res, 429, { error: 'too_many', message: 'Too many wrong tries. Request a new code.' }), true
    if (code !== a.loginOtp.code) { a.loginOtp.tries = (a.loginOtp.tries || 0) + 1; save(); return send(res, 400, { error: 'bad_code', message: 'Wrong code.' }), true }
    delete a.loginOtp
    save()
    return send(res, 200, { ok: true, accountToken: newToken(email), account: pubAccount(a) }), true
  }

  if (p === '/api/account/google') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const clientId = process.env.GOOGLE_CLIENT_ID || ''
    if (!clientId) return send(res, 503, { error: 'not_configured', message: 'Google sign-in is not set up on the server yet.' }), true
    let info
    try {
      const r = await fetch(`https://oauth2.googleapis.com/tokeninfo?id_token=${encodeURIComponent(String(body.idToken || ''))}`)
      info = await r.json()
    } catch {
      return send(res, 502, { error: 'google', message: "Couldn't reach Google. Try again." }), true
    }
    if (!info?.email || !info?.email_verified || info.aud !== clientId) {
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
      trial = grantSignupTrial(db.byEmail[email], body.device, ip)
      const number = String(body.number || '').replace(/[^0-9]/g, '').slice(0, 20)
      if (trial && number) addPlanDays(number, 1, true, 'pro')
    }
    save()
    return send(res, 200, { ok: true, trial, accountToken: newToken(email), account: pubAccount(db.byEmail[email]) }), true
  }

  if (p === '/api/account/me') {
    const au = auth(body, req)
    if (!au) return send(res, 401, { error: 'bad_token' }), true
    return send(res, 200, { ok: true, account: pubAccount(au.a) }), true
  }

  // Log out: the server forgets this device's token. The app waits for this answer before it leaves the app screens.
  if (p === '/api/account/logout') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const t = body.accountToken || req?.headers?.['x-account-token']
    const email = accountByToken(t)
    if (email) {
      const a = db.byEmail[email]
      a.tokens = (a.tokens || []).filter((x) => x !== t)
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
    if (!checkPassword(String(body.oldPassword || ''), au.a.passHash)) return send(res, 401, { error: 'bad_password', message: 'Current password is wrong.' }), true
    const pw = String(body.newPassword || '')
    if (pw.length < 6) return send(res, 400, { error: 'bad_password', message: 'New password must be at least 6 characters.' }), true
    au.a.passHash = hashPassword(pw)
    save()
    return send(res, 200, { ok: true }), true
  }

  if (p === '/api/account/delete') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const au = auth(body, req)
    if (!au) return send(res, 401, { error: 'bad_token' }), true
    delete db.byEmail[au.email]
    save()
    return send(res, 200, { ok: true }), true
  }

  // ---- forgot password (OTP) ----
  if (p === '/api/account/forgot/start') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    if (C.rateLimited(ip)) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    const email = cleanEmail(body.email)
    const a = db.byEmail[email]
    // Same response whether or not the account exists, so this can't be used to find out who has an account.
    if (a && a.provider === 'password') {
      const code = String(crypto.randomInt(100000, 999999))
      a.otp = { code, expires: Date.now() + OTP_TTL, tries: 0 }
      save()
      await sendOtpEmail(email, code)
    }
    return send(res, 200, { ok: true, message: 'If that email has an account, a code was sent to it.' }), true
  }

  if (p === '/api/account/forgot/verify') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    const a = db.byEmail[email]
    const code = String(body.code || '').trim()
    if (!a?.otp) return send(res, 400, { error: 'no_otp', message: 'Request a new code first.' }), true
    if (Date.now() > a.otp.expires) return send(res, 400, { error: 'expired', message: 'This code expired. Request a new one.' }), true
    if ((a.otp.tries || 0) >= 5) return send(res, 429, { error: 'too_many', message: 'Too many wrong tries. Request a new code.' }), true
    if (code !== a.otp.code) { a.otp.tries = (a.otp.tries || 0) + 1; save(); return send(res, 400, { error: 'bad_code', message: 'Wrong code.' }), true }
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
    if (!a?.otp?.verified || a.otp.verified !== body.resetToken || Date.now() > (a.otp.verifiedExpires || 0)) {
      return send(res, 400, { error: 'bad_reset_token', message: 'Verify the code again.' }), true
    }
    if ((a.resetsUsed || 0) >= MAX_RESETS) {
      return send(res, 403, { error: 'limit', message: "You've used all 3 self-service resets for this account. Contact Help Center so the ZEN TEAM can reset it." }), true
    }
    const pw = String(body.newPassword || '')
    if (pw.length < 6) return send(res, 400, { error: 'bad_password', message: 'New password must be at least 6 characters.' }), true
    a.passHash = hashPassword(pw)
    a.provider = 'password'
    a.resetsUsed = (a.resetsUsed || 0) + 1
    delete a.otp
    a.tokens = []   // a password reset logs out every other device, for safety
    save()
    return send(res, 200, { ok: true, accountToken: newToken(email), account: pubAccount(a) }), true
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
      .filter((a) => !q || a.email.includes(q))
      .sort((x, y) => y.created - x.created)
      .slice(0, 200)
      .map((a) => ({ ...pubAccount(a), otpPending: !!a.otp && Date.now() < a.otp.expires, otpCode: a.otp && Date.now() < a.otp.expires ? a.otp.code : null }))
    return send(res, 200, { ok: true, accounts: list }), true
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
    a.tokens = []
    save()
    return send(res, 200, { ok: true }), true
  }

  if (p === '/admin/account/set-tier') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    const a = db.byEmail[email]
    if (!a) return send(res, 404, { error: 'not_found' }), true
    const tier = body.tier === 'premium' ? 'premium' : body.tier === 'pro' ? 'pro' : null
    if (!tier) { a.tier = null; a.tierUntil = 0 } else {
      const days = Math.max(1, Math.min(3650, Math.floor(+body.days || 30)))
      a.tier = tier
      a.tierUntil = Math.max(Date.now(), a.tierUntil || 0) + days * 24 * 3600_000
    }
    save()
    return send(res, 200, { ok: true, account: pubAccount(a) }), true
  }

  if (p === '/admin/account/delete') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const email = cleanEmail(body.email)
    if (!db.byEmail[email]) return send(res, 404, { error: 'not_found' }), true
    delete db.byEmail[email]
    save()
    return send(res, 200, { ok: true }), true
  }

  return false
}
