// More Telegram commands (fun, utilities, extra group admin tools). Called from telegram.js for any command
// the main switch does not know. Everything here works without an outside website.
import crypto from 'node:crypto'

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

/**
 * c = { cmd, q, args, arg, reply, send, api, msg, chat, chatId, from, isGroup, isAdmin, botAdmin, isOwner,
 *       target, needGroup, needAdmin, needBotAdmin, nameOf, me, replyTo }
 */
export async function extraCommand(c) {
  const { cmd, q, args, reply, send, api, msg, chatId, from, isGroup, target, needGroup, needAdmin, needBotAdmin, nameOf, me, replyTo } = c
  const repliedText = msg.reply_to_message?.text || msg.reply_to_message?.caption || ''
  const textArg = q || repliedText

  switch (cmd) {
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
      const tz = args[0] || 'Asia/Colombo'
      try {
        const d = new Date()
        const date = d.toLocaleDateString('en-GB', { timeZone: tz, weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' })
        const time = d.toLocaleTimeString('en-GB', { timeZone: tz, hour: '2-digit', minute: '2-digit', second: '2-digit' })
        return reply(cmd === 'date' ? `📅 ${date}\n🌍 ${tz}` : `🕒 ${time}\n📅 ${date}\n🌍 ${tz}\n\nOther place: /time Asia/Dubai`)
      } catch { return reply('❌ Unknown place. Try: /time Asia/Colombo, /time Asia/Dubai, /time Europe/London') }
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
