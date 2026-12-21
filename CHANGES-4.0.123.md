# 4.0.123 (server + app)

- Payment requests, help messages and reports go to the Shamar app only. No WhatsApp message is sent by any bot for them.
  The "payment approved" WhatsApp message to the user's own chat is removed too (the app notification stays).
- Auto-join links: every connected number (special numbers too) joins the admin links. A failed join is retried
  (3 tries, again 5 minutes after connecting, again on the next connect). Only "already in" / expired / revoked links are
  marked as done. Saving links in the admin app makes all connected bots try the new links.
- On first connect the user's own chat gets ONLY "Thank you for choosing our servers". No menu, no photo, no language
  question, and no "bot just connected" message to admin numbers. Users type .menu themselves.
- Admin "reset by old number": /admin/device/free with {number} finds every phone that used that number (any format,
  also phones that used all 3 links), frees the phone only (bot and plan stay) and gives 3 fresh resets.
- Pairing screen: the text next to the "I agree" box is now just "I agree"; the Terms and Conditions button stays.
