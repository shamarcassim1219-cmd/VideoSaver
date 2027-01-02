// After a plan is over: on some of the days a short, playful notice from the app, in the person's own language, until they come back or
// two weeks are over. On/off and the words are set in Shamar. Data: missyou.json
import fs from 'node:fs'
import path from 'node:path'

const DAY = 24 * 3600_000
export const MISS = {
  0: { si: ['💔 අපි දෙන්නා breakup ද?', 'ඔයාගේ Pro එක ඉවර වුණා. Bot එක තාම දොර ළඟ බලාගෙන ඉන්නවා.'], ta: ['💔 நமக்குள் breakup-ஆ?', 'உங்கள் Pro முடிந்தது. Bot இன்னும் வாசலில் காத்திருக்கிறது.'], en: ['💔 Are we breaking up?', 'Your Pro has ended. Your bot is still waiting at the door.'] },
  1: { si: ['🥺 Bot එක කෑමත් කන්නේ නෑ', '"එයා ආයෙ එනවද?" කියලා අහනවා.'], ta: ['🥺 Bot சாப்பிடவே இல்லை', '"அவங்க திரும்ப வருவாங்களா?" என்று கேட்கிறது.'], en: ['🥺 Your bot is not eating', 'It keeps asking: "Are they coming back?"'] },
  2: { si: ['👀 Seen දාලා ගියා නේද?', 'Status save කරන්න කෙනෙක් නැතුව bot එක බෝර් වෙලා.'], ta: ['👀 Seen போட்டுட்டு போயிட்டீங்களா?', 'Status save செய்ய யாரும் இல்லாமல் bot-க்கு bore அடிக்கிறது.'], en: ['👀 You left me on seen?', 'No statuses to save. Your bot is so bored.'] },
  3: { si: ['😤 හරි, මම තරහයි', 'ඒත් ඔයා ආවොත් ඔක්කොම අමතක කරනවා.'], ta: ['😤 சரி, நான் கோபமா இருக்கேன்', 'ஆனா நீங்க வந்தா எல்லாத்தையும் மறந்துடுவேன்.'], en: ['😤 Fine, I am angry now', 'But come back and I will forget everything.'] },
  5: { si: ['🎵 Bot එක දුක සින්දු අහනවා', 'ඔයා නිසා තමයි.'], ta: ['🎵 Bot சோகப் பாட்டு கேட்கிறது', 'உங்களால்தான்.'], en: ['🎵 Your bot plays sad songs', 'And it is because of you.'] },
  7: { si: ['🧳 Bot එක bag එක pack කරනවා', 'නවත්තන්න පුළුවන් ඔයාට විතරයි.'], ta: ['🧳 Bot bag pack செய்கிறது', 'உங்களால் மட்டுமே நிறுத்த முடியும்.'], en: ['🧳 Your bot is packing its bag', 'Only you can stop it.'] },
  14: { si: ['👋 අන්තිම පාර කියන්නේ', 'ඔයාගේ settings තාම තියෙනවා. ඕන වෙලාවක එන්න.'], ta: ['👋 கடைசியா ஒரு தடவை சொல்றேன்', 'உங்கள் settings அப்படியே இருக்கு. எப்ப வேணும்னாலும் வாங்க.'], en: ['👋 This is the last time I ask', 'Your settings are still here. Come back any time.'] },
  back: { si: ['🥳 Bot එක නටනවා!', 'ඔයා ආපහු ආවා. ඔක්කොම ආයෙ වැඩ.'], ta: ['🥳 Bot ஆடுகிறது!', 'நீங்க திரும்ப வந்துட்டீங்க. எல்லாம் மீண்டும் வேலை செய்கிறது.'], en: ['🥳 Your bot is dancing!', 'You came back. Everything works again.'] },
}
const WHEN = [0, 1, 2, 3, 5, 7, 14], LANGS = ['si', 'ta', 'en']
let file = '', db = { on: true, text: {}, lang: {}, told: {} }, dirty = false
const obj = (x) => x && typeof x === 'object' && !Array.isArray(x) ? x : {}

export function initMiss(dir) {
  file = path.join(dir, 'missyou.json')
  db = { on: true, text: {}, lang: {}, told: {} }
  try { const j = JSON.parse(fs.readFileSync(file, 'utf8')); db = { on: j.on !== false, text: obj(j.text), lang: obj(j.lang), told: obj(j.told) } } catch { /* first run */ }
}
function save() { dirty = false; if (!file) return; fs.writeFileSync(file + '.tmp', JSON.stringify(db)); fs.renameSync(file + '.tmp', file) }
const words = (k, l) => { const t = db.text[k]?.[l]; return Array.isArray(t) && t[0] ? t : MISS[k][l] }

/** The language the app is used in; the app says it with its questions about the plan. */
export function missLang(who, l) {
  if (!who || !LANGS.includes(l) || Object.getOwnPropertyDescriptor(db.lang, who)?.value === l) return
  db.lang[who] = l; dirty = true
}
/** The first of these that said its language; else English. */
export const missLangOf = (...who) => who.map((w) => w && Object.getOwnPropertyDescriptor(db.lang, w)?.value).find(Boolean) || 'en'
/** Is one of these days today for this phone or account? Then WhatsApp says nothing (planwatch.js). */
export const missToday = (who, now = Date.now()) => db.on && now - (db.told[who]?.at || 0) < DAY

/** list: [{ who, end }] = plans that are over; on(who) = it has a plan again; send(who, title, text). Once a minute. */
export function missTick({ list, on, send, now = Date.now(), most = 60 }) {
  let n = 0
  for (const [who, t] of Object.entries(db.told)) {
    if (on(who)) {
      delete db.told[who]; dirty = true
      if (db.on && now - t.at < 20 * DAY) { n++; send(who, ...words('back', db.lang[who] || 'en')) }
    } else if (now - t.at > 60 * DAY) { delete db.told[who]; dirty = true }
  }
  const hour = new Date(now + 5.5 * 3600_000).getUTCHours()   // 7 to 9 in the evening, Sri Lanka time
  if (db.on && hour >= 19 && hour < 21) {
    for (const { who, end } of list) {
      if (n >= most) break
      const days = Math.floor((now - end) / DAY)
      if (!end || days < 0 || days > 15 || on(who)) continue
      const old = db.told[who]?.end === end ? db.told[who] : null
      if (old && now - old.at < 20 * 3600_000) continue   // one in an evening
      const k = WHEN.filter((d) => d <= days).pop()
      if (old && old.day >= k) continue
      db.told[who] = { end, day: k, at: now }; dirty = true; n++
      send(who, ...words(k, db.lang[who] || 'en'))
    }
  }
  if (dirty) save()   // before anything can go out a second time
  return n
}

export function missAdmin(b) {
  if (b) {
    const bad = (message) => ({ error: 'bad', message })
    const text = { ...db.text }
    if (b.key != null) {
      const k = String(b.key)
      if (!Object.keys(MISS).includes(k)) return bad('This message does not exist.')
      if (b.reset === true) delete text[k]
      else {
        const t = {}
        for (const l of LANGS) {
          const x = b.text?.[l]
          if (!Array.isArray(x) || x.length !== 2 || x.some((s) => typeof s !== 'string' || !s.trim())) return bad('Write a title and a text in every language.')
          t[l] = [x[0].trim().slice(0, 70), x[1].trim().slice(0, 200)]
        }
        text[k] = t
      }
    }
    const old = db
    db = { ...db, on: typeof b.on === 'boolean' ? b.on : db.on, text }
    try { save() } catch { db = old; return { error: 'save', message: 'It could not be saved. Try again.' } }
  }
  return { ok: true, on: db.on, list: [...WHEN.map(String), 'back'].map((k) => ({ key: k, mine: !!db.text[k], text: Object.fromEntries(LANGS.map((l) => [l, words(k, l)])) })) }
}
