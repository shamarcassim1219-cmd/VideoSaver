# 4.0.106

Server (server/bot - deploy to the VPS and restart the bot):
- bot.js: delivered/read receipts that arrive before the message is recorded are remembered, so a sent message no longer stays on one tick.
- dl.js: VPS download jobs (/api/dl/job, /api/dl/job/status). The VPS downloads, keeps the file 6 hours, and sends a push when it is ready.
- server.js: /api/chat/send-media now follows the same chat tool gate as /api/chat/send.

App:
- Downloads run on the VPS only (kVpsOnlyDownloads in downloads.dart). Close the app any time; finished files are collected the next time it opens.
- Profile photos are cached on the phone for 7 days (cached_network_image), no more reload every time.
- Share a TikTok/Instagram/Facebook link to Zanebot from any app: the download sheet opens. Share a photo: pick a WhatsApp chat to send it to.
- Photo button in the chat screen to send a photo.
