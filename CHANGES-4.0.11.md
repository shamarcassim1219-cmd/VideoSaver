# 4.0.11 (app only) - Pro per number, Santa hat on "Bots", snow, sound preview

- Pro now belongs to the linked WhatsApp number only. When the bot is unlinked the PRO badges on the WhatsApp / Telegram / Discord
  tiles come back, and they break away again when a Pro number is linked. The last Pro answer is cached per number so the badges do not flash.
- The PRO / FREE chip under the email in Settings is removed (the email has no Pro of its own in the app any more).
- The Santa hat moved from the bot logo to the "B" of the "Bots" title, leaning to the left.
- Falling snow now also shows on Login / Sign up, Verify email and Reset password (December only, as before).
- Server: no change. NOTE: the server still counts a Pro email account as Pro in /api/status (isPro = number plan OR account),
  so a number without its own plan on a Pro email can still show Pro. Change `isPro` in server/bot/server.js to `hasPro(n)` to make it number-only.
- Reviewed by reading only (no Flutter SDK here), please build once.
- Snow also falls on the Settings tab (December only).
- Snow now has two kinds: round dots and 6-arm snowflake crystals (every 4th flake).
- Sound sticker: a Play / Stop button under the picked sound (phone file or library effect) plays the part that will be used (from the start position, up to 8 s).
- Sound sticker: the single "start" slider is now a crop slider with two handles (start and end, 1 to 8 s apart), like the video clip.
  It knows the length of the picked sound (phone file / library effect), and the Play button plays exactly the cropped part.
- Server (needs `vps.sh update`): /api/soundsticker accepts `soundLen` (seconds of the sound to use). Old app versions keep working (no soundLen = 8 s as before).
- "My WhatsApp stickers": each sticker shows once. The same picture that arrived in several chats was stored once per message and listed
  several times; the server now matches them by content (newest copy kept, at most 60) and remembers what it learnt about each file,
  so the list also comes back fast. (server/bot/bot.js stickerList, needs `vps.sh update`)
- The sticker picker opens faster: pictures are built only when they scroll into view (was: all at once), they are small (240 px) and kept on
  the phone after the first load, and the last list shows at once while the new one loads. An old server still works (the app also drops repeated ids).
- Server: "That sound could not be read" when the start position was past the end of a short sound (start 8 s on a 2 s effect gave an empty
  file). Now such a start plays the sound from the beginning. The new app also limits the crop slider to the length of the sound.
- Sound library: `vps.sh sounds FOLDER_OR_ZIP ["Category"]` (Termux) uploads many sound files at once to the library on the VPS
  (default category "Sri Lanka"; the folder name is the category; flattened; files over 10 MB skipped; no restart needed).
  The Library picker now has category chips (All / Sri Lanka / ...) above the list so hundreds of sounds are easy to browse.
