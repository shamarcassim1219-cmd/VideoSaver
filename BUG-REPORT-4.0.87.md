# Zanebot 4.0.87 - bug audit and fixes (from 4.0.85)

Scope: login / OTP / Google / forgot-password flow (app + server), server request handling, storage.
No bug list was supplied, so these came from reading the code. `node --check` passes on every server file and a
smoke test of the changed account routes passed. The Dart changes were NOT compiled (no Flutter SDK here), so build once.

## Already fixed in the zip (checked, not changed)
- Auth `onDone` silently failing after Gate disposes: `_replaceRoute` in `lib/main.dart` now uses the global `navKey`, no `mounted` guard.

## Fixed now (high to low)
| # | Severity | Where | Problem | Fix |
|---|----------|-------|---------|-----|
| 1 | HIGH | accounts.js `/api/account/register` | Created an account + free trial for any email with no code, bypassing email verification. | Route closed (426). Sign-up only via `/signup/start` + `/signup/verify`. |
| 2 | HIGH | accounts.js `/api/account/google` | `email_verified` from Google tokeninfo is the string `"false"`/`"true"`; `!info.email_verified` accepts `"false"`. | Compare `String(...) !== 'true'`. |
| 3 | MEDIUM | server.js `readBody` | Body over the limit called `req.destroy()`, `end` never fired, promise never resolved: request hung and leaked. | Resolve on oversize / close / error. |
| 4 | MEDIUM | accounts.js `/signup/start` | Same email with a different password inside the 60 s window skipped the cooldown: email-bombing a victim. | Return the "wait" answer while the cooldown runs. |
| 5 | MEDIUM | vault.js `writeSecure` | Non-atomic write: a crash mid-write left a corrupt file, `readSecure` returned the fallback and the next save wiped the data. | Write temp file then rename. |
| 6 | MEDIUM | accounts.js `/change-password` | Other devices stayed logged in after a password change. | Keep only the current token. |
| 7 | MEDIUM | auth_screen.dart Google | Google account cached after logout: could not pick another account. | `signOut()` before `signIn()`. |
| 8 | LOW | server.js `rateLimited` | `pairHits` map never pruned (memory growth). | Prune when over 5000 keys. |
| 9 | LOW | accounts.js | Abandoned `pendingSignups` kept forever. | Drop entries older than 24 h on load. |
| 10 | LOW | signup_otp_screen.dart | After sign-up the phone forgot the token but the server kept it valid. | Revoke via `logoutServer()` (falls back to local logout). |
| 11 | LOW | auth_screen.dart | `setState` without `mounted` when Google was cancelled. | Added `mounted`. |

## Found, NOT changed (needs your decision)
1. HIGH: `signing/vidro.keystore` is in the repo. Anyone with repo access can sign APKs as you. Remove it from git history and keep it only in GitHub Secrets.
2. MEDIUM: `/api/account/delete` needs only the token, not the password or a code.
3. MEDIUM: Session tokens are stored in plain text and never expire; `accountByToken` scans every account on each request. Store a hash, add expiry, index by token.
4. LOW: `/forgot/start` tells whether an email is registered (account enumeration). This is a deliberate choice in the code comments.
5. LOW: CORS is `*` on all routes. Admin is protected by the key, but restrict it if the panel has a fixed origin.
6. LOW: The OTP is logged and shown in the admin panel when `EMAIL_PROVIDER` is unset. Set Brevo env vars in production.
7. INFO: `TRUST_PROXY=1` must stay set behind the tunnel, otherwise all users share one rate-limit bucket (it is set in `vps/setup.sh`).

Deploy note: server files changed (accounts.js, server.js, vault.js), so run `tools/vps.sh update` as well as building the app.

## Round 2 - changes you asked for
| Change | Where | What it does now |
|---|---|---|
| Delete account needs confirmation | settings_screen.dart, account_api.dart, accounts.js `/api/account/delete` | The Delete dialog asks for the password (Google accounts: type DELETE). The server checks it (rate-limited), and the app shows a waiting dialog; "Your account was deleted" appears only after the server confirmed. Wrong password / no network = nothing deleted and an error is shown. |
| Forgot password works for every email | accounts.js `/forgot/start`, `/forgot/verify` | Same answer for any email ("A code was sent"). A real code is emailed ONLY to registered password accounts. Unregistered / Google-only emails get nothing, and their code boxes behave the same (wrong code, 5 tries, lock) so it cannot be used to find out who is registered. No more "No account with this email". |
| Login expires after 1 minute away | main.dart (`SessionWatcher`, Gate), account_api.dart `expireIfIdle`, `touch` | While the app is on screen it stamps "active" every 10 s and when it goes to the background. Coming back (or opening fresh) after more than 1 minute: the session is cleared, the server token is revoked in the background, Google is signed out, and the Log in screen opens with "Your session expired". Change `AccountApi.idleLimit` to adjust. |

Notes:
- Expiry is enforced by the app, and the server token is revoked right away when online. If the phone is offline at that moment the old token stays valid on the server until the next log out.
- Anything that takes the person out of the app for over a minute (e.g. installing an update, a long WhatsApp chat) will also require a new login.
- First launch of this build with an existing login only starts the clock; it does not log out.
- Dart changes are not compiled here. Build once and test: delete with a wrong password, forgot password with an unregistered email, leave the app 70 seconds.

## 4.0.87
- Log in screen: small version label (`v4.0.87`) centered at the very bottom. It reads `Config.appVersion`, which the build workflow sets from `version:` in pubspec.yaml, so it always matches the APK.

## 4.0.88
- Removed the 1-minute idle auto logout (SessionWatcher, `expireIfIdle`, `touch`, `idleLimit`). The login now stays until the person logs out, deletes the account, or the server revokes the token.

## 4.0.89
- Tab switching lag (Bots -> Downloads and others): tabs are built the first time they are opened and kept alive, each in its own `RepaintBoundary`; the Bots tab's 5 s status poll now pauses while another tab is showing (`activeTab` in nav.dart); tapping a tab no longer reads the clipboard (copied links are still picked up when the app comes back to the front); Downloads thumbnails are decoded at small size.

## 4.0.90
- Smooth tab animation: the tab you open fades in and slides ~28 px from the side it is on (260 ms, easeOutCubic). Once finished it adds no extra layers. Change the duration / `28.0` in `_ShellState` (shell.dart) to tune.
