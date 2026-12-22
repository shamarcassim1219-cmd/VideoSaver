# 4.0.7 (server + app) - Sound sticker: sound-effect library

- New "Library" sound source (the default): a searchable list of sound effects kept on the bot server, with a play button to
  preview each one and a tap to choose it. Works like WhatsApp's "Add sound" list.
- Server: audio files (mp3, ogg, opus, m4a, aac, wav) in the folder SFX_DIR (default ./sounds next to server.js) are the library.
  Sub-folders are categories (two levels). New routes /api/soundsticker/sfx (list) and /api/soundsticker/sfxfile (the file),
  and the send route takes "sfx". File names become the sound names (evil_laugh.mp3 -> "evil laugh"). Max 10 MB per file.
- The sounds themselves are NOT in the repo: add them to the server folder (see the notes in the chat).
- The Dart changes were reviewed by reading only (no Flutter SDK here), please build once.
