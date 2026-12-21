# 4.0.43 (577) - security

- Every phone has a secret of its own (server/bot/devkey.js). Wallet, Mini Wallet, Freefire orders, payments, Help chats, presents, invites, rewards and bot keys need it; the phone id alone opens nothing. Installed again: the same email opens it, otherwise Shamar > Reset device.
- December offer: only with a linked WhatsApp number, once per number.
- Chats: the Local Team sees nothing until the owner taps Allow, for 1 hour. Settings > Who can see my chats: stop it, and what happened before. Old automatic permissions are erased. Terms say it.
- Login goes in headers only, never in addresses.
- Shamar: own pass for each phone, alerts on a secret topic (server/bot/platforms.js).
- Changing the phone / number name in requests does not get around the limit; plans of strangers are not shown; group join works again.

Old app versions see "Please update the app" in the wallet and the Freefire pages.
