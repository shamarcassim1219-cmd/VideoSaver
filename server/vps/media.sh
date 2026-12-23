#!/usr/bin/env bash
# Download tools for the bots (yt-dlp, gallery-dl). Run as root by setup.sh and by "tools/vps.sh update". Safe to run again.
# They live in /opt/ms-bot/tools and belong to the msbot user, so the server can update them by itself twice a day
# (the old /usr/local/bin/yt-dlp belonged to root, so the server's own update never worked).
set -uo pipefail
T=/opt/ms-bot/tools
ENV_FILE=/etc/ms-bot.env
mkdir -p "$T"

set_env() { sed -i "/^$1=/d" "$ENV_FILE"; printf '%s=%s\n' "$1" "$2" >> "$ENV_FILE"; }

echo "==> yt-dlp (nightly: gets YouTube / TikTok fixes first)"
if curl -fsSL --retry 3 -o "$T/yt-dlp.new" https://github.com/yt-dlp/yt-dlp-nightly-builds/releases/latest/download/yt-dlp_linux \
  && want=$(curl -fsSL --retry 3 https://github.com/yt-dlp/yt-dlp-nightly-builds/releases/latest/download/SHA2-256SUMS | awk '$2=="yt-dlp_linux"{print $1}') \
  && [ -n "$want" ] && echo "$want  $T/yt-dlp.new" | sha256sum -c --status \
  && chmod +x "$T/yt-dlp.new" && "$T/yt-dlp.new" --version >/dev/null 2>&1; then
  mv -f "$T/yt-dlp.new" "$T/yt-dlp"
else
  rm -f "$T/yt-dlp.new"
  echo "!! Could not get the new yt-dlp, keeping the old one"
fi
if [ -x "$T/yt-dlp" ]; then
  echo "   yt-dlp $("$T/yt-dlp" --version)"
  set_env YTDLP_PATH "$T/yt-dlp"
  rm -f /etc/cron.daily/yt-dlp-update
fi

echo "==> gallery-dl (backup for TikTok photo posts)"
export DEBIAN_FRONTEND=noninteractive
python3 -c 'import ensurepip' 2>/dev/null || { apt-get update -y -q; apt-get install -y -q python3-venv; } >/dev/null 2>&1
if { [ -x "$T/py/bin/python" ] || python3 -m venv "$T/py"; } && "$T/py/bin/python" -m pip install -q -U gallery-dl; then
  echo "   gallery-dl $("$T/py/bin/gallery-dl" --version)"
  set_env GALLERYDL_PATH "$T/py/bin/gallery-dl"
else
  echo "!! gallery-dl was not installed (the other TikTok ways still work)"
fi

echo "==> Photo model (.hd / .enhance makes blurred photos clear)"
if [ -x "$T/py/bin/python" ] && "$T/py/bin/python" -m pip install -q -U numpy onnxruntime && "$T/py/bin/python" /opt/ms-bot/app/enhance.py check >/dev/null; then
  "$T/py/bin/python" /opt/ms-bot/app/enhance.py setup "$T/models" | sed 's/^/   /' || echo "!! The big photo model was not downloaded: the small one is used"
else
  echo "!! onnxruntime was not installed: .hd only sharpens, as before"
fi
chown -R msbot:msbot "$T"
chmod 600 "$ENV_FILE"
exit 0
