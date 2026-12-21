# 4.0.25
Freefire box:
- Snow added on the Freefire screen (December only, same as the rest of the app).
- Like Bot: capped at 200 likes per UID every 24 hours by default (admin can change the number, or turn it off).
- Level Up: once delivered for a UID, that UID cannot buy Level Up again (admin can turn this off per service).
- Optional "look up the account before paying" step: once the admin fills in a profile-check API for a service,
  the app shows the account's name (and level, if given) and a confirm dialog before the money is taken.
  Until that's filled in, buying works exactly as before.
- "Delivered within N days" can be set per service and is shown on the buy sheet.
- Wallet history: a Freefire purchase now shows its own fire icon/colour instead of the Pro-plan crown.
- New admin-only /admin/ff/sales endpoint: Freefire's own revenue (paid + delivered orders), completely separate
  from the Plans/top-up Sales page - see the new "Sales" tab inside Shamar's Freefire page.

Checked https://ggbluewhale.store/ for the Like API: the page only advertises a "Likes API", the actual
endpoint docs are behind their signup/dashboard. Nothing to wire yet - once you have the key and the docs,
fill them into the existing per-service reseller fields in Shamar (Setup tab), same as Guild Glory. No new
build will be needed for that part.

Syntax-checked only (no Flutter SDK here) - please build once.
