# 4.0.9 (583)
Security fixes on top of 4.0.8:
- Freefire: when the reseller gives no clear answer the order is kept on hold (not sent again, not refunded). Owner: POST /admin/ff/order/resolve {id, delivered}.
- Sub admins without "slips" see only the top-ups they asked for, and no slip pictures.
- A waiting Mini Wallet slip never gets more USDT than at the rate of the day it was sent.
- Two Freefire orders at the same moment can no longer pass the limits together.
- Limits on the number checker and on link checks with made-up phone ids.
- A damaged freefire.json stops the server instead of being written over.
- Server setup and vps.sh: DATA_KEY / APK_SIG_ALLOW checks, `vps.sh move NEW_IP`.
