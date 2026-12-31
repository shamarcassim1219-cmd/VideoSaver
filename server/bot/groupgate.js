// May this account write in a group? Not when only admins may and it is no admin, and not when it is out of the group.
const FRESH = 5 * 60_000, AGAIN = 60_000

/** o: sock() , mine() -> own ids (phone number and lid), num(jid) -> digits, changed() */
export function groupGate(o) {
  const groups = new Map()   // jid -> { ann, admin (true | false | null = not sure), out, at, try }
  const of = (j) => { let g = groups.get(j); if (!g) groups.set(j, g = { ann: false, admin: null, out: false, at: 0, try: 0 }); return g }
  const shut = (j) => { const g = groups.get(j); return !g ? '' : g.out ? 'left' : g.ann && g.admin === false ? 'admins' : '' }
  const isMe = (p) => { const me = o.mine().map(o.num); return (typeof p === 'string' ? [p] : [p?.id, p?.phoneNumber, p?.lid]).filter(Boolean).some((x) => me.includes(o.num(x))) }
  const change = (j, f) => { const was = shut(j), g = of(j); f(g); if (shut(j) !== was) o.changed() }
  /** Everything about a group, or only what changed in it. */
  const learn = (m) => {
    if (!m?.id?.endsWith?.('@g.us')) return
    change(m.id, (g) => {
      if (typeof m.announce === 'boolean') g.ann = m.announce
      if (!Array.isArray(m.participants) || !m.participants.length) return
      const me = m.participants.find(isMe)
      // a list without us (a community hides its members): only sure when we know both of our ids
      g.admin = me ? !!me.admin : o.mine().length > 1 ? false : null
      g.out = false; g.at = Date.now()
    })
  }
  const busy = new Map()
  const look = (j, old = FRESH) => {
    const g = of(j), s = o.sock()
    if (busy.has(j)) return busy.get(j)
    if (!s?.groupMetadata || Date.now() - g.at < old || Date.now() - g.try < Math.min(old, AGAIN)) return Promise.resolve()
    g.try = Date.now()
    const p = (async () => {
      try { const m = await s.groupMetadata(j); if (m) learn({ ...m, id: j, announce: !!m.announce }) } catch (e) {
        // WhatsApp says so itself: not in this group, or the group is gone. Any other trouble changes nothing.
        const code = Number(e?.output?.statusCode || e?.data)
        if ([403, 404, 410].includes(code)) change(j, (x) => { x.out = true; x.at = Date.now() })
      }
    })().finally(() => busy.delete(j))
    busy.set(j, p)
    return p
  }
  return {
    learn, look, shut,
    members({ id, participants, action }) {
      if (!id || !(participants || []).some(isMe)) return
      change(id, (g) => {
        if (action === 'promote') g.admin = true
        else if (action === 'demote') g.admin = false
        else if (action === 'remove') g.out = true
        else if (action === 'add') { g.out = false; g.admin = false; g.at = g.try = 0 }
      })
    },
    /** Asked before something is sent: what is known is looked up once more, so that nobody is stopped by old news. */
    async stop(j) {
      if (!String(j).endsWith('@g.us')) return ''
      if (!groups.get(j)?.at || shut(j)) await look(j, 5000)
      return shut(j)
    },
  }
}
export const SHUT_SAYS = { admins: 'Only admins can send messages in this group.', left: 'You are not in this group any more.' }
