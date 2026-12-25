// =====================================================================
//  Zen Chat, the social half: followers, private accounts, status, mentions, the lists on top of the chats,
//  the Zanebot warnings, profile links and notifications. zenchat.js owns the data and the messages.
// =====================================================================
const DAY = 86400_000, HOUR = 3600_000
export const ALL_HOUR = 2          // "@all" one person may use in an hour (room and status together)
const NEWS_KEEP = 100, STATUS_DAY = 20, FOLLOW_MAX = 2000

/** `Z` is what zenchat.js gives: the data, the helpers. */
export function zenSocial(Z) {
  const { now, newId, save } = Z
  const db = () => Z.db()
  const list = (u, k) => (u[k] ||= [])

  const follows = (a, b) => !!a.following?.includes(b.id)
  const followersOf = (u) => Object.values(db().users).filter((x) => !x.banned && follows(x, u))

  /** A line for "New followers" or "Activity". */
  function news(to, k, from, more = {}) {
    if (to.id === from.id || Z.blockedPair(to, from)) return
    const l = list(to, 'news')
    const same = l.findIndex((x) => x.k === k && x.from === from.id && (k === 'follow' || k === 'request' || k === 'accept'))
    if (same >= 0) l.splice(same, 1)
    l.push({ id: newId(6), k, from: from.id, at: now(), ...more })
    if (l.length > NEWS_KEEP) l.splice(0, l.length - NEWS_KEEP)
    save()
    if (!Z.muted(to, from.id) && !(more.where === 'room' && Z.muted(to, 'all'))) Z.ping(to, `@${from.name} ${WORDS[k]}`)
  }
  const WORDS = { follow: 'followed you', request: 'wants to follow you', accept: 'accepted your request', mention: 'mentioned you', reply: 'replied to you', smention: 'mentioned you in a status' }
  const FOLLOW_KINDS = ['follow', 'request', 'accept']
  const boxOf = (u, box) => list(u, 'news').filter((x) => FOLLOW_KINDS.includes(x.k) === (box === 'followers') && Z.userOf(x.from) && !u.blocked?.includes(x.from))

  /** The official chat: what Zanebot told this person. Nobody can write in it. */
  function warn(u, k, more = {}) {
    const l = list(u, 'warns')
    l.push({ id: newId(6), k, at: now(), ...more })
    if (l.length > 30) l.splice(0, l.length - 30)
    save()
    Z.ping(u, 'Zanebot: a message about your account')
  }

  // ---------------- "@name" and "@all" ----------------
  const allUsed = (u) => (u.allAt ||= []).filter((t) => now() - t < HOUR)
  const allState = (u) => { const used = allUsed(u); return { left: Math.max(0, ALL_HOUR - used.length), next: used.length >= ALL_HOUR ? used[0] + HOUR : 0 } }
  const namesIn = (text) => [...new Set([...String(text || '').matchAll(/(?:^|[^a-z0-9_.@])@([a-z0-9_.]{3,20})/gi)].map((m) => m[1].toLowerCase().replace(/\.+$/, '')))].slice(0, 10)
  const hasAll = (text) => /(^|[^a-z0-9_.@])@all(?![a-z0-9_.])/i.test(String(text || ''))
  /** Before something with "@all" is taken: an error when the hour's two are used up, else one is counted. */
  function takeAll(me) {
    const s = allState(me)
    if (!s.left) return { error: 'all_limit', message: `@all can be used 2 times in an hour. Try again in ${Math.max(1, Math.ceil((s.next - now()) / 60_000))} min.`, next: s.next }
    me.allAt = [...allUsed(me), now()]
    save()
    return null
  }

  // ---------------- status ----------------
  const statuses = () => (db().stats ||= [])
  const liveStatus = () => statuses().filter((s) => now() - s.at < DAY)
  const canSee = (me, owner) => owner.id === me.id || (!owner.banned && !Z.blockedPair(me, owner) && (!owner.priv || follows(me, owner) || follows(owner, me)))
  const statusOut = (s, me) => ({ id: s.id, at: s.at, k: s.k, text: s.text || '', bg: s.bg || 0, seen: !!s.views?.[me.id] || s.u === me.id, ...(s.u === me.id ? { views: Object.keys(s.views || {}).length } : {}) })
  function statusList(me) {
    const by = new Map()
    for (const s of liveStatus()) {
      const o = Z.userOf(s.u)
      if (!o || !canSee(me, o)) continue
      let g = by.get(o.id)
      if (!g) by.set(o.id, g = { ...Z.face(o, me), items: [] })
      g.items.push(statusOut(s, me))
    }
    const all = [...by.values()]
    for (const g of all) { g.at = g.items.at(-1).at; g.new = g.items.filter((x) => !x.seen).length }
    const mine = all.find((g) => g.id === me.id) || null
    // somebody with a new one comes to the front again; then the ones already looked at
    const others = all.filter((g) => g.id !== me.id).sort((a, b) => !!a.mute - !!b.mute || (b.new > 0) - (a.new > 0) || b.at - a.at)
    return { mine, people: others.slice(0, 200) }
  }
  const statusById = (id) => liveStatus().find((s) => s.id === id)

  async function addStatus(me, body) {
    const stop = Z.shut(me)
    if (stop) return [403, stop]
    if (statuses().filter((s) => s.u === me.id && now() - s.at < DAY).length >= STATUS_DAY) return [429, { error: 'many_status', message: 'You added many status today. Try again tomorrow.' }]
    const text = Z.clean(body.text).slice(0, 500)
    if (text && Z.hasBadWord(text)) return [400, { error: 'bad_word', message: 'There is a word in it that is not allowed here.' }]
    const s = { id: newId(8), u: me.id, at: now(), k: 'text', text, bg: Math.min(7, Math.max(0, Math.round(+body.bg) || 0)), views: {} }
    if (hasAll(text) && allState(me).left === 0) return [429, takeAll(me)]
    if (body.image) {
      const r = await Z.makeFile(body.image, 'photo')
      if (r.error) return [r.code, r]
      s.f = r.f; s.k = 'photo'
      if (Z.shut(me) || !Z.userOf(me.id)) return [403, { error: 'not_available', message: 'Not possible now.' }]
    }
    if (!text && !s.f) return [400, { error: 'empty', message: 'Write your message.' }]
    const told = new Set()
    if (hasAll(text)) {
      const bad = takeAll(me)
      if (bad) return [429, bad]
      for (const f of followersOf(me)) told.add(f.id)
    }
    for (const n of namesIn(text)) { const u = Object.values(db().users).find((x) => x.name === n); if (u && canSee(u, me)) told.add(u.id) }
    s.mentions = [...told]
    statuses().push(s)
    if (statuses().length > 5000) statuses().splice(0, statuses().length - 5000)
    for (const id of told) { const u = Z.userOf(id); if (u) news(u, 'smention', me, { sid: s.id }) }
    save()
    return [200, { ok: true, ...statusList(me) }]
  }

  // ---------------- follow ----------------
  function follow(me, u, on) {
    if (on) {
      if (Z.blockedPair(me, u) || u.banned) return [403, { error: 'not_available', message: 'You cannot follow this person.' }]
      if (follows(me, u)) return [200, { ok: true }]
      if (list(me, 'following').length >= FOLLOW_MAX) return [429, { error: 'many', message: 'You follow too many people.' }]
      if (Z.limit('fw|' + me.id, 60, HOUR)) return [429, { error: 'slow', message: 'Too many tries. Wait a little.' }]
      if (u.priv) {
        if (!list(u, 'requests').includes(me.id)) { u.requests.push(me.id); if (u.requests.length > 500) u.requests.shift(); news(u, 'request', me) }
      } else { me.following.push(u.id); news(u, 'follow', me) }
    } else {
      me.following = list(me, 'following').filter((x) => x !== u.id)
      u.requests = list(u, 'requests').filter((x) => x !== me.id)
      u.news = list(u, 'news').filter((x) => !(x.from === me.id && (x.k === 'follow' || x.k === 'request')))
    }
    save()
    return [200, { ok: true }]
  }
  /** A follow request is accepted or refused. */
  function answer(me, u, ok) {
    if (!list(me, 'requests').includes(u.id)) return [404, { error: 'not_found', message: 'This request is not here any more.' }]
    me.requests = me.requests.filter((x) => x !== u.id)
    me.news = list(me, 'news').filter((x) => !(x.from === u.id && x.k === 'request'))
    if (ok && !Z.blockedPair(me, u)) {
      if (!list(u, 'following').includes(me.id)) u.following.push(me.id)
      news(me, 'follow', u)
      news(u, 'accept', me)
    }
    save()
    return [200, { ok: true }]
  }
  /** A block ends the follows in both directions. */
  function blocked(me, u) {
    for (const [a, b] of [[me, u], [u, me]]) {
      a.following = list(a, 'following').filter((x) => x !== b.id)
      a.requests = list(a, 'requests').filter((x) => x !== b.id)
      a.news = list(a, 'news').filter((x) => x.from !== b.id)
    }
  }

  function profile(me, u) {
    const followers = followersOf(u).length
    return {
      ok: true, user: Z.face(u, me), name: u.name, followers, following: (u.following || []).filter((id) => Z.userOf(id)).length,
      isFollowing: follows(me, u), requested: !!u.requests?.includes(me.id), followsMe: follows(u, me), priv: !!u.priv,
      blocked: !!me.blocked?.includes(u.id), link: Z.linkOf(u), status: canSee(me, u) && liveStatus().some((s) => s.u === u.id)
    }
  }

  /** The counts and last lines for the rows on top of the chats. */
  function inbox(me) {
    const box = (name, readKey) => {
      const l = boxOf(me, name), read = me[readKey] || 0, last = l.at(-1)
      return { new: Math.min(99, l.filter((x) => x.at > read).length), last: last ? { k: last.k, name: Z.userOf(last.from)?.name || '', at: last.at } : null }
    }
    const w = me.warns || [], last = w.at(-1)
    return {
      followers: box('followers', 'readF'), activity: box('activity', 'readA'),
      zanebot: last ? { new: w.filter((x) => x.at > (me.readW || 0)).length, last: { k: last.k, at: last.at } } : null,
      requests: (me.requests || []).filter((id) => Z.userOf(id)).length
    }
  }
  function openBox(me, box) {
    if (box === 'zanebot') { me.readW = now(); save(); return { ok: true, items: [...(me.warns || [])] } }
    const key = box === 'followers' ? 'readF' : 'readA', read = me[key] || 0
    const items = boxOf(me, box).slice(-80).reverse().map((x) => {
      const u = Z.userOf(x.from)
      return { id: x.id, k: x.k, at: x.at, new: x.at > read, user: Z.face(u, me), isFollowing: follows(me, u), requested: !!u.requests?.includes(me.id),
        ...(x.text ? { text: x.text } : {}), ...(x.where ? { where: x.where } : {}), ...(x.sid ? { sid: x.sid } : {}) }
    })
    me[key] = now(); save()
    return { ok: true, items }
  }

  /** The routes of this half. null = not one of them. */
  async function route(p, post, me, body, sendFile) {
    const u = () => { const x = Z.userOf(body.user); return x && x.id !== me.id ? x : null }
    const gone = [404, { error: 'not_found', message: 'This person is not here any more.' }]
    const needPost = [405, { error: 'method' }]
    if (p === 'profile') {
      const x = body.link ? Object.values(db().users).find((v) => v.link === String(body.link)) : Z.userOf(body.u)
      return !x || x.banned || Z.blockedPair(me, x) && !me.blocked?.includes(x.id) ? gone : [200, profile(me, x)]
    }
    if (p === 'follows') {
      const x = Z.userOf(body.u)
      if (!x || Z.blockedPair(me, x)) return gone
      if (x.priv && x.id !== me.id && !follows(me, x)) return [403, { error: 'private', message: 'This account is private.' }]
      const l = body.kind === 'following' ? (x.following || []).map((id) => Z.userOf(id)).filter(Boolean) : followersOf(x)
      return [200, { ok: true, people: l.filter((v) => !v.banned && !Z.blockedPair(me, v)).slice(0, 300).map((v) => ({ ...Z.face(v, me), isFollowing: follows(me, v), requested: !!v.requests?.includes(me.id) })) }]
    }
    if (p === 'follow') { if (!post) return needPost; const x = u(); return x ? follow(me, x, body.on !== false) : gone }
    if (p === 'answer') { if (!post) return needPost; const x = u(); return x ? answer(me, x, body.ok === true) : gone }
    if (p === 'settings') {
      if (post && typeof body.priv === 'boolean') {
        me.priv = body.priv
        if (!me.priv) for (const id of [...list(me, 'requests')]) { const x = Z.userOf(id); if (x) answer(me, x, true); else me.requests = me.requests.filter((v) => v !== id) }
        save()
      }
      return [200, { ok: true, priv: !!me.priv, link: Z.linkOf(me), ...profile(me, me) }]
    }
    if (p === 'nick') {
      if (!post) return needPost
      const x = u()
      if (!x) return gone
      const n = Z.clean(body.name).replace(/\n/g, ' ').slice(0, 30)
      me.nicks ||= {}
      if (n) me.nicks[x.id] = n; else delete me.nicks[x.id]
      if (Object.keys(me.nicks).length > 2000) delete me.nicks[Object.keys(me.nicks)[0]]
      save()
      return [200, { ok: true, nick: n }]
    }
    if (p === 'mute') {   // hours: 8, 168 or 0 = always; on: false takes it away
      if (!post) return needPost
      const key = body.user === 'all' ? 'all' : u()?.id
      if (!key) return gone
      const h = +body.hours || 0
      me.mutes = Object.fromEntries(Object.entries(me.mutes || {}).filter(([k, t]) => k !== key && (t === -1 || t > now())))
      if (body.on !== false) {
        if (Object.keys(me.mutes).length >= 1000) return [429, { error: 'many', message: 'Too many tries. Wait a little.' }]
        me.mutes[key] = h > 0 ? now() + Math.min(h, 24 * 365) * HOUR : -1
      }
      save()
      return [200, { ok: true, mute: body.on !== false }]
    }
    if (p === 'news') return [200, openBox(me, body.box === 'followers' || body.box === 'zanebot' ? body.box : 'activity')]
    if (p === 'status') return [200, { ok: true, ...statusList(me), all: allState(me) }]
    if (p === 'status/add') return post ? addStatus(me, body) : needPost
    if (p.startsWith('status/')) {
      const s = statusById(String(body.sid || '')), o = s && Z.userOf(s.u)
      if (!s || !o || !canSee(me, o)) return [404, { error: 'not_found', message: 'This status is not here any more.' }]
      if (p === 'status/file') { const f = Z.getFile(s.f); if (!f) return gone; sendFile({ data: f, mime: 'image/jpeg' }); return [0] }
      if (p === 'status/view') { if (s.u !== me.id) { (s.views ||= {})[me.id] ||= now(); save() } return [200, { ok: true }] }
      if (p === 'status/viewers') {
        if (s.u !== me.id) return gone
        return [200, { ok: true, people: Object.entries(s.views || {}).sort((a, b) => b[1] - a[1]).map(([id, at]) => { const v = Z.userOf(id); return v ? { ...Z.face(v, me), at } : null }).filter(Boolean).slice(0, 500) }]
      }
      if (p === 'status/delete') {
        if (!post || s.u !== me.id) return gone
        db().stats = statuses().filter((x) => x !== s); save()
        return [200, { ok: true, ...statusList(me) }]
      }
    }
    return null
  }

  /** Old status, old lines, and follows of people who are gone. */
  function tidy() {
    db().stats = statuses().filter((s) => now() - s.at < DAY && Z.userOf(s.u))
    for (const u of Object.values(db().users)) {
      if (u.news) u.news = u.news.filter((x) => now() - x.at < 30 * DAY && Z.userOf(x.from))
      if (u.warns) u.warns = u.warns.filter((x) => now() - x.at < 90 * DAY)
      for (const k of ['following', 'requests']) if (u[k]) u[k] = u[k].filter((id) => Z.userOf(id))
    }
  }
  const files = () => statuses().map((s) => s.f).filter(Boolean)

  return { route, news, warn, inbox, namesIn, hasAll, allState, takeAll, follows, followersOf, blocked, statusById, canSee, statusList, tidy, files }
}
