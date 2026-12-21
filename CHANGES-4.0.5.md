# 4.0.5 (server + app) - Sound sticker: choose the clip, sound from a gallery video

- Pick a video, then choose where the sticker clip starts and how long it is (1-8 s). With "Video" sound, the same part of the video gives the sound.
- Sound "Phone" now asks: Files (audio) or Gallery (a video - its sound is taken). The sticker itself is always silent.
- Server: soundsticker.js takes clipStart / clipLen (clamped to the video length); server.js and bot.js pass them on.
- The Dart changes were reviewed by reading only (no Flutter SDK here), please build once.
- Plan reminders: the server sends an app notification (push) 1 day and 1 hour before a paid plan or the free trial ends (server/bot/plans.js remindersDue, interval in server.js). Each reminder is sent once; extending a plan starts new ones. Needs the push key (fcm) to be on.
