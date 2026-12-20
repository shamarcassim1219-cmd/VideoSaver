# 4.0.14 (server only) - bots: photo posts come as ONE video (photos + sound)

- A TikTok photo post (slideshow) sent to the WhatsApp or Telegram bot used to arrive as the photos and, after them, the sound as a
  separate audio message. Now the bot joins them into ONE video, the way TikTok plays the post: 1080x1920, a new photo every
  3 seconds, the sound plays to its end (long sounds keep going, short ones loop the photos). Same one-video answer for the .dl / .tiktok commands and for a pasted link.
- Only when the post has a sound. Photo posts without a sound (Facebook / Instagram photos) still arrive as photos.
- If the video cannot be made (ffmpeg problem, or it would be over 49 MB), the bot falls back to the old way: photos first, the sound after.
- Files: server/bot/social.js, server/bot/slideshow.js (renderSlideshow). The app needs no change. Needs `vps.sh update` (or copy the 2 files) and a restart.
