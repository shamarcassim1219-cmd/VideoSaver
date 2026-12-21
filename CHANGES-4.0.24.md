# 4.0.24 — Freefire box

**App** (Bots tab, no Pro needed): new orange **Freefire** tile → `lib/screens/freefire_screen.dart`
- Balance card (wallet) with Top up, 3 service cards: **Guild Glory**, **Like Bot**, **Level Up Bot**
- Tap a service → sheet: ID box (paste button), package chips, total → Buy now
- Order screen: pulsing flame while delivering, then the **Congratulations!** animation (pop-in check, confetti, haptic)
- Failed order shows the reason and the money is refunded to the wallet automatically
- "Your orders" history with Delivering / Delivered / Refunded chips; a push notification arrives when an order finishes

**Server** (`server/bot/freefire.js`, wired in server.js; `walletSpend` / `walletRefund` added to plans.js)
- `/api/ff/info`, `/api/ff/order`, `/api/ff/status` (user, money from the phone's wallet)
- `/admin/ff/cfg`, `/admin/ff/orders`, `/admin/ff/free`, `/admin/ff/order` (admin, `x-admin-key` header)
- **Free admin**: `/admin/ff/free {device, on}` makes a phone order with no charge; `/admin/ff/order` places a free order for any UID
- Nothing of the reseller API is hard-coded. Base address, key, auth header, endpoint path, JSON body template
  (`{uid} {qty} {order}`), success/status fields are all set through `/admin/ff/cfg`. A service stays "Coming soon"
  until it is switched on, has an endpoint and at least one package with a price.

## Setup (once, after deploying the server)
```
curl -X POST https://bot.zanebot.online/admin/ff/cfg -H "x-admin-key: $ADMIN_KEY" -H 'content-type: application/json' -d '{
  "base":"https://<reseller api host from ffglory.pro>", "key":"<reseller api key>",
  "authHeader":"x-api-key", "authScheme":"",
  "services":{"guild":{"on":true,"path":"/<order endpoint>",
     "body":"{\"uid\":\"{uid}\",\"amount\":{qty}}",
     "packs":[{"qty":1000,"price":150},{"qty":5000,"price":700}]}}}'
```
Like / Level Up: same call with `"like"` / `"level"` once their API docs are known.
Not tested against the real ffglory.pro API (its docs were not reachable): only against a mocked reseller.
Syntax-checked only (Flutter side not compiled here).
