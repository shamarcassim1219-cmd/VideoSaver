# 4.0.16 (app + server) - free 30 days for every phone, with a Claim button

- Every phone can claim 30 days of Pro ONCE. It is kept per PHONE (device id), never per SIM or number: another number or SIM on the same phone does not give another gift.
- Nothing is given automatically. The app shows a "Claim" card after it opens; "Later" keeps it for the next start. After Claim: confetti + a check mark, and the Pro badges refresh.
- Server: plans.js (giftStatus / giftClaim, db.gifts), server.js (/api/gift/status, /api/gift/claim; 6 claims per IP per day). GIFT_DAYS env changes the 30.
- App: lib/screens/gift_claim.dart (new), shell.dart (shows it), bot_api.dart (2 calls), strings4.dart (texts en / si / ta).
- The days are added to the phone's plan (stack with Pro days it already has).
