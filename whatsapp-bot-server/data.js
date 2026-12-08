// Games walata data – kemathi nam aluth ewa add karanna

export const QUIZ = [
  { q: 'Sri Lankawe parliament eka thiyena aganuwara?', o: ['Colombo', 'Sri Jayawardenepura Kotte', 'Kandy', 'Galle'], a: 'B' },
  { q: 'Solar system eke loku-ma planet eka?', o: ['Saturn', 'Earth', 'Jupiter', 'Neptune'], a: 'C' },
  { q: '2 + 2 × 2 = ?', o: ['8', '6', '4', '10'], a: 'B' },
  { q: 'Telephone eka hoyagaththe kawda?', o: ['Edison', 'Tesla', 'Newton', 'Graham Bell'], a: 'D' },
  { q: 'Lankawe dige-ma ganga?', o: ['Kelani', 'Mahaweli', 'Kalu', 'Walawe'], a: 'B' },
  { q: 'Sri Lanka cricket World Cup eka dinuwe kawadada?', o: ['1992', '1996', '2003', '2011'], a: 'B' },
  { q: 'H₂O kiyanne mokakda?', o: ['Salt', 'Oxygen', 'Water', 'Hydrogen'], a: 'C' },
  { q: 'Lokaye mahadweepa keeyada?', o: ['5', '6', '7', '8'], a: 'C' },
  { q: 'Wegawath-ma godabima sathwaya?', o: ['Lion', 'Cheetah', 'Horse', 'Tiger'], a: 'B' },
  { q: 'Sigiriya hadapu raja?', o: ['Dutugemunu', 'Kashyapa', 'Parakramabahu', 'Vijaya'], a: 'B' },
  { q: 'Irata langa-ma planet eka?', o: ['Venus', 'Mars', 'Mercury', 'Earth'], a: 'C' },
  { q: 'Android apps walata Google official kiyana language eka?', o: ['Swift', 'Kotlin', 'Ruby', 'PHP'], a: 'B' },
  { q: '1 KB = bytes keeyada?', o: ['1000', '1024', '512', '2048'], a: 'B' },
  { q: 'Lokaye loku-ma samudraya?', o: ['Atlantic', 'Indian', 'Arctic', 'Pacific'], a: 'D' },
  { q: 'Adam\'s Peak walata Sinhalen kiyanne?', o: ['Sri Pada', 'Pidurutalagala', 'Knuckles', 'Ella Rock'], a: 'A' }
]

export const TRUTHS = [
  'Oyage crush kawda? 👀',
  'Anthima parata andapu welawa kawadada?',
  'Kawuruth danna nathi secret ekak kiyanna.',
  'Oya kiyapu loku-ma boruwa mokakda?',
  'Phone eke search history eke anthima eka mokakda?',
  'Oyage loku-ma baya mokakda?',
  'Me group eke kawuda oyata hoda-ma?',
  'Oya karapu loku-ma lajja wena deya?',
  'Oya kenekwa block karala thiyenawada? Ai?',
  'Oyage first crush kawda?'
]

export const DARES = [
  'Oyage anthima selfie eka group ekata dapan 🤳',
  'Next message eka okkoma CAPITAL walin type karanna.',
  'Oyage crush ta "Hi 👋" kiyala message ekak dapan.',
  'Voice note ekak dala sindu kallak kiyanna 🎤',
  'Minithu 10k status eke "I love Mondays" kiyala danna.',
  'Group eke kenekwa compliment karanna.',
  'Oyage phone wallpaper eka screenshot karala dapan.',
  'Emoji 10k witharak use karala oyage dawasa explain karanna.',
  'Oyage anthima gallery photo eka dapan (safe ekak 😅).',
  'Minithu 5k oyage nama "Potato 🥔" kiyala wenas karanna.'
]

export const WEATHER_CODES = {
  0: '☀️ Clear', 1: '🌤️ Mostly clear', 2: '⛅ Partly cloudy', 3: '☁️ Cloudy',
  45: '🌫️ Fog', 48: '🌫️ Fog', 51: '🌦️ Light drizzle', 53: '🌦️ Drizzle', 55: '🌧️ Heavy drizzle',
  61: '🌧️ Light rain', 63: '🌧️ Rain', 65: '🌧️ Heavy rain', 80: '🌦️ Showers', 81: '🌧️ Showers',
  82: '⛈️ Heavy showers', 95: '⛈️ Thunderstorm', 96: '⛈️ Thunderstorm', 99: '⛈️ Thunderstorm'
}

// Features the Vidro app shows as switches.
// "auto" = runs by itself; "commands" = a group of WhatsApp commands that the app can turn off.
export const AUTO = [
  ['autostatus', 'Auto status view', 'Views statuses automatically'],
  ['statusreact', 'Status react', 'Reacts to statuses with a heart'],
  ['autosavestatus', 'Auto save status', 'Saves every status to your own chat'],
  ['statussend', 'Send status on reply', 'Sends your status to anyone who replies "send"'],
  ['autoread', 'Auto read', 'Marks messages as read'],
  ['autoreact', 'Auto react', 'Reacts to messages with a random emoji'],
  ['autotyping', 'Auto typing', 'Shows "typing..." when a command runs'],
  ['autorecording', 'Auto recording', 'Shows "recording..." when a command runs'],
  ['alwaysonline', 'Always online', 'Keeps you shown as online'],
  ['anticall', 'Anti call', 'Rejects incoming calls'],
  ['autobio', 'Auto bio', 'Updates your about with the bot uptime'],
  ['antiviewonce', 'Auto save view once', 'Saves every view-once photo and video to your own chat'],
  ['antidelete', 'Anti delete', 'When someone deletes a message for everyone, it is sent to your own chat']
]

export const GROUPS = [
  ['status', 'Status saver', 'Save statuses by replying "save"', [['send / save', 'Reply to a status to save it'], ['.save', 'Save a status or message']], ['save']],
  ['viewonce', 'View once', 'Open view-once photos, videos and voice notes', [['.vv', 'Reply to a view-once message to open it in the chat'], ['.vv2', 'Same, but sends it to your own chat']], ['vv', 'vv2', 'viewonce']],
  ['download', 'Downloads', 'Songs and videos from YouTube', [['.song <name>', 'Download a song'], ['.video <name>', 'Download a video'], ['.yts <name>', 'Search YouTube']], ['song', 'play', 'video', 'yts']],
  ['sticker', 'Stickers', 'Make and edit stickers', [['.sticker', 'Photo or video to sticker'], ['.take pack|author', 'Rename a sticker'], ['.toimg', 'Sticker to photo'], ['.getpp @user', 'Get a profile picture']], ['sticker', 's', 'take', 'toimg', 'getpp']],
  ['image', 'Photo tools', 'HD and effects for photos', [['.enhance', 'Make a photo sharper'], ['.removebg', 'Remove the background'], ['.blur / .grey / .invert', 'Photo effects']], ['enhance', 'hd', 'removebg', 'rmbg', 'blur', 'grey', 'gray', 'invert']],
  ['tools', 'Tools', 'Voice, translate, weather and more', [['.tts en <text>', 'Text to voice'], ['.tr en <text>', 'Translate'], ['.weather <city>', 'Weather now'], ['.qr <text>', 'Make a QR code'], ['.calc 5*3', 'Calculator']], ['tts', 'tr', 'translate', 'weather', 'qr', 'calc']],
  ['games', 'Games', 'Tic-tac-toe, quiz, truth or dare', [['.ttt @user', 'Tic-tac-toe'], ['.quiz', 'Quiz'], ['.truth / .dare', 'Truth or dare']], ['ttt', 'tictactoe', 'tttend', 'quiz', 'truth', 'dare']],
  ['group', 'Group tools', 'Admin tools for groups', [['.antilink on/off', 'Block group links'], ['.antispam on/off', 'Block spam'], ['.antibadword on/off', 'Block bad words'], ['.welcome on/off', 'Welcome message'], ['.warn @user', 'Warn (3 warns = kick)'], ['.tagall / .hidetag', 'Mention everyone'], ['.kick / .promote / .demote', 'Manage members'], ['.mute / .unmute', 'Lock the group'], ['.link / .ginfo', 'Group link and info']], ['antilink', 'welcome', 'antibadword', 'antispam', 'warn', 'unwarn', 'resetwarn', 'warns', 'tagall', 'hidetag', 'kick', 'promote', 'demote', 'mute', 'unmute', 'link', 'revoke', 'ginfo']]
]

export const AUTO_KEYS = AUTO.map((a) => a[0])
export const GROUP_KEYS = GROUPS.map((g) => g[0])
export const CMD_GROUP = Object.fromEntries(GROUPS.flatMap(([key, , , , cmds]) => cmds.map((c) => [c, key])))

// ======================= Telegram bot =======================
export const TG_AUTO = [
  ['autoreact', 'Auto react', 'Reacts to messages with a random emoji'],
  ['autotyping', 'Typing indicator', 'Shows "typing..." while a command runs'],
  ['welcome', 'Welcome messages', 'Greets people who join or leave your groups'],
  ['autodl', 'Auto download links', 'Sends the video when someone posts a TikTok, Instagram or Facebook link'],
  ['inline', 'Inline search', 'Search YouTube from any chat by typing @yourbot (turn on inline mode in BotFather)']
]

export const TG_GROUPS = [
  ['social', 'Social downloads', 'TikTok, Instagram and Facebook', [['/dl <link>', 'Download from a link'], ['Send a link', 'Downloads by itself when Auto download links is on']], ['dl', 'tiktok', 'tt', 'ig', 'insta', 'fb']],
  ['download', 'YouTube', 'Songs and videos from YouTube', [['/song <name>', 'Download a song'], ['/video <name>', 'Download a video'], ['/yts <name>', 'Search YouTube']], ['song', 'play', 'video', 'yts']],
  ['sticker', 'Stickers', 'Make stickers and get profile photos', [['/sticker', 'Reply to a photo to make a sticker'], ['/toimg', 'Reply to a sticker to get a photo'], ['/getpp', 'Get a profile photo']], ['sticker', 's', 'toimg', 'getpp']],
  ['image', 'Photo tools', 'HD and effects for photos', [['/enhance', 'Make a photo sharper'], ['/removebg', 'Remove the background'], ['/blur /grey /invert', 'Photo effects']], ['enhance', 'hd', 'removebg', 'rmbg', 'blur', 'grey', 'gray', 'invert']],
  ['tools', 'Tools', 'Voice, translate, weather and more', [['/tts en <text>', 'Text to voice'], ['/tr en <text>', 'Translate'], ['/weather <city>', 'Weather now'], ['/qr <text>', 'Make a QR code'], ['/calc 5*3', 'Calculator'], ['/id', 'Show chat and user IDs']], ['tts', 'tr', 'translate', 'weather', 'qr', 'calc', 'id']],
  ['games', 'Games', 'Tic-tac-toe, quiz, truth or dare', [['/ttt', 'Tic-tac-toe with buttons'], ['/quiz', 'Quiz poll'], ['/truth /dare', 'Truth or dare']], ['ttt', 'tictactoe', 'quiz', 'truth', 'dare']],
  ['notes', 'Filters and notes', 'Saved auto replies and notes', [['/filter <word> <reply>', 'Auto reply when someone says a word (or reply to a message)'], ['/stop <word>', 'Delete a filter'], ['/filters', 'List filters'], ['/save <name> <text>', 'Save a note (or reply to a message)'], ['#name or /get name', 'Show a note'], ['/notes', 'List notes'], ['/clear <name>', 'Delete a note']], ['filter', 'stop', 'filters', 'save', 'get', 'notes', 'clear']],
  ['group', 'Group tools', 'Admin tools (make the bot an admin)', [['/captcha on|off', 'New members must tap a button or get removed'], ['/setwelcome <text>', 'Custom welcome, use {name} and {group}'], ['/setrules <text>', 'Set the group rules'], ['/rules', 'Show the rules'], ['/antilink on|off', 'Delete invite links'], ['/antispam on|off', 'Stop flooding'], ['/antibadword on|off', 'Delete bad words'], ['/warn', 'Reply to warn (3 warns = kick)'], ['/kick /ban /unban', 'Remove members'], ['/promote /demote', 'Admin rights'], ['/mute /unmute', 'Lock the group'], ['/pin /unpin', 'Pin a message'], ['/link /ginfo', 'Invite link and info']], ['captcha', 'setwelcome', 'setrules', 'rules', 'antilink', 'antispam', 'antibadword', 'warn', 'unwarn', 'resetwarn', 'warns', 'kick', 'ban', 'unban', 'promote', 'demote', 'mute', 'unmute', 'pin', 'unpin', 'link', 'ginfo']]
]

export const TG_AUTO_KEYS = TG_AUTO.map((a) => a[0])
export const TG_GROUP_KEYS = TG_GROUPS.map((g) => g[0])
export const TG_CMD_GROUP = Object.fromEntries(TG_GROUPS.flatMap(([key, , , , cmds]) => cmds.map((c) => [c, key])))
