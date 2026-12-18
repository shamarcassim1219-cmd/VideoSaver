// ====== Oyage settings methana wenas karanna ======
export default {
  // Firebase project of the app (android/.../values/firebase.xml). The server's push key must be from the same project.
  FIREBASE_PROJECT: 'vidro-af822',

  BOT_NAME: 'ZANEBOT',
  PREFIX: '.',
  // Server eke owner kiyanne bot eka link karapu number ekamai (eka user kenekta eka bot ekak)
  // 'public' = hamotama commands, 'private' = owner witharai
  DEFAULT_MODE: 'private',

  // true = all bots (WhatsApp + Telegram) are OFF: no session starts, no new number can be linked.
  // Set to false (or run the server with BOTS_OFF=0) to turn the bots back on.
  BOTS_OFF: false,

  // .founder command eke pennana details
  FOUNDER: {
    name: 'ZENTRIX TEAM',
    number: '94703327225',
    about: 'Made by ZENTRIX TEAM 👑',
    github: ''
  },

  // Sticker pack details
  STICKER_PACK: 'Zanebot',
  STICKER_AUTHOR: 'ZENTRIX TEAM',

  // remove.bg API key (free: https://www.remove.bg/api) – .removebg walata
  REMOVEBG_KEY: '',

  // Warns keeyak awoth kick karanna one da
  MAX_WARNS: 3,

  // Antibadword list – oyata one words add karanna (lowercase)
  BAD_WORDS: ['badword1', 'badword2'],

  // Status reply eke me words thibboth status eka ewanawa
  STATUS_SEND_WORDS: ['send', 'save', 'ewanna', 'evanna', 'dpn', 'ewapn', 'sv']
}
