# 4.0.15 (server) - expired plan: no commands, "renew" message, thank-you after reconnect

- WhatsApp: when the bot's plan has ended, no command runs (also while the app is paused from Shamar > Control).
  The chat gets "Your plan has expired. Please renew..." (once per chat every 10 minutes). This check comes before the "paused" reply.
- WhatsApp: when a plan ends, the bot is stopped as before and remembers it. When it connects again after renewing,
  it sends "Thank you for choosing our service" to the owner's own chat (first link still sends it too).
- Telegram: the locked reply for an ended plan now says to renew the plan.
- Server files: bot.js, server.js, telegram.js. Copy to the VPS and restart (`vps.sh update`).
- WhatsApp: while the plan has ended or the app is stopped (Shamar > Control), the auto features stop too: auto status view / react,
  anti call, anti delete, auto reply, busy mode, welcome / goodbye, scheduled messages and statuses, auto bio, online alerts.
  A typed command only gets the "plan expired" (or "paused") notice. Everything comes back by itself when the plan is renewed.
- Plan ended: the bot is no longer stopped. It stays linked but LOCKED (no commands, no auto features); a typed command gets the "plan expired" notice.
  The "plan has ended" message goes to the owner once. When the plan is renewed the bot says "Thank you for choosing our service" and runs again, no re-link needed.
