// =====================================================================
//  Zonara: what a person's OWN Telegram account can do here and Telegram itself cannot (or only with Premium).
//  While the Telegram package runs the account stays connected on this server, so that deleted messages, old texts of edited
//  ones and view-once media of the person's own chats are kept for them, and alerts and answers work with the phone off.
//  Everything is in one encrypted file per login (t-<id>.json) and encrypted files next to it; only that login reads it.
//  Logging out of Telegram here deletes all of it.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { readSecure, writeSecure } from './vault.js'

const MIN = 60_000, HOUR = 60 * MIN, DAY = 24 * HOUR, SL = 330 * MIN
const KEEP = { priv: 1500, grp: 1000, list: 200, blobs: 60, bytes: 80_000_000, one: 25_000_000 }
const MAX_ON = () => Number(process.env.TG_WATCH_MAX) || 120      // accounts that stay connected at the same time
const now = () => Date.now()
const rnd = () => crypto.randomBytes(8).toString('hex')
const cut = (v, n) => String(v ?? '').replace(/\s+$/, '').slice(0, n)
const list = (v) => (Array.isArray(v) ? v : [])

/** The chat of a message as the app names it: user 123, small group -123, channel or big group -100123. */
export function chatOf(p) {
  if (!p) return ''
  if (p.channelId != null) return '-100' + p.channelId
  if (p.chatId != null) return '-' + p.chatId
  return p.userId != null ? String(p.userId) : ''
}
const slDay = (t = now()) => new Date(t + SL).toISOString().slice(0, 10)
const slMin = (t = now()) => Math.floor((t + SL) / MIN) % 1440
const hm = (v, d) => { const m = /^(\d{1,2}):(\d{2})$/.exec(String(v || '')); return m && +m[1] < 24 && +m[2] < 60 ? +m[1] * 60 + +m[2] : d }
const inHours = (a, t = slMin()) => { const f = hm(a.from, -1), u = hm(a.to, -1); return f < 0 || u < 0 || f === u ? true : f < u ? t >= f && t < u : t >= f || t < u }

const BLANK = () => ({
  set: { deleted: true, edits: true, once: true, ghost: false, notes: false, strangers: false },
  del: [], edit: [], once: [], names: {}, watch: [], seen: {}, words: [], hits: [], auto: { on: false, text: '', from: '', to: '', rules: [] }, away: {},
  strange: [], okay: [], boom: [], stats: {}
})

export function makePlus(o) {
  // o: dir, lib(), open(id, user), peer(session, chat), personOf(entity), fileInfo(chat, m), textOf(m, f), allowed(acc), notify(acc, title, text), codeOf(e), explain(e), changeVoice, toOgg, hear, dead(id, e)
  const on = new Map()      // id -> { d, s, u, msgs, dirty, off() }
  const fileOf = (id) => path.join(o.dir(), `t-${id}.json`), blobDir = (id) => path.join(o.dir(), `m-${id}`)
  const load = (id) => { const d = readSecure(fileOf(id), {}), b = BLANK(); return { ...b, ...d, set: { ...b.set, ...d.set }, auto: { ...b.auto, ...d.auto } } }
  const store = (id, w) => { w.dirty = false; writeSecure(fileOf(id), w.d) }
  const mark = (w) => { w.dirty = true }
  const saver = setInterval(() => { for (const [id, w] of on) if (w.dirty) try { store(id, w) } catch (e) { console.log('[tg+] save ' + (e?.name || 'Error')) } }, 20_000)
  saver.unref?.()
  const add = (l, x, n = KEEP.list) => { l.unshift(x); if (l.length > n) l.length = n }
  const tell = (w, title, text) => { try { o.notify?.(w.u.acc, title, cut(text, 160)) } catch {} }

  // ---- saved photos, videos and voices ----
  function putBlob(id, w, data, mime) {
    const name = rnd()
    fs.mkdirSync(blobDir(id), { recursive: true, mode: 0o700 })
    writeSecure(path.join(blobDir(id), name), { mime, b: Buffer.from(data).toString('base64') })
    w.d.blobs = [...list(w.d.blobs), { name, size: data.length, at: now() }]
    let sum = w.d.blobs.reduce((a, b) => a + b.size, 0)
    while (w.d.blobs.length > KEEP.blobs || sum > KEEP.bytes) { const x = w.d.blobs.shift(); sum -= x.size; fs.rmSync(path.join(blobDir(id), x.name), { force: true }) }
    return 's:' + name
  }
  function blob(id, ref) {
    const m = /^s:([a-f0-9]{16})$/.exec(ref)
    const x = m && readSecure(path.join(blobDir(id), m[1]), null)
    return x ? { data: Buffer.from(x.b, 'base64'), mime: x.mime } : null
  }
  async function keepFile(id, w, m, f) {
    if (!f || f.big || Number(m.file?.size || 0) > KEEP.one) return null
    const data = await w.s.client.downloadMedia(m, {})
    if (!data?.length) return null
    const mime = f.k === 'photo' ? 'image/jpeg' : m.file?.mimeType || 'application/octet-stream'
    return { k: f.k, id: putBlob(id, w, data, mime), dur: f.dur, name: f.name }
  }

  // ---- names ----
  async function nameOf(w, id, hint) {
    if (!id) return ''
    const known = w.d.names[id]
    if (known && !hint) return known
    let n = hint ? o.personOf(hint) : ''
    if (!n && w.s.peers.has(id)) try { n = o.personOf(await w.s.client.getEntity(w.s.peers.get(id))) } catch {}
    if (n && n !== known) {
      w.d.names[id] = n.slice(0, 80)
      const k = Object.keys(w.d.names); if (k.length > 1500) for (const x of k.slice(0, 300)) delete w.d.names[x]
      mark(w)
    }
    return n || known || ''
  }

  // ---- what comes in ----
  function remember(w, c, x, big) {
    const m = big ? w.grp : w.msgs, key = big ? c + ':' + x.m : String(x.m)
    m.delete(key); m.set(key, x)
    const max = big ? KEEP.grp : KEEP.priv
    while (m.size > max) m.delete(m.keys().next().value)
  }
  function count(w, c, out) {
    const d = (w.d.stats[slDay()] ||= { s: 0, r: 0, by: {} }), by = (d.by[c] ||= [0, 0])
    if (out) { d.s++; by[0]++ } else { d.r++; by[1]++ }
    const days = Object.keys(w.d.stats).sort(); while (days.length > 31) delete w.d.stats[days.shift()]
    const ks = Object.keys(d.by); if (ks.length > 400) for (const k of ks.sort((a, b) => d.by[a][0] + d.by[a][1] - d.by[b][0] - d.by[b][1]).slice(0, 150)) delete d.by[k]
  }
  async function came(id, w, m) {
    const c = chatOf(m.peerId)
    if (!c || !m.id || m.className === 'MessageService' || m.action) return
    if (m.post) return                                     // broadcast channels: nothing of a person
    const priv = !c.startsWith('-'), big = c.startsWith('-100'), out = !!m.out, f = o.fileInfo(c, m), t = o.textOf(m, f)
    const who = priv ? c : chatOf(m.fromId) || c
    const x = { c, m: +m.id, w: who, o: out ? 1 : 0, t: cut(t, 2000), k: f?.k || '', at: +m.date * 1000 || now() }
    if (f && !f.big && priv && !out) x.raw = m             // only in memory: the file of a deleted message can still be fetched for a while
    remember(w, c, x, big)
    if (w.msgs.size > 300) { let n = 0; for (const y of [...w.msgs.values()].reverse()) if (y.raw && ++n > 120) delete y.raw }
    count(w, c, out)
    if (out) { if (priv) w.wrote.set(c, now()); return mark(w) }
    mark(w)
    const name = await nameOf(w, who, m._sender || m.sender)
    if (priv && w.d.set.once && Number(m.media?.ttlSeconds) > 0) await once(id, w, m, c, f, name)
    const low = ' ' + String(m.message || '').toLowerCase() + ' '
    const hit = w.d.words.find((k) => low.includes(k))
    if (hit) {
      const title = priv ? name : await nameOf(w, c, m._chat || m.chat)
      add(w.d.hits, { k: hit, c, m: x.m, n: name, g: priv ? '' : title, t: cut(m.message, 300), at: x.at })
      if (now() - (w.told.get('w:' + hit) || 0) > MIN) { w.told.set('w:' + hit, now()); tell(w, `🔎 ${hit}`, `${title}: ${m.message}`) }
    }
    if (!priv) return
    const bot = !!(m._sender || m.sender)?.bot || c === '777000'
    if (bot) return
    if (w.d.set.strangers && await stranger(w, m, c, name, x)) return
    if (w.d.set.notes && !hit && now() - (w.told.get('n:' + c) || 0) > 15_000) { w.told.set('n:' + c, now()); tell(w, name || 'Telegram', x.t) }
    await autoReply(w, c, String(m.message || ''))
  }
  async function once(id, w, m, c, f, name) {
    const e = { id: rnd(), c, n: name, at: now(), f: null, t: cut(m.message, 300) }
    try { e.f = await keepFile(id, w, m, f || {}) } catch (x) { console.log('[tg+] once ' + (x?.name || 'Error')) }
    if (!e.f) return
    add(w.d.once, e, 60); mark(w)
    tell(w, 'View once saved', name || 'Telegram')
  }
  /** Somebody who is no contact and to whom the person never wrote: into the archive, silent. true = it was one. */
  async function stranger(w, m, c, name, x) {
    if (w.d.okay.includes(c)) return false
    const old = w.d.strange.find((s) => s.c === c)
    if (old) { old.t = x.t; old.at = x.at; old.cnt = (old.cnt || 1) + 1; mark(w); return true }
    const p = await o.peer(w.s, c), who = m._sender || m.sender || await w.s.client.getEntity(p)
    if (who?.contact || who?.mutualContact || who?.self) return false
    const last = await w.s.client.getMessages(p, { limit: 20 })
    if ([...last].some((y) => y?.out)) { w.d.okay = [c, ...w.d.okay].slice(0, 1000); return false }
    await w.s.client.editPeerFolders(p, 1)
    await w.s.client.updateNotifySettings(p, { muteUntil: 2147483647 })
    add(w.d.strange, { c, n: name, t: x.t, at: x.at, cnt: 1 }, 100); mark(w)
    return true
  }
  async function autoReply(w, c, text) {
    const a = w.d.auto, low = text.toLowerCase().trim()
    const lim = () => { const h = w.sent.filter((t) => now() - t < HOUR); w.sent = h; if (h.length >= 30) return false; h.push(now()); return true }
    const r = list(a.rules).find((x) => low === x.w || (x.w.length > 2 && (' ' + low + ' ').includes(' ' + x.w + ' ')))
    if (r) {
      if (now() - (w.told.get('r:' + c) || 0) < 20_000 || !lim()) return
      w.told.set('r:' + c, now())
      return void await w.s.client.sendMessage(await o.peer(w.s, c), { message: r.t, parseMode: false })
    }
    if (!a.on || !a.text || !inHours(a)) return
    if (now() - (w.wrote.get(c) || 0) < 10 * MIN || now() - (w.d.away[c] || 0) < 3 * HOUR || !lim()) return
    w.d.away[c] = now()
    for (const k of Object.keys(w.d.away)) if (now() - w.d.away[k] > DAY) delete w.d.away[k]
    mark(w)
    await w.s.client.sendMessage(await o.peer(w.s, c), { message: a.text, parseMode: false })
    w.wrote.delete(c)
  }
  async function gone(id, w, u) {
    const ch = u.channelId != null ? '-100' + u.channelId : ''
    for (const n of list(u.messages)) {
      const x = ch ? w.grp.get(ch + ':' + n) : w.msgs.get(String(n))
      if (!x || w.mine.has(x.c + ':' + n)) continue
      const raw = x.raw
      if (ch) w.grp.delete(ch + ':' + n); else w.msgs.delete(String(n))
      if (x.o || !w.d.set.deleted) continue
      const e = { id: rnd(), c: x.c, m: x.m, n: await nameOf(w, x.w), g: x.c.startsWith('-') ? await nameOf(w, x.c) : '', t: x.t, k: x.k, at: x.at, del: now() }
      add(w.d.del, e); mark(w)
      if (raw) try { const f = await keepFile(id, w, raw, o.fileInfo(x.c, raw)); if (f) { e.f = f; mark(w) } } catch {}
    }
  }
  async function edited(w, m) {
    const c = chatOf(m.peerId)
    if (!c || m.post) return
    const big = c.startsWith('-100'), x = big ? w.grp.get(c + ':' + m.id) : w.msgs.get(String(m.id))
    if (!x) return
    const t = cut(o.textOf(m, o.fileInfo(c, m)), 2000)
    if (t === x.t) return                                  // a reaction or a link picture is an "edit" too
    const old = x.t
    x.t = t
    if (x.o || !w.d.set.edits) return
    add(w.d.edit, { id: rnd(), c, m: x.m, n: await nameOf(w, x.w), g: c.startsWith('-') ? await nameOf(w, c) : '', old, t, at: x.at, ed: now() }); mark(w)
  }
  /** Online or offline of somebody who is watched. */
  function status(w, uid, st) {
    const p = w.d.watch.find((x) => x.id === uid)
    if (!p) return
    const online = st?.className === 'UserStatusOnline' && +st.expires * 1000 > now() - 5000
    const log = (w.d.seen[uid] ||= []), last = log[0], isOn = !!last && !last.off
    if (online === isOn) return
    if (online) {
      log.unshift({ on: now(), off: 0 })
      if (log.length > 100) log.length = 100
      if (p.bell !== false && now() - (w.told.get('o:' + uid) || 0) > 3 * MIN) { w.told.set('o:' + uid, now()); tell(w, `🟢 ${p.n}`, 'is online on Telegram') }
    } else last.off = Math.min(now(), +st?.wasOnline * 1000 || now())
    mark(w)
  }

  // ---- staying connected ----
  async function start(id, u) {
    if (on.has(id) || !u?.acc) return on.get(id) || null
    if (on.size >= MAX_ON()) return null
    const w = { d: load(id), u, s: null, msgs: new Map(), grp: new Map(), wrote: new Map(), told: new Map(), mine: new Set(), sent: [], dirty: false }
    on.set(id, w)
    try {
      const s = w.s = await o.open(id, u), L = o.lib()
      s.keep = true
      const safe = (f) => async (...a) => { try { await f(...a) } catch (e) { if (!o.dead(id, e)) console.log('[tg+] ' + (o.codeOf(e) || e?.name || 'Error').slice(0, 60)) } }
      const onNew = safe((e) => came(id, w, e.message)), a1 = new L.NewMessage({})
      const onRaw = safe((x) => {
        const k = x?.className
        if (k === 'UpdateDeleteMessages' || k === 'UpdateDeleteChannelMessages') return gone(id, w, x)
        if (k === 'UpdateEditMessage' || k === 'UpdateEditChannelMessage') return edited(w, x.message)
        if (k === 'UpdateUserStatus') return status(w, String(x.userId), x.status)
      }), a2 = new L.Raw({})
      s.client.addEventHandler(onNew, a1); s.client.addEventHandler(onRaw, a2)
      try { await o.warm(s) } catch (e) { if (o.dead(id, e)) return null }   // the chat list: who is who, and Telegram starts to send what is new
      w.off = () => { try { s.client.removeEventHandler(onNew, a1); s.client.removeEventHandler(onRaw, a2) } catch {} s.keep = false }
      return w
    } catch (e) {
      on.delete(id); o.dead(id, e)
      return null
    }
  }
  function stop(id, wipe = false) {
    const w = on.get(id)
    on.delete(id)
    if (w) { w.off?.(); if (!wipe) try { store(id, w) } catch {} }
    if (wipe) { fs.rmSync(fileOf(id), { force: true }); fs.rmSync(blobDir(id), { recursive: true, force: true }) }
  }
  /** Which logins should be connected: the package runs. Called at the start and every 10 minutes. */
  let turning = false
  async function round(users) {
    if (turning) return
    turning = true
    try {
      for (const [id, w] of on) if (!o.allowed(w.u.acc)) stop(id); else if (w.s && w.s.client.connected === false) { stop(id); o.drop(id) }
      for (const [id, u] of users()) if (!on.has(id) && u.acc && o.allowed(u.acc)) { await start(id, u); await new Promise((r) => setTimeout(r, o.gap ?? 1500).unref?.()) }
    } finally { turning = false }
  }
  /** Telegram does not tell everybody's state by itself: the watched ones are looked at once a minute. */
  async function look() {
    for (const [id, w] of on) for (const p of w.s ? w.d.watch.slice(0, 10) : []) {
      try { status(w, p.id, (await w.s.client.getEntity(await o.peer(w.s, p.id)))?.status) } catch (e) { if (o.dead(id, e)) break }
    }
  }
  async function blow() {
    for (const w of on.values()) for (const b of [...w.d.boom]) if (b.at <= now()) {
      w.d.boom = w.d.boom.filter((x) => x !== b); mark(w)
      try { w.mine.add(b.c + ':' + b.m); await w.s.client.deleteMessages(await o.peer(w.s, b.c), [b.m], { revoke: true }) } catch (e) { console.log('[tg+] boom ' + o.codeOf(e).slice(0, 40)) }
    }
  }

  // ---- the app asks ----
  const used = new Map()
  const often = (id, k, n, per) => { const key = id + k, l = (used.get(key) || []).filter((t) => now() - t < per); if (l.length >= n) return true; l.push(now()); used.set(key, l); if (used.size > 3000) used.delete(used.keys().next().value); return false }
  const mid = (v) => { const n = Math.floor(+v); return n > 0 && n < 2 ** 31 ? n : 0 }

  const TABS = { deleted: 'del', edits: 'edit', once: 'once', hits: 'hits' }
  const WHAT = ['plus', 'log', 'clear', 'watch', 'online', 'words', 'auto', 'strangers', 'search', 'stories', 'story', 'cleaner', 'leave', 'wipe', 'react', 'edit', 'del', 'forward', 'planned', 'unplan', 'translate', 'hear', 'read', 'stats', 'voice', 'media', 'say', 'find', 'mark', 'info']
  /** Answers one request; undefined = not one of these. ctx: { id, u, s, peer(chat), msgs(chat, p) } */
  async function app(p, body, { id, u, s, reply, bad }) {
    if (!WHAT.includes(p)) return undefined
    const w = await start(id, u) || (on.size >= MAX_ON() ? null : on.get(id))
    if (!w) return bad(503, 'full', 'Too many people use this right now. Please try again later.')
    const c = s.client, { Api } = o.lib(), ok = (x = {}) => reply({ ok: true, ...x })
    const d = w.d, save = () => store(id, w)
    if (p === 'plus') {
      if (body.set && typeof body.set === 'object') { for (const k of Object.keys(BLANK().set)) if (typeof body.set[k] === 'boolean') d.set[k] = body.set[k]; save() }
      return ok({ set: d.set, n: { deleted: d.del.length, edits: d.edit.length, once: d.once.length, hits: d.hits.length, strangers: d.strange.length } })
    }
    if (p === 'log') {
      const l = d[TABS[Object.hasOwn(TABS, body.tab) ? body.tab : 'deleted']]
      return ok({ list: body.chat ? l.filter((x) => x.c === String(body.chat)) : l, on: d.set[body.tab] })
    }
    if (p === 'clear') { if (Object.hasOwn(TABS, body.tab)) { d[TABS[body.tab]] = body.id ? d[TABS[body.tab]].filter((x) => x.id !== String(body.id)) : []; save() } return ok() }
    if (p === 'watch' || p === 'online') {
      if (p === 'watch' && body.chat) {
        const x = String(body.chat)
        if (!/^\d{1,20}$/.test(x)) return bad(400, 'bad_chat', 'Choose a person.')
        const have = d.watch.find((y) => y.id === x)
        if (body.off) { d.watch = d.watch.filter((y) => y.id !== x); delete d.seen[x] }
        else if (have) have.bell = body.bell !== false
        else {
          if (d.watch.length >= 10) return bad(400, 'full', 'You can watch 10 people.')
          const to = await o.peer(s, x), e = to && await c.getEntity(to)
          if (!e || e.bot) return bad(404, 'not_found', 'This chat was not found.')
          d.watch.push({ id: x, n: o.personOf(e).slice(0, 80), bell: true })
          w.told.set('o:' + x, now()); status(w, x, e.status)   // online already: no alert for that
        }
        save()
      }
      return ok({ list: d.watch.map((x) => ({ ...x, bell: x.bell !== false, on: !!d.seen[x.id]?.[0] && !d.seen[x.id][0].off, log: list(d.seen[x.id]).slice(0, 60) })) })
    }
    if (p === 'words') {
      if (Array.isArray(body.words)) { d.words = [...new Set(body.words.map((x) => String(x).toLowerCase().trim().slice(0, 40)).filter((x) => x.length > 1))].slice(0, 20); save() }
      return ok({ words: d.words, list: d.hits })
    }
    if (p === 'auto') {
      if (body.auto && typeof body.auto === 'object') {
        const a = body.auto
        d.auto = { on: a.on === true, text: cut(a.text, 1000), from: hm(a.from, -1) < 0 ? '' : a.from, to: hm(a.to, -1) < 0 ? '' : a.to,
          rules: list(a.rules).map((r) => ({ w: String(r?.w || '').toLowerCase().trim().slice(0, 60), t: cut(r?.t, 1000) })).filter((r) => r.w && r.t).slice(0, 20) }
        d.away = {}; save()
      }
      return ok({ auto: d.auto })
    }
    if (p === 'strangers') {
      if (body.chat) {
        const x = String(body.chat), to = d.strange.some((y) => y.c === x) && await o.peer(s, x)
        if (!to) return bad(404, 'not_found', 'This chat was not found.')
        if (body.act === 'block') await c.block(to)
        else if (body.act === 'allow') { await c.editPeerFolders(to, 0); await c.updateNotifySettings(to, { muteUntil: 0 }); d.okay = [x, ...d.okay].slice(0, 1000) }
        d.strange = d.strange.filter((y) => y.c !== x); save()
      }
      return ok({ on: d.set.strangers, list: d.strange })
    }
    if (p === 'stats') {
      const days = Object.keys(d.stats).sort().slice(body.days == 1 ? -1 : body.days == 30 ? -30 : -7).filter((k) => body.days != 1 || k === slDay())
      const by = {}; let sent = 0, got = 0
      for (const k of days) { const x = d.stats[k]; sent += x.s; got += x.r; for (const [q, v] of Object.entries(x.by)) { by[q] ||= [0, 0]; by[q][0] += v[0]; by[q][1] += v[1] } }
      const top = Object.entries(by).sort((a, b) => b[1][0] + b[1][1] - a[1][0] - a[1][1]).slice(0, 10)
      const out = []
      for (const [q, v] of top) out.push({ c: q, n: await nameOf(w, q), s: v[0], r: v[1] })
      return ok({ sent, got, chats: Object.keys(by).length, top: out, days: days.map((k) => ({ d: k, s: d.stats[k].s, r: d.stats[k].r })), deleted: d.del.length })
    }
    if (p === 'search') {
      const q = String(body.q || '').trim().slice(0, 100)
      if (q.length < 2) return ok({ list: [] })
      if (often(id, 's', 20, MIN)) return bad(429, 'too_many', 'Too many tries. Wait a moment.')
      const one = body.chat ? await o.peer(s, String(body.chat)) : undefined   // only in this chat
      if (body.chat && !one) return bad(404, 'not_found', 'This chat was not found.')
      const l = await c.getMessages(one, { search: q, limit: 40 }), out = []
      for (const m of l) {
        const x = chatOf(m?.peerId)
        if (!x) continue
        const f = o.fileInfo(x, m)
        out.push({ c: x, m: m.id, o: m.out ? 1 : 0, n: await nameOf(w, x, m._chat || m.chat), w: o.personOf(m._sender || m.sender), t: cut(o.textOf(m, f), 300), at: +m.date * 1000, type: !x.startsWith('-') ? 'private' : m.post ? 'channel' : 'group' })
      }
      return ok({ list: out })
    }
    if (p === 'stories') {
      const r = await c.getAllStories({}), names = new Map()
      for (const e of [...list(r.users), ...list(r.chats)]) { const k = e.className === 'User' ? String(e.id) : '-100' + e.id; names.set(k, o.personOf(e)); if (!s.peers.has(k)) s.peers.set(k, e) }
      return ok({ list: list(r.peerStories).map((x) => { const k = chatOf(x.peer); return { c: k, n: names.get(k) || '', cnt: list(x.stories).length, new: list(x.stories).some((y) => y.id > (x.maxReadId || 0)), at: Math.max(0, ...list(x.stories).map((y) => +y.date || 0)) * 1000 } }).filter((x) => x.c && x.cnt) })
    }
    if (p === 'cleaner') {
      const old = now() - (body.days == 30 ? 30 : body.days == 365 ? 365 : 90) * DAY, l = await c.getDialogs({ limit: 500 }), out = []
      for (const x of l) {
        const e = x.entity
        if (x.isUser || !e || e.creator || e.left || e.deactivated) continue
        const at = (+x.date || +x.message?.date || 0) * 1000, k = String(x.id)
        s.peers.set(k, x.inputEntity || e)
        if (at && at < old) out.push({ c: k, n: x.title || x.name || '', type: x.isGroup ? 'group' : 'channel', at, admin: !!e.adminRights || undefined })
      }
      return ok({ list: out.sort((a, b) => a.at - b.at).slice(0, 200) })
    }
    if (p === 'leave') {
      const ids = [...new Set(list(body.chats).map(String))].filter((x) => /^-\d{1,20}$/.test(x)).slice(0, 20)
      let n = 0
      for (const x of ids) {
        const to = await o.peer(s, x)
        if (!to) continue
        if (x.startsWith('-100')) await c.leaveChannel(to)
        else await c.invoke(new Api.messages.DeleteChatUser({ chatId: BigInt(x.slice(1)), userId: new Api.InputUserSelf() }))
        n++; s.peers.delete(x)
        await new Promise((r) => setTimeout(r, o.gap ?? 700))    // slowly: Telegram stops an account that leaves many at once
      }
      return ok({ n })
    }

    if (p === 'find') {   // somebody new: a name, @username, a t.me link or a number
      const q = String(body.q || '').trim().slice(0, 80), num = /^\+?[\d\s()-]{8,20}$/.test(q) ? q.replace(/\D/g, '') : ''
      const un = /^(?:@|(?:https?:\/\/)?t\.me\/)([a-z]\w{3,31})\/?$/i.exec(q)?.[1]
      if (q.length < 3) return ok({ list: [] })
      if (often(id, 'find', 15, 10 * MIN)) return bad(429, 'too_many', 'Too many tries. Wait a moment.')
      const r = await c.invoke(num ? new Api.contacts.ResolvePhone({ phone: num }) : un ? new Api.contacts.ResolveUsername({ username: un }) : new Api.contacts.Search({ q, limit: 20 }))
      const all = new Map(), out = []
      for (const e of [...list(r.users), ...list(r.chats)]) all.set(e.className === 'User' ? String(e.id) : (e.className === 'Channel' ? '-100' : '-') + e.id, e)
      for (const x of r.peer ? [r.peer] : [...list(r.myResults), ...list(r.results)]) {
        const k = chatOf(x), e = all.get(k)
        if (!e || out.some((y) => y.c === k)) continue
        s.peers.set(k, e)
        out.push({ c: k, n: o.personOf(e).slice(0, 80), u: e.username || '', type: e.className === 'User' ? 'private' : e.broadcast ? 'channel' : 'group', cnt: +e.participantsCount || undefined })
      }
      return ok({ list: out.slice(0, 30) })
    }

    // everything from here is about one chat
    const chat = String(body.chat || ''), to = await o.peer(s, chat)
    if (!to) return bad(404, 'not_found', 'This chat was not found.')
    if (p === 'mark') {
      const a = String(body.act || '')
      if (a === 'read') await c.markAsRead(to)
      else if (a === 'mute' || a === 'unmute') await c.updateNotifySettings(to, { muteUntil: a === 'mute' ? 2147483647 : 0 })
      else if (a === 'archive' || a === 'unarchive') await c.editPeerFolders(to, a === 'archive' ? 1 : 0)
      else if (a === 'pin' || a === 'unpin') await c.invoke(new Api.messages.ToggleDialogPin({ pinned: a === 'pin', peer: new Api.InputDialogPeer({ peer: await c.getInputEntity(to) }) }))
      else return bad(400, 'bad_act', '')
      return ok()
    }
    if (p === 'info') {
      const e = await c.getEntity(to), me = e.className === 'User'
      let f = {}
      try {
        const r = await c.invoke(me ? new Api.users.GetFullUser({ id: to }) : e.className === 'Channel' ? new Api.channels.GetFullChannel({ channel: to }) : new Api.messages.GetFullChat({ chatId: BigInt(chat.slice(1)) }))
        f = r.fullUser || r.fullChat || {}
      } catch (x) { if (o.dead(id, x)) throw x }
      const st = me && !e.bot ? e.status : null
      return ok({ n: o.personOf(e), u: e.username || list(e.usernames)[0]?.username || '', phone: me && e.phone ? '+' + e.phone : '', about: String(f.about || '').slice(0, 500), bot: !!e.bot, ver: !!e.verified, prem: !!e.premium,
        cnt: me ? 0 : +(f.participantsCount || e.participantsCount || list(f.participants?.participants).length || 0), same: +f.commonChatsCount || 0,
        on: st?.className === 'UserStatusOnline', seen: st?.className === 'UserStatusOffline' ? +st.wasOnline * 1000 : 0 })
    }
    const fresh = async (x = {}) => ok({ ...x, msgs: await o.messages(s, chat, to, 0) })
    const m = mid(body.m)
    if (p === 'story') {
      const r = await c.getPeerStories(to)
      return ok({ list: list(r.stories?.stories).filter((x) => x.media).map((x) => ({ id: x.id, at: +x.date * 1000, t: cut(x.caption, 1000), f: storyFile(chat, x) })) })
    }
    if (p === 'wipe') {
      if (!chat.startsWith('-')) return bad(400, 'bad_chat', 'This is only for groups.')
      if (often(id, 'wipe', 6, HOUR)) return bad(429, 'too_many', 'Too many tries. Wait a moment.')
      let n = 0
      for (let i = 0; i < 10; i++) {
        const l = [...await c.getMessages(to, { fromUser: 'me', limit: 100 })].filter((x) => x?.id && x.out)
        if (!l.length) break
        for (const x of l) w.mine.add(chat + ':' + x.id)
        await c.deleteMessages(to, l.map((x) => x.id), { revoke: true })
        n += l.length
        if (l.length < 100) break
      }
      return ok({ n, more: n >= 1000 })
    }
    if (p === 'planned') return ok({ list: [...await c.getScheduledMessages(to)].map((x) => ({ m: x.id, t: cut(o.textOf(x, o.fileInfo(chat, x)), 500), at: +x.date * 1000 })).sort((a, b) => a.at - b.at) })
    if (p === 'say') {
      const text = String(body.text || '').trim().slice(0, 4096), re = mid(body.reply), at = Math.floor(+body.at || 0), boom = Math.floor(+body.boom || 0)
      if (!text) return bad(400, 'empty', 'Write a message first.')
      if (at && (at < now() + 30_000 || at > now() + 365 * DAY)) return bad(400, 'bad_time', 'Choose a time in the future.')
      const r = await c.sendMessage(to, { message: text, parseMode: false, ...(re ? { replyTo: re } : {}), ...(at ? { schedule: Math.floor(at / 1000) } : {}) })
      if (!at && boom >= 5 && boom <= 86400 && r?.id) { d.boom = [...d.boom, { c: chat, m: r.id, at: now() + boom * 1000 }].slice(-200); save() }
      return fresh(at ? { planned: true } : {})
    }
    if (p === 'voice' || p === 'media') {
      const data = Buffer.from(String(body.data || ''), 'base64'), re = mid(body.reply)
      if (data.length < 100) return bad(400, 'empty', 'Choose a file first.')
      if (p === 'voice') {
        let ogg
        try { ogg = await o.toOgg(body.voice ? await o.changeVoice(data, String(body.voice)) : data) } catch (e) { return bad(400, 'voice', e?.message === 'busy' ? 'Busy right now. Try again in a moment.' : 'That recording could not be used. Record it again.') }
        await sendTmp(c, to, ogg, 'voice.ogg', { voiceNote: true, ...(re ? { replyTo: re } : {}) })
      } else {
        const name = path.basename(String(body.name || 'file')).replace(/[^\p{L}\p{N}._ ()-]/gu, '_').slice(-80) || 'file'
        await sendTmp(c, to, data, name, { caption: cut(body.text, 1024), forceDocument: body.doc === true, supportsStreaming: true, ...(re ? { replyTo: re } : {}) })
      }
      return fresh()
    }
    if (p === 'forward') {
      const ids = list(body.ms).map(mid).filter(Boolean).slice(0, 50), where = await o.peer(s, String(body.to || ''))
      if (!ids.length || !where) return bad(400, 'bad_chat', 'Choose a chat.')
      await c.forwardMessages(where, { messages: ids, fromPeer: to, dropAuthor: body.hide === true })
      return ok()
    }
    if (p === 'del') {
      const ids = list(body.ms).map(mid).filter(Boolean).slice(0, 100)
      for (const x of ids) w.mine.add(chat + ':' + x)
      if (w.mine.size > 3000) w.mine = new Set([...w.mine].slice(-1000))
      if (ids.length) await c.deleteMessages(to, ids, { revoke: body.all === true })
      return fresh()
    }
    if (!m) return bad(400, 'bad_message', 'This message is not there any more.')
    if (p === 'unplan') { await c.deleteScheduledMessages(to, [m]); return ok() }
    if (p === 'react') { const e = String(body.e || '').slice(0, 16); await c.sendReaction(to, m, e ? [new Api.ReactionEmoji({ emoticon: e })] : []); return fresh() }
    if (p === 'edit') { const t = String(body.text || '').trim().slice(0, 4096); if (!t) return bad(400, 'empty', 'Write a message first.'); await c.editMessage(to, { message: m, text: t, parseMode: false }); return fresh() }
    if (p === 'translate') {
      const lang = /^[a-z]{2}$/.test(body.lang) ? body.lang : 'en'
      const r = await c.invoke(new Api.messages.TranslateText({ peer: to, id: [m], toLang: lang }))
      return ok({ text: String(r.result?.[0]?.text || '') })
    }
    if (p === 'read') {
      if (!chat.startsWith('-')) {
        try { return ok({ at: +(await c.invoke(new Api.messages.GetOutboxReadDate({ peer: to, msgId: m }))).date * 1000 }) } catch (e) {
          const k = o.codeOf(e)
          return ok({ at: 0, why: /NOT_READ/.test(k) ? 'Not read yet' : /PRIVACY/.test(k) ? 'The read time is hidden' : /TOO_OLD/.test(k) ? 'This message is too old' : 'Not known' })
        }
      }
      const out = []
      for (const x of [...await c.invoke(new Api.messages.GetMessageReadParticipants({ peer: to, msgId: m }))].slice(0, 50)) out.push({ n: await nameOf(w, String(x.userId)), at: +x.date * 1000 })
      return ok({ list: out })
    }
    if (p === 'hear') {
      if (!o.hear) return bad(503, 'off', 'This is temporarily unavailable. Please try again later.')
      if (often(id, 'hear', 20, DAY)) return bad(429, 'too_many', 'You can do this 20 times a day.')
      const x = (await c.getMessages(to, { ids: [m] }))[0], f = x && o.fileInfo(chat, x)
      if (f?.k !== 'audio' || Number(x.file?.size || 0) > 4_000_000) return bad(400, 'bad_message', 'This voice message cannot be read.')
      const t = await o.hear(Buffer.from(await c.downloadMedia(x, {})))
      return t ? ok({ text: t }) : bad(502, 'hear', 'Nothing could be heard in it.')
    }
    return bad(404, 'not_found', '')
  }
  async function sendTmp(c, to, data, name, more) {
    const dir = fs.mkdtempSync(path.join(o.tmp, 'tgu-')), f = path.join(dir, name)
    try { fs.writeFileSync(f, data, { mode: 0o600 }); await c.sendFile(to, { file: f, ...more }) } finally { fs.rmSync(dir, { recursive: true, force: true }) }
  }
  const storyFile = (chat, x) => {
    const doc = x.media?.document, a = list(doc?.attributes).find((y) => y.className === 'DocumentAttributeVideo'), id = `y:${chat}:${x.id}`
    return doc ? { k: 'video', id, big: Number(doc.size || 0) > 50_000_000 || undefined, dur: Math.round(a?.duration || 0) || undefined } : { k: 'photo', id }
  }
  /** Bytes of a saved file (s:) or a story (y:). A story that is loaded here is not marked as seen. */
  async function file(id, s, ref) {
    if (ref.startsWith('s:')) return blob(id, ref)
    const y = /^y:(-?\d{1,20}):(\d{1,12})$/.exec(ref), to = y && await o.peer(s, y[1])
    if (!to) return null
    const x = list((await s.client.getStoriesByID(to, [+y[2]])).stories)[0], doc = x?.media?.document
    if (!x?.media || Number(doc?.size || 0) > 50_000_000) return null
    const b = await s.client.downloadMedia(x.media, {})
    return b?.length ? { data: Buffer.from(b), mime: doc?.mimeType || 'image/jpeg' } : null
  }
  /** The deleted messages of one chat between two message numbers, for the chat page. */
  const goneIn = (id, chat, from, to) => { const w = on.get(id); return w ? w.d.del.filter((x) => x.c === chat && x.m >= from && (!to || x.m <= to)).map((x) => ({ m: x.m, o: 0, n: x.n, t: x.t, at: x.at, f: x.f, x: 1 })) : [] }
  const flag = (id, k) => (on.get(id)?.d || null)?.set[k] === true
  const flush = () => { for (const [id, w] of on) if (w.dirty) try { store(id, w) } catch {} }
  return { app, file, start, stop, round, look, blow, goneIn, flag, flush, has: (id) => on.has(id), size: () => on.size, WHAT }
}
