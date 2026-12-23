// Read a linked WhatsApp account's SAVED chat data straight from its session folder, with NO live
// WhatsApp socket. This is what lets the Shamar admin keep viewing a user's chats after that user's
// plan has ended and their bot has gone offline: the bot is offline for the USER (no commands, no
// features, nothing new captured), but the Local Team can still open what was already saved on disk.
//
// It reads the same files bot.js writes (chats.json, contacts.json, calls.json, statuses.json,
// deleted.json, msgstats.json, and the viewonce/ + mcache/ folders) and returns the SAME shapes the
// live session's reader methods return, so the admin app needs no change. Anything that needs a live
// socket (blocked list, a contact's live profile, joining a group, sending a reply) is not offered here.
import fs from 'node:fs'
import path from 'node:path'
import { readSecure } from './vault.js'
import { buildReport } from './report.js'

const MSG_MAX = 800
const VO_MAX = 150
const STATUS_KEEP = 26 * 3600_000
const PIC_TTL = 12 * 3600_000
const safeName = (mid) => String(mid).replace(/[^A-Za-z0-9_-]/g, '_')

/** Is this account's saved data present in `dir`? (A linked account always has chats.json once it has run.) */
export function hasOfflineData(dir) {
  try { return fs.existsSync(path.join(dir, 'chats.json')) || fs.existsSync(path.join(dir, 'contacts.json')) } catch { return false }
}

/**
 * Open a read-only view of the saved data in session folder `dir`.
 * Returns the same reader methods the live session exposes for the admin's chat-access screens.
 */
export function openOffline(dir) {
  const read = (name, fallback, opts) => readSecure(path.join(dir, name), fallback, opts)
  const chatStore = new Map(Object.entries(read('chats.json', {})))
  const contactStore = new Map(Object.entries(read('contacts.json', {})))
  const callLog = read('calls.json', [])
  let statusLog = read('statuses.json', [])
  const deletedRaw = read('deleted.json', [])
  const deletedLog = Array.isArray(deletedRaw) ? deletedRaw.filter((x) => x && typeof x === 'object') : []
  const statsRaw = read('msgstats.json', {})
  const msgStats = (statsRaw.b && typeof statsRaw.b === 'object') ? statsRaw.b : {}
  const statsStartedAt = Number(statsRaw.startedAt) || 0

  // The same person can be saved under a phone-number jid and an @lid jid. Rebuild the lid->number link
  // from the saved contacts so names and numbers resolve the same way they do live.
  const lidToPn = new Map()
  for (const [jid, ct] of contactStore) {
    if (jid.endsWith('@lid')) {
      let pn = ct?.phoneNumber || ''
      if (pn && !pn.endsWith('@s.whatsapp.net')) pn = String(pn).replace(/[^0-9]/g, '') + '@s.whatsapp.net'
      if (pn) lidToPn.set(jid, pn)
    }
    if (ct?.lid && jid.endsWith('@s.whatsapp.net')) lidToPn.set(ct.lid, jid)
  }

  const normJid = (jid) => {
    if (typeof jid !== 'string' || !jid) return jid
    return (jid.endsWith('@lid') && lidToPn.get(jid)) || jid
  }
  const chatName = (jid) => {
    if (typeof jid !== 'string' || !jid) return 'Unknown'
    let ct = contactStore.get(jid)
    if (!jid.endsWith('@g.us')) {
      const other = jid.endsWith('@lid') ? contactStore.get(lidToPn.get(jid) || '') : (ct?.lid ? contactStore.get(ct.lid) : null)
      if (other) ct = { ...other, ...ct, name: ct?.name || other.name, notify: ct?.notify || other.notify }
    }
    if (ct?.name) return ct.name
    if (jid.endsWith('@g.us')) return chatStore.get(jid)?.name || 'Group'
    const n = '+' + jid.split('@')[0].split(':')[0]
    if (ct?.notify) return jid.endsWith('@lid') ? '~ ' + ct.notify : `${n} ~${ct.notify}`
    return jid.endsWith('@lid') ? (ct?.notify || 'Unknown contact') : n
  }
  const numberOf = (jid) => {
    if (typeof jid !== 'string' || !jid || jid.endsWith('@g.us')) return ''
    let j = jid
    if (j.endsWith('@lid')) j = lidToPn.get(j) || contactStore.get(j)?.phoneNumber || ''
    if (!j) return ''
    if (!j.endsWith('@s.whatsapp.net')) { const d = String(j).replace(/[^0-9]/g, ''); return /^\d{8,15}$/.test(d) && !String(j).includes('@') ? d : '' }
    const d = j.split('@')[0].split(':')[0]
    return /^\d{8,15}$/.test(d) ? d : ''
  }
  // Offline we show whatever profile photo was saved, with no freshness check (there is no socket to refresh it).
  const picOf = (jid) => contactStore.get(jid)?.pic || ''

  const VO_DIR = path.join(dir, 'viewonce')
  const MC_DIR = path.join(dir, 'mcache')

  return {
    offline: true,
    chats: (locked = false) => [...chatStore.values(), ...[...contactStore.entries()]
      .filter(([j, ct]) => j.endsWith('@g.us') && ct?.name && !chatStore.has(j))
      .map(([j]) => ({ jid: j, name: '', at: 0, unread: 0, last: '', fromMe: false, msgs: [] }))]
      .filter((c) => !!contactStore.get(c.jid)?.locked === !!locked)
      .sort((a, b) => b.at - a.at)
      .map((c, i) => ({ jid: c.jid, name: chatName(c.jid), number: numberOf(c.jid), last: c.last, at: c.at, unread: c.unread || 0, fromMe: c.fromMe, st: c.fromMe ? (c.msgs?.[c.msgs.length - 1]?.st || 0) : 0, group: c.jid.endsWith('@g.us'),
        me: false, locked: !!contactStore.get(c.jid)?.locked, pic: i < 80 ? picOf(c.jid) : (contactStore.get(c.jid)?.pic || '') })),

    chatMsgs: (jid, limit = 200) => {
      jid = normJid(jid)
      const c = chatStore.get(jid)
      const lim = Math.max(20, Math.min(MSG_MAX, Math.floor(+limit) || 200))
      return { jid, name: chatName(jid), number: numberOf(jid), group: jid.endsWith('@g.us'), pic: contactStore.get(jid)?.pic || '',
        msgs: c ? c.msgs.slice(-lim) : [], total: c ? c.msgs.length : 0, oldest: c?.msgs?.[0]?.at || 0,
        watch: false, act: null, ghosts: Array.isArray(c?.ghosts) ? c.ghosts : [] }
    },
    hasChat: (jid) => chatStore.has(normJid(jid)),

    calls: () => callLog.map((e) => ({ id: e.id, jid: e.jid, name: chatName(e.jid), at: e.at, video: e.video, group: e.group,
      state: e.state === 'ringing' && Date.now() - e.at > 120_000 ? 'missed' : e.state, secs: e.secs || 0, pic: picOf(e.jid) })),

    deleted: () => deletedLog.slice(0, 400).map((e) => {
      const who = typeof e.who === 'string' ? e.who : ''
      const jid = typeof e.jid === 'string' ? e.jid : ''
      return { ...e, who, jid, name: (who ? chatName(who) : '') || e.name || 'Unknown',
        chat: jid ? chatName(jid) : '', pic: who ? picOf(who) : '' }
    }),

    statuses: () => {
      const cut = Date.now() - STATUS_KEEP
      statusLog = statusLog.filter((x) => x && x.at > cut)
      return statusLog.map((e) => ({ id: e.id, jid: e.jid, name: chatName(e.jid), at: e.at, kind: e.kind, text: e.text, pic: picOf(e.jid) }))
    },

    viewOnceList: () => {
      try {
        if (!fs.existsSync(VO_DIR)) return []
        const out = []
        for (const n of fs.readdirSync(VO_DIR)) {
          if (n.endsWith('.mime') || n.endsWith('.json')) continue
          const f = path.join(VO_DIR, n)
          let meta = {}
          try { meta = JSON.parse(fs.readFileSync(f + '.json', 'utf8')) } catch {}
          let mime = ''
          try { mime = fs.readFileSync(f + '.mime', 'utf8') } catch {}
          let jid = meta.jid || '', at = meta.at || 0, fromMe = !!meta.fromMe, who = meta.who || ''
          if (!jid) {
            for (const [j, c] of chatStore) {
              const hit = (c.msgs || []).find((x) => x.id === n)
              if (hit) { jid = j; at = hit.at; fromMe = !!hit.fromMe; who = hit.who || ''; break }
            }
          }
          out.push({ id: n, jid, name: jid ? chatName(jid) : 'Unknown', at: at || Math.round(fs.statSync(f).mtimeMs),
            kind: mime.startsWith('video') ? 'video' : mime.startsWith('audio') ? 'audio' : 'image', mime, size: fs.statSync(f).size,
            fromMe, who: who && who !== jid ? chatName(who) : '' })
        }
        return out.sort((a, b) => b.at - a.at).slice(0, VO_MAX)
      } catch { return [] }
    },

    // Only files already saved to disk (view-once + cached media) can be opened offline; a fresh
    // download would need the live socket, so for those this returns null (the app shows "no longer available").
    media: async (mid) => {
      try {
        const f = path.join(VO_DIR, safeName(mid))
        if (fs.existsSync(f)) return { buf: fs.readFileSync(f), mime: (fs.existsSync(f + '.mime') ? fs.readFileSync(f + '.mime', 'utf8') : 'application/octet-stream') }
      } catch {}
      try {
        const f = path.join(MC_DIR, safeName(mid))
        if (fs.existsSync(f)) return { buf: fs.readFileSync(f), mime: (fs.existsSync(f + '.mime') ? fs.readFileSync(f + '.mime', 'utf8') : 'application/octet-stream') }
      } catch {}
      return null
    },

    report: (period) => buildReport(period, { chatStore, callLog, statusLog, chatName, picOf, msgMax: MSG_MAX, msgStats, statsStartedAt }),
  }
}
