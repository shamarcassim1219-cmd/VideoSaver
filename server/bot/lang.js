// ---------------- Multi-language support ----------------
// Supported languages: English, Sinhala, Singlish (Sinhala in Latin letters),
// Tamil, Tanglish (Tamil in Latin letters).
// This file holds the language list, the first-connect picker text, and the
// translated menu. Other replies are still being migrated to this system
// one at a time; anything not yet in STRINGS stays in its original language.

const LANGS = ['en', 'si', 'singlish', 'ta', 'tanglish']

const LABELS = {
  en: 'English',
  si: 'සිංහල (Sinhala)',
  singlish: 'Singlish',
  ta: 'தமிழ் (Tamil)',
  tanglish: 'Tanglish'
}

// Shown once, the very first time the bot connects (before we know the owner's
// language), so it has to be readable in all 5 at once.
function pickerText(botName) {
  return `*${botName}*

Choose your language / භාෂාව තෝරන්න / Language eka thoranna / மொழியைத் தேர்வு செய்யவும் / Language-a select pannunga

Reply with a number:
1. English
2. සිංහල (Sinhala)
3. Singlish
4. தமிழ் (Tamil)
5. Tanglish

Type the number (1-5) and send.
You can change this anytime with .language`
}

// Parses an owner reply to the picker (or to the .language command) into a
// language code, or returns null if it doesn't match anything.
function detectChoice(textRaw) {
  const text = String(textRaw || '').trim().toLowerCase()
  if (!text) return null
  const byNumber = { '1': 'en', '2': 'si', '3': 'singlish', '4': 'ta', '5': 'tanglish' }
  if (byNumber[text]) return byNumber[text]
  if (/^(en|eng|english)$/.test(text)) return 'en'
  if (/^(si|sin|sinhala|සිංහල)$/.test(text)) return 'si'
  if (/^(singlish)$/.test(text)) return 'singlish'
  if (/^(ta|tam|tamil|தமிழ்)$/.test(text)) return 'ta'
  if (/^(tanglish|tamlish)$/.test(text)) return 'tanglish'
  return null
}

function confirmText(lang) {
  const t = {
    en: 'Language set to English. Change it anytime with .language',
    si: 'භාෂාව සිංහල ලෙස සකසා ඇත. .language ලෙස ඕනෑම වෙලාවක මාරු කරගත හැක',
    singlish: 'Language eka Singlish widihata set una. .language ekenma ennath welawak change karanna puluwan',
    ta: 'மொழி தமிழ் ஆக அமைக்கப்பட்டது. .language மூலம் எப்போது வேண்டுமானாலும் மாற்றலாம்',
    tanglish: 'Language-a Tanglish-a set pannitom. .language vachu eppovum maathalam'
  }
  return t[lang] || t.en
}

// Builds the full .menu / .help reply in the chosen language. `p` is the
// command prefix, `name`/`uptime` are interpolated like the old hardcoded menu.
function menuText(lang, botName, p, uptimeStr) {
  const BODY = {
    en: `
Type a command starting with '${p}'.
Example: ${p}song adariye

DOWNLOAD
${p}song <name> - download a song (audio)
${p}video <name> - download a video
${p}yts <name> - search YouTube
${p}dl <link> - TikTok (video / photos), Instagram, Facebook download

STATUS
Reply "save" to a friend's status to save it
${p}poststatus - post a photo/video to your status (reply to it)
${p}poststatus 21:30 - post your status at a set time

STICKER & PHOTO
${p}sticker - turn a photo/video into a sticker (reply)
${p}toimg - turn a sticker into a photo
${p}removebg - remove the background
${p}enhance - sharpen a photo
${p}blur / ${p}grey / ${p}invert - effects
${p}getpp @user - get someone's profile photo

VOICE & TEXT
${p}tts <text> - turn typed text into speech (Sinhala by default)
${p}ttslang si - choose the speaking language
${p}tr <lang> <text> - translate (example: ${p}tr en ආයුබෝවන්)
${p}lyrics <song> - get a song's lyrics

HELPERS
${p}busy on / off - send an auto-reply while you're busy
${p}busy daily 22:00 06:00 - auto-busy overnight
${p}autoreply <number> <text> - set an auto-reply for someone
${p}remind 30m <text> - set yourself a reminder
${p}weather <city> - check the weather
${p}qr <text> - make a QR code
${p}calc <sum> - calculate (example: ${p}calc 50*4)

FUN
${p}ttt @user - tic-tac-toe
${p}quiz - a quiz question
${p}truth / ${p}dare

OWNER ONLY
${p}mode public/private - everyone, or just you
${p}settings - every setting
${p}antidelete on/off - see deleted messages
${p}autoread, ${p}autotyping ... (see ${p}settings)
${p}block / ${p}unblock @user

GROUP ADMIN
${p}tagall [msg] - tag everyone
${p}antilink on/off - block links
${p}welcome on/off - welcome new members
${p}kick / ${p}promote / ${p}demote @user
${p}mute / ${p}unmute - the group
${p}warn @user - give a warning
(every group command: ${p}menu group, or ${p}settings)

MORE
${p}alive  ${p}ping  ${p}owner  ${p}founder
${p}language - change this menu's language

Need help? Message the founder: ${p}founder`,

    singlish: `
Command ekak use karanna '${p}' eka ekka type karanna.
Udaharana: ${p}song adariye

DOWNLOAD
${p}song <name> - song eka (audio) download
${p}video <name> - video eka download
${p}yts <name> - YouTube eka search
${p}dl <link> - TikTok (video / photo), Instagram, Facebook download

STATUS
Friend kenekge status ekakata reply karala "save" - eka save karanna
${p}poststatus - obe status ekata photo/video damanna (reply karala)
${p}poststatus 21:30 - thora welawata status eka damanna

STICKER & PHOTO
${p}sticker - photo/video eka sticker ekak karanna (reply)
${p}toimg - sticker eka photo ekak karanna (reply)
${p}removebg - background eka ain karanna
${p}enhance - photo eka clear karanna
${p}blur / ${p}grey / ${p}invert - effects
${p}getpp @user - kenekge profile photo eka

VOICE & TEXT
${p}tts <text> - type karana eka kathawata harawanna (Sinhala auto)
${p}ttslang si - kathaa karana language eka thoranna
${p}tr <lang> <text> - translate (udaharana: ${p}tr en ආයුබෝවන්)
${p}lyrics <song> - song ekak gana

HELPERS
${p}busy on / off - busy unama auto reply ekak yawanna
${p}busy daily 22:00 06:00 - raeta auto busy
${p}autoreply <number> <text> - kenekta auto reply ekak
${p}remind 30m <text> - obatama mathak kirimak
${p}weather <city> - kaalaguna
${p}qr <text> - QR code ekak
${p}calc <sum> - ganan (udaharana: ${p}calc 50*4)

FUN
${p}ttt @user - tic-tac-toe
${p}quiz - prashna
${p}truth / ${p}dare

OWNER ONLY
${p}mode public/private - hemotama da, obata vitharak da
${p}settings - hema setting ekakma
${p}antidelete on/off - delete karana msg balanna
${p}autoread, ${p}autotyping ... (${p}settings balanna)
${p}block / ${p}unblock @user

GROUP ADMIN
${p}tagall [msg] - hemotama tag
${p}antilink on/off - link block
${p}welcome on/off - aluth ayata welcome
${p}kick / ${p}promote / ${p}demote @user
${p}mute / ${p}unmute - group eka
${p}warn @user - anaturu angaweema
(hema group command ekakma: ${p}menu group, nethnam ${p}settings)

MORE
${p}alive  ${p}ping  ${p}owner  ${p}founder
${p}language - language eka change karanna

Help ona nam founder ta message karanna: ${p}founder`,

    si: `
විධානයක් භාවිතා කිරීමට '${p}' එකෙන් පටන් ගෙන type කරන්න.
උදාහරණය: ${p}song adariye

බාගත කිරීම
${p}song <නම> - ගීතය (audio) බාගත කරගන්න
${p}video <නම> - වීඩියෝව බාගත කරගන්න
${p}yts <නම> - YouTube සොයන්න
${p}dl <link> - TikTok (video / photo), Instagram, Facebook බාගත කරගන්න

STATUS
යාළුවෙකුගේ status එකකට "save" කියලා reply කරන්න - එය save වේ
${p}poststatus - ඔබේ status එකට photo/video දාන්න (reply කරලා)
${p}poststatus 21:30 - තෝරපු වේලාවකට status එක දාන්න

STICKER & PHOTO
${p}sticker - photo/video එකක් sticker කරන්න (reply කරලා)
${p}toimg - sticker එකක් photo කරන්න
${p}removebg - background එක ඉවත් කරන්න
${p}enhance - photo එක පැහැදිලි කරන්න
${p}blur / ${p}grey / ${p}invert - effects
${p}getpp @user - කෙනෙකුගේ profile photo එක

VOICE & TEXT
${p}tts <text> - type කරන එක කටහඬට හරවන්න (default සිංහල)
${p}ttslang si - කතා කරන language එක තෝරන්න
${p}tr <lang> <text> - translate කරන්න (උදා: ${p}tr en ආයුබෝවන්)
${p}lyrics <song> - ගීතයක වචන

HELPERS
${p}busy on / off - busy වෙලාවක auto reply එකක් යවන්න
${p}busy daily 22:00 06:00 - රෑට auto busy
${p}autoreply <number> <text> - කෙනෙකුට auto reply එකක්
${p}remind 30m <text> - ඔබටම මතක් කිරීමක්
${p}weather <city> - කාලගුණය
${p}qr <text> - QR code එකක්
${p}calc <ගණිතය> - ගණනය (උදා: ${p}calc 50*4)

FUN
${p}ttt @user - tic-tac-toe
${p}quiz - ප්‍රශ්නයක්
${p}truth / ${p}dare

OWNER ONLY
${p}mode public/private - හැමෝටම ද, ඔබට විතරක් ද
${p}settings - හැම setting එකක්ම
${p}antidelete on/off - delete කරන msg බලන්න
${p}autoread, ${p}autotyping ... (${p}settings බලන්න)
${p}block / ${p}unblock @user

GROUP ADMIN
${p}tagall [msg] - හැමෝටම tag
${p}antilink on/off - link block
${p}welcome on/off - අලුත් අයට welcome
${p}kick / ${p}promote / ${p}demote @user
${p}mute / ${p}unmute - group එක
${p}warn @user - අනතුරු අඟවීම
(හැම group command එකක්ම: ${p}menu group, නැත්නම් ${p}settings)

MORE
${p}alive  ${p}ping  ${p}owner  ${p}founder
${p}language - language එක මාරු කරන්න

උදව් ඕන නම් founder ට message කරන්න: ${p}founder`,

    ta: `
ஒரு கட்டளையை பயன்படுத்த '${p}' உடன் தட்டச்சு செய்யவும்.
உதாரணம்: ${p}song adariye

பதிவிறக்கம்
${p}song <பெயர்> - பாடலை (audio) பதிவிறக்கவும்
${p}video <பெயர்> - வீடியோவை பதிவிறக்கவும்
${p}yts <பெயர்> - YouTube-இல் தேடவும்
${p}dl <link> - TikTok (video / photo), Instagram, Facebook பதிவிறக்கவும்

STATUS
நண்பரின் status-க்கு "save" என reply செய்தால் அது சேமிக்கப்படும்
${p}poststatus - உங்கள் status-க்கு photo/video சேர்க்கவும் (reply செய்து)
${p}poststatus 21:30 - குறிப்பிட்ட நேரத்தில் status போடவும்

STICKER & PHOTO
${p}sticker - photo/video-ஐ sticker ஆக மாற்றவும் (reply செய்து)
${p}toimg - sticker-ஐ photo ஆக மாற்றவும்
${p}removebg - பின்னணியை நீக்கவும்
${p}enhance - photo-வை தெளிவாக்கவும்
${p}blur / ${p}grey / ${p}invert - effects
${p}getpp @user - ஒருவரின் profile photo

VOICE & TEXT
${p}tts <text> - தட்டச்சு செய்ததை குரலாக மாற்றவும் (default சிங்களம்)
${p}ttslang si - பேசும் language-ஐ தேர்வு செய்யவும்
${p}tr <lang> <text> - மொழிபெயர்க்கவும் (உதா: ${p}tr en ஆயுபோவன்)
${p}lyrics <song> - பாடல் வரிகள்

HELPERS
${p}busy on / off - busy ஆக இருக்கும்போது auto reply அனுப்பவும்
${p}busy daily 22:00 06:00 - இரவு நேர auto busy
${p}autoreply <number> <text> - ஒருவருக்கு auto reply அமைக்கவும்
${p}remind 30m <text> - உங்களுக்கே ஒரு நினைவூட்டல்
${p}weather <city> - வானிலை
${p}qr <text> - QR code உருவாக்கவும்
${p}calc <கணக்கு> - கணக்கிடவும் (உதா: ${p}calc 50*4)

FUN
${p}ttt @user - tic-tac-toe
${p}quiz - ஒரு கேள்வி
${p}truth / ${p}dare

OWNER ONLY
${p}mode public/private - அனைவருக்கும், அல்லது உங்களுக்கு மட்டும்
${p}settings - எல்லா setting-களும்
${p}antidelete on/off - delete செய்த msg-களை பார்க்கவும்
${p}autoread, ${p}autotyping ... (${p}settings பார்க்கவும்)
${p}block / ${p}unblock @user

GROUP ADMIN
${p}tagall [msg] - அனைவரையும் tag செய்யவும்
${p}antilink on/off - link-களை block செய்யவும்
${p}welcome on/off - புதியவர்களுக்கு welcome
${p}kick / ${p}promote / ${p}demote @user
${p}mute / ${p}unmute - group-ஐ
${p}warn @user - எச்சரிக்கை கொடுக்கவும்
(எல்லா group command-உம்: ${p}menu group, இல்லையெனில் ${p}settings)

MORE
${p}alive  ${p}ping  ${p}owner  ${p}founder
${p}language - language-ஐ மாற்றவும்

உதவி வேண்டுமா? founder-க்கு message அனுப்பவும்: ${p}founder`,

    tanglish: `
Oru command use panna '${p}' kooda type pannunga.
Example: ${p}song adariye

DOWNLOAD
${p}song <peyar> - pattu (audio) download pannunga
${p}video <peyar> - video download pannunga
${p}yts <peyar> - YouTube search pannunga
${p}dl <link> - TikTok (video / photo), Instagram, Facebook download pannunga

STATUS
Oru friend-oda status-ku "save" nu reply pannaa adhu save aagum
${p}poststatus - unga status-ku photo/video podunga (reply pannitu)
${p}poststatus 21:30 - specific time-ku status podunga

STICKER & PHOTO
${p}sticker - photo/video-a sticker-a maathunga (reply pannitu)
${p}toimg - sticker-a photo-a maathunga
${p}removebg - background-a edutheengal
${p}enhance - photo-a clear-a pannunga
${p}blur / ${p}grey / ${p}invert - effects
${p}getpp @user - oruthoda profile photo

VOICE & TEXT
${p}tts <text> - type pannadha voice-a maathunga (default Sinhala)
${p}ttslang si - pesura language select pannunga
${p}tr <lang> <text> - translate pannunga (example: ${p}tr en ஆயுபோவன்)
${p}lyrics <song> - pattu lyrics

HELPERS
${p}busy on / off - busy irukkum pothu auto reply anuppunga
${p}busy daily 22:00 06:00 - raathiri auto busy
${p}autoreply <number> <text> - oruthoda auto reply set pannunga
${p}remind 30m <text> - ungaluku oru reminder
${p}weather <city> - weather paarunga
${p}qr <text> - QR code pannunga
${p}calc <sum> - calculate pannunga (example: ${p}calc 50*4)

FUN
${p}ttt @user - tic-tac-toe
${p}quiz - oru question
${p}truth / ${p}dare

OWNER ONLY
${p}mode public/private - ellarukum, illa ungaluku mattum
${p}settings - ella setting-um
${p}antidelete on/off - delete panna msg paarunga
${p}autoread, ${p}autotyping ... (${p}settings paarunga)
${p}block / ${p}unblock @user

GROUP ADMIN
${p}tagall [msg] - ellarayum tag pannunga
${p}antilink on/off - link block pannunga
${p}welcome on/off - pudhusa varavaangalukku welcome
${p}kick / ${p}promote / ${p}demote @user
${p}mute / ${p}unmute - group-a
${p}warn @user - warning kodunga
(ella group command-um: ${p}menu group, illana ${p}settings)

MORE
${p}alive  ${p}ping  ${p}owner  ${p}founder
${p}language - language-a maathunga

Help venuma? founder-ku message pannunga: ${p}founder`
  }

  return beautifyMenu(BODY[lang] || BODY.en, botName, p, uptimeStr)
}

// Turns the plain menu text above into a tidy, boxed WhatsApp layout (same text in every language):
// a title card, then one box per section with the command in bold and its description under it.
const SECTION_ICONS = ['📥', '📸', '🎨', '🎙️', '🧰', '🎮', '👑', '🛡️', 'ℹ️']
function beautifyMenu(body, botName, p, uptimeStr) {
  const lines = String(body).replace(/^\n/, '').split('\n')
  const isHeading = (i) =>
    lines[i] && lines[i].trim() && !lines[i].startsWith(p) && lines[i].trim().length <= 28 &&
    (i === 0 || !lines[i - 1].trim()) && lines[i + 1] && lines[i + 1].trim() && !/[.:!?]$/.test(lines[i].trim())
  const out = []
  out.push('╭━━━━━━━━━━━━━━━━━━╮')
  out.push(`   ✨ *${botName}* ✨`)
  out.push('╰━━━━━━━━━━━━━━━━━━╯')
  if (uptimeStr) out.push(`⏱️ ${uptimeStr}   •   🔑 Prefix: *${p}*`)
  else out.push(`🔑 Prefix: *${p}*`)
  out.push('')
  let section = -1
  let open = false
  const close = () => { if (open) { out.push('┗━━━━━━━━━━━━━━━'); out.push(''); open = false } }
  for (let i = 0; i < lines.length; i++) {
    const raw = lines[i]
    const t = raw.trim()
    if (!t) continue
    if (isHeading(i)) {
      close()
      if (section < 0) out.push('')
      section++
      out.push(`┏━ ${SECTION_ICONS[section] || '▫️'} *${t.toUpperCase()}*`)
      out.push('┃')
      open = true
      continue
    }
    if (!open) { out.push(`_${t}_`); continue }   // intro lines before the first section
    if (t.startsWith(p)) {
      const cut = t.indexOf(' - ')
      if (cut > 0) { out.push(`┃ ▸ *${t.slice(0, cut)}*`); out.push(`┃    ${t.slice(cut + 3)}`) }
      else out.push(`┃ ▸ *${t}*`)
    } else if (t.startsWith('(')) out.push(`┃ _${t}_`)
    else out.push(`┃ ${t.startsWith('Need') || /founder/i.test(t) && !t.startsWith(p) ? '💬' : '▸'} ${t}`)
  }
  close()
  // trailing help line (the last non-section line) is already inside the MORE box; leave as is
  return out.join('\n').trimEnd()
}

export { LANGS, LABELS, pickerText, detectChoice, confirmText, menuText }
