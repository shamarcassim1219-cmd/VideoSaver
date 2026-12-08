# VIDRO-MD bot server

Vidro app eke **Settings → WhatsApp Bot** eka wada karanne me server eken.
User app eke number eka gahuwama server eka WhatsApp eken pairing code ekak aran app ekata denawa.
User eka WhatsApp eke gahuwama e kenage bot eka me server eke 24/7 run wenawa.

## Run karana widiya

```bash
cd whatsapp-bot-server
npm install
APP_KEY=oyage-secret-ekak PORT=3000 npm start
```

| Env | Mokakda |
|---|---|
| `APP_KEY` | App eke `Bot.kt` → `APP_KEY` ekama danna. Nathnam kawuruth API eka use karanna puluwan. |
| `PORT` | Default `3000` |
| `SESSIONS_DIR` | Users la link wela inna data save wena folder eka (default `./sessions`). **Delete karanna epa**, delete kaloth okkotama aye link karanna wenawa. |
| `MAX_SESSIONS` | Ekama welawe run wena bots keeyada (default 100). Ekka bot ekakata RAM ~40–80MB witharai yanne. |

Docker: `docker build -t vidro-md . && docker run -d -p 3000:3000 -e APP_KEY=... -v vidro-md:/data vidro-md`

## Host karanna one widiha

- Node 20+ thiyenna one, **24/7 run wenna one** (sleep wena free hosts walata bots disconnect wenawa).
- `sessions` folder eka restart unath nathi wenne nathi disk ekaka thiyenna one.
- App eka `https://` URL ekak witharai bara ganne. VPS ekaka nam domain ekak + Caddy/Nginx (free SSL) danna.

## App eka connect karanna

`app/src/main/java/com/shamar/videosaver/Bot.kt`:

```kotlin
const val SERVER = "https://oyage-bot-server.com"
const val APP_KEY = "oyage-secret-ekak"
```

## API (app eka use karana ewa)

| Method | Path | Body / query | Response |
|---|---|---|---|
| GET | `/api/info` | – | bot name, version, founder, `auto` features, command `groups` |
| POST | `/api/pair` | `{number}` | `{status:"pairing", code, token, expiresIn}` |
| GET | `/api/status` | `?number&token` | `{status, uptime, name, settings}` |
| POST | `/api/settings` | `{number, token, key, value}` | `{ok, settings}` – key is an `auto` key or a command group key; `false` also blocks it in WhatsApp |
| POST | `/api/logout` | `{number, token}` | `{ok}` |

Hama request ekakama `x-app-key` header eka one. `token` eka pair weddi witharai labenne, eka thiyena kenata witharai e bot eka control karanna puluwan.

Bot name, founder, sticker pack wage ewa `config.js` eke, quiz / truth / dare / app eke switches / command list eka `data.js` eke wenas karanna puluwan.
