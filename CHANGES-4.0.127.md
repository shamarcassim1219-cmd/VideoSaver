# 4.0.127 (app only) - Bots page flow

- The Bots page now always opens on the big tiles (WhatsApp, Telegram, Discord), also when no number is linked and after
  "Bot unlinked". The old tab picker with the number form on top is gone.
- Tap the WhatsApp tile -> enter the number -> tick "I agree" (Terms & Conditions link is there) -> "Get pairing code" ->
  the code screen -> when WhatsApp is linked, the bot card with the tiles shows, as before.
- A back arrow (and the phone's back button) on the number form goes back to the tiles.
- The Dart changes were reviewed by reading only (no Flutter SDK here), please build once.
