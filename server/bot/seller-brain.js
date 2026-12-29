// =====================================================================
//  Zonara Seller: how the shop bot understands a customer and what it answers. No AI and nothing from outside: words, the
//  shop's own products and the place where the order stands. Nothing here sends or stores; seller.js does that.
//    think(shop, conv, input) -> { out: [...], order?: {...}, person?: true }
//    input: { text } what was typed | { tap: 'key' } a choice of the last question | { photo: true }
//    out:   { text } | { ask: { q, opts: [{ k, t }] } } | { photos: product id } | { slip: order }
//  conv (kept by seller.js): { lang, at, d, opts, miss, buy }
// =====================================================================

export const KINDS = ['clothes', 'shoes', 'phones', 'food', 'beauty', 'other']
export const MAX_OPTS = 12          // a WhatsApp poll takes no more
const money = (n) => 'Rs. ' + Number(n || 0).toLocaleString('en-US')
export { money }

// ---------------- the words of the bot ----------------
// si = Sinhala letters, sl = Sinhala in English letters, en = English
const T = {
  hello: { si: 'ආයුබෝවන්! {s} වෙත සාදරයෙන් පිළිගන්නවා.', sl: 'Ayubowan! {s} ekata welcome.', en: 'Hello! Welcome to {s}.' },
  what: { si: 'මොකක්ද ඕන?', sl: 'Mokakda one?', en: 'What would you like?' },
  mPhotos: { si: 'Photos බලන්න', sl: 'Photos balanna', en: 'See photos' },
  mOrder: { si: 'Order කරන්න', sl: 'Order karanna', en: 'Order' },
  mMine: { si: 'මගේ order එක', sl: 'Mage order eka', en: 'My order' },
  mPerson: { si: 'කෙනෙක් එක්ක කතා කරන්න', sl: 'Kenek ekka katha karanna', en: 'Talk to a person' },
  back: { si: 'Back', sl: 'Back', en: 'Back' },
  menu: { si: 'Menu', sl: 'Menu', en: 'Menu' },
  more: { si: 'තව බලන්න', sl: 'Thawa balanna', en: 'More' },
  whichPhoto: { si: 'මොකේ photos ද?', sl: 'Moke photos da?', en: 'Photos of which one?' },
  whichItem: { si: 'මොකක්ද ගන්නේ?', sl: 'Mokakda ganne?', en: 'Which one would you like?' },
  take: { si: '{p} ගන්නද?', sl: '{p} gannada?', en: 'Would you like to order {p}?' },
  other: { si: 'වෙන ඒවා', sl: 'Wena ewa', en: 'Other items' },
  pick: { si: '{o} එක තෝරන්න', sl: '{o} eka thoranna', en: 'Choose the {o}' },
  many: { si: 'කීයක් ඕනද?', sl: 'Keeyak oneda?', en: 'How many?' },
  gone: { si: '{p} දැනට ඉවරයි.', sl: '{p} danata iwarai.', en: '{p} is sold out right now.' },
  goneOpt: { si: '{v} ඉවරයි. තියෙන ඒවා මෙන්න.', sl: '{v} iwarai. Thiyena ewa menna.', en: '{v} is sold out. These are left.' },
  few: { si: 'තියෙන්නේ {n}ක් විතරයි.', sl: 'Thiyenne {n}k witharai.', en: 'Only {n} left.' },
  none: { si: 'තාම බඩු දාලා නෑ. ටිකකින් බලන්න.', sl: 'Thama badu dala na. Tikakin balanna.', en: 'Nothing here yet. Please look again soon.' },
  name: { si: 'ඔයාගේ නම type කරන්න', sl: 'Oyage nama type karanna', en: 'Please type your name' },
  address: { si: 'බඩු එවන්න ඕන address එක type කරන්න', sl: 'Badu ewanna one address eka type karanna', en: 'Please type the delivery address' },
  phone: { si: 'Phone number එක type කරන්න', sl: 'Phone number eka type karanna', en: 'Please type your phone number' },
  badPhone: { si: 'Number එක හරි නෑ වගේ. ආයෙත් type කරන්න.', sl: 'Number eka hari na wage. Ayeth type karanna.', en: 'That number does not look right. Please type it again.' },
  badText: { si: 'ටිකක් දිගට type කරන්න.', sl: 'Tikak digata type karanna.', en: 'Please type a little more.' },
  sure: { si: 'ඔක්කොම හරිද?', sl: 'Okkoma harida?', en: 'Is everything right?' },
  yes: { si: 'Confirm', sl: 'Confirm', en: 'Confirm' },
  change: { si: 'වෙනස් කරන්න', sl: 'Wenas karanna', en: 'Change' },
  cancel: { si: 'Cancel', sl: 'Cancel', en: 'Cancel' },
  cancelled: { si: 'හරි, cancel කළා.', sl: 'Hari, cancel kala.', en: 'OK, it is cancelled.' },
  done: { si: 'Order {n} confirm කළා. ස්තූතියි!', sl: 'Order {n} confirm kala. Thank you!', en: 'Order {n} is confirmed. Thank you!' },
  pay: { si: 'සල්ලි ගෙවන්නේ කොහොමද?', sl: 'Salli gewanne kohomada?', en: 'How would you like to pay?' },
  bank: { si: 'Bank', sl: 'Bank', en: 'Bank transfer' },
  cod: { si: 'බඩු ලැබුණම (COD)', sl: 'Badu labunama (COD)', en: 'Cash on delivery' },
  bankTo: { si: 'මේ account එකට {t} දාලා slip එකේ photo එකක් එවන්න.', sl: 'Me account ekata {t} dala slip eke photo ekak ewanna.', en: 'Please pay {t} to this account and send a photo of the slip.' },
  bankLater: { si: 'Bank details ටිකකින් එවනවා.', sl: 'Bank details tikakin ewanawa.', en: 'We will send the bank details in a moment.' },
  codOk: { si: 'හරි, බඩු ලැබුණම {t} ගෙවන්න.', sl: 'Hari, badu labunama {t} gewanna.', en: 'OK, please pay {t} when it arrives.' },
  slipOk: { si: 'Slip එක ලැබුණා. බලලා කියන්නම්.', sl: 'Slip eka labuna. Balala kiyannam.', en: 'We have your slip. We will check it and tell you.' },
  photoIn: { si: 'Photo එක ලැබුණා. මේක බලලා කෙනෙක් කියයි.', sl: 'Photo eka labuna. Meka balala kenek kiyai.', en: 'We have your photo. Somebody will look at it and answer.' },
  mediaIn: { si: 'මේක ලැබුණා. බලලා කෙනෙක් කියයි.', sl: 'Meka labuna. Balala kenek kiyai.', en: 'We have it. Somebody will look at it and answer.' },
  noOrder: { si: 'ඔයාගේ order එකක් තාම නෑ.', sl: 'Oyage order ekak thama na.', en: 'You have no order yet.' },
  mine: { si: 'Order {n}: {i}\n{s}', sl: 'Order {n}: {i}\n{s}', en: 'Order {n}: {i}\n{s}' },
  person: { si: 'හරි, පොඩ්ඩක් ඉන්න. කෙනෙක් ඉක්මනට කතා කරයි.', sl: 'Hari, poddak inna. Kenek ikmanata katha karai.', en: 'OK, one moment. Somebody will answer you soon.' },
  notSure: { si: 'හරියට තේරුණේ නෑ. මේකෙන් එකක් තෝරන්න.', sl: 'Hariyata therune na. Meken ekak thoranna.', en: 'I did not get that. Please choose one of these.' },
  thanks: { si: 'ඔයාටත් ස්තූතියි!', sl: 'Oyatath thank you!', en: 'Thank you too!' },
  bot: { si: 'ඔව්, මම {s} එකේ auto assistant. කෙනෙක් එක්ක කතා කරන්නත් පුළුවන්.', sl: 'Ow, mama {s} eke auto assistant. Kenek ekka katha karannath puluwan.', en: 'Yes, I am the automatic assistant of {s}. You can also talk to a person.' },
  priceIs: { si: '{p}: {t}', sl: '{p}: {t}', en: '{p}: {t}' },
  delIs: { si: 'Delivery {t}.', sl: 'Delivery {t}.', en: 'Delivery is {t}.' },
  delFree: { si: 'Delivery free.', sl: 'Delivery free.', en: 'Delivery is free.' },
  payHow: { si: 'ගෙවන්න පුළුවන්: {w}.', sl: 'Gewanna puluwan: {w}.', en: 'You can pay by: {w}.' },
  code: { si: 'Code එක හරි. {n}% අඩුයි.', sl: 'Code eka hari. {n}% aduyi.', en: 'The code works: {n}% off.' },
  codeDel: { si: 'Code එක හරි. Delivery free.', sl: 'Code eka hari. Delivery free.', en: 'The code works: free delivery.' },
  st_new: { si: 'Order එක ලැබිලා තියෙනවා.', sl: 'Order eka labila thiyenawa.', en: 'We have your order.' },
  st_packed: { si: 'Pack කරලා තියෙනවා.', sl: 'Pack karala thiyenawa.', en: 'It is packed.' },
  st_sent: { si: 'යවලා තියෙන්නේ.', sl: 'Yawala thiyenne.', en: 'It is on the way.' },
  st_delivered: { si: 'ලැබිලා තියෙන්නේ.', sl: 'Labila thiyenne.', en: 'It was delivered.' },
  st_cancelled: { si: 'Cancel කරලා තියෙන්නේ.', sl: 'Cancel karala thiyenne.', en: 'It was cancelled.' },
  track: { si: 'Tracking: {t}', sl: 'Tracking: {t}', en: 'Tracking: {t}' },
  paidOk: { si: 'ගෙවීම හරි. Order {n} ලෑස්ති කරනවා. ස්තූතියි!', sl: 'Payment eka hari. Order {n} lasthi karanawa. Thank you!', en: 'Your payment is in. We are getting order {n} ready. Thank you!' },
  paidNo: { si: 'Slip එක හරි නෑ. හරි slip එක ආයෙත් එවන්න.', sl: 'Slip eka hari na. Hari slip eka ayeth ewanna.', en: 'That slip did not work. Please send the right one again.' },
  remind: { si: 'Order {n} එකේ {t} ගෙවලා slip එක එවන්න පුළුවන්ද?', sl: 'Order {n} eke {t} gewala slip eka ewanna puluwanda?', en: 'Could you pay {t} for order {n} and send the slip?' },
  full: { si: 'දැන් orders ගන්නේ නෑ. කෙනෙක් ඉක්මනට කතා කරයි.', sl: 'Dan orders ganne na. Kenek ikmanata katha karai.', en: 'We cannot take orders right now. Somebody will answer you soon.' },
}
export function say(lang, key, v = {}) { return (T[key][lang] || T[key].en).replace(/\{(\w)\}/g, (_, k) => v[k] ?? '') }

// ---------------- reading ----------------
/** Small letters, no signs, "heyyy" = "hey". */
export const plain = (s) => String(s || '').normalize('NFC').toLowerCase().replace(/[\u200b\u200d\u200c\ufe0f]/g, '')
  .replace(/[^\p{L}\p{M}\p{N}\s%+]/gu, ' ').replace(/([a-z])\1{2,}/g, '$1').replace(/\s+/g, ' ').trim()
/** One spelling for sounds people write in two ways: thiyenawada / tiyenavada. */
const sound = (w) => w.replace(/th/g, 't').replace(/dh/g, 'd').replace(/v/g, 'w').replace(/sh/g, 's').replace(/ph/g, 'p').replace(/ck/g, 'k').replace(/ee/g, 'i').replace(/oo/g, 'u').replace(/([a-z])\1/g, '$1')
const words = (t) => plain(t).split(' ').filter(Boolean)
function far(a, b) {   // is it one slip of the finger away?
  if (a === b) return 0
  if (Math.abs(a.length - b.length) > 1) return 2
  let i = 0; while (i < a.length && a[i] === b[i]) i++
  let j = 0; while (j < a.length - i && j < b.length - i && a[a.length - 1 - j] === b[b.length - 1 - j]) j++
  if (Math.max(a.length, b.length) - i - j <= 1) return 1
  return a.length === b.length && a.length - i - j === 2 && a[i] === b[i + 1] && a[i + 1] === b[i] ? 1 : 2   // two letters changed places
}
const like = (a, b) => { const x = sound(a), y = sound(b); return x === y || (/^[a-z]/.test(x) && Math.min(x.length, y.length) >= 4 && Math.max(x.length, y.length) >= 5 && far(x, y) <= 1) }

const W = {
  hello: 'hi hello hey helo hii hy ayubowan ආයුබෝවන් හායි හලෝ හෙලෝ හායී kohomada කොහොමද morning machan මචං',
  photos: 'photo photos pic pics picture pictures image images poto pota pinthura පින්තූර ෆොටෝ ෆොටෝස් catalog catalogue',
  order: 'order buy oder odar ganna gannawa ganna one onee ona oni ඕන ඕනෑ ඕනි ගන්න ගන්නවා ඕඩර් ඔඩර් මිලදී',
  price: 'price prices keeyada kiyada keyada kiyda mila gana gaana rate cost කීයද මිල ගාණ ගණන kiyakda කීයක්ද much',
  have: 'thiyenawada thiyenawd thiyeda tiyeda thiyenawa thiyenawad available stock have තියෙනවද තියෙනවාද තියෙද තියනවද තියේද',
  track: 'track tracking status awe awada aawada awilla ewwada yauwada yawwada where kohed koheda කොහෙද ආවේ ආවද යැව්වද එව්වද',
  person: 'person human agent owner admin manager kenek kenekta manussayek call kathakaranna කෙනෙක් මනුස්සයෙක් කතාකරන්න',
  delivery: 'delivery deliver courier post delivary ඩිලිවරි ගෙනත් කුරියර්',
  payment: 'payment pay bank account cod gewanne gewanna ගෙවන්නේ ගෙවන්න බැංකු',
  thanks: 'thanks thank thanx thx tnx thankyou isthuthi sthuthi ස්තූතියි ස්තුතියි තෑන්ක්ස් තැන්ක්ස්',
  yes: 'yes yeah yep ok okay okey ow owu ov hari harি confirm ඔව් හරි ඔකේ ඕකේ sure',
  no: 'no nope na naa nah nehe epa එපා නෑ නැහැ',
  cancel: 'cancel cancell epa එපා කැන්සල්',
  menu: 'menu manu start main මෙනු',
  back: 'back passata aapassata ආපස්සට',
  botq: 'bot robot රොබෝ බොට්',
  change: 'change wenas wenaskaranna වෙනස්',
}
const SETS = Object.fromEntries(Object.entries(W).map(([k, v]) => [k, v.split(' ')]))
const hit = (ws, key) => ws.some((w) => SETS[key].some((x) => like(w, x)))

// words that only Sinhala people write in English letters
const SINGLISH = new Set('mata mage oya oyage eka ekak ekk ake one ona onee ganna gannawa thiyenawada thiyeda thiyenawa tiyeda keeyada kiyada kohomada mokakda monawada denna dennako ewanna ewannako balanna badu mila hari ow owu nehe naa na puluwanda puluwan karanna krnna kiyanna aiye akke malli machan mchn bro kota dan danna kawada kohed koheda wena pata paata epa ayubowan isthuthi salli gewanna lamai ganu pirimi widihata wage witharai da'.split(' '))
const ENGLISH = new Set('the is are do you have want need please what how much can i a for my this that price available send show order hello buy which would like when where with and to of your it in on'.split(' '))
export function langOf(text) {
  if (/[\u0d80-\u0dff]/.test(text)) return 'si'
  const ws = words(text)
  const s = ws.filter((w) => SINGLISH.has(w)).length, e = ws.filter((w) => ENGLISH.has(w)).length
  if (s > e || (s && s === e)) return 'sl'
  if (e) return 'en'
  return ''            // "hi", "ok": nothing to go by
}

const NUM = { eka: 1, ekak: 1, ekk: 1, one: 0, එකක්: 1, දෙකක්: 2, dekak: 2, dekk: 2, two: 2, තුනක්: 3, thunak: 3, three: 3, හතරක්: 4, hatharak: 4, four: 4, පහක්: 5, pahak: 5, five: 5, හයක්: 6, hayak: 6, දහයක්: 10, dahayak: 10 }
function howMany(ws) {
  for (const w of ws) { const m = /^x?(\d{1,3})(k|ක්|ak|x|pcs|pieces)?$/.exec(w); if (m && +m[1] > 0) return +m[1]; if (NUM[w]) return NUM[w] }
  return 0
}

// ---------------- the products ----------------
export const live = (shop) => shop.products.filter((p) => !p.off)
/** The options with their values; no options = one single kind. */
const keyOf = (vals) => vals.join('\u001f')
export { keyOf }
/** How many are left of one kind; null = not counted. */
export function left(p, vals) {
  const s = p.stock || {}, k = keyOf(vals)
  return Object.hasOwn(s, k) ? s[k] : p.opts.length ? 0 : null
}
/** Every kind that still fits what was chosen, with at least one left. */
function rest(p, chosen) {
  const all = p.opts.reduce((l, o) => l.flatMap((x) => o.values.map((v) => [...x, v])), [[]])
  return all.filter((v) => v.every((x, i) => chosen[p.opts[i]?.name] === undefined || chosen[p.opts[i].name] === x) && left(p, v) !== 0)
}
export const inStock = (p) => (p.opts.length ? rest(p, {}).length > 0 : left(p, []) !== 0)
export function priceOf(p, vals) { return p.prices?.[keyOf(vals)] ?? p.price }

const STOP = new Set('eka ekak ekk one ona the a an of for and with set new black white'.split(' '))
/** Which product is meant: its name, its other names, one main word of the name. Best match only, and never by a guess between two. */
function findProduct(shop, text) {
  const t = plain(text), ws = words(text)
  let best = null, score = 0, tie = false
  for (const p of live(shop)) {
    let s = 0
    for (const n of [p.name, ...(p.also || [])]) {
      const nw = words(n), joined = nw.join('')
      if (!nw.length) continue
      if ((' ' + t + ' ').includes(' ' + nw.join(' ') + ' ')) s = Math.max(s, 100 + nw.join('').length)
      if (joined.length > 3 && ws.some((w) => w === joined || w === joined + 's')) s = Math.max(s, 95 + joined.length)
      let k = 0
      for (const w of nw) if (w.length > 2 && !STOP.has(w) && ws.some((x) => like(x, w) || like(x, w + 's') || like(x + 's', w))) k += 10 + w.length
      s = Math.max(s, k)
    }
    if (s > score) { best = p; score = s; tie = false } else if (s && s === score) tie = true
  }
  return { p: tie ? null : best, tie }
}
const HUES = { kalu: 'black', කළු: 'black', කලු: 'black', sudu: 'white', සුදු: 'white', rathu: 'red', රතු: 'red', nil: 'blue', නිල්: 'blue', kola: 'green', කොළ: 'green', kaha: 'yellow', කහ: 'yellow', rosa: 'pink', රෝස: 'pink', alu: 'grey', අළු: 'grey', dumburu: 'brown', දුඹුරු: 'brown', ලොකු: 'large', loku: 'large', podi: 'small', පොඩි: 'small', medium: 'm', large: 'l', small: 's' }
/** The options that were named in the message. */
function findValues(p, text) {
  const ws = words(text), t = ' ' + plain(text) + ' ', out = {}
  for (const o of p.opts) {
    for (const v of [...o.values].sort((a, b) => b.length - a.length)) {
      const pv = plain(v)
      if (!pv) continue
      if (t.includes(' ' + pv + ' ') || ws.some((w) => HUES[w] === pv || (HUES[w] && HUES[HUES[w]] === pv)) || (pv.length > 4 && ws.some((w) => like(w, pv))) || t.replace(/ /g, '').includes(pv.replace(/ /g, '')) && /\d/.test(pv) && pv.length > 2) { out[o.name] = v; break }
    }
  }
  return out
}

// ---------------- talking ----------------
const NAME = /^[\p{L}\p{M}][\p{L}\p{M}\p{N} .'-]{1,59}$/u
export function phoneOf(text) {
  let n = String(text).replace(/[^\d+]/g, '')
  if (/^\+?94\d{9}$/.test(n)) n = '0' + n.replace(/^\+?94/, '')
  return /^0\d{9}$/.test(n) || /^\+\d{9,14}$/.test(n) ? n : ''
}

export function think(shop, c, input, { mine = null, canOrder = true, now = Date.now() } = {}) {
  const out = []
  const res = { out }
  c.d ||= {}
  // yesterday's half order is not picked up in the middle
  if (c.at && now - c.at > 12 * 3600_000) { c.d = {}; c.opts = null }
  c.at = now
  const typed = String(input.text || '').slice(0, 1000)
  if (typed && shop.lang === 'auto') { const l = langOf(typed); if (l && !(l !== 'si' && ['name', 'address', 'phone'].includes(c.d.step))) c.lang = l }
  const L = shop.lang !== 'auto' ? shop.lang : (c.lang || 'si')
  const s = (k, v) => say(L, k, v)
  const tell = (k, v) => out.push({ text: s(k, v) })
  const ask = (q, opts, step) => { c.d.step = step; c.opts = opts; out.push({ ask: { q, opts } }) }
  const nav = (back) => [...(back ? [{ k: 'back', t: s('back') }] : []), { k: 'menu', t: s('menu') }]

  const hello = () => (shop.hello ? shop.hello.replace(/\{shop\}/g, shop.name) : s('hello', { s: shop.name }))
  function menu(greet = false, lead = '') {
    c.d = {}
    ask((lead ? lead + '\n\n' : greet ? hello() + '\n\n' : '') + s('what'), [
      ...(live(shop).length ? [{ k: 'photos', t: s('mPhotos') }, { k: 'order', t: s('mOrder') }] : []),
      ...(mine ? [{ k: 'mine', t: s('mMine') }] : []), { k: 'person', t: s('mPerson') },
    ].concat(live(shop).length || mine ? [] : [{ k: 'menu', t: s('menu') }]), 'menu')   // a poll needs two choices
  }
  /** Products as choices, a page at a time. */
  function list(step, page = 0) {
    const all = live(shop), per = MAX_OPTS - 2
    if (!all.length) { tell('none'); res.person = !c.lonely; c.lonely = true; return }
    const part = all.length <= MAX_OPTS - 1 ? all : all.slice(page * per, page * per + per)
    const used = new Set()
    const name = (p) => { let t = p.name; for (let i = 2; used.has(t); i++) t = `${p.name} (${i})`; used.add(t); return t }
    c.d.page = page
    ask(s(step === 'photos' ? 'whichPhoto' : 'whichItem'), [...part.map((p) => ({ k: 'p:' + p.id, t: name(p) })), ...(all.length > (page + 1) * per && part !== all ? [{ k: 'more', t: s('more') }] : []), { k: 'menu', t: s('menu') }], step)
  }
  const prod = () => shop.products.find((p) => p.id === c.d.pid && !p.off)
  function view(p, withPrice = false) {
    c.d = { pid: p.id }
    if (p.photos?.length) out.push({ photos: p.id }); else if (withPrice || !p.photos?.length) tell('priceIs', { p: p.name, t: money(p.price) })
    if (!inStock(p)) { tell('gone', { p: p.name }); return list('photos') }
    ask(s('take', { p: p.name }), [{ k: 'order', t: s('mOrder') }, { k: 'photos', t: s('other') }, { k: 'menu', t: s('menu') }], 'view')
  }
  /** The next thing that is not known yet. */
  function go() {
    if (!canOrder) { c.d = {}; c.opts = null; tell('full'); res.person = true; return }
    const p = prod()
    if (!p) return list('item')
    if (!inStock(p)) { tell('gone', { p: p.name }); return list('item') }
    c.d.v ||= {}
    for (const o of p.opts) {
      const can = [...new Set(rest(p, Object.fromEntries(Object.entries(c.d.v).filter(([k]) => k !== o.name && p.opts.findIndex((x) => x.name === k) < p.opts.indexOf(o)))).map((x) => x[p.opts.indexOf(o)]))]
      const now_ = c.d.v[o.name]
      if (now_ !== undefined && can.includes(now_)) continue
      if (now_ !== undefined) { delete c.d.v[o.name]; tell('goneOpt', { v: now_ }) }
      if (can.length === 1 && o.values.length === 1) { c.d.v[o.name] = can[0]; continue }
      c.d.opt = o.name
      return ask(s('pick', { o: o.name }), [...can.slice(0, MAX_OPTS - 2).map((v) => ({ k: 'v:' + v, t: v })), ...nav(true)], 'opt')
    }
    const vals = p.opts.map((o) => c.d.v[o.name]), n = left(p, vals)
    if (c.d.qty && n !== null && c.d.qty > n) { tell('few', { n }); delete c.d.qty }
    if (!c.d.qty) return ask(s('many'), [...[1, 2, 3, 4, 5].filter((x) => n === null || x <= n).map((x) => ({ k: 'q:' + x, t: String(x) })), ...nav(true)], 'qty')
    if (!c.buy?.name || !c.d.keep) { if (!c.d.name) { c.opts = null; c.d.step = 'name'; return tell('name') } }
    if (!c.d.address) { c.opts = null; c.d.step = 'address'; return tell('address') }
    if (!c.d.phone) { c.opts = null; c.d.step = 'phone'; return tell('phone') }
    const each = priceOf(p, vals), sum = each * c.d.qty, code = shop.offers.find((o) => o.code === c.d.code && o.on !== false)
    const off = code?.percent ? Math.round(sum * code.percent / 100) : 0, del = code?.freeDel ? 0 : shop.delivery || 0
    c.d.draft = { pid: p.id, item: p.name, v: p.opts.map((o) => [o.name, c.d.v[o.name]]), qty: c.d.qty, each, off, code: code?.code || '', delivery: del, total: sum - off + del, name: c.d.name, address: c.d.address, phone: c.d.phone }
    out.push({ slip: { ...c.d.draft } })
    ask(s('sure'), [{ k: 'yes', t: s('yes') }, { k: 'change', t: s('change') }, { k: 'cancel', t: s('cancel') }], 'sure')
  }
  function person(say_ = true) { c.d = {}; c.opts = null; c.miss = 0; if (say_) tell('person'); res.person = true }
  function mineIs() {
    if (!mine) { tell('noOrder'); return menu() }
    out.push({ text: s('mine', { n: mine.no, i: mine.item, s: s('st_' + mine.state) }) + (mine.track ? '\n' + s('track', { t: mine.track }) : '') })
    ask(s('what'), [{ k: 'menu', t: s('menu') }, { k: 'person', t: s('mPerson') }], 'end')
  }
  function pay() {
    const ways = [...(shop.bank ? [{ k: 'bank', t: s('bank') }] : []), ...(shop.cod ? [{ k: 'cod', t: s('cod') }] : [])]
    if (ways.length > 1) return ask(s('pay'), ways, 'pay')
    paid(ways[0]?.k || 'later')
  }
  function paid(k) {
    const o = c.d.order || mine
    res.pay = { no: o?.no, how: k === 'cod' ? 'cod' : 'bank' }
    const t = money(o?.total)
    out.push({ text: k === 'cod' ? s('codOk', { t }) : k === 'bank' ? s('bankTo', { t }) + '\n\n' + shop.bank : s('bankLater') })
    c.d = {}; c.opts = null
    if (k === 'later') res.person = true
  }
  function back() {
    const p = prod()
    if (!p) return menu()
    if (c.d.step === 'qty') { const l = p.opts.at(-1); delete c.d.qty; if (l) { delete c.d.v[l.name]; return go() } delete c.d.pid; return list('item') }
    if (c.d.step === 'opt') { const i = p.opts.findIndex((o) => o.name === c.d.opt); if (i > 0) { delete c.d.v[p.opts[i - 1].name]; return go() } c.d = {}; return list('item') }
    if (['name', 'address', 'phone'].includes(c.d.step)) { delete c.d.qty; return go() }
    return menu()
  }

  function tap(k) {
    c.miss = 0
    if (k === 'menu') return menu()
    if (k === 'back') return back()
    if (k === 'person') return person()
    if (k === 'mine') return mineIs()
    if (k === 'photos') return list('photos')
    if (k === 'more') return list(c.d.step === 'photos' ? 'photos' : 'item', (c.d.page || 0) + 1)
    if (k === 'order') { if (c.d.step === 'view' && prod()) return go(); c.d = {}; return canOrder ? list('item') : go() }
    if (k.startsWith('p:')) {
      const p = shop.products.find((x) => x.id === k.slice(2) && !x.off)
      if (!p) return list('item')
      if (c.d.step === 'photos') return view(p)
      c.d = { pid: p.id }
      return go()
    }
    if (k.startsWith('v:')) { if (!prod()) return menu(); (c.d.v ||= {})[c.d.opt] = k.slice(2); return go() }
    if (k.startsWith('q:')) { c.d.qty = +k.slice(2); return go() }
    if (k === 'change') { c.d = { pid: undefined, code: c.d.code }; return list('item') }
    if (k === 'cancel') { tell('cancelled'); return menu() }
    if (k === 'yes') {
      const d = c.d.draft, p = d && shop.products.find((x) => x.id === d.pid && !x.off)
      if (!d || !p) return menu()
      const n = left(p, d.v.map((x) => x[1]))
      if (n !== null && n < d.qty) { delete c.d.qty; return go() }   // somebody else was faster
      if (!canOrder) return go()
      c.buy = { name: d.name, address: d.address, phone: d.phone }
      res.order = { ...d }
      return res
    }
    if (k === 'bank' || k === 'cod') return paid(k)
    menu()
  }
  /** seller.js wrote the order down: the bot goes on from there. */
  res.ordered = (o) => { c.d = { order: { no: o.no, total: o.total } }; out.push({ done: o, text: s('done', { n: o.no }) }); pay() }

  if (input.tap) { tap(input.tap); return res }
  if (input.photo) {
    if (mine && mine.pay !== 'cod' && ['wait', 'no'].includes(mine.paid)) { res.slip = mine.no; tell('slipOk'); return res }
    tell(input.other ? 'mediaIn' : 'photoIn'); res.person = true
    return res
  }
  const t = plain(typed), ws = words(typed), short = ws.length <= 3
  if (!t) return menu(true), res
  // the same as a tap: the words of a choice, or its place in the list
  const asked = c.opts || []
  const same = asked.find((o) => plain(o.t) === t) || (/^\d{1,2}$/.test(t) && c.d.step !== 'qty' ? asked[+t - 1] : null)
  if (same) { tap(same.k); return res }
  const typing = ['name', 'address', 'phone'].includes(c.d.step)   // a person may be called Manu
  if (typing ? t === 'menu' || t === 'මෙනු' : short && hit(ws, 'menu')) return menu(), res
  if (typing ? t === 'back' : ws.length === 1 && hit(ws, 'back')) return back(), res
  if (typing && (t === 'change' || t === 'වෙනස් කරන්න' || t === 'wenas karanna')) { tap('change'); return res }
  const code = shop.offers.find((o) => o.on !== false && ws.includes(o.code.toLowerCase()))
  if (code && c.d.step !== 'name' && c.d.step !== 'address') {
    out.push({ text: code.percent ? s('code', { n: code.percent }) : s('codeDel') })
    c.d.code = code.code
    if (!prod()) { const keep = code.code; list('item'); c.d.code = keep } else go()
    return res
  }
  // things that are typed
  if (['name', 'address', 'phone'].includes(c.d.step)) {
    if (t === 'cancel' || t === 'epa' || t === 'එපා') { tell('cancelled'); menu(); return res }
    const line = typed.replace(/[\u0000-\u0009\u000b-\u001f]/g, ' ').trim()
    if (c.d.step === 'name') {
      // name, address and number sent together, one under the other
      const rows = line.split('\n').map((x) => x.trim()).filter(Boolean), ph = rows.map(phoneOf).findIndex(Boolean)
      if (rows.length >= 3 && ph > 0 && NAME.test(rows[0])) { c.d.name = rows[0]; c.d.phone = phoneOf(rows[ph]); c.d.address = rows.filter((_, i) => i && i !== ph).join(', ').slice(0, 300); go(); return res }
      if (!NAME.test(rows[0] || '')) { tell('badText'); return res }
      c.d.name = rows[0].slice(0, 60)
      if (rows.length > 1) c.d.address = rows.slice(1).join(', ').slice(0, 300)
    } else if (c.d.step === 'address') {
      if (line.length < 6) { tell('badText'); return res }
      c.d.address = line.replace(/\n+/g, ', ').slice(0, 300)
    } else {
      const n = phoneOf(line)
      if (!n) { tell('badPhone'); return res }
      c.d.phone = n
    }
    go()
    return res
  }
  if (c.d.step === 'sure') {
    if (short && hit(ws, 'yes')) { tap('yes'); return res }
    if (short && hit(ws, 'cancel')) { tap('cancel'); return res }
    const p = prod(), v = p ? findValues(p, typed) : {}
    if (Object.keys(v).length) { c.d.v = { ...c.d.v, ...v }; go(); return res }
    if (hit(ws, 'change') || (short && hit(ws, 'no'))) { tap('change'); return res }
  }
  if (c.d.step === 'pay') {
    if (hit(ws, 'payment') || hit(ws, 'delivery')) { const k = /cod|cash|delivery/.test(t) ? 'cod' : 'bank'; if (asked.some((o) => o.k === k)) { tap(k); return res } }
  }
  if (c.d.step === 'view' && short && hit(ws, 'yes')) { tap('order'); return res }
  if (c.d.step === 'qty') { const n = howMany(ws); if (n && short) { c.d.qty = n; go(); return res } }
  if (c.d.step === 'opt') { const p = prod(), v = p ? findValues(p, typed) : {}; if (Object.keys(v).length) { c.d.v = { ...c.d.v, ...v }; const n = howMany(ws.filter((w) => !Object.values(v).map(plain).includes(w))); if (n && n < 100 && (n > 1 || /\d/.test(t)) && !Object.values(v).some((x) => /\d/.test(x))) c.d.qty = n; go(); return res } }
  if (hit(ws, 'botq') && ws.length <= 8) { c.miss = 0; tell('bot', { s: shop.name }); menu(); return res }
  // what is it about?
  const { p, tie } = findProduct(shop, typed)
  const wantsPhotos = hit(ws, 'photos')
  if (p) {
    c.miss = 0
    const v = findValues(p, typed)
    if (wantsPhotos) return view(p), res
    if (Object.keys(v).length || (hit(ws, 'order') && !hit(ws, 'price'))) {
      const n = howMany(ws.filter((w) => !Object.values(v).map(plain).includes(w) && !words(p.name).includes(w)))
      c.d = { pid: p.id, v, code: c.d.code, ...(n > 1 && n < 100 ? { qty: n } : {}) }
      go()
      return res
    }
    return view(p, true), res
  }
  if (tie) { c.miss = 0; return list(wantsPhotos ? 'photos' : 'item'), res }
  if (wantsPhotos) { c.miss = 0; return list('photos'), res }
  if (mine && hit(ws, 'track') && !hit(ws, 'price')) { c.miss = 0; return mineIs(), res }
  if (hit(ws, 'person')) return person(), res
  if (hit(ws, 'delivery')) { c.miss = 0; tell(shop.delivery ? 'delIs' : 'delFree', { t: money(shop.delivery) }); menu(); return res }
  if (hit(ws, 'payment') && !hit(ws, 'order')) { c.miss = 0; const w = [...(shop.bank ? [s('bank')] : []), ...(shop.cod ? [s('cod')] : [])]; if (w.length) { tell('payHow', { w: w.join(', ') }); menu() } else person(); return res }
  if (hit(ws, 'thanks')) { c.miss = 0; tell('thanks'); return res }
  if (hit(ws, 'price') || hit(ws, 'have') || hit(ws, 'order')) {
    // a thing was named that this shop does not have under that name: show what there is
    c.miss = 0
    return list(hit(ws, 'order') ? 'item' : 'photos'), res
  }
  if (hit(ws, 'hello') && ws.length <= 6) { c.miss = 0; return menu(true), res }
  if (short && (hit(ws, 'yes') || hit(ws, 'no')) && !asked.length) { c.miss = 0; return res }   // "ok" at the end of a talk needs no answer
  c.miss = (c.miss || 0) + 1
  if (c.miss >= 2) return person(), res
  if (asked.length && c.d.step && c.d.step !== 'menu') { const { step } = c.d; out.push({ ask: { q: s('notSure'), opts: asked } }); c.d.step = step; return res }
  menu(!c.met, s('notSure'))
  return res
}
