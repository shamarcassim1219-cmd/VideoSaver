// Who gets a status of the owner: WhatsApp's "My contacts" - every contact saved in the phone - with the owner's own status
// privacy kept. The list of people is made by the one who posts, so a wrong list would show a status to somebody it is hidden from.
const ALLOW = 0, DENY = 1, CLOSE = 3, CUSTOM = 4
export const COLLECTIONS = ['critical_block', 'critical_unblock_low', 'regular_high', 'regular_low', 'regular']

/** The setting as WhatsApp keeps it, cut down to what is used. */
export function privacyOf(a) {
  const mode = Number(a?.mode ?? 2)
  const users = mode === CUSTOM ? (a?.customLists || []).filter((l) => l?.isSelected).flatMap((l) => l.userJid || []) : a?.userJid || []
  return { mode, users: [...users].map(String) }
}

/** contacts: Map jid -> { name, lid, removed }. priv: from privacyOf, null = "My contacts". plain: a lid as its number, when known. */
export function audienceOf(contacts, priv, plain = (j) => j) {
  const named = new Set((priv?.users || []).flatMap((j) => [j, plain(j)]))
  const only = priv && [ALLOW, CLOSE, CUSTOM].includes(priv.mode), not = priv?.mode === DENY
  const out = new Set()
  for (const [jid, c] of contacts) {
    if (!c?.name || c.removed || !/@(s\.whatsapp\.net|lid)$/.test(jid)) continue   // saved in the phone, a person
    const is = named.has(jid) || (!!c.lid && named.has(c.lid))
    if ((only && !is) || (not && is)) continue
    out.add(jid)
  }
  return [...out]
}
