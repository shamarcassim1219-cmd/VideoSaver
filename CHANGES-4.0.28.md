# 4.0.28
Freefire - Like Bot's daily cap now matches the reseller's real daily reset instead of a rolling 24h window:
- Admin sets a "Daily reset time (UTC hour)" per service (Like Bot defaults to 5.5 = 5:30 UTC = 11:00 Colombo,
  matching the reseller's own cutoff). Orders are "the same day" only between one reset and the next, not
  24h after each order.
- When the daily limit is hit, the app now also shows exactly when it reopens (in the person's own time).
Server-only change (freefire.js) + one new admin field (Shamar, Freefire > Setup > per service).
Syntax-checked only.
