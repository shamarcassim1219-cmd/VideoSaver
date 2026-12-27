// Notifications of WhatsApp messages for the owner's phones, like the ones WhatsApp shows.
// Google only gets "wake up" (no names, no words). The phone then asks this server what is new, with a key that was given to it while
// it was logged in; that key can read what is new, answer a chat and mark it as read, nothing else.
import crypto from 'node:crypto'

const PHONES = 6, FRESH = 12 * 3600_000, ALERT_FOR = 20 * 60_000
export const okPhone = (d) => /^[A-Za-z0-9_-]{6,80}$/.test(String(d || ''))
const same = (a, b) => typeof a === 'string' && typeof b === 'string' && a.length === b.length && crypto.timingSafeEqual(Buffer.from(a), Buffer.from(b))

/**
 * o.phones()            the saved phones { id: { key, msg, grp, txt, onl, at } } (kept in the bot's settings)   o.save()
 * o.chats()             all chats: { jid, unread, at, msgs }        o.name(jid)      o.quiet(jid)  muted, archived or locked
 * o.wake(phone, quiet, again)  tells one phone to ask. quiet: only something was read; again: 1, 2, 3 = it did not ask after the time before
 */
const SIGN = { image: ['📷', 'Photo'], video: ['🎥', 'Video'], audio: ['🎤', 'Voice message'], sticker: ['🖼️', 'Sticker'], document: ['📄', 'File'], location: ['📍', 'Location'], contact: ['👤', 'Contact'], poll: ['📊', 'Poll'] }
function words(m) {
  const s = SIGN[m.kind]
  if (!s) return String(m.text || '')
  if (m.kind === 'audio' && m.secs) return `${s[0]} ${s[1]} (${Math.floor(m.secs / 60)}:${String(Math.floor(m.secs % 60)).padStart(2, '0')})`
  return `${s[0]} ${m.caption || m.file || s[1]}`
}

export function createPush(o, { gap = 3500, now = () => Date.now(), again = [20_000, 90_000, 300_000] } = {}) {
  const last = new Map(), timers = new Map(), waits = new Map(), told = new Set()   // told: chats a phone was woken for and that are not read yet
  let alerts = []
  const isGroup = (jid) => String(jid).endsWith('@g.us')

  const calm = (d) => { clearTimeout(waits.get(d)); waits.delete(d) }
  /** Wakes a phone; one that does not ask then is woken again some times (the push got lost, or the phone slept on). */
  function go(d, quiet) {
    o.wake(d, quiet, 0)
    if (quiet || /^(ios|web)-/.test(d)) return
    calm(d)
    const step = (i) => {
      if (i >= again.length) return waits.delete(d)
      const t = setTimeout(() => { if (!o.phones()[d]) return calm(d); o.wake(d, false, i + 1); step(i + 1) }, again[i])
      t.unref?.()
      waits.set(d, t)
    }
    step(0)
  }
  /** Many messages at once wake a phone one time now and one time at the end, never for each of them. */
  function wake(want, quiet = false) {
    for (const [d, p] of Object.entries(o.phones())) {
      if (!want(p)) continue
      // a quiet one never holds back a new message: they count apart
      const k = d + (quiet ? ' q' : ''), wait = (last.get(k) || 0) + gap - now()
      if (wait <= 0) { last.set(k, now()); go(d, quiet); continue }
      if (timers.has(k)) continue
      const t = setTimeout(() => { timers.delete(k); if (o.phones()[d]) { last.set(k, now()); go(d, quiet) } }, wait)
      t.unref?.()
      timers.set(k, t)
    }
  }
  return {
    /** The phone asked: it is awake. */
    asked: calm,
    any: (k) => Object.values(o.phones()).some((p) => p[k]),
    set(d, { msg = true, grp = true, txt = true, onl = true, token = '' } = {}) {
      const all = o.phones(), old = all[d]
      all[d] = { key: old?.key || crypto.randomBytes(24).toString('hex'), msg: !!msg, grp: !!grp, txt: !!txt, onl: !!onl, at: now(), ...(/^[\w:-]{20,400}$/.test(token) ? { token } : {}) }
      const ids = Object.keys(all).sort((a, b) => all[b].at - all[a].at)
      for (const x of ids.slice(PHONES)) delete all[x]
      o.save()
      return all[d].key
    },
    off(d) { if (o.phones()[d]) { delete o.phones()[d]; for (const k of [d, d + ' q']) { clearTimeout(timers.get(k)); timers.delete(k) } calm(d); o.save() } },
    ok: (d, key) => same(o.phones()[d]?.key, String(key || '')),
    /** A message came in just now. */
    message(jid, at) {
      if (now() - at > 10 * 60_000 || o.quiet(jid)) return
      told.add(jid)
      wake((p) => isGroup(jid) ? p.grp : p.msg)
    },
    /** It was read somewhere else: the notification goes away. */
    read(jid) { if (told.delete(jid)) wake((p) => isGroup(jid) ? p.grp : p.msg, true) },
    /** Somebody the owner chose came online, and the like. true = a phone hears about it. */
    alert(jid, title, text) {
      if (!this.any('onl')) return false
      alerts = [...alerts.filter((a) => now() - a.at < ALERT_FOR), { jid, title, text, at: now() }].slice(-20)
      wake((p) => p.onl)
      return true
    },
    items(d) {
      const p = o.phones()[d]
      if (!p) return []
      const out = []
      for (const c of o.chats()) {
        const g = isGroup(c.jid)
        if (!c.unread || !(g ? p.grp : p.msg) || now() - c.at > FRESH || o.quiet(c.jid)) continue
        const msgs = (c.msgs || []).filter((m) => !m.fromMe && !m.del).slice(-Math.min(c.unread, 6))
        if (!msgs.length) continue
        out.push({ chat: c.jid, title: o.name(c.jid), group: g, n: c.unread, at: msgs.at(-1).at, reply: true, face: !g,
          msgs: p.txt ? msgs.map((m) => ({ id: m.id, at: m.at, who: g ? m.who || '' : '', text: words(m).replace(/\s+\n/g, '\n').slice(0, 400) }))
            : [{ id: msgs.at(-1).id, at: msgs.at(-1).at, who: '', text: c.unread > 1 ? `${c.unread} new messages` : 'New message' }] })
      }
      out.sort((a, b) => a.at - b.at)
      const l = out.slice(-12)
      if (p.onl) for (const a of alerts) if (now() - a.at < ALERT_FOR) l.push({ chat: 'alert:' + a.jid, jid: a.jid, title: a.title, at: a.at, face: true, alert: true, msgs: [{ id: 'a' + a.at, at: a.at, who: '', text: a.text }] })
      return l
    },
    stop() { for (const t of [...timers.values(), ...waits.values()]) clearTimeout(t); timers.clear(); waits.clear() }
  }
}
