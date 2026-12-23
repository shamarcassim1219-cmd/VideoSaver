// More Telegram commands (fun, utilities, extra group admin tools). Called from telegram.js for any command
// the main switch does not know. Everything here works without an outside website.
import crypto from 'node:crypto'
import { placeZone } from './helpers.js'

const pick = (a) => a[Math.floor(Math.random() * a.length)]
const esc = (s) => String(s).replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c]))
const hash = (s) => { let h = 0; for (const ch of s) h = (h * 31 + ch.charCodeAt(0)) >>> 0; return h }

const BALL = ['Yes, for sure.', 'It is certain.', 'Most likely.', 'Looks good.', 'Ask again later.', 'Not sure, try again.', "Don't count on it.", 'My answer is no.', 'Very doubtful.', 'Definitely not.']
const JOKES = [
  'Why do programmers prefer dark mode? Because light attracts bugs.',
  'I told my phone I needed a break. Now it is on 1% and ignoring me.',
  'Why did the scarecrow win a prize? He was outstanding in his field.',
  'I would tell you a UDP joke, but you might not get it.',
  'Why did the math book look sad? It had too many problems.',
  'A SQL query walks into a bar, goes up to two tables and asks: can I join you?',
  'There are 10 kinds of people: those who know binary and those who do not.',
  'I asked the gym for a trainer. They gave me a mirror and said: start with him.',
  'Why was the computer cold? It left its Windows open.',
  'My WiFi and I have a lot in common: we both disconnect when things get serious.'
]
const QUOTES = [
  'A journey of a thousand miles begins with a single step.',
  'Well begun is half done.',
  'Fall seven times, stand up eight.',
  'Slow and steady wins the race.',
  'Actions speak louder than words.',
  'Do not put off until tomorrow what you can do today.',
  'Where there is a will, there is a way.',
  'Every cloud has a silver lining.',
  'Practice makes perfect.',
  'The best time to plant a tree was 20 years ago. The second best time is now.'
]
const FACTS = [
  'Honey never spoils. Jars found in old tombs were still good to eat.',
  'Octopuses have three hearts.',
  'A day on Venus is longer than a year on Venus.',
  'Bananas are berries, but strawberries are not.',
  'Sri Lanka was once known as Serendib, the word behind "serendipity".',
  'Sound cannot travel through space because there is no air.',
  'Your brain uses about 20 percent of your body energy.',
  'The Eiffel Tower grows a little taller in summer because metal expands in heat.',
  'Lightning is hotter than the surface of the sun.',
  'Sharks existed before trees did.'
]
const MORSE = { a: '.-', b: '-...', c: '-.-.', d: '-..', e: '.', f: '..-.', g: '--.', h: '....', i: '..', j: '.---', k: '-.-', l: '.-..', m: '--', n: '-.', o: '---', p: '.--.', q: '--.-', r: '.-.', s: '...', t: '-', u: '..-', v: '...-', w: '.--', x: '-..-', y: '-.--', z: '--..', 0: '-----', 1: '.----', 2: '..---', 3: '...--', 4: '....-', 5: '.....', 6: '-....', 7: '--...', 8: '---..', 9: '----.' }

// ---- new commands (22 Dec 2026) ----
const DAY = 86400000
/** "2001-05-20" (also with / or .) as a UTC day, null when there is no such day. */
function dayOf(t) {
  const m = /^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$/.exec(String(t || '').trim())
  if (!m) return null
  const d = new Date(Date.UTC(+m[1], +m[2] - 1, +m[3]))
  return d.getUTCMonth() === +m[2] - 1 && d.getUTCDate() === +m[3] ? d : null
}
/** Today in Sri Lanka, as a UTC day. */
const today = (now) => { const d = new Date(now + 330 * 60000); return new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate())) }
export function ageText(t, now = Date.now()) {
  const b = dayOf(t), n = today(now)
  if (!b) return 'Use: /age 2001-05-20 (year-month-day)'
  if (b > n || n.getUTCFullYear() - b.getUTCFullYear() > 130) return '❌ Check the birthday.'
  const at = (y) => new Date(Date.UTC(y, b.getUTCMonth(), b.getUTCDate()))   // 29 Feb becomes 1 March in other years
  const y = n.getUTCFullYear(), years = y - b.getUTCFullYear() - (at(y) > n ? 1 : 0)
  const next = at(y) >= n ? at(y) : at(y + 1), left = Math.round((next - n) / DAY)
  return `🎂 ${years} years old\n📅 ${Math.round((n - b) / DAY).toLocaleString('en-US')} days since birth\n` + (left ? `🎁 Next birthday in ${left} day${left === 1 ? '' : 's'}` : '🎉 Happy birthday!')
}
export function countdownText(t, now = Date.now()) {
  const d = dayOf(t)
  if (!d) return 'Use: /countdown 2027-04-14 (year-month-day)'
  const n = Math.round((d - today(now)) / DAY), s = Math.abs(n) === 1 ? '' : 's'
  return n > 0 ? `⏳ ${n.toLocaleString('en-US')} day${s} left` : n < 0 ? `📅 That was ${(-n).toLocaleString('en-US')} day${s} ago` : '🎉 It is today!'
}
export function splitText(args) {
  const total = +String(args[0] || '').replace(/,/g, ''), people = +args[1], tip = args[2] == null ? 0 : +String(args[2]).replace('%', '')
  if (!(total > 0 && total < 1e12) || !(Number.isInteger(people) && people > 0 && people <= 1000) || !(tip >= 0 && tip <= 100)) return 'Use: /split 4500 3\nWith a 10% tip: /split 4500 3 10'
  const all = total * (1 + tip / 100), f = (x) => x.toLocaleString('en-US', { maximumFractionDigits: 2 })
  return `💵 Total: ${f(all)}${tip ? ` (with ${tip}% tip)` : ''}\n👥 ${people} people\n➡️ Each: ${f(all / people)}`
}
const UNITS = {
  length: { mm: 0.001, cm: 0.01, m: 1, km: 1000, in: 0.0254, ft: 0.3048, yd: 0.9144, mi: 1609.344 },
  weight: { mg: 1e-6, g: 0.001, kg: 1, oz: 0.028349523125, lb: 0.45359237, t: 1000 },
  volume: { ml: 0.001, l: 1, cup: 0.2365882365, gal: 3.785411784 },
  data: { kb: 1 / 1024, mb: 1, gb: 1024, tb: 1048576 },
}
export function convertText(args) {
  const v = Number(String(args[0] ?? '').replace(/,/g, '') || NaN), norm = (x) => String(x || '').toLowerCase().replace('°', '')
  const [a, b] = [norm(args[1]), norm(args[2] === 'to' ? args[3] : args[2])]
  const f = (x) => Number(x.toPrecision(7)).toLocaleString('en-US', { maximumFractionDigits: 6 })
  if (Number.isFinite(v)) {
    if (/^[cfk]$/.test(a) && /^[cfk]$/.test(b)) {
      const c = a === 'c' ? v : a === 'f' ? (v - 32) * 5 / 9 : v - 273.15
      return `🌡 ${f(v)} ${a.toUpperCase()} = ${f(b === 'c' ? c : b === 'f' ? c * 9 / 5 + 32 : c + 273.15)} ${b.toUpperCase()}`
    }
    for (const u of Object.values(UNITS)) if (Object.hasOwn(u, a) && Object.hasOwn(u, b)) return `📏 ${f(v)} ${a} = ${f(v * u[a] / u[b])} ${b}`
  }
  return 'Use: /convert 10 km mi\n\nLength: mm cm m km in ft yd mi\nWeight: mg g kg t oz lb\nVolume: ml l cup gal\nData: kb mb gb tb\nHeat: c f k'
}
// start of A, a and 0 of each style in Unicode (0 = the style has no numbers)
const STYLES = [[0x1D5D4, 0x1D5EE, 0x1D7EC], [0x1D63C, 0x1D656, 0], [0x1D670, 0x1D68A, 0x1D7F6], [0x1D4D0, 0x1D4EA, 0], [0x24B6, 0x24D0, 0]]
export const fancyText = (t) => STYLES.map(([A, a, n]) => [...t].map((ch) => {
  const c = ch.codePointAt(0)
  return c >= 65 && c <= 90 ? String.fromCodePoint(A + c - 65) : c >= 97 && c <= 122 ? String.fromCodePoint(a + c - 97) : n && c >= 48 && c <= 57 ? String.fromCodePoint(n + c - 48) : ch
}).join('')).join('\n\n')

/**
 * c = { cmd, q, args, arg, reply, send, api, msg, chat, chatId, from, isGroup, isAdmin, botAdmin, isOwner,
 *       target, needGroup, needAdmin, needBotAdmin, nameOf, me, replyTo }
 */
export async function extraCommand(c) {
  const { cmd, q, args, reply, send, api, msg, chatId, from, isGroup, target, needGroup, needAdmin, needBotAdmin, nameOf, me, replyTo } = c
  const repliedText = msg.reply_to_message?.text || msg.reply_to_message?.caption || ''
  const textArg = q || repliedText

  switch (cmd) {
    case 'age': return reply(ageText(args[0]))
    case 'countdown': return reply(countdownText(args[0]))
    case 'split': return reply(splitText(args))
    case 'convert': return reply(convertText(args))
    case 'fancy': return reply(/[A-Za-z0-9]/.test(textArg) ? fancyText(textArg.slice(0, 300)) : 'Use: /fancy Hello (English letters)')
    // ================= FUN =================
    case 'dice': return api('sendDice', { chat_id: chatId, emoji: '🎲', ...replyTo })
    case 'slot': return api('sendDice', { chat_id: chatId, emoji: '🎰', ...replyTo })
    case 'dart': return api('sendDice', { chat_id: chatId, emoji: '🎯', ...replyTo })
    case 'coin':
    case 'flip': return reply(`🪙 ${Math.random() < 0.5 ? 'Heads' : 'Tails'}`)
    case '8ball':
      if (!q) return reply('Use: /8ball Will I pass?')
      return reply(`🎱 ${pick(BALL)}`)
    case 'rps': {
      const map = { rock: '🪨', paper: '📄', scissors: '✂️', r: '🪨', p: '📄', s: '✂️' }
      const names = { r: 'rock', p: 'paper', s: 'scissors', rock: 'rock', paper: 'paper', scissors: 'scissors' }
      const mine = names[(args[0] || '').toLowerCase()]
      if (!mine) return reply('Use: /rps rock, /rps paper or /rps scissors')
      const bot = pick(['rock', 'paper', 'scissors'])
      const beats = { rock: 'scissors', paper: 'rock', scissors: 'paper' }
      const res = mine === bot ? '🤝 Draw!' : beats[mine] === bot ? '🏆 You win!' : '😎 I win!'
      return reply(`${map[mine]} vs ${map[bot]}\n\n${res}`)
    }
    case 'ship': {
      const a = target ? nameOf(target) : (args[0] || nameOf(from))
      const b = target ? nameOf(from) : (args[1] || '')
      if (!target && !args[1]) return reply('Use: /ship Name1 Name2 (or reply to someone)')
      const pct = hash([a, b].map((x) => x.toLowerCase()).sort().join('+')) % 101
      const bar = '❤️'.repeat(Math.round(pct / 10)) + '🤍'.repeat(10 - Math.round(pct / 10))
      return reply(`💘 ${a} + ${b}\n\n${bar}\n${pct}% match`)
    }
    case 'rate': {
      if (!q) return reply('Use: /rate pizza')
      return reply(`⭐ ${q.slice(0, 80)}: ${hash(q.toLowerCase()) % 11}/10`)
    }
    case 'choose': {
      const opts = q.split(/\s*(?:\||,|\bor\b)\s*/i).filter(Boolean)
      if (opts.length < 2) return reply('Use: /choose tea | coffee | juice')
      return reply(`🤔 I pick: ${pick(opts)}`)
    }
    case 'roll': {
      const m = (args[0] || '1d6').toLowerCase().match(/^(\d{1,2})d(\d{1,4})$/)
      if (!m || +m[1] < 1 || +m[1] > 20 || +m[2] < 2) return reply('Use: /roll 2d6 (up to 20 dice)')
      const rolls = Array.from({ length: +m[1] }, () => crypto.randomInt(1, +m[2] + 1))
      return reply(`🎲 ${m[1]}d${m[2]}: ${rolls.join(' + ')} = ${rolls.reduce((x, y) => x + y, 0)}`)
    }
    case 'joke': return reply(`😂 ${pick(JOKES)}`)
    case 'quote': return reply(`💬 ${pick(QUOTES)}`)
    case 'fact': return reply(`🧠 ${pick(FACTS)}`)

    // ================= UTILITIES =================
    case 'time':
    case 'date': {
      const where = await placeZone(args.join(' ')), tz = where?.tz
      if (!where) return reply('❌ Unknown place. Try: /time Dubai, /time London, /time New York')
      try {
        const d = new Date()
        const date = d.toLocaleDateString('en-GB', { timeZone: tz, weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' })
        const time = d.toLocaleTimeString('en-GB', { timeZone: tz, hour: '2-digit', minute: '2-digit', second: '2-digit' })
        return reply(cmd === 'date' ? `📅 ${date}\n🌍 ${where.name}` : `🕒 ${time}\n📅 ${date}\n🌍 ${where.name}\n\nOther place: /time Dubai`)
      } catch { return reply('❌ Unknown place. Try: /time Dubai, /time London, /time New York') }
    }
    case 'echo':
    case 'say':
      if (!textArg) return reply(`Use: /${cmd} hello`)
      return send(textArg.slice(0, 3000).replace(/^\//, ' /'))
    case 'reverse': return textArg ? reply([...textArg].reverse().join('')) : reply('Use: /reverse hello (or reply to a message)')
    case 'upper': return textArg ? reply(textArg.toUpperCase()) : reply('Use: /upper hello (or reply to a message)')
    case 'lower': return textArg ? reply(textArg.toLowerCase()) : reply('Use: /lower HELLO (or reply to a message)')
    case 'count': {
      if (!textArg) return reply('Use: /count some text (or reply to a message)')
      const words = textArg.trim().split(/\s+/).filter(Boolean).length
      return reply(`🔢 Words: ${words}\nLetters (with spaces): ${[...textArg].length}\nLetters (no spaces): ${[...textArg.replace(/\s/g, '')].length}`)
    }
    case 'b64': {
      const mode = (args[0] || '').toLowerCase()
      const t = args.slice(1).join(' ') || repliedText
      if (!['enc', 'dec'].includes(mode) || !t) return reply('Use: /b64 enc hello\n/b64 dec aGVsbG8=')
      try { return reply(mode === 'enc' ? Buffer.from(t).toString('base64') : Buffer.from(t, 'base64').toString('utf8')) } catch { return reply('❌ That is not valid Base64.') }
    }
    case 'pass': {
      const n = Math.max(6, Math.min(64, parseInt(args[0], 10) || 16))
      const set = 'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789!@#$%&*?'
      const pw = Array.from({ length: n }, () => set[crypto.randomInt(set.length)]).join('')
      // a password in a group is seen by everyone: send it privately only
      if (isGroup) return reply('🔒 Ask me in a private chat: passwords are not sent in groups.')
      return reply(`🔑 ${pw}`)
    }
    case 'rand': {
      let a = parseInt(args[0], 10), b = parseInt(args[1], 10)
      if (Number.isNaN(a)) { a = 1; b = 100 } else if (Number.isNaN(b)) { b = a; a = 1 }
      if (a > b) [a, b] = [b, a]
      return reply(`🎯 ${crypto.randomInt(a, b + 1)}  (${a} to ${b})`)
    }
    case 'uuid': return reply(`🆔 ${crypto.randomUUID()}`)
    case 'morse': {
      if (!textArg) return reply('Use: /morse hello')
      return reply([...textArg.toLowerCase()].map((ch) => (ch === ' ' ? '/' : MORSE[ch] || '')).filter(Boolean).join(' ') || '❌ Use letters and numbers.')
    }
    case 'poll': {
      const parts = q.split('|').map((x) => x.trim()).filter(Boolean)
      if (parts.length < 3 || parts.length > 11) return reply('Use: /poll Best fruit? | Mango | Banana | Apple\n(a question and 2 to 10 choices)')
      return api('sendPoll', { chat_id: chatId, question: parts[0].slice(0, 300), options: parts.slice(1).map((text) => ({ text: text.slice(0, 100) })), is_anonymous: false })
    }
    case 'me':
    case 'whois': {
      const u = cmd === 'whois' ? (target || from) : from
      let role = ''
      if (isGroup) {
        const m = await api('getChatMember', { chat_id: chatId, user_id: u.id }).catch(() => null)
        if (m) role = `\n🎖 ${m.status === 'creator' ? 'Owner' : m.status === 'administrator' ? 'Admin' : m.status === 'member' ? 'Member' : m.status}`
      }
      return reply(`👤 ${nameOf(u)}\n🆔 ${u.id}${u.username ? `\n🔗 @${u.username}` : ''}${role}${u.language_code ? `\n🌐 ${u.language_code}` : ''}`)
    }

    // ================= GROUP ADMIN EXTRAS =================
    case 'del': {
      if (!needGroup() || !needAdmin() || !needBotAdmin()) return
      const r = msg.reply_to_message
      if (!r) return reply('Reply to a message with /del')
      await api('deleteMessage', { chat_id: chatId, message_id: r.message_id }).catch(() => {})
      return api('deleteMessage', { chat_id: chatId, message_id: msg.message_id }).catch(() => {})
    }
    case 'purge': {
      if (!needGroup() || !needAdmin() || !needBotAdmin()) return
      const r = msg.reply_to_message
      if (!r) return reply('Reply to the first message you want to delete with /purge. Everything from there to now is removed.')
      const ids = []
      for (let i = r.message_id; i <= msg.message_id && ids.length < 100; i++) ids.push(i)
      await api('deleteMessages', { chat_id: chatId, message_ids: ids }).catch(async () => {
        for (const id of ids) await api('deleteMessage', { chat_id: chatId, message_id: id }).catch(() => {})
      })
      const note = await send(`🧹 Cleared ${ids.length} messages.`)
      setTimeout(() => api('deleteMessage', { chat_id: chatId, message_id: note.message_id }).catch(() => {}), 4000)
      return
    }
    case 'admins':
    case 'staff': {
      if (!needGroup()) return
      const list = await api('getChatAdministrators', { chat_id: chatId }).catch(() => null)
      if (!list) return reply("❌ I couldn't read the admin list.")
      return reply('👮 Admins\n\n' + list.filter((a) => !a.user.is_bot).map((a) => `${a.status === 'creator' ? '👑' : '🛡'} ${nameOf(a.user)}${a.user.username ? ' @' + a.user.username : ''}`).join('\n'))
    }
    case 'report': {
      if (!needGroup()) return
      if (!msg.reply_to_message) return reply('Reply to the message you want to report with /report')
      const list = await api('getChatAdministrators', { chat_id: chatId }).catch(() => [])
      const tags = list.filter((a) => !a.user.is_bot).map((a) => `<a href="tg://user?id=${a.user.id}">${esc(nameOf(a.user))}</a>`).join(' ')
      return reply(`🚨 Reported to the admins\n${tags}`, { parse_mode: 'HTML' })
    }
    case 'settitle':
    case 'setdesc': {
      if (!needGroup() || !needAdmin() || !needBotAdmin()) return
      if (!q) return reply(`Use: /${cmd} <text>`)
      await api(cmd === 'settitle' ? 'setChatTitle' : 'setChatDescription', cmd === 'settitle' ? { chat_id: chatId, title: q.slice(0, 128) } : { chat_id: chatId, description: q.slice(0, 255) })
      return reply(cmd === 'settitle' ? '✅ Group name changed.' : '✅ Description changed.')
    }
    case 'unpinall': {
      if (!needGroup() || !needAdmin() || !needBotAdmin()) return
      await api('unpinAllChatMessages', { chat_id: chatId })
      return reply('📌 All pins removed.')
    }
  }
  return undefined
}
