#!/usr/bin/env bash
# Download tools for the bots (yt-dlp, gallery-dl). Run as root by setup.sh and by "tools/vps.sh update". Safe to run again.
# They live in /opt/ms-bot/tools and belong to the msbot user, so the server can update them by itself twice a day
# (the old /usr/local/bin/yt-dlp belonged to root, so the server's own update never worked).
set -uo pipefail
T=/opt/ms-bot/tools
ENV_FILE=/etc/ms-bot.env
# Everything in that folder can be changed by the bot's own user, so root only writes the settings file: the rest is done as msbot.
as() { runuser -u msbot -- env HOME=/opt/ms-bot/.npm-home PATH="$PATH" "$@"; }
[ -L "$T" ] && rm -f "$T"
as mkdir -p "$T" /opt/ms-bot/.npm-home 2>/dev/null || { mkdir -p "$T" /opt/ms-bot/.npm-home; chown -h msbot:msbot "$T" /opt/ms-bot/.npm-home; }
chown -R -h msbot:msbot "$T"
cd /

set_env() { sed -i "/^$1=/d" "$ENV_FILE"; printf '%s=%s\n' "$1" "$2" >> "$ENV_FILE"; }

echo "==> yt-dlp (nightly: gets YouTube / TikTok fixes first)"
if as bash -c '
  set -e; f="$1/yt-dlp.new"
  curl -fsSL --retry 3 -o "$f" https://github.com/yt-dlp/yt-dlp-nightly-builds/releases/latest/download/yt-dlp_linux
  want=$(curl -fsSL --retry 3 https://github.com/yt-dlp/yt-dlp-nightly-builds/releases/latest/download/SHA2-256SUMS | awk "\$2==\"yt-dlp_linux\"{print \$1}")
  [ -n "$want" ]; echo "$want  $f" | sha256sum -c --status
  chmod +x "$f"; "$f" --version >/dev/null 2>&1; mv -f "$f" "$1/yt-dlp"' _ "$T"; then :
else
  as rm -f "$T/yt-dlp.new"
  echo "!! Could not get the new yt-dlp, keeping the old one"
fi
if [ -x "$T/yt-dlp" ]; then
  echo "   yt-dlp $(as "$T/yt-dlp" --version)"
  set_env YTDLP_PATH "$T/yt-dlp"
  rm -f /etc/cron.daily/yt-dlp-update
fi

echo "==> gallery-dl (backup for TikTok photo posts)"
export DEBIAN_FRONTEND=noninteractive
python3 -c 'import ensurepip' 2>/dev/null || { apt-get update -y -q; apt-get install -y -q python3-venv; } >/dev/null 2>&1
if { [ -x "$T/py/bin/python" ] || as python3 -m venv "$T/py"; } && as "$T/py/bin/python" -m pip install -q -U gallery-dl; then
  echo "   gallery-dl $(as "$T/py/bin/gallery-dl" --version)"
  set_env GALLERYDL_PATH "$T/py/bin/gallery-dl"
else
  echo "!! gallery-dl was not installed (the other TikTok ways still work)"
fi

echo "==> Photo model (.hd / .enhance makes blurred photos clear)"
if [ -x "$T/py/bin/python" ] && as "$T/py/bin/python" -m pip install -q -U numpy onnxruntime && as "$T/py/bin/python" /opt/ms-bot/app/enhance.py check >/dev/null; then
  as "$T/py/bin/python" /opt/ms-bot/app/enhance.py setup "$T/models" | sed 's/^/   /' || echo "!! The big photo model was not downloaded: the small one is used"
else
  echo "!! onnxruntime was not installed: .hd only sharpens, as before"
fi

echo "==> Somebody who tries SSH passwords has to wait"
if ! command -v fail2ban-server >/dev/null; then
  { apt-get install -y -q -o DPkg::Lock::Timeout=120 fail2ban || { apt-get update -y -q; apt-get install -y -q -o DPkg::Lock::Timeout=120 fail2ban; }; } >/dev/null 2>&1
fi
if command -v fail2ban-server >/dev/null; then
  mkdir -p /etc/fail2ban/jail.d
  printf '[DEFAULT]\nignoreip = 127.0.0.1/8 ::1\nbantime = 30m\nbantime.increment = true\nbantime.maxtime = 24h\nfindtime = 10m\nmaxretry = 8\n\n[sshd]\nenabled = true\nbackend = systemd\n' > /etc/fail2ban/jail.d/zonara.conf
  systemctl enable fail2ban >/dev/null 2>&1; systemctl restart fail2ban >/dev/null 2>&1
  sleep 2; systemctl is-active --quiet fail2ban && echo "   on" || echo "!! fail2ban did not start"
else echo "!! fail2ban was not installed"; fi
chown -R -h msbot:msbot "$T"
chmod 600 "$ENV_FILE"
exit 0
