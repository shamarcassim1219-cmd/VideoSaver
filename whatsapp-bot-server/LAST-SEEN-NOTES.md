# Last Seen presence tracking

The Android app's **Last Seen** screen uses the authenticated `GET /api/presence` and `POST /api/presence` endpoints.

- The server subscribes to presence for up to 250 recent private contacts/chats and can subscribe to a selected known contact from the app.
- It stores only `available` / `unavailable` transitions actually delivered by WhatsApp, in the account's `presence.json` file through the existing encrypted storage helper.
- Timeline times are when the linked bot received a WhatsApp presence update. They are not guaranteed to be the exact moment a person changed state. WhatsApp may withhold presence because of privacy settings, contact relationship, connection gaps, or protocol limits.
- A reconnect marks live state as unknown until a fresh update arrives; old green Online state is not carried across a connection gap.
- The bot's own presence behavior is unchanged: `markOnlineOnConnect: false` and the existing `unavailable` update after send/read operations remain in place. Contact presence subscriptions do not call `sendPresenceUpdate('available')` for the bot.

Deploy the updated `whatsapp-bot-server/bot.js` and `whatsapp-bot-server/server.js` to the bot host as well as building the updated Android app. Updating only the APK will call an endpoint the old server does not have.
