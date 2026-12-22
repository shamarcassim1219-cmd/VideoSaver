// ZANEBOT Discord bot (slash commands). Set DISCORD_TOKEN in the server's env file to turn it on.
import crypto from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import { redeem, planOf, hasPro, addDays, setPro, discordRedeem, discordUntil } from './plans.js'
import config from './config.js'

const rand = (list) => list[crypto.randomInt(list.length)]
const getJSON = async (url) => {
  const r = await fetch(url, { signal: AbortSignal.timeout(10_000) })
  if (!r.ok) throw new Error('HTTP ' + r.status)
  return r.json()
}
// option: [name, description, type (3 text, 4 number, 6 user), required]
const opt = ([name, description, type = 3, required = true]) =>
  ({ name, description, type, required, ...(type === 3 ? { max_length: 500 } : {}) })
const cmd = (name, description, run, options = []) => ({ name, description, run, options: options.map(opt) })
const TEXT = ['text', 'Text']

const EIGHT = ['Yes ✅', 'No ❌', 'Maybe 🤔', 'Definitely!', 'Ask again later', 'I doubt it']
const TRUTH = ['What is your biggest fear?', 'What is the last lie you told?', 'What is your most embarrassing moment?', 'Which app do you use the most?']
const DARE = ['Send your last emoji 5 times', 'Type with your eyes closed', 'Say something nice to the person above', 'Change your nickname for 10 minutes']
const JOKES = ['Why do programmers prefer dark mode? Because light attracts bugs.', 'I told my computer I needed a break. It froze.', 'There are 10 kinds of people: those who know binary and those who don’t.']
const QUOTES = ['Small steps every day add up.', 'Done is better than perfect.', 'Learn from yesterday, work today.']

export const COMMANDS = [
  cmd('redeem', 'Turn on Pro with the code from the Zanebot app', (i) => {
    const id = i.user.id, last = tries.get(id) || 0
    if (Date.now() - last < 10_000) return 'Wait a few seconds and try again.'
    tries.set(id, Date.now())
    const app = discordRedeem(id, i.options.getString('key'))   // the DC- code from the Zanebot app
    if (app) {
      if (app.error) return '❌ ' + app.message
      remember(id)
      return `✅ Pro is on until <t:${Math.floor(app.until / 1000)}:f>.`
    }
    const r = redeem(uid(id), i.options.getString('key'))
    if (r.error) return '❌ ' + r.message
    remember(id)
    return `✅ Pro is on (${r.days} days).`
  }, [['key', 'DC-XXXXXXXX']]),
  cmd('myplan', 'See your plan', (i) => isProUser(i.user.id) ? `⭐ Pro until <t:${Math.floor(proUntil(i.user.id) / 1000)}:f>` : 'You do not have Pro. Buy a package with Discord in the Zanebot app, then use /redeem.'),
  cmd('help', 'List all commands', () => COMMANDS.map((c) => `\`/${c.name}\` – ${c.description}`).join('\n')),
  cmd('ping', 'Check the bot speed', (i) => `🏓 ${Math.max(0, Math.round(i.client.ws.ping))} ms`),
  cmd('about', 'About this bot', () => `🤖 *${config.BOT_NAME}* – made by ${config.FOUNDER.name}`),
  cmd('uptime', 'How long the bot has been running', () => { const s = Math.floor(process.uptime()); return `⏱️ ${Math.floor(s / 3600)}h ${Math.floor(s / 60) % 60}m ${s % 60}s` }),
  cmd('time', 'Time in Sri Lanka', () => '🕒 ' + new Date().toLocaleString('en-GB', { timeZone: 'Asia/Colombo' })),
  cmd('userinfo', 'Info about a user', (i) => { const u = i.options.getUser('user') || i.user; return `👤 ${u.username}\nID: ${u.id}\nJoined Discord: <t:${Math.floor(u.createdTimestamp / 1000)}:D>` }, [['user', 'User', 6, false]]),
  cmd('avatar', 'Show a profile picture', (i) => (i.options.getUser('user') || i.user).displayAvatarURL({ size: 1024 }), [['user', 'User', 6, false]]),
  cmd('serverinfo', 'Info about this server', (i) => i.guild ? `🏠 ${i.guild.name}\nMembers: ${i.guild.memberCount}` : 'Use this inside a server.'),
  cmd('coinflip', 'Flip a coin', () => rand(['🪙 Heads', '🪙 Tails'])),
  cmd('dice', 'Roll a dice', () => `🎲 ${crypto.randomInt(1, 7)}`),
  cmd('8ball', 'Ask the magic ball', () => '🎱 ' + rand(EIGHT), [['question', 'Your question']]),
  cmd('rps', 'Rock, paper, scissors', (i) => {
    const all = ['rock', 'paper', 'scissors'], you = all.indexOf(i.options.getString('pick').trim().toLowerCase())
    if (you < 0) return 'Pick rock, paper or scissors.'
    const bot = crypto.randomInt(3)
    return `You: ${all[you]} · Bot: ${all[bot]} → ${['Draw 🤝', 'You win 🎉', 'You lose 😅'][(you - bot + 3) % 3]}`
  }, [['pick', 'rock / paper / scissors']]),
  cmd('choose', 'Pick one of your options', (i) => { const l = i.options.getString('options').split(',').map((s) => s.trim()).filter(Boolean); return l.length ? '👉 ' + rand(l) : 'Give options like: tea, coffee' }, [['options', 'Separate with commas']]),
  cmd('truth', 'Truth question', () => '🗣️ ' + rand(TRUTH)),
  cmd('dare', 'Dare', () => '🔥 ' + rand(DARE)),
  cmd('joke', 'A joke', () => '😂 ' + rand(JOKES)),
  cmd('quote', 'A quote', () => '💬 ' + rand(QUOTES)),
  cmd('calc', 'Calculator', (i) => {
    const q = i.options.getString('sum')
    if (q.length > 100 || !/^[0-9+\-*/().%\s]+$/.test(q)) return 'Example: 5*(3+2)'
    try { return `🧮 ${q} = **${Function(`"use strict";return (${q})`)()}**` } catch { return '❌ Wrong sum.' }
  }, [['sum', 'Example: 5*(3+2)']]),
  cmd('password', 'Make a strong password (only you see it)', () => ({ content: '🔑 `' + crypto.randomBytes(12).toString('base64url') + '`', flags: 64 })),
  cmd('reverse', 'Reverse text', (i) => [...i.options.getString('text')].reverse().join(''), [TEXT]),
  cmd('base64', 'Text to Base64', (i) => Buffer.from(i.options.getString('text')).toString('base64'), [TEXT]),
  cmd('qr', 'Make a QR code', (i) => `https://api.qrserver.com/v1/create-qr-code/?size=600x600&margin=10&data=${encodeURIComponent(i.options.getString('text'))}`, [TEXT]),
  cmd('translate', 'Translate text', async (i) => {
    const to = encodeURIComponent(i.options.getString('to'))
    const d = await getJSON(`https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=${to}&dt=t&q=${encodeURIComponent(i.options.getString('text'))}`)
    return '🌐 ' + d[0].map((x) => x[0]).join('')
  }, [['to', 'Language code: si, en, ta'], TEXT]),
  cmd('weather', 'Weather in a city', async (i) => {
    const geo = await getJSON(`https://geocoding-api.open-meteo.com/v1/search?count=1&name=${encodeURIComponent(i.options.getString('city'))}`)
    const p = geo.results?.[0]
    if (!p) return '❌ City not found.'
    const { current: c } = await getJSON(`https://api.open-meteo.com/v1/forecast?latitude=${p.latitude}&longitude=${p.longitude}&current=temperature_2m,relative_humidity_2m,wind_speed_10m`)
    return `🌍 ${p.name}: ${c.temperature_2m}°C · 💧 ${c.relative_humidity_2m}% · 🌬️ ${c.wind_speed_10m} km/h`
  }, [['city', 'City name']]),
  cmd('remind', 'Remind you later (1-1440 minutes)', (i) => {
    const min = i.options.getInteger('minutes'), text = i.options.getString('text'), user = i.user
    if (min < 1 || min > 1440) return 'Minutes must be 1 to 1440.'
    setTimeout(() => user.send(`⏰ ${text}`).catch(() => {}), min * 60_000)
    return `✅ I will DM you in ${min} min.`
  }, [['minutes', 'Minutes', 4], TEXT])
]

// ---------- Pro rules, set from the admin panel ----------
const FILE = process.env.DISCORD_RULES_FILE || path.join(path.dirname(path.resolve(process.env.PLANS_FILE || './plans.json')), 'discord-rules.json')
const ALWAYS = ['help', 'redeem', 'myplan', 'ping']   // always open, so people can get Pro
const locked = () => COMMANDS.map((c) => c.name).filter((n) => !ALWAYS.includes(n))
let rules = { off: [], pro: locked(), users: [] }      // first start: everything else is Pro
try { rules = { ...rules, ...JSON.parse(fs.readFileSync(FILE, 'utf8')) } } catch {}
const saveRules = () => { try { fs.writeFileSync(FILE, JSON.stringify(rules)) } catch (e) { console.log('[discord] could not save rules: '  + (e?.name || 'Error')) } }
const uid = (id) => 'dc:' + id
const isProUser = (id) => hasPro(uid(id)) || discordUntil(id) > 0
const proUntil = (id) => Math.max(hasPro(uid(id)) ? planOf(uid(id)).until : 0, discordUntil(id))
const tries = new Map()
const remember = (id) => { if (!rules.users.includes(id)) { rules.users.push(id); saveRules() } }
const clean = (list) => [...new Set((Array.isArray(list) ? list : []).map(String).filter((n) => locked().includes(n)))]

/** '' = allowed, otherwise the message to show. */
export function refusal(name, userId) {
  if (rules.off.includes(name)) return '⛔ This command is turned off right now.'
  if (rules.pro.includes(name) && !isProUser(userId)) return '🔒 This is a Pro command. Buy a package with Discord in the Zanebot app, then use /redeem.'
  return ''
}

/** Admin panel: body {off, pro} changes the rules; {userId, days} gives Pro; {userId, remove: true} takes it away. */
let online = false, invite = ''
/** For the Zanebot app's Discord page: is the bot online, the link to add it to a server, and its commands. */
export function discordInfo() {
  const off = Array.isArray(rules.off) ? rules.off : []
  return {
    ok: true,
    on: online,
    invite: online ? invite : '',
    commands: COMMANDS.filter((c) => !off.includes(c.name) && c.name !== 'password').map((c) => ({ name: c.name, description: c.description })),
  }
}

export function discordAdmin(body = {}) {
  if (body.off !== undefined) rules.off = clean(body.off)
  if (body.pro !== undefined) rules.pro = clean(body.pro)
  const id = String(body.userId || '')
  if (/^\d{15,21}$/.test(id)) {
    if (body.remove) setPro(uid(id), false)
    else if (+body.days > 0) { addDays(uid(id), Math.min(3650, +body.days)); remember(id) }
  }
  saveRules()
  return {
    ok: true,
    tools: locked().map((key) => ({ key, title: COMMANDS.find((c) => c.name === key).description })),
    off: rules.off,
    pro: rules.pro,
    users: rules.users.map((u) => ({ id: u, pro: isProUser(u), until: proUntil(u) }))
  }
}

async function handle(i) {
  if (!i.isChatInputCommand()) return
  const c = COMMANDS.find((x) => x.name === i.commandName)
  if (!c) return
  try {
    const no = refusal(c.name, i.user.id)
    if (no) return await i.reply({ content: no, flags: 64 })
    await i.deferReply(['password', 'redeem', 'myplan'].includes(c.name) ? { flags: 64 } : {})
    const out = await c.run(i)
    const msg = typeof out === 'string' ? { content: out } : { content: out.content }
    await i.editReply({ ...msg, content: msg.content.slice(0, 2000), allowedMentions: { parse: [] } })
  } catch (e) {
    console.log(`[discord] /${c.name}: ${e?.name || 'Error'}`)
    await i.editReply('❌ That did not work. Try again.').catch(() => {})
  }
}

export async function startDiscordBot(token = process.env.DISCORD_TOKEN) {
  if (!token) return console.log('ℹ️  DISCORD_TOKEN not set – Discord bot is off.')
  const { Client, GatewayIntentBits, Events } = await import('discord.js')
  const client = new Client({ intents: [GatewayIntentBits.Guilds] })
  client.once(Events.ClientReady, async (c) => {
    await c.application.commands.set(COMMANDS.map(({ run, ...data }) => data))
    online = true
    invite = `https://discord.com/oauth2/authorize?client_id=${encodeURIComponent(c.application.id)}&scope=${encodeURIComponent('bot applications.commands')}`
    console.log(`✅ Discord bot ${c.user.tag} online (${COMMANDS.length} commands)`)
  })
  client.on(Events.InteractionCreate, handle)
  client.on(Events.Error, (e) => console.log('[discord] '  + (e?.name || 'Error')))
  client.on(Events.ShardDisconnect, () => { online = false })
  client.on(Events.ShardResume, () => { online = true })
  await client.login(token)
  return client
}
