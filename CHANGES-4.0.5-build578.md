# 4.0.5 (578)
Works with Shamar 4.0.1 (147). Put the server on the VPS first (tools/vps.sh update), then both apps.

## Money
- Freefire: an order is sent to the reseller once. When its answer is lost (timeout, gateway error, server stopped) the order is put on hold:
  not sent again, not refunded. Shamar > Freefire > Orders shows "Check it" with "Delivered" / "Not delivered".
  Only when no connection was made at all it is tried again (3 times), then refunded.
- An order the reseller took but did not finish in 6 hours is also put on hold, not refunded by itself.
- Two orders at the same moment can not pass the daily limit together.
- Mini Wallet top-up with a slip (Freefire > Top up). One reference number counts once for plans, wallet and Mini Wallet together.

## Sub admins
- Login ID + password (SubZane: POST /admin/sub/login {user, pass, name} -> {token}, sent as x-admin-key), on / off, new password, log out, log.
- The server checks the permissions: slips, prices, money, free. Without "money" the change waits for the owner.
- OLD KEYS (ff-...) still open the Freefire pages, but every permission is off until you turn it on in Shamar > Settings > Sub admins.

## Shamar
- Added on the server: /admin/login and /admin/sessions (a pass for each phone), /admin/device/key (locked phone), the secret alert topic in /admin/me.
  A new ADMIN_KEY logs every phone out.

## VPS
- setup.sh makes a DATA_KEY on an empty server only, and says when APK_SIG_ALLOW is missing.
- vps.sh update stops before it changes anything when one of the two is missing.
- vps.sh move NEW_IP: moves everything to a new VPS. The old one goes on again when the new one does not start.
- vps.sh migrate refuses when the VPS already has bots.
- A damaged platforms.json or freefire.json stops the start instead of being overwritten.

Checked: 56 tests of the server files and about 20 requests to the running server, without WhatsApp / Telegram. vps.sh move only with a fake ssh.
The Dart code was only read (no Flutter SDK here): the first build is the test.
