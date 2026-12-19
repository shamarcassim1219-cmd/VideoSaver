# VideoSaver license server (Cloudflare Workers + D1, free tier)

Features: admin panel (generate keys, expire now, restore, +30 days, reset devices, delete),
per-key validity days (0 = lifetime), max devices per key. The clock starts at first activation.

## Deploy (once, ~10 minutes)
1. Make a free account at https://dash.cloudflare.com and install Node.js on your PC.
2. In this folder:
   ```
   npm i -g wrangler
   wrangler login
   wrangler d1 create videosaver-licenses
   ```
   Copy the printed `database_id` into `wrangler.toml` (replace PASTE-YOUR-DATABASE-ID-HERE).
3. Create the tables, set the admin password, deploy:
   ```
   wrangler d1 execute videosaver-licenses --remote --file=schema.sql
   wrangler secret put ADMIN_PASSWORD      # type a LONG password
   wrangler deploy
   ```
4. Wrangler prints your address, e.g. `https://videosaver-license.yourname.workers.dev`
   - Admin panel:  `https://videosaver-license.yourname.workers.dev/admin`
5. Put the same address in `browser-extension/helper/helper.py` (`LICENSE_URL`)
   or run the helper with the env variable `VS_LICENSE_URL`.

## Notes
- Expiring a key in the panel takes effect within 1 hour on running helpers (they re-check hourly),
  immediately after the helper is restarted.
- If the license server is unreachable, the helper keeps working for 48 hours after the last good check.
- The check lives in helper.py, which is a plain Python file on the user's PC: a determined person can
  edit it out. This stops normal sharing of keys, not reverse engineering. For stronger protection,
  ship the helper as a compiled .exe (e.g. PyInstaller) and keep the server check there.

## No-install alternative (browser dashboard only, works from a phone)
Use `worker-single.js` (same code in one file): Cloudflare dashboard -> Storage & Databases -> D1 -> create
`videosaver-licenses` -> Console tab -> paste `schema.sql` -> Run. Then Workers & Pages -> Create -> Hello World ->
Deploy -> Edit code -> paste `worker-single.js` -> Deploy. Settings -> Bindings -> Add -> D1 database ->
variable name `DB`. Settings -> Variables and secrets -> add secret `ADMIN_PASSWORD`.
