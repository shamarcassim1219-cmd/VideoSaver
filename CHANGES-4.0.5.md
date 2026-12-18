# 4.0.5 (server + app) - Sound sticker: choose the clip, sound from a gallery video

- Pick a video, then choose where the sticker clip starts and how long it is (1-8 s). With "Video" sound, the same part of the video gives the sound.
- Sound "Phone" now asks: Files (audio) or Gallery (a video - its sound is taken). The sticker itself is always silent.
- Server: soundsticker.js takes clipStart / clipLen (clamped to the video length); server.js and bot.js pass them on.
- The Dart changes were reviewed by reading only (no Flutter SDK here), please build once.
