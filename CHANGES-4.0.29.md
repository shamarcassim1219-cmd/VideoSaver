# 4.0.29 (server only)
Level Up: when a reseller/script does the leveling itself (not a simple API with its own status), the order can
now be confirmed against the account's REAL level instead of trusting what the script reports:
- At order time, the account's current level is recorded (via the profile-check API).
- While delivering, the server re-checks the account every ~30s; the order is marked delivered only once the
  level has actually risen by the amount bought (or hit 99).
- "Delivered within N days" (already in Setup) becomes the deadline - if the level hasn't moved by then, the
  order fails and the money is refunded automatically, same as any other failure.
Needs BOTH switched on in Shamar > Freefire > Setup > Level Up Bot: "Confirm by the real level..." AND
"Look up the account before paying" (with the check endpoint/fields filled in, e.g. the ff.ggbluewhale.store
API). With either one off, Level Up behaves exactly as before (trusts the script's own status/acceptance).
Syntax-checked only.
