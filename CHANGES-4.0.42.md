# 4.0.42 (576)

Fixes
- Build error in sound_sticker_page.dart (a const with a translated text) that stopped 4.0.39 - 4.0.41 from building.
- Chat list shows the real ticks (one, two, blue). It always drew one tick before. Ticks can not go back any more.
- Copy: holding any message (text, photo, voice, file) opens the menu with Copy / Select a part / Save. Deleted messages and statuses can be copied too.
- Voice message: live sound bars from the microphone, blinking dot, moving ring.

New (Pro by default, every one can be switched in Shamar > Tools)
- Spy tools: Secret message, Hidden message in photo, Self-destruct message, Hacker prank, Password toolkit.
- Bulk message: only people who wrote before, 50 a run, 100 a day, 5 second countdown with Cancel, warning, Stop.
- WhatsApp commands: .lock .unlock .hide .reveal .boom .prank

Look
- New flow (header, steps, cards that open) for Tools, WhatsApp, Telegram, Discord and Freefire.

Server: new file server/bot/spytools.js. New package in the app: crypto.
