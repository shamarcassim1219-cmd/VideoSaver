// The plan of a linked bot is over: its owner is told once, in the own WhatsApp chat, how to go on. When it is paid again: thanks.
// A mark in the bot's meta file says "a plan was on", so the message goes once for each end, also after the server started again,
// and never to people who had no plan. It covers every kind of plan (a number, an account, a package, the free day).
const HEAD = {
  en: (d) => `🔴 *Your ${d.paid ? 'plan' : 'free day'} has ended.*\n\nThe WhatsApp bot is locked now. Commands and automatic features do not work until you buy again. Your settings are kept.`,
  si: (d) => `🔴 *ඔයාගේ ${d.paid ? 'plan එක' : 'free day එක'} ඉවරයි.*\n\nWhatsApp bot එක දැන් lock වෙලා. ආයෙ ගන්නකම් commands සහ automatic දේවල් වැඩ කරන්නේ නැහැ. ඔයාගේ settings එහෙමම තියෙනවා.`,
  singlish: (d) => `🔴 *Oyage ${d.paid ? 'plan eka' : 'free day eka'} iwarai.*\n\nWhatsApp bot eka dan lock wela. Aye gannakam commands saha automatic dewal wada karanne naha. Oyage settings ehemama thiyenawa.`,
  ta: (d) => `🔴 *உங்கள் ${d.paid ? 'plan' : 'free day'} முடிந்தது.*\n\nWhatsApp bot இப்போது lock ஆகியுள்ளது. மீண்டும் வாங்கும் வரை commands, automatic வேலைகள் இயங்காது. உங்கள் settings அப்படியே இருக்கும்.`,
  tanglish: (d) => `🔴 *Unga ${d.paid ? 'plan' : 'free day'} mudinjadhu.*\n\nWhatsApp bot ippo lock aagiduchu. Marupadiyum vaangura varaikkum commands, automatic velaigal odadhu. Unga settings appadiye irukkum.`
}
const BUY = {
  en: '👉 *Buy:* Zonara app > Settings > Buy package\nThe bot is on again as soon as it is paid.',
  si: '👉 *ගන්න:* Zonara app > Settings > Buy package\nගෙවපු ගමන් bot එක ආයෙ on වෙනවා.',
  singlish: '👉 *Ganna:* Zonara app > Settings > Buy package\nGewapu gaman bot eka aye on wenawa.',
  ta: '👉 *வாங்க:* Zonara app > Settings > Buy package\nபணம் செலுத்தியதும் bot மீண்டும் இயங்கும்.',
  tanglish: '👉 *Vaanga:* Zonara app > Settings > Buy package\nPay pannadhum bot marupadiyum odum.'
}
const BACK = {
  en: '💚 *Thank you! Your plan is on again.*\nThe bot works again.', si: '💚 *Thank you! ඔයාගේ plan එක ආයෙ on.*\nBot එක ආයෙ වැඩ.',
  singlish: '💚 *Thank you! Oyage plan eka aye on.*\nBot eka aye wada.', ta: '💚 *நன்றி! உங்கள் plan மீண்டும் on.*\nBot மீண்டும் இயங்குகிறது.', tanglish: '💚 *Nandri! Unga plan marupadiyum on.*\nBot marupadiyum odudhu.'
}
const UNTIL = { en: 'Until', si: 'ඉවර වෙන දවස', singlish: 'Iwara wena dawasa', ta: 'முடியும் நாள்', tanglish: 'Mudiyum naal' }
const w = (t, lang) => t[lang] || t.en
export const endedText = (lang, { paid = true, offers = '' } = {}) => [w(HEAD, lang)({ paid }), offers, w(BUY, lang)].filter(Boolean).join('\n\n')
export const backText = (lang, until = 0) => w(BACK, lang) + (until > Date.now() ? `\n${w(UNTIL, lang)}: ${new Date(until).toLocaleDateString('en-GB', { timeZone: 'Asia/Colombo', day: 'numeric', month: 'short', year: 'numeric' })}` : '')

/** o: planOf(n), readMeta(n), writeMeta(n, meta), send(s, text), wasPaid(n), offers(), quiet(n) = nothing is told now */
export function createPlanWatch(o) {
  const on = new Set(), off = new Map()   // off: number -> since when it is seen locked (0 = nothing more to say)
  const HOLD = o.hold ?? 45_000           // a plan that is being changed is not "over": it has to stay so for a moment
  async function look(n, s) {
    if (s.status !== 'connected' || o.quiet?.(n)) return
    const p = o.planOf(n), lang = s.settings?.lang
    if (p.active && !p.locked) {
      off.delete(n)
      if (on.has(n)) return
      const m = o.readMeta(n)
      if (!m) return
      on.add(n)
      if (!m.planOn || m.planEnd) { const { planEnd, ...rest } = m; o.writeMeta(n, { ...rest, planOn: true }) }
      if (m.planEnd) await o.send(s, backText(lang, p.until)).catch(() => {})
      return
    }
    on.delete(n)
    if (off.get(n) === 0) return
    if (!off.has(n)) off.set(n, Date.now())
    const m = o.readMeta(n)
    if (!m?.planOn) { off.set(n, 0); return }                 // never had a plan, or was told already
    if (Date.now() - off.get(n) < HOLD) return
    await o.send(s, endedText(lang, { paid: o.wasPaid(n), offers: o.offers() }))   // not sent = tried again the next minute
    const { planOn, ...rest } = o.readMeta(n) || m
    o.writeMeta(n, { ...rest, planEnd: Date.now() })
    off.set(n, 0)
  }
  let busy = false
  return {
    tick: async (sessions) => {
      if (busy) return
      busy = true
      try { for (const [n, s] of [...sessions]) { try { await look(n, s) } catch {} } } finally { busy = false }
      for (const n of off.keys()) if (!sessions.has(n)) off.delete(n)
      for (const n of on) if (!sessions.has(n)) on.delete(n)
    }
  }
}
