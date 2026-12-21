# 4.0.18 server fix - Pro for the owner's number on a paid phone

- `plans.js` `proFor`: a phone with a paid Pro plan (wallet, slip, key, December Season Offer) now unlocks the Pro tools
  for a free number too (the owner's number / FREE_NUMBERS). Before, the owner's phone kept showing PRO locks even
  after buying a plan, because free numbers ignored the phone's plan.
- Server only, no app change: push, then `tools/vps.sh update`.
