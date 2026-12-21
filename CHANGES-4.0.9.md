# 4.0.9 (app + server) - Pro notice fix, PRO badge animation, refund policy, 3 languages, invite types, payment methods, logo

App
- PRO badges on the Bots tiles break into pieces and fall away the moment Pro turns on (once per Pro period). The tab looks for a Pro change every 15 s.
- Settings > Refund policy (English, Sinhala, Tamil).
- App languages are English, Sinhala and Tamil only. An old Singlish / Tanglish choice moves to Sinhala / Tamil (the bot language follows).
- Invite friends: shows the reward the admin picked (Telegram key, or WhatsApp bot time) and says each friend phone counts once.
- Buy plan: choose the payment method the admin added (bank transfer, cash, Binance ...). The reference box takes English letters and numbers only (English keyboard).
- The round logo on the Bots tab (widget BrandLogo) is the logo the admin uploaded (default icon when none).
- Every account call now carries this phone's id (needed for the Pro notice below).

Server (files: accounts.js, rewards.js, ms-extra.js, server.js)
- Pro given / taken from the admin app is sent as a normal app notification to the phones the account logged in on, also when no WhatsApp number is tied to the phone (after a number reset). It is never sent to a WhatsApp number.
- Invite reward: admin picks Telegram key or WhatsApp bot time, in hours or days (max 90 days). Paid once per friend phone and once per friend number (reinstalling, or the same number on another phone, pays nothing). WhatsApp time goes straight to the inviter's bot; with no bot yet it waits until they link one.
- Payment methods: /admin/paycfg takes `methods` (name, details as "Label: value" lines, note, kind, needSlip, on) and `bankOn`; /api/pay/info returns `methods`; a payment remembers its method.
- /admin/sales?from=YYYY-MM-DD&to=YYYY-MM-DD: totals of approved payments by plan, method and day.
- /admin/logo (upload / remove) and public /api/logo, /api/logo/info.

Notes
- The Dart changes were checked by reading only (no Flutter SDK here), please build once.
- Install the server files on the VPS and restart the bot server.
