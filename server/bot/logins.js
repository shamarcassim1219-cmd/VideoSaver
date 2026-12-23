// =====================================================================
//  Zanebot: one email = one device at a time.
//  A log in from another device waits until the device that is logged in accepts it. When nobody answers for 3 minutes, or
//  no device is logged in but a bot is still linked, a link goes to the email. A code from the email counts too. With nobody logged in
//  and no bot linked the person goes straight in: Google (or the code) has already shown that the email is theirs. After "Accept" (or the link) every other device
//  is logged out. "Decline" three times on one day closes new log ins until the next day (Sri Lanka time).
//  What waits here lives only in memory: after a restart the person just logs in again.
// =====================================================================
import crypto from 'node:crypto'

export const ASK_MS = +process.env.LOGIN_ASK_MS || 3 * 60_000        // time to press Accept / Decline before the email goes out
const LINK_MS = 15 * 60_000                                          // how long the link in the email works
const DAY_DECLINES = 3
const SEEN_MS = 45 * 86400_000                                       // a device that was not used for so long is not asked
const PUBLIC = (process.env.PUBLIC_URL || 'https://bot.zanebot.online').replace(/\/+$/, '')
const OFFSET = (+process.env.TZ_OFFSET_MIN || 330) * 60_000
const today = () => new Date(Date.now() + OFFSET).toISOString().slice(0, 10)
const secret = () => crypto.randomBytes(32).toString('hex')
const sha = (t) => crypto.createHash('sha256').update(String(t)).digest('hex')
const mask = (e) => { const [u, d] = String(e).split('@'); return `${u.slice(0, 2)}${'•'.repeat(Math.max(2, Math.min(6, u.length - 2)))}@${d}` }
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`)

/** What the other device is, in words nobody can use to write something else there. */
export function deviceLabel(req, body, kind) {
  const ua = String(req?.headers?.['user-agent'] || '')
  if (kind === 'web') {
    const b = /Edg\//.test(ua) ? 'Edge' : /OPR\//.test(ua) ? 'Opera' : /SamsungBrowser/.test(ua) ? 'Samsung Internet' : /Firefox\//.test(ua) ? 'Firefox' : /Chrome\//.test(ua) ? 'Chrome' : /Safari\//.test(ua) ? 'Safari' : 'Browser'
    const s = /iPhone/.test(ua) ? 'iPhone' : /iPad/.test(ua) ? 'iPad' : /Android/.test(ua) ? 'Android' : /Windows/.test(ua) ? 'Windows' : /Macintosh/.test(ua) ? 'Mac' : /Linux/.test(ua) ? 'Linux' : ''
    return s ? `${b} · ${s}` : b
  }
  const name = String(body?.name || '').replace(/[^\p{L}\p{N} .,_()+-]/gu, '').replace(/\s+/g, ' ').trim().slice(0, 40)
  return name || (kind === 'ios' ? 'iPhone' : 'Android')
}

/** env: { db, save, grant(email, ask) -> answer with a new token, live(a) -> [{hash, who, ask, seen}], linked(a), notify(a, label), mail(email, label, link) } */
export function createLogins(env) {
  const byPoll = new Map(), byLink = new Map(), byMail = new Map()   // sha of the secrets -> what waits; email -> what waits
  const made = new Map()                                             // email -> times of the latest asks

  const forget = (x) => {
    clearTimeout(x.timer); clearTimeout(x.end)
    byPoll.delete(x.poll); if (x.link) byLink.delete(x.link)
    if (byMail.get(x.email) === x) byMail.delete(x.email)
  }
  const deniedToday = (a) => (a.denied?.day === today() ? a.denied.n : 0)
  const closed = (a) => deniedToday(a) >= DAY_DECLINES
  const CLOSED = [429, { error: 'denied_today', message: 'Logging in was declined 3 times today. Try again tomorrow.' }]

  async function sendLink(x) {
    if (x.state !== 'ask' && x.state !== 'mail') return
    x.state = 'mail'
    x.sentAt = Date.now()
    clearTimeout(x.timer)
    if (x.link) byLink.delete(x.link)   // only the newest link works
    const s = secret()
    x.link = sha(s)
    byLink.set(x.link, x)
    x.until = Date.now() + LINK_MS
    clearTimeout(x.end)
    x.end = setTimeout(() => { if (x.state === 'mail') x.state = 'old'; setTimeout(() => forget(x), 60_000).unref?.() }, LINK_MS)
    x.end.unref?.()
    x.mailed = await env.mail(x.email, x.label, `${PUBLIC}/l/${s}`)
  }
  const view = (x) => ({ ok: true, wait: x.state === 'mail' ? 'email' : 'device', left: Math.max(0, Math.ceil((x.until - Date.now()) / 1000)), email: mask(x.email), againIn: x.state === 'mail' ? Math.max(0, Math.ceil((x.sentAt + 60_000 - Date.now()) / 1000)) : 0, ...(x.mailed === 'failed' ? { emailFailed: true } : {}) })

  return {
    /** A log in whose password / Google sign-in was right. proven = the email itself was just checked with a code.
     *  Returns null when it may go on at once, else [status, answer] for the new device. */
    async start(email, d, { proven = false } = {}) {
      const a = env.db().byEmail[email]
      const live = env.live(a), same = !!d.who && live.some((s) => s.who === d.who), back = !live.length && !!d.who && a.last === d.who
      if (closed(a) && !same && !back) return CLOSED
      const before = byMail.get(email)
      if (before && d.who && before.who === d.who) {
        if (before.state === 'yes') { forget(before); return null }                     // allowed a moment ago (an app without the waiting page)
        if (before.state === 'no') { forget(before); return [403, { error: 'declined', message: 'The other device declined.' }] }
      }
      if (same) return null                                                             // the same device again
      if (d.device && live.some((s) => !s.who) && (a.devs || []).includes(d.device)) return null   // the same phone, logged in before this rule
      if (!live.length && (proven || !env.linked(a))) return null
      if (before && d.who && before.who === d.who && (before.state === 'ask' || before.state === 'mail')) return [200, { ...view(before), poll: before.pollRaw }]
      const times = (made.get(email) || []).filter((t) => Date.now() - t < 3600_000)
      if (times.length >= 6) return [429, { error: 'too_many', message: 'Too many log in requests for this account. Try again in an hour.' }]
      made.set(email, [...times, Date.now()])
      if (made.size > 5000) for (const [k, v] of made) if (Date.now() - v[v.length - 1] > 3600_000) made.delete(k)
      if (before) forget(before)                                                        // only the newest one waits
      const poll = secret()
      const x = { id: crypto.randomBytes(8).toString('hex'), poll: sha(poll), pollRaw: poll, email, ...d, at: Date.now(), until: Date.now() + ASK_MS, state: 'ask' }
      byPoll.set(x.poll, x); byMail.set(email, x)
      const canAnswer = live.some((s) => s.ask && Date.now() - (s.seen || 0) < SEEN_MS)
      if (canAnswer) {
        env.notify(a)
        x.timer = setTimeout(() => sendLink(x).catch(() => {}), ASK_MS)
        x.timer.unref?.()
      } else {
        if (live.length) env.notify(a)   // an older app: it is told, but has no Accept button
        await sendLink(x)
        if (back && x.mailed === 'failed') { forget(x); return null }                   // the phone that just logged out is not shut out while no email can be sent
      }
      return [200, { ...view(x), poll }]
    },

    /** The new device asks how it stands. */
    async wait(poll, again = false) {
      const x = typeof poll === 'string' && poll.length === 64 ? byPoll.get(sha(poll)) : null
      if (!x || x.state === 'old') { if (x) forget(x); return [410, { error: 'gone', message: 'This took too long. Log in again.' }] }
      if (x.state === 'no') { forget(x); return closed(env.db().byEmail[x.email] || {}) ? CLOSED : [403, { error: 'declined', message: 'The other device declined.' }] }
      if (x.state === 'yes') {
        forget(x)
        if (!env.db().byEmail[x.email]) return [410, { error: 'gone', message: 'This took too long. Log in again.' }]
        return [200, env.grant(x.email, x)]
      }
      // the device that was asked logged out meanwhile: nobody is left to answer
      if (x.state === 'ask' && !env.live(env.db().byEmail[x.email]).length) await sendLink(x)
      else if (x.state === 'mail' && again && Date.now() - x.sentAt > 60_000) await sendLink(x)
      return [200, view(x)]
    },
    cancel(poll) { const x = typeof poll === 'string' && byPoll.get(sha(poll)); if (x && x.state !== 'yes') forget(x) },

    /** For the device that is logged in: who wants to log in now (null = nobody). */
    pending(email) {
      const x = byMail.get(email)
      return x && (x.state === 'ask' || x.state === 'mail') ? { id: x.id, label: x.label, at: x.at } : null
    },
    answer(email, id, yes) {
      const x = byMail.get(email), a = env.db().byEmail[email]
      if (!a || !x || x.id !== String(id) || (x.state !== 'ask' && x.state !== 'mail')) return false
      clearTimeout(x.timer)
      x.state = yes ? 'yes' : 'no'
      if (x.link) byLink.delete(x.link)
      if (!yes) { a.denied = { day: today(), n: deniedToday(a) + 1 }; env.save() }
      clearTimeout(x.end)
      x.end = setTimeout(() => forget(x), 15 * 60_000); x.end.unref?.()   // the new device has so long to hear it
      return true
    },
    closed, CLOSED,
    reopen(a) { delete a.denied },

    /** The page behind the link in the email. Opening it does nothing (mail programs open links by themselves): the button does. */
    page(req, res, url) {
      const m = /^\/l\/([a-f0-9]{64})$/.exec(url.pathname)
      if (!m) return false
      const x = byLink.get(sha(m[1])), good = x && x.state === 'mail' && Date.now() < x.until
      let body
      if (!good) body = '<h2>This link does not work any more</h2><p>Go back to Zanebot and log in again.</p>'
      else if (req.method === 'POST') {
        byLink.delete(x.link)
        x.state = 'yes'
        clearTimeout(x.end); x.end = setTimeout(() => forget(x), 15 * 60_000); x.end.unref?.()
        body = `<div class="ok">✓</div><h2>Verified</h2><p>Go back to <b>${esc(x.label)}</b>. It logs in by itself.</p>`
      } else body = `<h2>Log in to Zanebot?</h2><p><b>${esc(x.label)}</b> wants to use your account ${esc(mask(x.email))}.</p><form method="post"><button>Verify</button></form><p class="s">Other devices are then logged out. Not you? Close this page: nothing happens.</p>`
      res.writeHead(good ? 200 : 410, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer', 'X-Content-Type-Options': 'nosniff', 'X-Frame-Options': 'DENY', 'X-Robots-Tag': 'noindex',
        'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'" })
      res.end(`<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Zanebot</title><style>body{margin:0;font-family:system-ui,sans-serif;background:#0E1412;color:#EAF1ED;display:flex;min-height:100vh;align-items:center;justify-content:center}
.c{background:#18211D;border-radius:22px;padding:28px 22px;max-width:340px;margin:16px;text-align:center}.l{width:64px;height:64px;border-radius:32px;background:#2FB07F;color:#fff;font-weight:800;font-size:28px;line-height:64px;margin:0 auto 14px}
h2{margin:0;font-size:21px}p{color:#A9B7B0;line-height:1.5}b{color:#EAF1ED}button{width:100%;border:0;background:#2FB07F;color:#fff;font:800 17px system-ui;border-radius:14px;padding:15px;cursor:pointer}.s{font-size:12.5px}.ok{font-size:44px;color:#2FB07F;line-height:1;margin-bottom:8px}</style></head><body><div class="c"><div class="l">Z</div>${body}</div></body></html>`)
      return true
    },
  }
}

export const linkEmailHtml = (label, link) => `
<div style="font-family:-apple-system,Segoe UI,Roboto,Arial,sans-serif;max-width:420px;margin:0 auto;padding:32px 24px;background:#F4F1EA;">
  <div style="text-align:center;margin-bottom:22px;">
    <div style="display:inline-block;width:52px;height:52px;line-height:52px;border-radius:50%;background:#203429;color:#ffffff;font-size:20px;font-weight:800;font-family:Arial,sans-serif;">Z</div>
    <div style="margin-top:10px;font-size:19px;font-weight:800;color:#18231F;">Zanebot</div>
  </div>
  <div style="background:#ffffff;border-radius:16px;padding:26px 20px;text-align:center;">
    <p style="color:#18231F;font-size:15px;margin:0 0 18px;"><b>${esc(label)}</b> wants to log in to your account.</p>
    <a href="${esc(link)}" style="display:inline-block;background:#1B7F5A;color:#ffffff;text-decoration:none;font-weight:800;font-size:16px;border-radius:12px;padding:14px 34px;">Verify</a>
    <p style="color:#6D736F;font-size:13px;margin:18px 0 0;">The link works for 15 minutes. Other devices are then logged out.</p>
  </div>
  <p style="color:#A3AEA5;font-size:12px;text-align:center;margin-top:20px;">Not you? Ignore this email, nobody gets in. Then change your password.</p>
</div>`.trim()
