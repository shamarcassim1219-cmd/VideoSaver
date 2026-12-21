# 4.0.19 (app + server) - Number checker tool

New Pro tool "Number checker": type a number and get privacy-safe facts about it.
- Offline: country, likely carrier (Sri Lanka prefixes), mobile/landline, valid or not.
- If the bot is running: whether the number is on WhatsApp, and for a BUSINESS account its public
  profile (category, address, website, verified badge). A personal account's name/photo is NEVER shown -
  the tool cannot be used to put a name or face to a stranger's number.
- Community scam reports: users can flag a number as a scam (one report per phone); the count warns others.
- A simple risk label (low / medium / high) from the scam count + a couple of signals.

Server: new numinfo.js (parser + scam store, encrypted at rest), session.numInfo() in bot.js (onWhatsApp +
getBusinessProfile), endpoints /api/numinfo (Pro) and /api/numinfo/report (free). Tool key: numcheck.
Also included: the earlier server hardening (proFor free-number Pro, /api/link/check rate-limit).
Push the app, then tools/vps.sh update. Mark "numcheck" Pro/on in the admin Bot tools page after deploy.
Reviewed by reading + syntax checks only (no Flutter SDK here) - please build once.
