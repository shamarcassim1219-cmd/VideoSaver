# Security patch notes — Zanebot 4.0.98 (source hardening)

Builds on the 4.0.97 round below (Android signing, email OTP) with a second pass: encrypted WhatsApp
session storage, a mandatory/verified `DATA_KEY`, an IP-spoofing rate-limit bypass fix, an SSRF guard on
every outbound fetch the bot server makes, Android manifest hardening, an unauthenticated push-test endpoint
fix, and GitHub Actions pinned to commit SHAs. See "WhatsApp session files", "Admin access...", "Network /
request hardening", "Android app", "Firebase API key", and "CI supply chain" below.

## Android release signing

- CI no longer signs release APKs with Android's publicly-known debug keystore/password.
- The release workflow requires four private keystore secrets plus the expected SHA-256 certificate fingerprint:
  `SIGNING_KEYSTORE_B64`, `SIGNING_STORE_PASSWORD`, `SIGNING_KEY_ALIAS`, `SIGNING_KEY_PASSWORD`, and `SIGNING_CERT_SHA256`.
- The workflow configures Gradle's release signing config, then checks the produced APK certificate against `SIGNING_CERT_SHA256`.
- The keystore and `android/key.properties` are not committed or included in release artifacts.
- The backend no longer has a hard-coded old certificate fingerprint fallback. Production must explicitly set `APK_SIG_ALLOW`.

**Important compatibility warning:** changing the signing certificate means Android will not install this APK as an in-place update over an app signed with the old certificate. Users may need to uninstall the old app first (which can remove local app data) unless a supported Android signing-key upgrade/lineage is implemented. Do not rotate the signing key until you have backed up the existing keystore and planned the migration. Keep the exact same package ID and version lineage.

## Email OTP hardening

- OTP issuance/resend endpoints fail closed with HTTP 503 unless Brevo is configured with `EMAIL_PROVIDER=brevo`, `EMAIL_API_KEY`, and a valid `EMAIL_FROM`.
- There is no manual/admin-readable OTP fallback.
- Admin account listing no longer returns OTP values.
- Brevo requests have a 10-second timeout; API key remains server-side in `/etc/ms-bot.env`.
- OTP values are HMAC-SHA256 hashed in the account database using the server-only Brevo API key as a pepper; the raw code exists only in memory long enough to send the email.
- Rotating the Brevo API key invalidates any outstanding OTPs, which users can request again.
- OTP codes are never written to process logs. Generic email failure responses are returned when delivery fails.
- Configure a verified sender address/domain with Brevo before enabling signup, login OTP, or password-reset OTP.

## Required GitHub Actions secrets

Set these in GitHub repository → Settings → Secrets and variables → Actions:

1. `SIGNING_KEYSTORE_B64`: base64 of the private release `.jks`/`.keystore` file (single-line base64).
2. `SIGNING_STORE_PASSWORD`: keystore password.
3. `SIGNING_KEY_ALIAS`: key alias inside the keystore.
4. `SIGNING_KEY_PASSWORD`: private-key password.
5. `SIGNING_CERT_SHA256`: SHA-256 certificate fingerprint (hex; colons optional).

Never paste the keystore or passwords into chat or commit them to Git. Keep an offline backup of the keystore: losing it can prevent future Android updates.

## Required VPS environment

Set these in `/etc/ms-bot.env` (permissions `0600`):

- `REQUIRE_SIG=1`
- `APK_SIG_ALLOW=<exact SHA-256 fingerprint from the release signing certificate>`
- `EMAIL_PROVIDER=brevo`
- `EMAIL_API_KEY=<Brevo API key>`
- `EMAIL_FROM=<sender address verified in Brevo>`
- `EMAIL_FROM_NAME=Zanebot`

The server intentionally refuses to start with `REQUIRE_SIG=1` and no valid `APK_SIG_ALLOW`. Configure the new fingerprint before restarting/deploying the backend.

## WhatsApp session files, DATA_KEY (required now)

- `creds.json` and every other Baileys session file (`session-*.json`, `sender-key-*.json`,
  `app-state-sync-key-*.json`, ...) are now AES-256-GCM encrypted at rest (`server/bot/wa-authstate.js`),
  not plain JSON. Anyone with filesystem or backup access to the sessions folder previously got a
  ready-to-use copy of a linked WhatsApp login; they now get ciphertext.
- `DATA_KEY` is now **required**. The server refuses to start (`requireDataKey()` in `vault.js`) if it is
  unset, instead of the old behaviour of silently generating a new random key on disk whenever one
  happened to be missing - which quietly made all previously-encrypted data unreadable.
- The server also refuses to start if `DATA_KEY` does not match the key existing encrypted data on this
  machine was saved under (checked via a small marker file next to the sessions folder), instead of
  silently treating that data as absent and overwriting it with blank state on the first write.
- Keep `DATA_KEY` with your backups, exactly like `SIGNING_CERT_SHA256` and the Brevo API key - there is
  no recovery if it's lost, by design.
- Old plain-JSON session/account files from before this change are still read once, and are re-saved
  encrypted the next time each one is written (no manual migration step).

## Admin access to a linked WhatsApp account's chats and media

`/admin/chat-access/*` can show an admin (anyone with `ADMIN_KEY`) a linked number's chats, messages and
media once `chatAccessConsent.granted` is `true` on that account. **This patch does not change how that
flag gets set.** If it is still being set automatically whenever a number finishes linking (rather than
from an explicit, visible action the phone's own user takes and can see/revoke), that is a product/consent
decision, not a bug this hardening pass covers - encrypting the files at rest (above) does not change who
the running server will show this data to. Treat `ADMIN_KEY` accordingly: anyone who has it can read any
consented account's WhatsApp content while that account's bot is online.

## Network / request hardening

- **IP detection (`server.js`):** fixed a rate-limit bypass where, behind `TRUST_PROXY`, the server trusted
  the *first* entry of `X-Forwarded-For` - a value the client itself controls - instead of the last entry
  (the one a standard reverse proxy appends). Every IP-keyed limit (login, OTP, pairing, admin-auth lockout)
  was bypassable by sending a different fake `X-Forwarded-For` per request. `cf-connecting-ip` (Cloudflare
  Tunnel) is unaffected by this - it was already a single trustworthy value - and remains preferred when set.
- **SSRF guard (`server/bot/social.js`):** every outbound fetch this server makes on a user's behalf - the
  link they sent, tikwm.com's API response (a third-party service; its JSON is not TikTok's own data and
  was previously fetched with no restriction at all), and every redirect hop while resolving a short link -
  now has its hostname resolved and checked before connecting, rejecting loopback, link-local (including
  the `169.254.169.254` cloud metadata address), private (`10/8`, `172.16/12`, `192.168/16`), and CGNAT
  ranges, for both IPv4 and IPv6. Redirects are followed by the server itself (not left to `fetch`'s default
  auto-follow) so each hop gets the same check, closing a DNS-rebinding/malicious-redirect gap.
  This does **not** cover `yt-dlp`'s or `gallery-dl`'s own networking (they're separate OS processes with
  their own DNS/HTTP stack); if that matters for your deployment, run them under an egress proxy or network
  namespace that enforces the same restriction.
- **`/api/push/test`:** previously had no auth at all - any caller could name an arbitrary device id and
  make that phone buzz with a push notification, repeatedly. Now requires either a signed-in account
  (`x-account-token`) or a linked WhatsApp number+token.

## Android app

- `AndroidManifest.xml`: added `android:allowBackup="false"` (blocks ADB backup, cloud Auto Backup, and
  Android 12+ cross-device data transfer from pulling app data off the device) and
  `android:usesCleartextTraffic="false"` (defence in depth; every server address in `lib/core/config.dart`
  is already `https://`).

## Firebase API key (`android/app/src/main/res/values/firebase.xml`) - action required, not a code change

`google_api_key` / `google_crash_reporting_api_key` ship inside every installed APK, which is normal for
Firebase (it identifies the project, it is not a secret), but it should be **restricted** in Google Cloud
Console so a copy pulled from the APK can't be reused to call Google APIs as this project from somewhere
else:

1. Google Cloud Console -> **APIs & Services -> Credentials** (project `vidro-af822`).
2. Open the API key matching the value in `firebase.xml`.
3. Under **Application restrictions**, choose **Android apps** and add this app's package name
   (`com.shamar.videosaver`) with the release certificate's SHA-1 (not the SHA-256 used for `APK_SIG_ALLOW`/
   `x-sig` - Google Cloud's Android key restriction uses SHA-1).
4. Under **API restrictions**, limit it to the specific Firebase/Google APIs this app actually calls
   (Firebase Cloud Messaging, Firebase Installations, etc.) rather than leaving it unrestricted.

This can't be done from the source tree - it's a Google Cloud Console setting - so it's listed here as a
follow-up action rather than a diff.

## CI supply chain

`.github/workflows/build.yml`: every third-party GitHub Action is now pinned to the exact commit SHA behind
its version tag (with the tag kept as a trailing comment for readability), e.g.
`actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4` instead of `actions/checkout@v4`. A tag can
be moved by whoever controls that repository (or, for third-party actions, by an attacker who compromises
it) to point at different code without the version string in this file ever changing; a commit SHA cannot be
silently repointed. Re-resolve and update the SHA (and re-review the action's source) when deliberately
upgrading to a newer tagged version - don't just bump the comment.

## Limits

The `x-sig` header is still a client-reported certificate fingerprint. It is useful for compatibility/tamper filtering but is not cryptographic app attestation: a modified client can spoof it. For stronger runtime/device integrity, integrate Google Play Integrity API with server-side token verification and a Play-distributed app. This patch does not claim Play Integrity attestation.

The ZIP contains source changes only. It has not been built into a signed APK, deployed to the VPS, or tested against live Brevo credentials.
