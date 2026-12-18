# Zanebot (Flutter)

Video downloader + WhatsApp / Telegram bots. Made by ZANTRIX TEAM.
Package `com.shamar.videosaver` (same as the old Kotlin app, so phones update and keys stay on the same phone).

## Phases
1. **2.9.3:** Last seen screen added to Tools (online / offline list, history, track on/off, watch a contact, notify when online). **2.9.1:** opening a chat in the app no longer sends a WhatsApp "seen" (blue tick); save photos / videos / files from a chat. **2.1.0:** no app license key; Bots tab: link WhatsApp (2-day free trial, one number per phone), buy a plan with bank slip + reference number; Report a problem + Help chat in the app; About page. **2.0.1:** Zanebot icon, test pre-releases. **2.0.0:** key login, live key countdown, home, settings, language (app + bot), support, logout, update notifications ✅
2. Video downloader (yt-dlp plugin), Downloads list, player
3. Auto update, Unity Ads (set from admin), free trial
4. Bots: WhatsApp (Automatic / Tools / Commands) + Telegram, bot server on the VPS
5. Flutter admin panel

## Where the code lives
Branch **`flutter`** of the `VideoSaver` repo. The old Kotlin app stays on `main` until 2.0 is ready,
so users are not sent an update yet.

From Termux: `~/zanebot-push.sh "what changed"` (first time: see tools/termux-push.sh).

## Build
GitHub Actions builds a test APK on every push to `flutter` (Actions → **Build Zanebot (Flutter)** → **zanebot-apk**).
No release is published from this branch.

Only our own files are in the repo. Actions runs `flutter create` to add the rest of the Android project,
then adds Firebase Messaging for update notifications.

## Update notifications (FCM)
Firebase project `vidro-af822`, topic `updates`, same data-only message as the old app
(`type=update, code, name, notes, url`). Shown only when `code` is above the installed versionCode (2.0.0 = 300).

## Signing
Every build is signed with a private release keystore, kept ONLY in the GitHub secret `SIGNING_KEYSTORE_B64`
(never in the repo). The build stops if the produced APK's certificate does not match `SIGNING_CERT_SHA256`
(see `SECURITY-PATCH-NOTES.md`) - there is no hard-coded fingerprint here, so it can't go stale like this
paragraph once did.

This keystore should be **Zanebot's own**, not shared with any other app (the old Vidro / ZEN Admin keystore
mentioned in earlier versions of this file). Reusing one keystore across unrelated apps means a compromise of
either one exposes both; it buys nothing here since Zanebot already has its own package ID. `SECURITY-PATCH-NOTES.md`
has the required secrets and what changes for anyone updating from a build signed with the old shared key.

## Server addresses
`lib/core/config.dart`

## Bot server (VPS)
Code: `server/bot` (Node, Baileys). VPS: PXN / Linode, Ubuntu 24.04, `172.104.33.220`.
It runs as the `ms-bot` systemd service; settings in `/etc/ms-bot.env`; data in `/opt/ms-bot/data`.
`bot.handloom.online` reaches it through the same Cloudflare tunnel the phone used (no ports open but SSH).

From Termux:
```
~/zanebot-repo/tools/vps.sh key       # once
~/zanebot-repo/tools/vps.sh deploy    # once
~/zanebot-repo/tools/vps.sh migrate   # once: moves the bots from the phone
~/zanebot-repo/tools/vps.sh update    # after changing server/bot
~/zanebot-repo/tools/vps.sh logs
```
