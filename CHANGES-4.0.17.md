# 4.0.17 (app + server) - Wallet, turn Pro on again after it ends, snow everywhere until 31 December

This build is 4.0.14 (full project) + 4.0.15 (expired plan lock) + 4.0.16 (free gift) already merged, plus the changes below.

## Wallet (Settings > Wallet)
- The wallet belongs to the PHONE (like the plan). New row "Wallet" at the top of Settings shows the balance.
- Top up: amount (min / max below), pay to the Local Team's bank / methods, reference + slip. The Local Team approves it in the admin app
  (Payments > "Wallet top-ups") and the money lands in the wallet. Only one top-up can wait for checking at a time.
- Pay from the wallet: on the Buy screen, a card "Pay Rs. X from wallet" turns Pro on at once. Not enough money: the button says how much to
  top up and opens Top up with that amount filled in. The slip payment stays below as the other way.
- History (under the balance): newest first, each line with date and time: top-ups (checking / approved / not approved + reason),
  plan purchases from the wallet, slip plan payments, the free gift, and money the Local Team added or took.
- The wallet screen refreshes by itself every 15 s, so an approved top-up shows without reopening.
- Push "Wallet topped up" opens the wallet.
- Server: plans.js (walletOf / walletCredit / walletBuy / walletAdjust, db.wallets), ms-extra.js (/api/wallet, /api/wallet/topup, /api/wallet/buy,
  admin /admin/wallet, /admin/wallet/adjust, top-up approve in /admin/payments/decide), server.js (routing + 4 MB body for the slip).
- The price of a plan must contain a number ("Rs. 1,500") to be payable from the wallet; a plan with an empty price shows only the slip way.
- Optional env on the server: WALLET_CURRENCY (default "Rs."), WALLET_MIN_TOPUP (100), WALLET_MAX_TOPUP (100000).

## Turn Pro on again after it ended
- Bots tab: when the plan has ended, the button says "Turn Pro on again" and the WhatsApp tile also goes straight to the Buy screen.
- Pro tools: tapping a locked tool opens Buy; when Pro is turned on there, the app comes back and opens the tool the person tapped.
- After paying from the wallet: "Pro is on!" screen, the badges refresh, the bot (locked since 4.0.15) runs again by itself.
- Wallet screen shows "Turn Pro on again" while the phone has no active Pro.

## Snow
- One snow layer over EVERY screen (pages, sheets, dialogs), a bit more flakes. It uses the phone's date: it draws only in December,
  so after 31 December it is gone by itself (no update needed). The old per-screen snow was removed so it is not drawn twice.

## Files
- server/bot: plans.js, ms-extra.js, server.js. New: lib/screens/wallet_screen.dart. Changed: buy_screen, bots_screen, tools_pages, settings_screen, shell,
  bot_api, strings4, christmas, main.
- Admin app: use ms-admin 4.0.32 (Payments page shows top-ups, new Wallets page).
- Copy the server files to the VPS and restart (`vps.sh update`). No Flutter SDK was available here: server code was tested by running it,
  the Dart code was reviewed by reading only, please build once.

## Contact number in the admin chat view
- Server: bot.js (numberOf(): the phone number of a chat, also for @lid chats once the number is known) and server.js (/admin/chat-access/chats and /chat now return `number`).
  Used by admin app 4.0.32 to show "+94..." in the chat list, the chat header and the Profile box.
