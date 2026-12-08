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
  ['autobio', 'Auto bio', 'Updates your about with the bot uptime']
]

export const GROUPS = [
  ['status', 'Status saver', 'Save statuses by replying "save"', [['send / save', 'Reply to a status to save it'], ['.save', 'Save a status or message']], ['save']],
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
