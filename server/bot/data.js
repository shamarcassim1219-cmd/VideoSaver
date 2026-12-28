export const WEATHER_CODES = {
  0: '☀️ Clear', 1: '🌤️ Mostly clear', 2: '⛅ Partly cloudy', 3: '☁️ Cloudy',
  45: '🌫️ Fog', 48: '🌫️ Fog', 51: '🌦️ Light drizzle', 53: '🌦️ Drizzle', 55: '🌧️ Heavy drizzle',
  61: '🌧️ Light rain', 63: '🌧️ Rain', 65: '🌧️ Heavy rain', 80: '🌦️ Showers', 81: '🌧️ Showers',
  82: '⛈️ Heavy showers', 95: '⛈️ Thunderstorm', 96: '⛈️ Thunderstorm', 99: '⛈️ Thunderstorm'
}

// Features the Zanebot app shows as switches.
// "auto" = runs by itself; "commands" = a group of WhatsApp commands that the app can turn off.
export const AUTO = [
  // [key, title, description, section]  (section: general | status | protect | alerts)
  ['autoread', 'Auto read', 'Marks messages as read (blue tick)', 'general'],
  ['autoreact', 'Auto react', 'Reacts to messages with a random emoji', 'general'],
  ['autotyping', 'Auto typing', 'Shows "typing..." when a command runs', 'general'],
  ['autorecording', 'Auto recording', 'Shows "recording..." when a command runs', 'general'],
  ['anticall', 'Anti call', 'Rejects incoming calls', 'general'],
  ['autobio', 'Auto bio', 'Updates your about with the bot uptime', 'general'],
  ['antidelete', 'Anti delete', 'When someone deletes a message for everyone, it is sent to your own chat', 'general'],
  ['publicmode', 'Public mode', 'Everyone can use your commands (off = only you)', 'general'],
  ['cooldown', 'Command cooldown', 'One command every 3 seconds per person (stops flooding, you are not limited)', 'general'],
  ['adminonly', 'Admins only in groups', 'Only group admins (and you) can use commands in groups', 'general'],
  ['autodl', 'Auto download links', 'Paste a TikTok, Instagram or Facebook link in your own chat and the bot sends the video', 'general'],
  ['autosticker', 'Auto sticker', 'A photo or video you send in your own chat becomes a sticker by itself', 'general'],
  ['autostatus', 'Auto status view', 'Views statuses automatically. Only for numbers saved in your WhatsApp: save the number first.', 'status'],
  ['statusreact', 'Status react', 'Likes a status with a heart after 5 to 7 seconds. Save the number in your WhatsApp first.', 'status'],
  ['autosavestatus', 'Auto save status', 'Saves every status to your own chat', 'status'],
  ['statussend', 'Send status on reply', 'Sends your status to anyone who replies "send"', 'status'],
  ['antilinkAll', 'Block group links (all groups)', 'Deletes WhatsApp group invite links from members', 'protect'],
  ['antispamAll', 'Anti-spam (all groups)', 'Warns people who flood the chat (3 warns = kick)', 'protect'],
  ['antibadwordAll', 'Bad words filter (all groups)', 'Deletes bad words and warns', 'protect'],
  ['antiforward', 'Block forwarded messages', 'Deletes forwarded messages from members', 'protect'],
  ['antisticker', 'Block stickers', 'Deletes stickers from members', 'protect'],
  ['antimedia', 'Block photos and videos', 'Deletes photos, videos and GIFs from members', 'protect'],
  ['antivoice', 'Block voice and audio', 'Deletes voice notes and audio from members', 'protect'],
  ['antifile', 'Block files', 'Deletes documents from members', 'protect'],
  ['antimention', 'Block mass tagging', 'Deletes messages that tag 5 or more people', 'protect'],
  ['welcomeAll', 'Welcome in all groups', 'Greets people who join any group you are in', 'protect'],
  ['goodbyeAll', 'Goodbye in all groups', 'Says bye when someone leaves any group', 'protect'],
  ['alertgroup', 'Alert: added to a group', 'Messages your own chat when someone adds you to a group', 'alerts'],
  ['alertmention', 'Alert: someone tags you', 'Messages your own chat when someone tags you in a group', 'alerts']
]

export const GROUPS = [
  ['spy', 'Spy tools', 'Secret texts, hidden messages, self-destruct and a prank', [['.lock <password> <message>', 'Make a secret text (do this in your own chat)'], ['.unlock <password> <secret text>', 'Read a secret text'], ['.hide <message>', 'Hide a message in a photo (as its caption)'], ['.reveal', 'Reply to the photo file to read it'], ['.boom 30 <message>', 'Deletes itself after 30 seconds'], ['.prank', 'Fake hacking joke']], ['lock', 'unlock', 'hide', 'reveal', 'boom', 'prank'], '2026-12-22'],
  ['status', 'Status saver', 'Save statuses by replying "save"', [['send / save', 'Reply to a status to save it'], ['.save', 'Save a status or message']], ['save']],
  ['social', 'Social downloads', 'TikTok videos and photos, Instagram and Facebook', [['.dl <link>', 'Download from a link (or reply to the link)']], ['dl', 'tiktok', 'tt', 'ig', 'insta', 'fb']],
  ['download', 'YouTube Music', 'Songs and videos from YouTube', [['.song <name or link>', 'Download a song from YouTube Music'], ['.video <name or link>', 'Download a video'], ['.yts <name>', 'Search YouTube']], ['song', 'play', 'ytm', 'video', 'yts']],
  ['sticker', 'Stickers', 'Make and edit stickers', [['.sticker', 'Photo or video to sticker'], ['.take pack|author', 'Rename a sticker'], ['.toimg', 'Sticker to photo'], ['.getpp @user', 'Get a profile picture']], ['sticker', 's', 'take', 'toimg', 'getpp']],
  ['image', 'Photo tools', 'HD and effects for photos', [['.enhance', 'Make a blurred photo clear'], ['.removebg', 'Remove the background'], ['.blur / .grey / .invert', 'Photo effects']], ['enhance', 'hd', 'removebg', 'rmbg', 'blur', 'grey', 'gray', 'invert']],
  ['hub', 'Menu, editor and extras', 'Category menu, photo editor, logo maker, movie info and web tools', [['.menu', 'Category menu (reply with a number)'], ['.editor', 'Photo editor: pick an effect, send a photo'], ['.logo <style> <text>', 'Make a text logo'], ['.vdl <link>', 'Video from X, Pinterest, Vimeo, Dailymotion and more'], ['.movie / .tv / .anime / .trailer', 'Movie, series and anime info'], ['.wiki / .define / .country / .github', 'Look things up'], ['.currency / .crypto / .ipinfo / .short / .ss', 'Web tools'], ['.meme / .cat / .dog / .fox / .pokemon / .fancy', 'Fun and media']], ['editor', 'logo', 'vdl', 'thumb', 'short', 'ss', 'meme', 'cat', 'dog', 'fox', 'advice', 'wiki', 'define', 'currency', 'crypto', 'country', 'ipinfo', 'github', 'bmi', 'age', 'fancy', 'movie', 'tv', 'anime', 'trailer', 'pokemon']],
  ['tools', 'Tools', 'Voice, translate, weather and more', [['.tts en <text>', 'Text to voice'], ['.tr en <text>', 'Translate'], ['.weather <city>', 'Weather now'], ['.qr <text>', 'Make a QR code'], ['.calc 5*3', 'Calculator']], ['tts', 'tr', 'translate', 'weather', 'qr', 'calc']],
  ['games', 'Games', 'Tic-tac-toe, quiz, truth or dare', [['.ttt @user', 'Tic-tac-toe'], ['.quiz', 'Quiz'], ['.truth / .dare', 'Truth or dare']], ['ttt', 'tictactoe', 'tttend', 'quiz', 'truth', 'dare']],
  ['fun', 'Fun', 'Dice, 8ball, jokes and more', [['.dice / .coin', 'Roll a dice or flip a coin'], ['.8ball <question>', 'Ask the magic ball'], ['.rps rock|paper|scissors', 'Play against the bot'], ['.slot', 'Slot machine'], ['.ship @user', 'Love meter'], ['.rate <thing>', 'Rate anything out of 10'], ['.choose a | b | c', 'Pick one for you'], ['.roll 2d6', 'Roll dice'], ['.joke / .quote / .fact', 'Random joke, quote or fact']], ['dice', 'coin', 'flip', '8ball', 'rps', 'slot', 'ship', 'rate', 'choose', 'roll', 'joke', 'quote', 'fact']],
  ['utils', 'Utilities', 'Small handy tools', [['.time Dubai', 'Time in any place'], ['.date', 'Today'], ['.echo <text>', 'Bot repeats it'], ['.reverse / .upper / .lower', 'Change a text'], ['.count <text>', 'Words and letters'], ['.b64 enc|dec <text>', 'Base64'], ['.pass 16', 'Make a password (private chat)'], ['.rand 1 100', 'Random number'], ['.uuid', 'Make an ID'], ['.morse <text>', 'Text to Morse'], ['.poll Q | A | B', 'Make a poll'], ['.me / .whois @user', 'Info about you or someone']], ['time', 'date', 'echo', 'say', 'reverse', 'upper', 'lower', 'count', 'b64', 'pass', 'rand', 'uuid', 'morse', 'poll', 'me', 'whois']],
  ['group', 'Group tools', 'Admin tools for groups', [['.antilink on/off', 'Block group links'], ['.antispam on/off', 'Block spam'], ['.antibadword on/off', 'Block bad words'], ['.badword add <word>', 'Your own bad words'], ['.welcome on/off', 'Welcome and goodbye message'], ['.setwelcome / .setgoodbye <text>', 'Custom texts, use {name} and {group}'], ['.rules / .setrules <text>', 'Show or set the group rules'], ['.warn @user', 'Warn (3 warns = kick)'], ['.tagall / .hidetag', 'Mention everyone'], ['.kick / .promote / .demote', 'Manage members'], ['.mute / .unmute', 'Lock the group'], ['.del', 'Reply to delete a message'], ['.admins', 'List the admins'], ['.report', 'Reply to call the admins'], ['.settitle / .setdesc', 'Change the group name or description'], ['.link / .ginfo', 'Group link and info']], ['antilink', 'welcome', 'antibadword', 'badword', 'badwords', 'antispam', 'warn', 'unwarn', 'resetwarn', 'warns', 'tagall', 'hidetag', 'kick', 'promote', 'demote', 'mute', 'unmute', 'link', 'revoke', 'ginfo', 'del', 'admins', 'staff', 'report', 'settitle', 'setdesc', 'rules', 'setrules', 'setwelcome', 'setgoodbye']]
]

export const AUTO_KEYS = AUTO.map((a) => a[0])
export const GROUP_KEYS = GROUPS.map((g) => g[0])
export const CMD_GROUP = Object.fromEntries(GROUPS.flatMap(([key, , , , cmds]) => cmds.map((c) => [c, key])))

// commands that are not in a group above (they cannot be turned off in the app)
const OTHER = ['menu', 'help', 'language', 'alive', 'ping', 'owner', 'founder', 'jid', 'busy', 'autoreply', 'remind', 'lyrics', 'songinfo', 'poststatus', 'statuslist', 'statuscancel',
  'ttslang', 'settings', 'mode', 'block', 'unblock', 'autobio', 'antidelete', 'autoread', 'autotyping', 'autorecording', 'autoreact', 'anticall', 'autostatus', 'statusreact', 'autosavestatus', 'statussend']
export const COMMANDS = [...new Set([...Object.keys(CMD_GROUP), ...OTHER])]
const steps = (a, b) => {   // how many letters are wrong; two letters in the wrong order count as one
  const d = Array.from({ length: a.length + 1 }, (_, i) => [i, ...Array(b.length).fill(0)])
  for (let j = 1; j <= b.length; j++) d[0][j] = j
  for (let i = 1; i <= a.length; i++) for (let j = 1; j <= b.length; j++) {
    d[i][j] = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1))
    if (i > 1 && j > 1 && a[i - 1] === b[j - 2] && a[i - 2] === b[j - 1]) d[i][j] = Math.min(d[i][j], d[i - 2][j - 2] + 1)
  }
  return d[a.length][b.length]
}
/** The command somebody meant ('' = nothing is near). */
export function nearCommand(word) {
  if (!/^[a-z0-9]{3,16}$/.test(word)) return ''
  let best = '', n = word.length > 5 ? 2.5 : 1.5
  for (const c of COMMANDS) { if (c.length < 3) continue; const k = steps(word, c) + (c[0] === word[0] ? 0 : 0.4); if (k < n) { n = k; best = c } }
  return best
}
/** What the app's run button does with a line of a group: { names, hint }, or null when it needs a photo, a reply or a group. */
const BY_HAND = new Set(['hide', 'reveal', 'boom', 'prank', 'send', 'save', 'sticker', 'take', 'toimg', 'enhance', 'removebg', 'blur', 'ttt', 'ship', 'me'])
export function runOf(group, line) {
  if (group === 'group' || !line.startsWith('.')) return null
  const names = line.split(' / ').map((x) => x.trim().split(/\s+/)[0].replace(/^\./, ''))
  if (names.some((n) => BY_HAND.has(n))) return null
  return { names, hint: names.length > 1 && !/<|>/.test(line) ? '' : line.split(' / ').at(-1).trim().split(/\s+/).slice(1).join(' ') }
}
/** May the app run this text? One known command, not one for groups. */
export function mayRun(text) {
  const c = /^\.([a-z0-9]{1,16})(\s|$)/.exec(text)?.[1]
  return !!c && COMMANDS.includes(c) && CMD_GROUP[c] !== 'group' && !BY_HAND.has(c) && !['block', 'unblock', 'poststatus', 'mode'].includes(c)
}

// ======================= Telegram bot =======================
export const TG_AUTO = [
  // [key, title, description, section]  (section: general | protect | alerts)
  ['autoreact', 'Auto react', 'Reacts to messages with a random emoji', 'general'],
  ['autotyping', 'Typing indicator', 'Shows "typing..." while a command runs', 'general'],
  ['welcome', 'Welcome messages', 'Greets people who join your groups', 'general'],
  ['goodbye', 'Goodbye messages', 'Says bye when someone leaves a group', 'general'],
  ['autodl', 'Auto download links', 'Sends the video when someone posts a TikTok, Instagram or Facebook link', 'general'],
  ['inline', 'Inline search', 'Search YouTube from any chat by typing @yourbot (turn on inline mode in BotFather)', 'general'],
  ['autosticker', 'Auto sticker', 'A photo sent to the bot in private becomes a sticker by itself', 'general'],
  ['cooldown', 'Command cooldown', 'One command every 3 seconds per person (stops flooding)', 'general'],
  ['adminonly', 'Admins only in groups', 'Only group admins can use commands in groups', 'general'],
  ['privatemode', 'Private mode', 'Only you (the owner) can use the bot in private chat', 'general'],
  ['chatlog', 'Chats in the app', 'Keep the last 60 messages of each chat so you can read and reply from the app', 'general'],
  ['captchaAll', 'Captcha in all groups', 'New members must tap a button or they are removed', 'protect'],
  ['antilinkAll', 'Block invite links (all groups)', 'Deletes Telegram and WhatsApp group invite links from members', 'protect'],
  ['antiurl', 'Block all links (all groups)', 'Deletes any link from members', 'protect'],
  ['antispamAll', 'Anti-spam (all groups)', 'Warns people who flood the chat', 'protect'],
  ['antibadwordAll', 'Bad words filter (all groups)', 'Deletes bad words and warns', 'protect'],
  ['antiforward', 'Block forwarded messages', 'Deletes forwarded messages from members', 'protect'],
  ['antibot', 'Block bots', 'Removes bots that members add to a group', 'protect'],
  ['antisticker', 'Block stickers', 'Deletes stickers from members', 'protect'],
  ['antimedia', 'Block photos and videos', 'Deletes photos, videos and GIFs from members', 'protect'],
  ['antivoice', 'Block voice and audio', 'Deletes voice messages, audio and video notes from members', 'protect'],
  ['antifile', 'Block files', 'Deletes documents from members', 'protect'],
  ['antimention', 'Block mass tagging', 'Deletes messages that tag 5 or more people', 'protect'],
  ['delservice', 'Hide join and leave notices', 'Deletes the "X joined" and "X left" messages', 'protect'],
  ['alertnew', 'Alert: new user', 'Messages you in Telegram when someone starts the bot', 'alerts'],
  ['alertgroup', 'Alert: added to a group', 'Messages you in Telegram when the bot is added to a group', 'alerts']
]

// The 6th value is the day a command was added: the app shows a small "New" label on it for 10 days (Sri Lanka time).
export const TG_GROUPS = [
  ['age', 'Age', 'Age and days to the next birthday', [['/age 2001-05-20', 'How old, and when is the next birthday']], ['age'], '2026-12-22'],
  ['countdown', 'Countdown', 'Days left to a date', [['/countdown 2027-04-14', 'How many days are left']], ['countdown'], '2026-12-22'],
  ['split', 'Split a bill', 'Shares a bill between people', [['/split 4500 3', 'Each person\'s share'], ['/split 4500 3 10', 'The same with a 10% tip']], ['split'], '2026-12-22'],
  ['convert', 'Unit converter', 'km, miles, kg, lb, °C, °F and more', [['/convert 10 km mi', 'Change a unit into another one']], ['convert'], '2026-12-22'],
  ['fancy', 'Fancy text', 'Text in stylish letters', [['/fancy <text>', 'Your text in 5 styles']], ['fancy'], '2026-12-22'],
  ['social', 'Social downloads', 'TikTok, Instagram and Facebook', [['/dl <link>', 'Download from a link'], ['Send a link', 'Downloads by itself when Auto download links is on']], ['dl', 'tiktok', 'tt', 'ig', 'insta', 'fb']],
  ['download', 'YouTube Music', 'Songs and videos from YouTube', [['/song <name or link>', 'Download a song from YouTube Music'], ['/video <name or link>', 'Download a video'], ['/yts <name>', 'Search YouTube']], ['song', 'play', 'ytm', 'video', 'yts']],
  ['sticker', 'Stickers', 'Make stickers and get profile photos', [['/sticker', 'Reply to a photo to make a sticker'], ['/toimg', 'Reply to a sticker to get a photo'], ['/getpp', 'Get a profile photo']], ['sticker', 's', 'toimg', 'getpp']],
  ['image', 'Photo tools', 'HD and effects for photos', [['/enhance', 'Make a blurred photo clear'], ['/removebg', 'Remove the background'], ['/blur /grey /invert', 'Photo effects']], ['enhance', 'hd', 'removebg', 'rmbg', 'blur', 'grey', 'gray', 'invert']],
  ['tools', 'Tools', 'Voice, translate, weather and more', [['/tts en <text>', 'Text to voice'], ['/tr en <text>', 'Translate'], ['/weather <city>', 'Weather now'], ['/qr <text>', 'Make a QR code'], ['/calc 5*3', 'Calculator'], ['/id', 'Show chat and user IDs']], ['tts', 'tr', 'translate', 'weather', 'qr', 'calc', 'id']],
  ['games', 'Games', 'Tic-tac-toe, quiz, truth or dare', [['/ttt', 'Tic-tac-toe with buttons'], ['/quiz', 'Quiz poll'], ['/truth /dare', 'Truth or dare']], ['ttt', 'tictactoe', 'quiz', 'truth', 'dare']],
  ['fun', 'Fun', 'Dice, 8ball, jokes and more', [['/dice /coin', 'Roll a dice or flip a coin'], ['/8ball <question>', 'Ask the magic ball'], ['/rps rock|paper|scissors', 'Play against the bot'], ['/slot', 'Slot machine'], ['/ship', 'Love meter (reply to someone)'], ['/rate <thing>', 'Rate anything out of 10'], ['/choose a | b | c', 'Pick one for you'], ['/roll 2d6', 'Roll dice'], ['/joke /quote /fact', 'Random joke, quote or fact']], ['dice', 'coin', 'flip', '8ball', 'rps', 'slot', 'ship', 'rate', 'choose', 'roll', 'joke', 'quote', 'fact']],
  ['utils', 'Utilities', 'Small handy tools', [['/time Dubai', 'Time in any place'], ['/date', 'Today'], ['/echo <text>', 'Bot repeats it'], ['/reverse /upper /lower', 'Change a text'], ['/count <text>', 'Words and letters'], ['/b64 enc|dec <text>', 'Base64'], ['/pass 16', 'Make a password'], ['/rand 1 100', 'Random number'], ['/uuid', 'Make an ID'], ['/morse <text>', 'Text to Morse'], ['/poll Q | A | B', 'Make a poll'], ['/me /whois', 'Info about you or someone']], ['time', 'date', 'echo', 'say', 'reverse', 'upper', 'lower', 'count', 'b64', 'pass', 'rand', 'uuid', 'morse', 'poll', 'me', 'whois']],
  ['notes', 'Filters and notes', 'Saved auto replies and notes', [['/filter <word> <reply>', 'Auto reply when someone says a word (or reply to a message)'], ['/stop <word>', 'Delete a filter'], ['/filters', 'List filters'], ['/save <name> <text>', 'Save a note (or reply to a message)'], ['#name or /get name', 'Show a note'], ['/notes', 'List notes'], ['/clear <name>', 'Delete a note']], ['filter', 'stop', 'filters', 'save', 'get', 'notes', 'clear']],
  ['group', 'Group tools', 'Admin tools (make the bot an admin)', [['/captcha on|off', 'New members must tap a button or get removed'], ['/setwelcome <text>', 'Custom welcome, use {name} and {group}'], ['/setrules <text>', 'Set the group rules'], ['/rules', 'Show the rules'], ['/antilink on|off', 'Delete invite links'], ['/antispam on|off', 'Stop flooding'], ['/antibadword on|off', 'Delete bad words'], ['/warn', 'Reply to warn (3 warns = kick)'], ['/kick /ban /unban', 'Remove members'], ['/promote /demote', 'Admin rights'], ['/mute /unmute', 'Lock the group'], ['/pin /unpin', 'Pin a message'], ['/link /ginfo', 'Invite link and info'], ['/del', 'Reply to delete a message'], ['/purge', 'Reply to delete everything after a message'], ['/admins', 'List the admins'], ['/report', 'Reply to call the admins'], ['/settitle /setdesc', 'Change the group name or description'], ['/unpinall', 'Remove every pin']], ['captcha', 'setwelcome', 'setrules', 'rules', 'antilink', 'antispam', 'antibadword', 'badword', 'badwords', 'warn', 'unwarn', 'resetwarn', 'warns', 'kick', 'ban', 'unban', 'promote', 'demote', 'mute', 'unmute', 'pin', 'unpin', 'link', 'ginfo', 'del', 'purge', 'admins', 'staff', 'report', 'settitle', 'setdesc', 'unpinall']]
]

export const TG_AUTO_KEYS = TG_AUTO.map((a) => a[0])
export const TG_GROUP_KEYS = TG_GROUPS.map((g) => g[0])
export const TG_CMD_GROUP = Object.fromEntries(TG_GROUPS.flatMap(([key, , , , cmds]) => cmds.map((c) => [c, key])))
const NEW_MS = 10 * 86400000
export const isNewGroup = (g, now = Date.now()) => !!g[5] && now < Date.parse(g[5] + 'T00:00:00+05:30') + NEW_MS
