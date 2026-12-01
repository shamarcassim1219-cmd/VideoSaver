# Vidro license server (Cloudflare Workers + D1, free, no card)

Single file `worker.js`. Admin panel at `/admin`. App calls `POST /api/activate`.

## Deploy from the Cloudflare dashboard (phone is fine)
1. https://dash.cloudflare.com -> sign up (free).
2. Storage & Databases -> D1 -> Create database `vidro-licenses` -> Console tab -> paste `schema.sql` -> Run.
3. Workers & Pages -> Create -> Start with Hello World -> name `vidro-license` -> Deploy -> Edit code ->
   delete everything, paste `worker.js` -> Deploy.
4. Worker -> Settings -> Bindings -> Add -> D1 database -> variable name `DB` -> pick `vidro-licenses`.
5. Settings -> Variables and secrets -> add 2 secrets: `ADMIN_PASSWORD` and `SIGNING_KEY`
   (values in license-secrets.txt, never commit that file). Deploy again.
6. Open `https://vidro-license.<your-name>.workers.dev/admin`.
7. Put that address in `License.SERVER` (License.kt) and rebuild the app.

## How it works
- Key clock starts at first activation (days = 0 means lifetime). Each key has max devices.
- Every answer is signed (ECDSA P-256); the app trusts only answers that verify against the
  public key inside License.kt, so a fake server cannot unlock it.
- App re-checks every 6 hours. "Expire now" locks the app at the next check.
  Offline: works up to 3 days after the last good check, then asks to go online.
- Phone clock rollback is ignored.
