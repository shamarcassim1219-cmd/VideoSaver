# "X online ආවා" alerts

How it works: the bot server already receives contact presence (Last Seen). When a contact you chose goes
offline -> online, the server sends an alert (3 min cooldown per contact) to your own WhatsApp chat and/or a push to the app.

Use: Last Seen screen -> long-press a contact = alert on/off (bell next to the name).
"Send alerts to" button cycles: app + chat / app only / chat only. Needs "Track online / offline" ON.

Deploy:
1. Upload whatsapp-bot-server/bot.js, server.js and the NEW fcm.js to the bot host, restart.
2. For app push: set env FCM_SERVICE_ACCOUNT_JSON on the host (service-account JSON, raw or base64; same account
   as the release-notification one, role Firebase Cloud Messaging API Admin). Without it, chat alerts still work.
3. Build the new APK (new files: OnlineAlert.kt; changed: Bot.kt, PushService.kt, LastSeenActivity.kt).

## Favorite chats (1.3.100)
Bot -> Favorite chats: choose a contact (searchable list) or type a number (0xx = Sri Lanka, or +country code; the server
checks it is on WhatsApp), pick "All day" or "Only between" two times, and get the alert only when they come online in
that window. Saved favorites (tap Edit to change the window / remove) and the alert history are listed on the same screen.
Also fixed: contacts that showed twice (same person as @lid and as phone number) are merged on the server.
Server files to redeploy: bot.js, server.js (fcm.js unchanged).

## 1.3.101: status / profile alerts for favorites
Favorites also alert when they post a status (fresh ones only), change their profile photo or their about text.
Switches on the Favorite chats screen. Photo changes come from WhatsApp events; photo + about are also compared every
10 minutes (first sight only stores the value). Redeploy bot.js and server.js.

## 1.4.0: chat watch (typing / recording / edits)
In a chat: live "typing…" / "recording audio…" under the name, edited messages keep their earlier versions, and a
"typed something, sent nothing" note appears between messages. The bell (top right) turns push alerts on for that chat:
typing, recording, typed-and-not-sent, and edits ("old" -> "new"). Last Seen: refresh button added, the Online alerts
card was removed (use Favorite chats). Redeploy bot.js and server.js.

## 1.4.2: no fake last seen
Last seen / online / history are recorded and shown only while "Track online / offline" is on; the profile says so when it is off.
A contact that never shares presence shows "Hidden (privacy)". First snapshots are labelled "Detected ... (first seen)".
The "About" no longer shows [object Object]. Redeploy bot.js.

## 1.4.3: vault
"Move to vault" (from Vidro downloads) has a Select all / Clear all button.
