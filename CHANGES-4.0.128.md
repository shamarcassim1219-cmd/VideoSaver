# 4.0.128 (server + app) - Bots tiles, brand icons, team name

- Bots page: Material icons (font_awesome_flutter was removed: it breaks the current Flutter build) on the tiles, the bot card and the link form;
  all three tiles carry the PRO label.
- Plan ended: the green "+" on the bot card is hidden (the "Buy a plan" card is the way back).
- The team name "ZENTRIX TEAM" is now "Local Team" everywhere: app screens and strings (English, Sinhala, Singlish), splash,
  settings, support chat, push notification channel names, server messages, sticker pack author, README.
- Not changed: the admin app (separate repo) and any text that only lives on the server host (e.g. config saved in files).
- The Dart changes were reviewed by reading only (no Flutter SDK here), please build once.
