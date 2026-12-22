# ZANEBOT bot server

Vidro app eke **Settings → WhatsApp Bot** eka wada karanne me server eken.
User app eke number eka gahuwama server eka WhatsApp eken pairing code ekak aran app ekata denawa.
User eka WhatsApp eke gahuwama e kenage bot eka me server eke 24/7 run wenawa.

## Run karana widiya

```bash
cd whatsapp-bot-server
npm install
# For local development only, set REQUIRE_SIG=0; production must keep REQUIRE_SIG=1.
REQUIRE_SIG=0 PORT=3000 npm start
```

| Env | Mokakda |
|---|---|
| `REQUIRE_SIG` | Default `1`: require the official Android signing-certificate fingerprint (`x-sig`). Set `0` only for local development. This header is a compatibility/tamper signal, not proof against a custom client that spoofs headers. |
| `APK_SIG_ALLOW` | Comma-separated SHA-256 fingerprints of approved Android signing certificates. Required while `REQUIRE_SIG` is 1: there is no default and the server does not start without it (the `SIGNING_CERT_SHA256` secret on GitHub). |
| `ADMIN_ORIGINS` | Comma-separated exact origins allowed to call the admin API from a browser. Empty disables cross-origin browser access; wildcard origins are not enabled. |
| `PORT` | Default `3000` |
| `DATA_KEY` | Any long secret. Chats, contacts, calls and statuses saved on this server are encrypted with it (AES-256). Keep it safe: if you lose it that saved data cannot be read. Required. `setup.sh` makes one on a new, empty server. Older servers may have it in the file `.vidro-datakey` next to the sessions folder instead - back that up too. |
| `ADMIN_TOOLS_FILE` | Where the admin's "tool off" switches are saved (default: `vidro-tools-off.json` next to the sessions folder). |
| `TRUST_PROXY` | Set to `1` behind Cloudflare Tunnel / Caddy / Nginx, so wrong-token blocking works per real IP. |
| `SESSIONS_DIR` | Users la link wela inna data save wena folder eka (default `./sessions`). **Delete karanna epa**, delete kaloth okkotama aye link karanna wenawa. |
| `ADMIN_KEY` | Admin panel eke **Bots** tab eke danna one key eka. Meken bots okkoma balanna, off/on karanna puluwan. |
| `YTDLP_PATH` | yt-dlp eka PATH eke nathnam eke path eka (TikTok/IG/FB downloads walata). Docker image eke dan thiyenawa. |
| `YT_COOKIES` | Optional. cookies.txt of a spare Google account, only when YouTube asks the server to sign in (`tools/vps.sh cookies FILE`). |
| `GALLERYDL_PATH` | Optional. gallery-dl, a backup for TikTok photo posts. |
| `PUBLIC_URL` | Optional. The server's https address, when the proxy does not pass the real Host header. |
| `MAX_SESSIONS` | Ekama welawe run wena bots keeyada (default 100). Ekka bot ekakata RAM ~40–80MB witharai yanne. |

Docker: `docker build -t zanebot . && docker run -d -p 3000:3000 -e REQUIRE_SIG=1 -v zanebot:/data zanebot`

## Host karanna one widiha

- Node 20+ thiyenna one, **24/7 run wenna one** (sleep wena free hosts walata bots disconnect wenawa).
- `sessions` folder eka restart unath nathi wenne nathi disk ekaka thiyenna one.
- App eka `https://` URL ekak witharai bara ganne. VPS ekaka nam domain ekak + Caddy/Nginx (free SSL) danna.
- Admin panel eka වෙන domain ekakin run wenawanam `/etc/ms-bot.env` eke `ADMIN_ORIGINS=https://your-exact-admin-domain` set karala service restart karanna. `*` use karanna epa.

## Phone key

Wallet, Freefire, payments, support, gifts, invites, rewards, bot keys and linking need the headers `x-device` (phone id) and `x-dev-key` (that phone's secret key), see `devices.js`. Logins go in `x-number` + `x-token`, never in the address.

## App eka connect karanna

The Android app configures only the public HTTPS server URL. Do not put shared server secrets in Flutter/Kotlin code or APK assets.

## API (app eka use karana ewa)

| Method | Path | Body / query | Response |
|---|---|---|---|
| GET | `/api/info` | – | bot name, version, founder, `auto` features, command `groups` |
| POST | `/api/pair` | `{number}` | `{status:"pairing", code, token, expiresIn}` |
| GET | `/api/status` | `?number&token` | `{status, uptime, name, settings}` |
| POST | `/api/settings` | `{number, token, key, value}` | `{ok, settings}` – key is an `auto` key or a command group key; `false` also blocks it in WhatsApp |
| POST | `/api/logout` | `{number, token}` | `{ok}` |

APK ekata shared secret ekak embed karanne naha (APK ekak athule thiyena key ekak extract karanna puluwan). Sensitive WhatsApp/Telegram routes user-specific random session tokens verify karanawa; admin routes wenama `ADMIN_KEY` ekak verify karanawa. Production API requests official release certificate fingerprint allow-list ekata match wenna one, namuth `x-sig` header eka public/client-reported value ekak nisa eka thaniyama authentication ekak nowe. `x-integrity` flags telemetry hints pamanai; authorization/block decisions walata use karanne naha. Global per-IP request limits saha sensitive-route limits dekam thiyenawa.

Bot name, founder, sticker pack wage ewa `config.js` eke, quiz / truth / dare / app eke switches / command list eka `data.js` eke wenas karanna puluwan.

## Telegram bots

Me server ekama Telegram bots run karanawa (official Bot API, ban risk naha).
User @BotFather eken bot ekak hadala token eka app eke paste karanawa → server eka bot eka run karanawa →
app eke "Open @bot" tap karama Telegram eke Start obuwama e user bot eke owner wenawa.

| Method | Path | Body / query | Response |
|---|---|---|---|
| POST | `/api/tg/link` | `{botToken}` | `{id, username, name, token, claimLink}` |
| GET | `/api/tg/status` | `?id&token` | `{status, username, name, owner, claimLink, uptime, settings}` |
| POST | `/api/tg/settings` | `{id, token, key, value}` | `{ok, settings}` |
| POST | `/api/tg/logout` | `{id, token}` | `{ok}` |

Bot tokens save wenne `TG_DIR` (default `./tg-sessions`) eke. Eka private thiyaganna.

### Telegram bot features

Social downloads (TikTok/IG/FB + auto link download), inline search (`@bot song name` – BotFather eke `/setinline` on karanna one),
button menu, captcha, filters & notes, custom welcome & rules, broadcast & stats.

App API: `POST /api/tg/texts {id, token, welcome, rules}`, `POST /api/tg/broadcast {id, token, text, target: all|users|groups}`.

## Admin API (admin panel → Bots tab)

Header: `x-admin-key: <ADMIN_KEY>` or a phone's own password (`tools/vps.sh adminphone`)

| Method | Path | Body | |
|---|---|---|---|
| GET | `/admin/bots` | – | WhatsApp + Telegram bots okkoma, status, users, totals |
| POST | `/admin/bot` | `{kind: "wa"\|"tg", id, action: "disable"\|"enable"\|"remove"}` | Off karoth login eka thiyenawa, aye on karama user ta kisi deyak karanna one naha |

## WhatsApp bot plans (1 day free, then a bot key)

- New number: the user watches a few rewarded ads (`TRIAL_ADS`, default 3; Game ID from the license admin panel → Free keys), then the bot works free for 24 hours from the moment it connects. One free day per number and per phone.
- 1 hour before the end the bot sends a reminder in WhatsApp; at the end it sends "Your bot is now offline" with the plans and goes offline.
- Plans and prices: admin panel → Bots → **Plans and prices**. The app shows them with a Buy button (opens WhatsApp to the owner).
- After that the bot pauses (the login is kept) and the app asks for a **bot key**.
- Make keys in the admin panel → **Bots → Bot keys** (1 day to 1 year). The user enters it in the app; the days are added.
- Admin panel can also **Add days** to any bot.
- Owner number (`config.js` → `FOUNDER.number`) is always free. More free numbers: `FREE_NUMBERS=9471...,9477...`
- Data file: `PLANS_FILE` (default `./plans.json`). **Do not delete it**, or everyone gets a new free day.
- Telegram bots are free.

| Method | Path | Body | |
|---|---|---|---|
| POST | `/api/redeem` | `{number, key}` | adds the key's days |
| POST | `/api/trial/start`, `/api/trial/claim` | `{number, did}` | free day after the ads |
| GET | `/api/offers` | – | plans and prices |
| GET/POST | `/admin/offers` | POST `{offers:[{name,days,price}]}` | edit plans |
| GET/POST | `/admin/botkeys` | POST `{days, count, note}` | list / make keys |
| POST | `/admin/botkeys/delete` | `{key}` | delete an unused key |
| POST | `/admin/bot` | `{kind:"wa", id, action:"adddays", days}` | add days to a bot |

## Bot tools (app → Bots → WhatsApp Bot → Tools)

- **Busy mode:** private chats get your busy message (once every 30 minutes per person).
- **Auto replies:** "when someone says X, reply Y" (up to 50). A word also matches inside a sentence. Private chats only.
- **Scheduled messages:** the bot sends a message from your WhatsApp at a chosen time (checked every 20 s; skipped if more than 6 h late).
- **Call reminders** live only in the app (alarm + "Call now"), not on the server.

| Method | Path | Body | |
|---|---|---|---|
| GET/POST | `/api/tools` | `{number, token, busy, busyText, replies:[{k,r}]}` | read / save |
| POST | `/api/schedule` | `{number, token, to, text, at}` or `{number, token, delete:id}` | add / delete |
