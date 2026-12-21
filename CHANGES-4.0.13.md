# 4.0.13 (app + server) - the plan belongs to the PHONE, no limit on unlink / link

- Pro days and the free trial are kept per PHONE (device), not per number. Every WhatsApp number a phone links runs on that phone's plan,
  until the days end. When the admin gives Pro / days / time to a number, or approves a payment, or a key is used, it goes to the phone
  that holds the number (a payment goes to the paying phone when no phone holds the number yet).
- A phone can unlink and link any number, as many times as it wants. The "3 per day" limit and the "one phone = one number" rule are gone
  (server: no link_limit / device_used answers any more; /api/device/reset has no limit; the "n left today" counters are always full).
- Unlinking a number does NOT take Pro away: the phone keeps it. The PRO badges / Pro tools on the phone follow the phone's own plan
  (new route /api/device/plan), also with no number linked.
- The free trial is one per phone (it was one per number): a phone cannot get a new trial by linking another number, and a number that
  already used a trial on another phone needs a plan on a new phone.
- Old data moves by itself the first time the server starts: a number's plan moves to the phone that holds it (plans.json, key "d:<phone id>").
  A number that no phone holds keeps its own record until a phone links it, then it moves to that phone.
- A bot key now counts PHONES: it can still be shared by up to 3 phones (all end together); using it again on the same phone adds nothing.
- Plan reminders (1 day / 1 hour before the end) go to the phone that holds the plan.
- Server files: plans.js, server.js, ms-extra.js, rewards.js. Needs `vps.sh update` (or copy them to the VPS) and a restart. Back up plans.json first:
  the first start rewrites it (numbers -> phones).
- App files: lib/core/bot_api.dart, lib/screens/bots_screen.dart. Reviewed by reading only (no Flutter SDK here), please build once.
