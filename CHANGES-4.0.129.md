# 4.0.129 (app only) - build fix

- The Android build failed in the `file_picker` plugin (it is compiled against Android SDK 34, the current Flutter needs 36).
  The Sound sticker page now picks the phone sound with `file_selector` (Flutter team package) instead. Same screen, same behaviour.
- The Dart change was reviewed by reading only (no Flutter SDK here), please build once.
