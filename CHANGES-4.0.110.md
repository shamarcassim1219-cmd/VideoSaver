# 4.0.110

Server
- WhatsApp `.menu`: tap buttons (one per category, then its commands, "Back to menu", Previous/Next pages). Falls back to the old tap list, then numbers. HUB_QUICK=0 turns the new buttons off.
- Admin: auto-join group links (GET/POST /admin/joinlinks). Each connected bot joins every link once.
- Chat: /api/chat/send-media now takes kind video and sticker (.webp) and `once: true` (view-once). New /api/chat/disappear {jid, secs}.

App
- Chat: paper-clip sheet (photo / video / sticker, "send once" switch; long-press the clip = once already on).
- Chat: mic button records a voice message (tap to start, tap to send); hold the mic and let go = one-time voice message.
- Chat menu: Disappearing messages (off / 24 h / 7 d / 90 d), also in groups.
- Nothing runs in the phone background any more: the "Zanebot is running" service is removed (the bot and downloads run on the VPS only).
- Downloads were already VPS-only (kVpsOnlyDownloads = true); unchanged.
- New package: record ^5.1.2.

Admin app 4.0.22: "Auto-join group links" box on the Notify tab.

More in 4.0.110
- Telegram and Discord: tapping them (and the Telegram tab when adding a bot) shows "Not available right now".
- Status videos: tap a video status to play it in the app (also video messages in chats; long-press saves). It is fetched once and played from a temp file.
- Contact names: a name saved under the phone number or under the @lid id now shows for both ids.
- Blue tick: the server never sends read receipts (no readMessages call), so opening a chat in the app does not turn messages blue. Nothing to change.
- The menu is no longer sent to your own chat when the bot connects (was repeating every ~6 hours). HUB_AUTOMENU=1 brings it back; .menu still works.

Chats, photos and view-once no longer vanish on unlink / re-link (server/bot/archive.js)
- Before a number's folder is deleted (unlink, re-link, remote logout) a small copy is kept in <sessions>/../archive/<number>: newest 300 chats x last 200 messages, calls, statuses, every view-once file, and saved photos / voice / stickers up to 150 MB.
- When the SAME number links again everything is merged back (and the copy is deleted). Linking needs the pairing code on that WhatsApp, so only its owner gets it back.
- A copy of a number that never returns is deleted after ARCHIVE_DAYS (default 30; 0 = keep nothing).
- Photos / voice / stickers / small videos are now downloaded to the server when they arrive (up to MEDIA_CACHE_MB = 300 per number), so they open even after WhatsApp's own link to the file is gone.
- Env: ARCHIVE_DIR, ARCHIVE_DAYS, ARCHIVE_MSGS, ARCHIVE_CHATS, ARCHIVE_MEDIA_MB, MEDIA_CACHE_MB.
