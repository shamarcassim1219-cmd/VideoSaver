# Fix: plan bought from the wallet did not unlock Pro

**Problem.** Buying a plan (e.g. 30 days) from the wallet showed the days and the PRO badge,
but the Pro tools stayed locked (`need_pro`).

**Cause.** A wallet purchase adds the days to the PHONE (`d:<device id>`). The Pro lock on the server
(`isPro` in server.js) only checked the phone the WhatsApp number was tied to (`numDev`). When that
link still pointed to another or an older device id, the badge (phone plan) said Pro while the lock (number plan) said no.

**Fix (server only, no new APK needed).**
- `plans.js`: new `claimNumber(n, device)` and `proFor(n, device)`. If the number has no Pro but the phone making
  the request has a paid Pro plan, the number moves to that phone's plan.
- `server.js`: `isPro(n, req, body)` now also uses the requesting phone (`device` / `did`). Used by the Pro tool lock,
  `/api/status` and `/api/tg/link`.
- `ms-extra.js`: `/api/wallet/buy` ties the phone's bot number to the phone right after the purchase, before restarting the bot.

Restart the server after deploying. Users who already bought get Pro on the app's next status check (just open the app).
