# 4.0.125 (server + app) - cleanup

- Removed code nothing uses: `hubAutoMenu`, `tellOwner`, the admin "notify numbers" list (`/admin/notify`, `getNotifyNumbers`,
  `setNotifyNumbers`), 4 unused imports in bot.js, and unused exports (`HUB_COMMANDS`, `archiveDir`, `isSecureFile`,
  `MAX_DEVICE_RESETS`).
- Removed 15 language strings no screen uses.
- accounts.js: a token lookup no longer scans every account on each request (token hash -> email index, still re-checked
  against the account, expiry and logout behave the same). Tokens are stored hashed and expire after 90 days, and deleting an
  account needs the password (or DELETE for Google accounts): both were already in 4.0.122.
- Tested with node: device reset by number (any number format, phone that used all 3 links) and token lookup
  (valid, legacy upgrade, expired, wrong).
- The Dart changes were reviewed by diff only (no Flutter SDK here), please build once.
