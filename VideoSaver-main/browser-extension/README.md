# VideoSaver browser extension (YouTube)

Needs 2 parts: the extension + the small local helper (the helper runs yt-dlp, because YouTube
cannot be downloaded from inside an extension any more).

1. PC: `pip install -U yt-dlp` and install ffmpeg (needed to merge video+audio).
2. Run the helper:  `python browser-extension/helper/helper.py`  (keep the window open)
3. Chrome/Edge: chrome://extensions -> Developer mode -> Load unpacked -> pick `browser-extension/extension`
   Firefox: about:debugging -> This Firefox -> Load Temporary Add-on -> pick `extension/manifest.json`
3b. Click the extension icon and enter your license key (from the admin panel: see ../license-server/README.md).
4. Open a YouTube video -> click the extension icon (or the blue Download button bottom-right).
Files are saved in ~/Downloads/VideoSaver.
