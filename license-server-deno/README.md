# Vidro license server (Deno Deploy + Deno KV, free)

Single file: `main.ts`. Admin panel at `/admin`. App calls `POST /api/activate`.

## Deploy (phone or PC, no card)
1. Make a free account at https://deno.com/deploy (sign in with GitHub).
2. Create an app. Easiest: put this `license-server-deno` folder in your GitHub repo,
   create the app from that repo, entrypoint = `main.ts` (root directory = `license-server-deno`).
3. Attach a Deno KV database to the app (Databases tab).
4. Add 2 environment variables (mark both as secret):
   - `ADMIN_PASSWORD`  = admin panel password
   - `SIGNING_KEY`     = the private key JSON from license-secrets.txt (never commit it)
5. Open `https://YOUR-APP.deno.dev/admin`, log in, generate keys.
6. In the Android app set `License.SERVER` (top of License.kt) to your address and rebuild.

## How it works
- Key clock starts at first activation (days = 0 means lifetime). Each key has max devices.
- Server signs every answer (ECDSA P-256). The app trusts only answers signed by the private key
  that matches the public key inside License.kt, so a fake server cannot unlock it.
- App re-checks every 6 hours. "Expire now" in the panel locks the app at the next check.
  Offline: works up to 3 days after the last good check, then asks to go online.
- Phone clock rollback is ignored (app remembers the latest time it has seen).

## New signing key (if the secret ever leaks)
Run once with Node: see gen script in the chat, put the new private JWK in SIGNING_KEY
and the new public key (SPKI base64) in `PUBLIC_KEY` in License.kt, rebuild the app.
All keys keep working; only the app build changes.

## Limits
Client-side checks can always be patched out of an APK by a determined person. This stops normal
key sharing and expired keys; for stronger protection add R8 obfuscation / Play Integrity later.
