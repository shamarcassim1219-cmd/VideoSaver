# 4.0.43 (577) - a secret key for every phone

Put the app build and the server update out together: the new app sends the phone id in headers (an old server does not read
them), and the new server asks older apps to update before it opens the wallet, orders, payments, help chat, gifts, invites,
rewards, bot keys and linking.

## App + server
- Every phone makes its own random key on first start and sends it with the phone id (headers x-device, x-dev-key). The phone id
  alone opens nothing. The server keeps only a SHA-256 hash (data/device-keys.json, include it in backups).
- A phone the server already knew: the first key is accepted only from the account (or the linked bot) of that phone.
- Installed again: log in with the email that was used last on that phone, or Shamar > Reset phone (/admin/device/free). After a
  reset the next key the phone sends within 3 days is accepted.
- Logins go in headers only, never in the address. A login in the address is ignored by the server.
- December offer: only with a linked WhatsApp number, once per phone and once per number. Numbers of phones that already
  claimed count as used.

## Server
- Limits count only a proven phone, number or Telegram bot. A made-up phone id or number no longer starts a fresh limit.
- /api/link/check and /api/pay/info no longer tell the plan, ban or payments of a number that is not on the asking phone.
- Scam reports: one per linked number (was: per phone id, which could be made up).
- Fixed: /admin/chat-access/join-group always failed (error 500). It now also needs the same consent as the pages next to it.
- Fixed: the number checker answered "bad_token" for every number except your own.

## Shamar (server side done, the Shamar app itself is in another repo)
- Own password for each phone: tools/vps.sh adminphone add "My phone" | list | remove ID. Type it in Shamar in place of the admin key.
  It opens everything except the list of phones and the sub admins; those need the main ADMIN_KEY.
- Alerts: GET /admin/topic (x-admin-key) returns {topic}: a secret Firebase topic for that phone. The Shamar app must
  unsubscribe from "admin" and subscribe to it on every start. SubZane the same, instead of "adminff".
  Until an updated app asks for its topic, the old public topic still gets a notice, but with no details in it. After that it gets
  nothing, so update every phone that has Shamar.

## Release script
- tools/termux-push.sh keeps the .github folder from git when the zip has none (this zip came without it; there is no APK build
  without that folder).

Checked: the server was run with fake WhatsApp sessions and about 60 requests, old and new behaviour. The Dart code was only read
(no Flutter SDK here), so the first build is the test.
