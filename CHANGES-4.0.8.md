# 4.0.8 (app only) - Sound sticker: play the picture, trim both ends

- After you pick a video, tap the picture in step 1 to play it (only the chosen part plays, in a loop). With the "Video" sound, it plays with its sound.
- The two sliders are now one range slider: drag the left end for where the clip starts, the right end for where it stops (0.1 s steps).
  The clip is at least 1 s and at most 8 s; the video jumps to the end you moved so you can see that frame.
- The server needed no change (it already took a start and a length; they can now have decimals).
- The Dart changes were reviewed by reading only (no Flutter SDK here), please build once.
