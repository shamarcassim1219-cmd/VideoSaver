# 4.0.18 server hardening (server only, no app change)

Two server-side fixes. Push, then `tools/vps.sh update`.

1. plans.js `proFor`: a phone with a paid Pro plan (wallet, slip, key, December offer) now unlocks the Pro
   tools for a free number too (the owner's number / FREE_NUMBERS). Fixes PRO locks showing on the owner's
   phone after buying a plan.

2. server.js `/api/link/check`: rate-limited to 40 checks/hour, keyed on the device id (falls back to IP when
   no device is sent). Stops someone scanning many phone numbers to learn which ones use the service. Keyed on
   device so many real users behind one mobile-carrier IP never trip it.
