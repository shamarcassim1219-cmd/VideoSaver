#!/usr/bin/env bash
# MS BOT server: one-time VPS setup (Ubuntu 24.04, run as root). Safe to run again.
# Normally started by tools/vps.sh deploy from Termux, which uploads the code to /opt/ms-bot/app first.
set -euo pipefail

APP=/opt/ms-bot/app
DATA=/opt/ms-bot/data
ENV_FILE=/etc/ms-bot.env

echo "==> System packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get upgrade -y
apt-get install -y curl ca-certificates gnupg ufw ffmpeg python3 unattended-upgrades

echo "==> Node.js 22"
if ! command -v node >/dev/null || [ "$(node -v | cut -d. -f1 | tr -d v)" -lt 22 ]; then
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
  apt-get install -y nodejs
fi
node -v

echo "==> yt-dlp (latest, kept up to date daily)"
curl -fsSL -o /usr/local/bin/yt-dlp https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_linux
chmod +x /usr/local/bin/yt-dlp
cat > /etc/cron.daily/yt-dlp-update <<'EOF'
#!/bin/sh
/usr/local/bin/yt-dlp -U >/dev/null 2>&1 || true
EOF
chmod +x /etc/cron.daily/yt-dlp-update

echo "==> cloudflared (keeps bot.handloom.online working through the same tunnel)"
if ! command -v cloudflared >/dev/null; then
  mkdir -p --mode=0755 /usr/share/keyrings
  curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg -o /usr/share/keyrings/cloudflare-main.gpg
  echo 'deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main' \
    > /etc/apt/sources.list.d/cloudflared.list
  apt-get update -y && apt-get install -y cloudflared
fi

echo "==> 4 GB swap (safety net for many bots)"
if ! swapon --show | grep -q /swapfile; then
  fallocate -l 4G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
  grep -q '/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

echo "==> Service user and folders"
id msbot >/dev/null 2>&1 || useradd --system --home /opt/ms-bot --shell /usr/sbin/nologin msbot
mkdir -p "$APP" "$DATA/sessions" "$DATA/tg-sessions"

echo "==> Settings file $ENV_FILE"
if [ ! -f "$ENV_FILE" ]; then
  cat > "$ENV_FILE" <<EOF
# MS BOT server settings. Change, then: systemctl restart ms-bot
PORT=3000
APP_KEY=ThinalishamarTSTEAM@2008/12/8
ADMIN_KEY=$(head -c 24 /dev/urandom | base64 | tr -d '/+=')
MAX_SESSIONS=100
TRUST_PROXY=1
SESSIONS_DIR=$DATA/sessions
TG_DIR=$DATA/tg-sessions
PLANS_FILE=$DATA/plans.json
YTDLP_PATH=/usr/local/bin/yt-dlp
EOF
  echo "   New ADMIN_KEY made. tools/vps.sh migrate replaces it with the phone's one."
fi
chmod 600 "$ENV_FILE"

echo "==> Bot server packages"
cd "$APP"
npm install --omit=dev --no-audit --no-fund
chown -R msbot:msbot /opt/ms-bot

echo "==> systemd service"
cat > /etc/systemd/system/ms-bot.service <<EOF
[Unit]
Description=MS BOT server (WhatsApp + Telegram bots)
After=network-online.target
Wants=network-online.target

[Service]
User=msbot
WorkingDirectory=$APP
EnvironmentFile=$ENV_FILE
ExecStart=/usr/bin/node --max-old-space-size=6144 server.js
Restart=always
RestartSec=5
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable ms-bot >/dev/null

echo "==> Firewall: only SSH open (the bot is reached through the Cloudflare tunnel)"
ufw allow 22/tcp >/dev/null
ufw --force enable >/dev/null

if [ -f "$DATA/sessions/.migrated" ]; then
  systemctl restart ms-bot
  echo "==> ms-bot started"
else
  echo "==> Setup done. ms-bot is NOT started yet: run 'tools/vps.sh migrate' from Termux to bring the bots over first."
fi
