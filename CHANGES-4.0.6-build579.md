# 4.0.6 (579)
Works with Shamar 4.0.2 (148). Server first, then both apps.
- A phone with a paid plan, money, open orders or help chats is closed for a new key unless its account or linked bot proves it. Before, the first one who
  knew the phone id could take the plan. Shamar > Reset device lists the refused phones and gives one to an account.
- "Reset phone" opens only a phone with nothing on it.
- Sub admins without "slips" see only the money they asked for themselves (the slip photos were closed since 4.0.5).
- A waiting Mini Wallet top-up gives USDT at the rate of the day it is approved, never more than on the day it was sent.
- Number checker: 60 an hour for each linked number. /api/link/check: phones without a login share 120 an hour per network.
- December offer: the card is shown only when a WhatsApp number is linked.
Checked against the running server without WhatsApp. The Dart code was only read: the first build is the test.
