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
