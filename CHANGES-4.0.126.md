# 4.0.126 (server + app) - Sound sticker tool

- New Pro tool "Sound sticker" in Tools: a sticker (gallery photo, video / GIF, or a sticker kept from your chats) + a sound
  (a file from the phone, a TikTok link, or the video's own sound) sent as ONE WhatsApp sound sticker (speaker badge) to your
  own chat or a number. Long-press it in WhatsApp and tap "Add to favourites" to keep it in your stickers.
- If WhatsApp does not take the one-message form, the sticker and its voice are sent as two messages.
- Server: new server/bot/soundsticker.js, routes /api/soundsticker and /api/soundsticker/list, tool key "soundsticker"
  (switched on as a Pro tool once; the admin can change it in Bot tools). Needs ffmpeg (and yt-dlp for TikTok links).
- App: new lib/screens/sound_sticker_page.dart, new package file_picker, longer timeout for /api/soundsticker.
- Server side tested with node + ffmpeg; the Dart code was reviewed by reading only (no Flutter SDK here), please build once.
