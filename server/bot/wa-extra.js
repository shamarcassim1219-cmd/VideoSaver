// More WhatsApp commands (fun, utilities, extra group admin tools). Called from bot.js for any command the
// main switch does not know. Everything here works without an outside website.
// extraCommand(c) returns true when it handled the command.
import crypto from 'node:crypto'
import { placeZone } from './helpers.js'

const pick = (a) => a[Math.floor(Math.random() * a.length)]
const hash = (s) => { let h = 0; for (const ch of String(s)) h = (h * 31 + ch.charCodeAt(0)) >>> 0; return h }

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
const SLOTS = ['🍒', '🍋', '🔔', '⭐', '7️⃣', '🍉']

/** The list shown by ".menu more". */
export function moreMenu(p) {
  return `*More commands*

*FUN*
${p}dice  ${p}coin  ${p}slot
${p}8ball <question>
${p}rps rock|paper|scissors
${p}ship @user  ${p}rate <thing>
${p}choose a | b | c
${p}roll 2d6
${p}joke  ${p}quote  ${p}fact

*UTILITIES*
${p}time Dubai  ${p}date
${p}echo <text>  ${p}reverse  ${p}upper  ${p}lower
${p}count <text>  ${p}b64 enc|dec <text>
${p}pass 16  ${p}rand 1 100  ${p}uuid
${p}morse <text>  ${p}poll Q | A | B
${p}me  ${p}whois @user

*GROUP ADMIN*
${p}del (reply)  ${p}admins  ${p}report (reply)
${p}settitle <name>  ${p}setdesc <text>
${p}rules  ${p}setrules <text>
${p}setwelcome <text>  ${p}setgoodbye <text>
(use {name} and {group} in welcome / goodbye)`
}

const bar = (pct) => '█'.repeat(Math.round(pct / 10)) + '░'.repeat(10 - Math.round(pct / 10))

/**
 * c = { cmd, q, args, arg, reply, sock, from, m, isGroup, isAdmin, botAdmin, isOwner, meta, target, sender, quoted,
 *       settings, save, p, num, getText }
 */
export async function extraCommand(c) {
  const { cmd, q, args, arg, reply, sock, from, m, isGroup, isAdmin, botAdmin, isOwner, meta, target, sender, quoted, settings, save, p, num, getText } = c
  const repliedText = quoted?.msg ? getText(quoted.msg) : ''
  const textArg = q || repliedText
  const needGroup = () => { if (!isGroup) { reply('👥 This works in groups only.'); return false } return true }
  const needAdmin = () => { if (!isAdmin && !isOwner) { reply('⛔ Admins only.'); return false } return true }
  const needBotAdmin = () => { if (!botAdmin) { reply('⚠️ Make the bot number an admin of this group first.'); return false } return true }

  switch (cmd) {
    // ================= FUN =================
    case 'dice': await reply(`🎲 You rolled *${1 + Math.floor(Math.random() * 6)}*`); return true
    case 'coin':
    case 'flip': await reply(`🪙 ${pick(['Heads', 'Tails'])}`); return true
    case 'slot': {
      const r = [pick(SLOTS), pick(SLOTS), pick(SLOTS)]
      const win = r[0] === r[1] && r[1] === r[2]
      const two = !win && (r[0] === r[1] || r[1] === r[2] || r[0] === r[2])
      await reply(`🎰 | ${r.join(' | ')} |\n${win ? '🎉 JACKPOT!' : two ? '👍 Two of a kind' : '😅 Try again'}`)
      return true
    }
    case '8ball': {
      if (!textArg) { await reply(`Use: ${p}8ball <question>`); return true }
      await reply(`🎱 ${pick(BALL)}`)
      return true
    }
    case 'rps': {
      const map = { rock: '🪨', paper: '📄', scissors: '✂️', r: '🪨', p: '📄', s: '✂️' }
      const full = { r: 'rock', p: 'paper', s: 'scissors' }
      let mine = arg
      if (full[mine]) mine = full[mine]
      if (!['rock', 'paper', 'scissors'].includes(mine)) { await reply(`Use: ${p}rps rock|paper|scissors`); return true }
      const bot = pick(['rock', 'paper', 'scissors'])
      const beats = { rock: 'scissors', paper: 'rock', scissors: 'paper' }
      const res = mine === bot ? '🤝 Draw!' : beats[mine] === bot ? '🏆 You win!' : '😎 I win!'
      await reply(`You: ${map[mine]}  vs  Me: ${map[bot]}\n${res}`)
      return true
    }
    case 'ship': {
      const a = sender
      const b = target && target !== sender ? target : null
      if (!b) { await reply(`Use: ${p}ship @user (or reply to someone)`); return true }
      const pct = hash([num(a), num(b)].sort().join('+')) % 101
      await reply(`💘 @${num(a)} + @${num(b)}\n${bar(pct)} *${pct}%*\n${pct > 80 ? '😍 Perfect match!' : pct > 50 ? '🙂 Not bad' : pct > 25 ? '🤔 Maybe as friends' : '😬 Better not'}`, { mentions: [a, b] })
      return true
    }
    case 'rate': {
      if (!textArg) { await reply(`Use: ${p}rate <anything>`); return true }
      const s = hash(textArg.toLowerCase()) % 11
      await reply(`⭐ *${textArg.slice(0, 60)}*\n${'⭐'.repeat(s)}${'▫️'.repeat(10 - s)}  *${s}/10*`)
      return true
    }
    case 'choose': {
      const opts = textArg.split(/[|,]/).map((x) => x.trim()).filter(Boolean)
      if (opts.length < 2) { await reply(`Use: ${p}choose pizza | rice | noodles`); return true }
      await reply(`🤔 I choose: *${pick(opts)}*`)
      return true
    }
    case 'roll': {
      const mt = (arg || '1d6').match(/^(\d{1,2})d(\d{1,4})$/)
      if (!mt) { await reply(`Use: ${p}roll 2d6`); return true }
      const n = Math.min(20, +mt[1] || 1), sides = Math.max(2, +mt[2])
      const rolls = Array.from({ length: n }, () => 1 + Math.floor(Math.random() * sides))
      await reply(`🎲 ${n}d${sides}: ${rolls.join(', ')}${n > 1 ? `\nTotal: *${rolls.reduce((x, y) => x + y, 0)}*` : ''}`)
      return true
    }
    case 'joke': await reply(`😄 ${pick(JOKES)}`); return true
    case 'quote': await reply(`💬 ${pick(QUOTES)}`); return true
    case 'fact': await reply(`🧠 ${pick(FACTS)}`); return true

    // ================= UTILITIES =================
    case 'time': {
      const where = await placeZone(args.join(' ')), tz = where?.tz
      try {
        if (!where) throw new Error('unknown')
        const t = new Date().toLocaleString('en-GB', { timeZone: tz, dateStyle: 'full', timeStyle: 'medium' })
        await reply(`🕐 ${where.name}\n${t}`)
      } catch { await reply(`❌ Unknown place. Example: ${p}time Dubai`) }
      return true
    }
    case 'date': await reply(`📅 ${new Date().toLocaleDateString('en-GB', { timeZone: 'Asia/Colombo', dateStyle: 'full' })}`); return true
    case 'echo':
    case 'say': {
      if (!textArg) { await reply(`Use: ${p}${cmd} <text>`); return true }
      await sock.sendMessage(from, { text: textArg.slice(0, 1500) })
      return true
    }
    case 'reverse': { if (!textArg) { await reply(`Use: ${p}reverse <text>`); return true } await reply([...textArg].reverse().join('')); return true }
    case 'upper': { if (!textArg) { await reply(`Use: ${p}upper <text>`); return true } await reply(textArg.toUpperCase()); return true }
    case 'lower': { if (!textArg) { await reply(`Use: ${p}lower <text>`); return true } await reply(textArg.toLowerCase()); return true }
    case 'count': {
      if (!textArg) { await reply(`Use: ${p}count <text>`); return true }
      const words = textArg.trim().split(/\s+/).filter(Boolean).length
      await reply(`🔢 Words: *${words}*\nLetters: *${textArg.replace(/\s/g, '').length}*\nCharacters: *${textArg.length}*`)
      return true
    }
    case 'b64': {
      const mode = arg
      const rest = q.slice(q.indexOf(' ') + 1).trim() || repliedText
      if (!['enc', 'dec'].includes(mode) || !rest) { await reply(`Use: ${p}b64 enc|dec <text>`); return true }
      try {
        await reply(mode === 'enc' ? Buffer.from(rest).toString('base64') : Buffer.from(rest, 'base64').toString('utf8'))
      } catch { await reply('❌ That is not valid Base64.') }
      return true
    }
    case 'pass': {
      if (isGroup) { await reply('🔒 Ask me for a password in a private chat, not in a group.'); return true }
      const n = Math.min(64, Math.max(6, parseInt(arg, 10) || 16))
      const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%&*'
      let out = ''
      for (let i = 0; i < n; i++) out += chars[crypto.randomInt(chars.length)]
      await reply(`🔑 ${out}`)
      return true
    }
    case 'rand': {
      let lo = parseInt(args[0], 10), hi = parseInt(args[1], 10)
      if (Number.isNaN(lo)) { lo = 1; hi = 100 } else if (Number.isNaN(hi)) { hi = lo; lo = 1 }
      if (lo > hi) [lo, hi] = [hi, lo]
      await reply(`🎯 ${lo + Math.floor(Math.random() * (hi - lo + 1))}`)
      return true
    }
    case 'uuid': await reply(crypto.randomUUID()); return true
    case 'morse': {
      if (!textArg) { await reply(`Use: ${p}morse <text>`); return true }
      await reply(textArg.toLowerCase().split('').map((ch) => (ch === ' ' ? '/' : MORSE[ch] || '')).filter(Boolean).join(' '))
      return true
    }
    case 'poll': {
      const parts = textArg.split('|').map((x) => x.trim()).filter(Boolean)
      if (parts.length < 3 || parts.length > 13) { await reply(`Use: ${p}poll Question | Option 1 | Option 2`); return true }
      await sock.sendMessage(from, { poll: { name: parts[0].slice(0, 200), values: parts.slice(1).map((x) => x.slice(0, 100)), selectableCount: 1 } })
      return true
    }
    case 'me':
    case 'whois': {
      const who = cmd === 'whois' ? (target || null) : sender
      if (!who) { await reply(`Use: ${p}whois @user (or reply to someone)`); return true }
      const part = meta?.participants?.find((x) => [x.id, x.phoneNumber, x.lid].filter(Boolean).map(num).includes(num(who)))
      const role = part?.admin === 'superadmin' ? 'Group owner' : part?.admin ? 'Admin' : isGroup ? 'Member' : ''
      await reply(`👤 @${num(who)}${cmd === 'me' && m.pushName ? `\nName: ${m.pushName}` : ''}${role ? `\nRole: ${role}` : ''}`, { mentions: [who] })
      return true
    }

    // ================= GROUP ADMIN =================
    case 'del': {
      if (!needGroup() || !needAdmin()) return true
      if (!quoted?.msg?.key?.id) { await reply(`Use: reply to a message with ${p}del`); return true }
      if (!botAdmin && !quoted.msg.key.fromMe) { needBotAdmin(); return true }
      await sock.sendMessage(from, { delete: { ...quoted.msg.key, remoteJid: from } }).catch(() => {})
      await sock.sendMessage(from, { delete: m.key }).catch(() => {})
      return true
    }
    case 'admins':
    case 'staff': {
      if (!needGroup()) return true
      if (!meta) { await reply('⚠️ Could not read the group right now.'); return true }
      const list = meta.participants.filter((x) => x.admin)
      const ids = list.map((x) => x.phoneNumber || x.id)
      await reply(`👑 *Admins (${list.length})*\n` + list.map((x) => `${x.admin === 'superadmin' ? '⭐' : '•'} @${num(x.phoneNumber || x.id)}`).join('\n'), { mentions: ids })
      return true
    }
    case 'report': {
      if (!needGroup()) return true
      if (!meta) { await reply('⚠️ Could not read the group right now.'); return true }
      const admins = meta.participants.filter((x) => x.admin).map((x) => x.phoneNumber || x.id)
      const why = textArg ? `\n📝 ${textArg.slice(0, 300)}` : ''
      const tag = quoted?.ctx?.participant ? `\n👤 About: @${num(quoted.ctx.participant)}` : ''
      await reply(`🚨 *Report* from @${num(sender)}${tag}${why}\n\n${admins.map((x) => `@${num(x)}`).join(' ')}`, { mentions: [sender, ...admins, ...(quoted?.ctx?.participant ? [quoted.ctx.participant] : [])] })
      return true
    }
    case 'settitle': {
      if (!needGroup() || !needAdmin() || !needBotAdmin()) return true
      if (!q) { await reply(`Use: ${p}settitle <new group name>`); return true }
      await sock.groupUpdateSubject(from, q.slice(0, 100)).catch(() => reply('❌ Could not change the name.'))
      return true
    }
    case 'setdesc': {
      if (!needGroup() || !needAdmin() || !needBotAdmin()) return true
      if (!q) { await reply(`Use: ${p}setdesc <text>`); return true }
      await sock.groupUpdateDescription(from, q.slice(0, 2000)).catch(() => reply('❌ Could not change the description.'))
      return true
    }
    case 'rules': {
      if (!needGroup()) return true
      const r = settings.gtext?.[from]?.rules || settings.rules
      await reply(r ? `📜 *Group rules*\n\n${r}` : `📜 No rules yet. Admins can set them with ${p}setrules <text>.`)
      return true
    }
    case 'setrules':
    case 'setwelcome':
    case 'setgoodbye': {
      if (!needGroup() || !needAdmin()) return true
      const key = cmd === 'setrules' ? 'rules' : cmd === 'setwelcome' ? 'welcome' : 'goodbye'
      if (!q) { await reply(`Use: ${p}${cmd} <text>${key === 'rules' ? '' : '  (you can write {name} and {group})'}`); return true }
      settings.gtext ||= {}
      settings.gtext[from] ||= {}
      settings.gtext[from][key] = q.slice(0, key === 'rules' ? 2000 : 1000)
      save()
      await reply(`✅ ${key === 'rules' ? 'Rules' : key === 'welcome' ? 'Welcome message' : 'Goodbye message'} saved.`)
      return true
    }
  }
  return false
}
