// The answers of the WhatsApp bot in the language its owner chose (.language). They were written in Singlish only.
// Every line: [Singlish (as in bot.js), English, Sinhala, Tamil]. {} = whatever stands there. Singlish stays as it is; a language without words gets English.
const T = [
  ['⛔ Owner command ekak.', '⛔ Only the owner of the bot can use this.', '⛔ මෙය බොට්ගේ හිමිකරුට පමණයි.', '⛔ இது பாட் உரிமையாளருக்கு மட்டும்.'],
  ['👥 Group ekaka witharai.', '👥 This works in groups only.', '👥 මෙය සමූහ තුළ පමණයි.', '👥 இது குழுக்களில் மட்டும் வேலை செய்யும்.'],
  ['⛔ Admin la witharai.', '⛔ Admins only.', '⛔ සමූහයේ ඇඩ්මින්ලාට පමණයි.', '⛔ அட்மின்களுக்கு மட்டும்.'],
  ['⚠️ Bot eka admin karanna one.', '⚠️ Make the bot number an admin of this group first.', '⚠️ මුලින්ම බොට් අංකය මේ සමූහයේ ඇඩ්මින් කරන්න.', '⚠️ முதலில் பாட் எண்ணை இந்தக் குழுவின் அட்மின் ஆக்குங்கள்.'],
  ['Status ekakata (or message ekakata) reply karala .save gahanna.', 'Reply to a status or a message with .save', 'තත්ත්වයකට හෝ පණිවිඩයකට පිළිතුරු දී .save යවන්න.', 'ஒரு ஸ்டேட்டஸ் அல்லது செய்திக்கு .save என்று பதிலளிக்கவும்.'],
  ['❌ Save karanna deyak naha.', '❌ There is nothing to save there.', '❌ සුරකින්න දෙයක් නැහැ.', '❌ சேமிக்க எதுவும் இல்லை.'],
  ['🖼️ Photo ekakata reply karala {} gahanna.', '🖼️ Reply to a photo with {}', '🖼️ ඡායාරූපයකට පිළිතුරු දී {} යවන්න.', '🖼️ ஒரு படத்திற்கு {} என்று பதிலளிக்கவும்.'],
  ['⚠️ {} install wela naha.', '⚠️ This is not ready on the server yet.', '⚠️ මෙය තවම සේවාදායකයේ සූදානම් නැහැ.', '⚠️ இது இன்னும் சர்வரில் தயாராக இல்லை.'],
  ['⚠️ {} install wela naha (npm install).', '⚠️ This is not ready on the server yet.', '⚠️ මෙය තවම සේවාදායකයේ සූදානම් නැහැ.', '⚠️ இது இன்னும் சர்வரில் தயாராக இல்லை.'],
  ['Dan {}tts <text> kiyala gahuwama e language ekata katha karanawa.', 'Now {}tts <text> speaks this language.', 'දැන් {}tts <text> යැව්වාම මේ භාෂාවෙන් කතා කරනවා.', 'இனி {}tts <text> இந்த மொழியில் பேசும்.'],
  ['{}busy on 22:00  (thorapu welawata on)', '{}busy on 22:00  (on at that time)', '{}busy on 22:00  (ඒ වෙලාවට සක්‍රිය වෙනවා)'],
  ['{}busy off 06:30  (thorapu welawata off)', '{}busy off 06:30  (off at that time)', '{}busy off 06:30  (ඒ වෙලාවට අක්‍රිය වෙනවා)'],
  ['{}busy daily 22:00 06:00  (dawal ekama welawata on/off)', '{}busy daily 22:00 06:00  (every day at these times)', '{}busy daily 22:00 06:00  (හැම දවසකම මේ වෙලාවට)'],
  ['{}busy text <message eka>', '{}busy text <message>', '{}busy text <පණිවිඩය>'],
  ['Daily window: nathi', 'Every day: not set', 'දිනපතා: නැහැ'],
  ['Scheduled: nathi', 'Planned: nothing', 'සැලසුම් කළ: නැහැ'],
  ['Message: (nathi)', 'Message: (none)', 'පණිවිඩය: (නැහැ)'],
  ['(nathi)', '(none yet)', '(තවම නැහැ)', '(இன்னும் இல்லை)'],
  ['✅ Cancel kala.', '✅ Cancelled.', '✅ අවලංගු කළා.', '✅ ரத்து செய்யப்பட்டது.'],
  ['Use: {}busy text Mama dan busy, passe katha karannam', 'Use: {}busy text I am busy now, I will talk to you later', 'මෙහෙම යවන්න: {}busy text මම දැන් කාර්යබහුලයි, පස්සේ කතා කරන්නම්'],
  ['✅ Busy message eka save una.', '✅ Busy message saved.', '✅ කාර්යබහුල පණිවිඩය සුරැකුවා.'],
  ['✅ Daily busy window eka ain kala.', '✅ The daily busy time was removed.', '✅ දිනපතා කාර්යබහුල වෙලාව ඉවත් කළා.'],
  ['✅ Dawal {} idan {} wenakan busy mode ON.', '✅ Busy mode will be ON every day from {} to {}.', '✅ හැම දවසකම {} සිට {} දක්වා කාර්යබහුල මාදිලිය සක්‍රියයි.'],
  ['Dan window eke inna nisa busy ON kala.', 'It is that time now, so busy is ON.', 'දැන් ඒ වෙලාව නිසා දැනටමත් සක්‍රිය කළා.'],
  ['❌ Welawa hariyata denna: {}', '❌ Write the time like this: {}', '❌ වෙලාව මෙහෙම ලියන්න: {}', '❌ நேரத்தை இப்படி எழுதவும்: {}'],
  ['✅ Busy mode *ON* wenawa: {}', '✅ Busy mode turns *ON*: {}', '✅ කාර්යබහුල මාදිලිය සක්‍රිය වෙනවා: {}'],
  ['✅ Busy mode *OFF* wenawa: {}', '✅ Busy mode turns *OFF*: {}', '✅ කාර්යබහුල මාදිලිය අක්‍රිය වෙනවා: {}'],
  ['{}autoreply here <message>  (me chat ekata)', '{}autoreply here <message>  (for this chat)', '{}autoreply here <message>  (මේ කතාබහට)'],
  ['❌ E number ekata auto reply naha.', '❌ There is no auto reply for this number.', '❌ ඒ අංකයට ස්වයං පිළිතුරක් නැහැ.'],
  ['✅ {} ta auto reply ain kala.', '✅ The auto reply for {} was removed.', '✅ {} සඳහා ස්වයං පිළිතුර ඉවත් කළා.'],
  ['❌ Number eka hariyata denna.', '❌ Write the whole number.', '❌ අංකය හරියට ලියන්න.', '❌ எண்ணைச் சரியாக எழுதவும்.'],
  ['{}autoreply 9477xxxxxxx Hello, mama passe katha karannam', '{}autoreply 9477xxxxxxx Hello, I will call you later', '{}autoreply 9477xxxxxxx ආයුබෝවන්, මම පස්සේ කතා කරන්නම්'],
  ['❌ Reply eka liyanna.', '❌ Write the reply too.', '❌ පිළිතුරත් ලියන්න.', '❌ பதிலையும் எழுதவும்.'],
  ['❌ 100ta wadi baha.', '❌ 100 is the most.', '❌ උපරිමය 100යි.'],
  ['✅ {} message karama auto reply yanawa (30 min ekakata eka parak).', '✅ {} gets this answer by itself (once in 30 minutes).', '✅ {} පණිවිඩයක් එව්වාම මේ පිළිතුර ඉබේම යනවා (විනාඩි 30කට එක පාරයි).'],
  ['✅ Meka mathak karannam: {}', '✅ I will remind you: {}', '✅ මම මතක් කරන්නම්: {}', '✅ நினைவூட்டுகிறேன்: {}'],
  ['⏰ Reminders naha.', '⏰ No reminders.', '⏰ මතක් කිරීම් නැහැ.', '⏰ நினைவூட்டல்கள் இல்லை.'],
  ['📤 Schedule karapu status naha.', '📤 No planned statuses.', '📤 සැලසුම් කළ තත්ත්ව නැහැ.'],
  ['❌ E id eka hambune naha.', '❌ There is nothing with this id.', '❌ ඒ අංකය (id) හම්බුණේ නැහැ.'],
  ['❌ Hambune naha.', '❌ Nothing found.', '❌ හම්බුණේ නැහැ.', '❌ எதுவும் கிடைக்கவில்லை.'],
  ['❌ Hambune naha. Wena namakin try karanna.', '❌ Nothing found. Try another name.', '❌ හම්බුණේ නැහැ. වෙන නමකින් උත්සාහ කරන්න.', '❌ கிடைக்கவில்லை. வேறு பெயரில் முயற்சிக்கவும்.'],
  ['{}  (download karanna)', '{}  (to download it)', '{}  (බාගන්න)', '{}  (பதிவிறக்க)'],
  ['❌ Schedule 10ta wadi baha. .statuslist / .statuscancel', '❌ 10 planned statuses is the most. .statuslist / .statuscancel', '❌ සැලසුම් කළ තත්ත්ව උපරිමය 10යි. .statuslist / .statuscancel'],
  ['✅ Status eka schedule kala: {}', '✅ The status will be posted: {}', '✅ තත්ත්වය පළ වෙන වෙලාව: {}'],
  ['📤 Status ekata dana widiya:', '📤 How to post a status:', '📤 තත්ත්වයක් දාන විදිය:'],
  ['• Photo/video ekakata reply karala {}poststatus', '• Reply to a photo or video with {}poststatus', '• ඡායාරූපයකට හෝ වීඩියෝවකට පිළිතුරු දී {}poststatus යවන්න'],
  ['• Caption ekak oni nam: {}poststatus caption eka', '• With words: {}poststatus <words>', '• වචන එක්ක: {}poststatus <වචන>'],
  ['✅ Status ekata dammā ({} kenekta pennanawa).', '✅ Posted to your status ({} people can see it).', '✅ තත්ත්වයට දැම්මා ({} දෙනෙකුට පේනවා).', '✅ ஸ்டேட்டஸில் போட்டாச்சு ({} பேர் பார்க்கலாம்).'],
  ['❌ Characters 1000ta adu wenna one.', '❌ Use less than 1000 letters.', '❌ අකුරු 1000ට අඩු වෙන්න ඕනේ.'],
  ['❌ TTS fail una. Internet ekath language code ekath balanna.', '❌ The voice could not be made. Try again in a minute.', '❌ හඬ හදන්න බැරි වුණා. විනාඩියකින් ආයෙත් උත්සාහ කරන්න.', '❌ குரலை உருவாக்க முடியவில்லை. ஒரு நிமிடத்தில் மீண்டும் முயற்சிக்கவும்.'],
  ['(or message ekakata reply karala {})', '(or reply to a message with {})', '(නැත්නම් පණිවිඩයකට පිළිතුරු දී {} යවන්න)'],
  ['❌ Translate fail una.', '❌ Could not translate that. Try again in a minute.', '❌ පරිවර්තනය කරන්න බැරි වුණා. විනාඩියකින් ආයෙත් උත්සාහ කරන්න.', '❌ மொழிபெயர்க்க முடியவில்லை. ஒரு நிமிடத்தில் மீண்டும் முயற்சிக்கவும்.'],
  ['❌ City eka hambune naha.', '❌ City not found.', '❌ නගරය හම්බුණේ නැහැ.', '❌ நகரம் கிடைக்கவில்லை.'],
  ['❌ Weather ganna bari una.', '❌ Could not get the weather. Try again in a minute.', '❌ කාලගුණය ගන්න බැරි වුණා. විනාඩියකින් ආයෙත් උත්සාහ කරන්න.', '❌ வானிலையைப் பெற முடியவில்லை.'],
  ['❌ QR hadanna bari una.', '❌ Could not make the QR code. Try again in a minute.', '❌ QR කේතය හදන්න බැරි වුණා. විනාඩියකින් ආයෙත් උත්සාහ කරන්න.', '❌ QR குறியீட்டை உருவாக்க முடியவில்லை.'],
  ['🎮 Game ekak dan yanawa. Iwara karanna {}', '🎮 A game is running. End it with {}', '🎮 දැනට ක්‍රීඩාවක් යනවා. ඉවර කරන්න {} යවන්න.', '🎮 ஒரு ஆட்டம் நடக்கிறது. முடிக்க {}'],
  ['😅 Oyath ekkama sellam karanna ba.', '😅 You cannot play with yourself.', '😅 ඔයා එක්කම සෙල්ලම් කරන්න බැහැ.', '😅 உங்களுடனேயே விளையாட முடியாது.'],
  ['👉 {} ge turn. 1-9 number ekak type karanna.', '👉 It is the turn of {}. Type a number from 1 to 9.', '👉 {} ගේ වාරය. 1 සිට 9 දක්වා අංකයක් යවන්න.', '👉 {} முறை. 1 முதல் 9 வரை ஒரு எண்ணை அனுப்பவும்.'],
  ['👉 {} ge turn ({})', '👉 It is the turn of {} ({})', '👉 {} ගේ වාරය ({})', '👉 {} முறை ({})'],
  ['🏆 {} dinuwa!', '🏆 {} won!', '🏆 {} දිනුවා!', '🏆 {} வென்றார்!'],
  ['🎮 Game ekak yanne naha.', '🎮 No game is running.', '🎮 ක්‍රීඩාවක් යන්නේ නැහැ.', '🎮 ஆட்டம் எதுவும் நடக்கவில்லை.'],
  ['⛔ Players la witharai.', '⛔ Only the players can end it.', '⛔ ක්‍රීඩකයන්ට පමණයි.', '⛔ ஆட்டக்காரர்கள் மட்டும்.'],
  ['🛑 Game eka nawathuwa.', '🛑 Game ended.', '🛑 ක්‍රීඩාව නැවැත්තුවා.', '🛑 ஆட்டம் முடிந்தது.'],
  ['❓ Quiz ekak dan yanawa! Answer karanna.', '❓ A quiz is running! Answer it first.', '❓ දැනට ප්‍රශ්නයක් තියෙනවා! ඒකට පිළිතුරු දෙන්න.', '❓ ஒரு கேள்வி உள்ளது! முதலில் பதிலளிக்கவும்.'],
  ['❓ *QUIZ* (seconds 30)', '❓ *QUIZ* (30 seconds)', '❓ *ප්‍රශ්නය* (තත්පර 30)', '❓ *வினாடி வினா* (30 வினாடிகள்)'],
  ['A / B / C / D type karanna!', 'Type A, B, C or D!', 'A, B, C හෝ D යවන්න!', 'A, B, C அல்லது D அனுப்பவும்!'],
  ['⏰ Time up! Answer eka: {}', '⏰ Time is up! The answer: {}', '⏰ වෙලාව ඉවරයි! පිළිතුර: {}', '⏰ நேரம் முடிந்தது! விடை: {}'],
  ['❌ Winadi 20kata wada diga ewa denna ba.', '❌ It is longer than 20 minutes.', '❌ විනාඩි 20කට වඩා දිගයි.', '❌ இது 20 நிமிடங்களை விட நீளம்.'],
  ['❌ Download wune naha. {}', '❌ The download failed. {}', '❌ බාගන්න බැරි වුණා. {}', '❌ பதிவிறக்க முடியவில்லை. {}'],
  ['⚠️ Photos {}n {}k witharai ganna puluwan wune.', '⚠️ Photos: {}. Only {} could be downloaded.', '⚠️ ඡායාරූප {}න් {}ක් විතරයි ගන්න පුළුවන් වුණේ.'],
  ['🖼️ Photo/video ekakata reply karala .sticker gahanna.', '🖼️ Reply to a photo or video with .sticker', '🖼️ ඡායාරූපයකට හෝ වීඩියෝවකට පිළිතුරු දී .sticker යවන්න.', '🖼️ படம் அல்லது வீடியோவிற்கு .sticker என்று பதிலளிக்கவும்.'],
  ['❌ Video eka seconds 10ta adu wenna one.', '❌ The video must be shorter than 10 seconds.', '❌ වීඩියෝව තත්පර 10ට අඩු වෙන්න ඕනේ.', '❌ வீடியோ 10 வினாடிகளுக்குக் குறைவாக இருக்க வேண்டும்.'],
  ['❌ Me file eka sticker karanna ba.', '❌ This file cannot be made a sticker.', '❌ මේ ගොනුව ස්ටිකරයක් කරන්න බැහැ.', '❌ இந்தக் கோப்பை ஸ்டிக்கராக்க முடியாது.'],
  ['Sticker ekakata reply karanna.', 'Reply to a sticker.', 'ස්ටිකරයකට පිළිතුරු දෙන්න.', 'ஒரு ஸ்டிக்கருக்குப் பதிலளிக்கவும்.'],
  ['❌ Me sticker eka ganna ba.', '❌ This sticker cannot be taken.', '❌ මේ ස්ටිකරය ගන්න බැහැ.'],
  ['❌ Profile picture eka private / naha.', '❌ The profile photo is private, or there is none.', '❌ පැතිකඩ ඡායාරූපය පෞද්ගලිකයි, නැත්නම් නැහැ.', '❌ சுயவிவரப் படம் தனிப்பட்டது அல்லது இல்லை.'],
  ['✅ Link reset kala.', '✅ The group has a new link. The old one no longer works.', '✅ සමූහයේ සබැඳිය අලුත් කළා. පරණ එක තව වැඩ කරන්නේ නැහැ.', '✅ குழு இணைப்பு புதுப்பிக்கப்பட்டது.'],
  ['📵 Calls auto reject wenawa. Message ekak dapan.', '📵 Calls are declined automatically. Please send a message.', '📵 ඇමතුම් ඉබේම ප්‍රතික්ෂේප වෙනවා. පණිවිඩයක් එවන්න.', '📵 அழைப்புகள் தானாக நிராகரிக்கப்படும். செய்தி அனுப்பவும்.'],
  ['🚫 {} group links allow naha!', '🚫 {} group links are not allowed here!', '🚫 {} මෙතන සමූහ සබැඳි දාන්න බැහැ!', '🚫 {} குழு இணைப்புகள் இங்கே அனுமதி இல்லை!'],
  ['⚠️ {} max warns! Eth bot admin naha kick karanna.', '⚠️ {} has all warnings, but the bot is not an admin and cannot remove them.', '⚠️ {} ගේ අවවාද ඉවරයි, ඒත් බොට් ඇඩ්මින් නැති නිසා ඉවත් කරන්න බැහැ.'],
  ['🚫 {} warns {}k nisa kick kala.', '🚫 {} was removed after {} warnings.', '🚫 {} අවවාද {}ක් නිසා ඉවත් කළා.'],
  ['❌ File eka loku wadi (49 MB).', '❌ The file is too big (49 MB is the most).', '❌ ගොනුව ලොකු වැඩියි (උපරිමය 49 MB).', '❌ கோப்பு மிகப் பெரியது (அதிகபட்சம் 49 MB).'],
  ['🔒 Me video eka balanna login wenna one. Private / age limit videos ganna ba.', '🔒 This post is private, was removed or needs a login, so it cannot be downloaded.', '🔒 මේ පළ කිරීම පෞද්ගලිකයි, මකලා, නැත්නම් බලන්න ලොග් වෙන්න ඕනේ. ඒ නිසා බාගන්න බැහැ.', '🔒 இந்தப் பதிவு தனிப்பட்டது, நீக்கப்பட்டது அல்லது உள்நுழைவு தேவை. பதிவிறக்க முடியாது.'],
  ['⏳ Site eka apé server eka tikakata block karala. Winadi kihipekin aye try karanna.', '⏳ The site is busy right now. Try again in a few minutes.', '⏳ අඩවිය දැන් කාර්යබහුලයි. විනාඩි කිහිපයකින් ආයෙත් උත්සාහ කරන්න.', '⏳ தளம் இப்போது பிஸியாக உள்ளது. சில நிமிடங்களில் மீண்டும் முயற்சிக்கவும்.'],
  ['❌ Video eka delete karala, naththan link eka waradi.', '❌ The post was removed, or the link is wrong.', '❌ පළ කිරීම මකලා, නැත්නම් සබැඳිය වැරදියි.', '❌ பதிவு நீக்கப்பட்டது அல்லது இணைப்பு தவறானது.'],
  ['❌ Me link eka download karanna bari wuna. Tikakin aye try karanna.', '❌ This link could not be downloaded. Try again in a minute.', '❌ මේ සබැඳිය බාගන්න බැරි වුණා. විනාඩියකින් ආයෙත් උත්සාහ කරන්න.', '❌ இந்த இணைப்பைப் பதிவிறக்க முடியவில்லை. ஒரு நிமிடத்தில் மீண்டும் முயற்சிக்கவும்.'],
  ['🟢 {} online ආවා{}', '🟢 {} came online{}', '🟢 {} සබැඳි වුණා{}', '🟢 {} ஆன்லைனில் வந்தார்{}'],
  ['📸 {} status ekak damma{}', '📸 {} posted a status{}', '📸 {} තත්ත්වයක් දැම්මා{}', '📸 {} ஸ்டேட்டஸ் போட்டார்{}'],
  ['🖼️ {} profile photo eka wenas kala{}', '🖼️ {} changed the profile photo{}', '🖼️ {} පැතිකඩ ඡායාරූපය වෙනස් කළා{}', '🖼️ {} சுயவிவரப் படத்தை மாற்றினார்{}'],
  ['✍️ {} about eka wenas kala{}', '✍️ {} changed the about text{}', '✍️ {} විස්තරය (about) වෙනස් කළා{}'],
  ['🎙️ {} voice message record karanawa…{}', '🎙️ {} is recording a voice message…{}', '🎙️ {} හඬ පණිවිඩයක් පටිගත කරනවා…{}'],
  ['🎙️ {} voice message ekak record kara, yawwe naha{}', '🎙️ {} recorded a voice message but did not send it{}', '🎙️ {} හඬ පණිවිඩයක් පටිගත කළා, ඒත් යැව්වේ නැහැ{}'],
  ['✍️ {} type kara, message eka yawwe naha{}', '✍️ {} typed a message but did not send it{}', '✍️ {} පණිවිඩයක් ලිව්වා, ඒත් යැව්වේ නැහැ{}'],
  // these were English for everybody
  ...[
    ['👥 This works in groups only.', '👥 මෙය සමූහ තුළ පමණයි.', '👥 இது குழுக்களில் மட்டும் வேலை செய்யும்.'],
    ['⛔ Admins only.', '⛔ සමූහයේ ඇඩ්මින්ලාට පමණයි.', '⛔ அட்மின்களுக்கு மட்டும்.'],
    ['⚠️ Make the bot number an admin of this group first.', '⚠️ මුලින්ම බොට් අංකය මේ සමූහයේ ඇඩ්මින් කරන්න.', '⚠️ முதலில் பாட் எண்ணை இந்தக் குழுவின் அட்மின் ஆக்குங்கள்.'],
    ['❌ This command did not work right now. Try again in a minute.', '❌ මේ විධානය දැන් වැඩ කළේ නැහැ. විනාඩියකින් ආයෙත් උත්සාහ කරන්න.', '❌ இந்த கட்டளை இப்போது வேலை செய்யவில்லை. ஒரு நிமிடத்தில் மீண்டும் முயற்சிக்கவும்.'],
    ['❓ Did you mean {}?', '❓ ඔයා කිව්වේ {} ද?', '❓ {} என்று சொல்ல வந்தீர்களா?'],
    ['❌ Nothing found.', '❌ හම්බුණේ නැහැ.', '❌ எதுவும் கிடைக்கவில்லை.'],
    ['❌ That did not work right now (the free service may be busy or nothing was found). Try again in a minute.', '❌ දැන් වැඩ කළේ නැහැ. විනාඩියකින් ආයෙත් උත්සාහ කරන්න.', '❌ இப்போது வேலை செய்யவில்லை. ஒரு நிமிடத்தில் மீண்டும் முயற்சிக்கவும்.'],
    ['⏳ Many photos are being made right now. Try again in a minute.', '⏳ දැන් ඡායාරූප ගොඩක් හැදෙනවා. විනාඩියකින් ආයෙත් උත්සාහ කරන්න.', '⏳ இப்போது பல படங்கள் தயாராகின்றன. ஒரு நிமிடத்தில் மீண்டும் முயற்சிக்கவும்.'],
    ['❌ I could not find a person or thing in this photo.', '❌ මේ ඡායාරූපයේ කෙනෙක් හෝ දෙයක් හොයාගන්න බැරි වුණා.', '❌ இந்தப் படத்தில் யாரையும் எதையும் கண்டறிய முடியவில்லை.'],
    ['❌ Could not download that link. It may be private or removed. Try again later.', '❌ මේ සබැඳිය බාගන්න බැරි වුණා. එක පෞද්ගලික හෝ මකපු එකක් වෙන්න පුළුවන්.', '❌ இந்த இணைப்பைப் பதிவிறக்க முடியவில்லை.'],
    ['❌ File is too big (49 MB max).', '❌ ගොනුව ලොකු වැඩියි (උපරිමය 49 MB).', '❌ கோப்பு மிகப் பெரியது (அதிகபட்சம் 49 MB).'],
    ['YouTube is not letting the server in right now.', 'YouTube දැන් ඉඩ දෙන්නේ නැහැ. ටිකකින් උත්සාහ කරන්න.', 'YouTube இப்போது அனுமதிக்கவில்லை.']
  ].map(([en, si, ta]) => [en, en, si, ta])
]
const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
const rows = T.map((r) => {
  const parts = r[0].split('{}')
  return { re: new RegExp('^' + parts.map(esc).join('([^\\n]*?)') + '$'), key: parts.reduce((a, b) => (b.length > a.length ? b : a)), en: r[1], si: r[2], ta: r[3] }
})
const put = (t, got) => { let i = 1; return t.replace(/\{\}/g, () => got[i++] ?? '') }

/** [text] in the bot's language: line by line, lines that are not in the list stay as they are. */
export function say(text, lang) {
  if (typeof text !== 'string' || lang === 'singlish') return text
  return text.split('\n').map((line) => {
    if (line.length > 400) return line
    for (const r of rows) {
      if (!line.includes(r.key)) continue
      const got = r.re.exec(line)
      if (got) return put(r[lang] || r.en, got.map((x, i) => (i && x.length > 25 ? say(x, lang) : x)))
    }
    return line
  }).join('\n')
}

// ---------------- games: [English, Sinhala, Singlish] ----------------
const at = (row, lang) => row[lang === 'si' ? 1 : lang === 'singlish' ? 2 : 0]
const QUIZ = [
  [['What is the capital of Sri Lanka where the parliament is?', 'ශ්‍රී ලංකාවේ පාර්ලිමේන්තුව තියෙන අගනුවර?', 'Sri Lankawe parliament eka thiyena aganuwara?'], ['Colombo', 'Sri Jayawardenepura Kotte', 'Kandy', 'Galle'], 'B'],
  [['Which planet is the biggest in the solar system?', 'සෞරග්‍රහ මණ්ඩලයේ ලොකුම ග්‍රහලෝකය?', 'Solar system eke loku-ma planet eka?'], ['Saturn', 'Earth', 'Jupiter', 'Neptune'], 'C'],
  [['2 + 2 × 2 = ?', '2 + 2 × 2 = ?', '2 + 2 × 2 = ?'], ['8', '6', '4', '10'], 'B'],
  [['Who invented the telephone?', 'දුරකථනය හොයාගත්තේ කවුද?', 'Telephone eka hoyagaththe kawda?'], ['Edison', 'Tesla', 'Newton', 'Graham Bell'], 'D'],
  [['Which river is the longest in Sri Lanka?', 'ලංකාවේ දිගම ගඟ?', 'Lankawe dige-ma ganga?'], ['Kelani', 'Mahaweli', 'Kalu', 'Walawe'], 'B'],
  [['When did Sri Lanka win the Cricket World Cup?', 'ශ්‍රී ලංකාව ක්‍රිකට් ලෝක කුසලානය දිනුවේ කවදාද?', 'Sri Lanka cricket World Cup eka dinuwe kawadada?'], ['1992', '1996', '2003', '2011'], 'B'],
  [['What is H₂O?', 'H₂O කියන්නේ මොකක්ද?', 'H₂O kiyanne mokakda?'], ['Salt', 'Oxygen', 'Water', 'Hydrogen'], 'C'],
  [['How many continents are there?', 'ලෝකයේ මහාද්වීප කීයද?', 'Lokaye mahadweepa keeyada?'], ['5', '6', '7', '8'], 'C'],
  [['Which land animal is the fastest?', 'වේගවත්ම ගොඩබිම් සත්වයා?', 'Wegawath-ma godabima sathwaya?'], ['Lion', 'Cheetah', 'Horse', 'Tiger'], 'B'],
  [['Which king built Sigiriya?', 'සීගිරිය හැදූ රජු?', 'Sigiriya hadapu raja?'], ['Dutugemunu', 'Kashyapa', 'Parakramabahu', 'Vijaya'], 'B'],
  [['Which planet is the closest to the sun?', 'හිරුට ළඟම ග්‍රහලෝකය?', 'Irata langa-ma planet eka?'], ['Venus', 'Mars', 'Mercury', 'Earth'], 'C'],
  [['Which language does Google recommend for Android apps?', 'Android යෙදුම් වලට Google නිර්දේශ කරන භාෂාව?', 'Android apps walata Google official kiyana language eka?'], ['Swift', 'Kotlin', 'Ruby', 'PHP'], 'B'],
  [['How many bytes are in 1 KiB?', '1 KiB එකක බයිට් කීයද?', '1 KiB = bytes keeyada?'], ['1000', '1024', '512', '2048'], 'B'],
  [['Which ocean is the biggest?', 'ලෝකයේ ලොකුම සාගරය?', 'Lokaye loku-ma samudraya?'], ['Atlantic', 'Indian', 'Arctic', 'Pacific'], 'D'],
  [["What is Adam's Peak called in Sinhala?", "Adam's Peak එකට සිංහලෙන් කියන්නේ?", "Adam's Peak walata Sinhalen kiyanne?"], ['Sri Pada', 'Pidurutalagala', 'Knuckles', 'Ella Rock'], 'A']
]
const TRUTHS = [
  ['Who is your crush? 👀', 'ඔයා ආස කෙනා කවුද? 👀', 'Oyage crush kawda? 👀'],
  ['When did you last cry?', 'අන්තිම පාරට ඇඬුවේ කවදාද?', 'Anthima parata andapu welawa kawadada?'],
  ['Tell a secret that nobody knows.', 'කවුරුත් දන්නේ නැති රහසක් කියන්න.', 'Kawuruth danna nathi secret ekak kiyanna.'],
  ['What is the biggest lie you have told?', 'ඔයා කියපු ලොකුම බොරුව මොකක්ද?', 'Oya kiyapu loku-ma boruwa mokakda?'],
  ['What is the last thing you searched on your phone?', 'දුරකථනයෙන් අන්තිමට සෙව්වේ මොකක්ද?', 'Phone eke search history eke anthima eka mokakda?'],
  ['What are you most afraid of?', 'ඔයාගේ ලොකුම බය මොකක්ද?', 'Oyage loku-ma baya mokakda?'],
  ['Who do you like most in this chat?', 'මේ කතාබහේ ඔයා වැඩියෙන්ම කැමති කාටද?', 'Me group eke kawuda oyata hoda-ma?'],
  ['What is the most embarrassing thing you have done?', 'ඔයා කරපු ලොකුම ලැජ්ජා හිතෙන දේ?', 'Oya karapu loku-ma lajja wena deya?'],
  ['Have you blocked somebody? Why?', 'ඔයා කාව හරි අවහිර කරලා තියෙනවද? ඇයි?', 'Oya kenekwa block karala thiyenawada? Ai?'],
  ['Who was your first crush?', 'ඔයා මුලින්ම ආස කළේ කාටද?', 'Oyage first crush kawda?']
]
const DARES = [
  ['Send your last selfie 🤳', 'ඔයාගේ අන්තිම සෙල්ෆිය එවන්න 🤳', 'Oyage anthima selfie eka group ekata dapan 🤳'],
  ['Write your next message in CAPITAL LETTERS.', 'ඊළඟ පණිවිඩය ඔක්කොම CAPITAL අකුරෙන් ලියන්න.', 'Next message eka okkoma CAPITAL walin type karanna.'],
  ['Send "Hi 👋" to your crush.', 'ඔයා ආස කෙනාට "Hi 👋" කියලා යවන්න.', 'Oyage crush ta "Hi 👋" kiyala message ekak dapan.'],
  ['Sing a little in a voice note 🎤', 'හඬ පණිවිඩයකින් සින්දු කෑල්ලක් කියන්න 🎤', 'Voice note ekak dala sindu kallak kiyanna 🎤'],
  ['Put "I love Mondays" in your status for 10 minutes.', 'විනාඩි 10ක් තත්ත්වයේ "I love Mondays" දාන්න.', 'Minithu 10k status eke "I love Mondays" kiyala danna.'],
  ['Say something nice about somebody here.', 'මෙතන ඉන්න කෙනෙක් ගැන හොඳ දෙයක් කියන්න.', 'Group eke kenekwa compliment karanna.'],
  ['Send a screenshot of your wallpaper.', 'දුරකථනයේ බිතුපත තිර රුවක් අරන් එවන්න.', 'Oyage phone wallpaper eka screenshot karala dapan.'],
  ['Tell about your day with 10 emojis only.', 'ඉමෝජි 10කින් විතරක් ඔයාගේ දවස විස්තර කරන්න.', 'Emoji 10k witharak use karala oyage dawasa explain karanna.'],
  ['Send the last photo in your gallery (a safe one 😅).', 'ගැලරියේ අන්තිම ඡායාරූපය එවන්න (එවන්න පුළුවන් එකක් 😅).', 'Oyage anthima gallery photo eka dapan (safe ekak 😅).'],
  ['Change your name to "Potato 🥔" for 5 minutes.', 'විනාඩි 5කට නම "Potato 🥔" කරන්න.', 'Minithu 5k oyage nama "Potato 🥔" kiyala wenas karanna.']
]
const pick = (a) => a[Math.floor(Math.random() * a.length)]
/** { q, o: four answers, a: 'A'..'D' } */
export const quizItem = (lang) => { const [q, o, a] = pick(QUIZ); return { q: at(q, lang), o, a } }
export const truth = (lang) => at(pick(TRUTHS), lang)
export const dare = (lang) => at(pick(DARES), lang)
