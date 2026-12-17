// Daily / weekly report for the app (Reports screen). Pure function: built from the stores kept in bot.js.
// period 'day' = last 24 hours, 'week' = last 7 days.
// The server runs in UTC; "busiest hour" must be the hour on the owner's clock.
const TZ = 'Asia/Colombo'
const hourFmt = new Intl.DateTimeFormat('en-GB', { hour: '2-digit', hourCycle: 'h23', timeZone: TZ })
const localHour = (ms) => Number(hourFmt.format(new Date(ms))) % 24

export function buildReport(period, { chatStore, callLog, statusLog, chatName, picOf, msgMax, msgStats, statsStartedAt }) {
  const now = Date.now()
  const week = period === 'week'
  const since = now - (week ? 7 : 1) * 24 * 3600_000

  let sent = 0, received = 0, truncated = false
  const kinds = {}
  const byChat = new Map()
  const hours = new Array(24).fill(0)
  if (msgStats) {
    // exact counters kept by bot.js (not limited by the 800 messages a chat keeps)
    for (const [hs, perChat] of Object.entries(msgStats)) {
      const t0 = Number(hs)
      if (!(t0 >= since)) continue
      let n = 0
      for (const [jid, e] of Object.entries(perChat || {})) {
        const cnt = (e.s || 0) + (e.r || 0)
        if (!cnt) continue
        sent += e.s || 0; received += e.r || 0; n += cnt
        for (const [k, v] of Object.entries(e.k || {})) kinds[k] = (kinds[k] || 0) + v
        const cur = byChat.get(jid) || { jid, name: chatName(jid), pic: picOf(jid), group: String(jid).endsWith('@g.us'), count: 0 }
        cur.count += cnt
        byChat.set(jid, cur)
      }
      hours[localHour(t0 + 300_000)] += n
    }
  } else {
  for (const c of chatStore.values()) {
      const msgs = c.msgs || []
      if (msgs.length >= msgMax && msgs[0] && msgs[0].at > since) truncated = true   // oldest kept message is newer than the period
      let n = 0
      for (const m of msgs) {
        if (!m || m.at < since) continue
        n++
        if (m.fromMe) sent++; else received++
        kinds[m.kind || 'text'] = (kinds[m.kind || 'text'] || 0) + 1
        hours[localHour(m.at)]++
      }
      if (n) byChat.set(c.jid, { jid: c.jid, name: chatName(c.jid), pic: picOf(c.jid), group: String(c.jid).endsWith('@g.us'), count: n })
    }
  }
  const top = [...byChat.values()].sort((a, b) => b.count - a.count).slice(0, 5)
  const busy = hours.reduce((bi, v, i, a) => (v > a[bi] ? i : bi), 0)

  const cs = { total: 0, missed: 0, answered: 0, rejected: 0, video: 0, secs: 0 }
  const callers = new Map()
  for (const e of callLog) {
    if (e.at < since) continue
    cs.total++
    // a call still "ringing" after 2 minutes never got an end event: it was missed (same rule as the Calls screen)
    const state = e.state === 'ringing' && now - e.at > 120_000 ? 'missed' : e.state
    if (state === 'missed') cs.missed++
    else if (state === 'answered') cs.answered++
    else if (state === 'rejected') cs.rejected++
    if (e.video) cs.video++
    cs.secs += e.secs || 0
    const k = callers.get(e.jid) || { jid: e.jid, name: chatName(e.jid), count: 0, missed: 0 }
    k.count++
    if (state === 'missed') k.missed++
    callers.set(e.jid, k)
  }
  const topCallers = [...callers.values()].sort((a, b) => b.count - a.count).slice(0, 5)

  return {
    period: week ? 'week' : 'day', since, until: now, truncated, msgMax, exact: !!msgStats, partial: !!msgStats && (Number(statsStartedAt) || 0) > since, trackedSince: Number(statsStartedAt) || 0,
    msgs: { sent, received, total: sent + received, chats: byChat.size, kinds, busyHour: sent + received ? busy : -1 },
    top,
    calls: cs, topCallers,
    statuses: period === 'day' ? statusLog.filter((x) => x.at >= since).length : null
  }
}
