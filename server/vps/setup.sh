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
apt-get install -y curl ca-certificates gnupg ufw ffmpeg fonts-dejavu-core python3 python3-venv unattended-upgrades

echo "==> Node.js 22"
if ! command -v node >/dev/null || [ "$(node -v | cut -d. -f1 | tr -d v)" -lt 22 ]; then
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
  apt-get install -y nodejs
fi
node -v

echo "==> cloudflared (the bot is reached through its tunnel)"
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
# Zanebot server settings. Change, then: systemctl restart ms-bot
NODE_ENV=production
PORT=3000
ADMIN_KEY=$(head -c 24 /dev/urandom | base64 | tr -d '/+=')
REQUIRE_SIG=1
MAX_SESSIONS=100
TRUST_PROXY=1
SESSIONS_DIR=$DATA/sessions
TG_DIR=$DATA/tg-sessions
PLANS_FILE=$DATA/plans.json
# Set this to the exact browser origin of the admin panel when it is hosted on another domain:
# ADMIN_ORIGINS=https://your-admin-domain.example
EOF
  echo "   New ADMIN_KEY made. tools/vps.sh migrate replaces it with the phone's one."
fi
# Remove the old app-wide shared secret: it was embedded in the APK and is no longer used.
sed -i '/^APP_KEY=/d' "$ENV_FILE"
# Enforce the official Android signing-certificate allow-list in production.
if grep -q '^NODE_ENV=' "$ENV_FILE"; then sed -i 's/^NODE_ENV=.*/NODE_ENV=production/' "$ENV_FILE"; else echo 'NODE_ENV=production' >> "$ENV_FILE"; fi
if grep -q '^REQUIRE_SIG=' "$ENV_FILE"; then sed -i 's/^REQUIRE_SIG=.*/REQUIRE_SIG=1/' "$ENV_FILE"; else echo 'REQUIRE_SIG=1' >> "$ENV_FILE"; fi
chmod 600 "$ENV_FILE"

# DATA_KEY encrypts the WhatsApp logins and the chats. One is made only when there is nothing yet that was saved with another key.
if ! grep -q '^DATA_KEY=.' "$ENV_FILE" && [ ! -f "$DATA/.vidro-datakey" ]; then
  if [ -e "$DATA/.vidro-key-check" ] || [ -n "$(ls -A "$DATA/sessions" 2>/dev/null)" ]; then
    echo "!! There is data in $DATA but no DATA_KEY. Put the OLD key into $ENV_FILE, then run this again."; exit 1
  fi
  sed -i '/^DATA_KEY=/d' "$ENV_FILE"
  echo "DATA_KEY=$(head -c 48 /dev/urandom | base64 | tr -d '/+=\n')" >> "$ENV_FILE"
  echo "   New DATA_KEY made. Keep a copy of $ENV_FILE in a safe place: without it the saved data can not be read."
fi
# The fingerprint of the key that signs the app (secret SIGNING_CERT_SHA256 on GitHub). It can not be guessed here.
if [ -n "${APK_SIG_ALLOW:-}" ]; then
  sed -i '/^APK_SIG_ALLOW=/d' "$ENV_FILE"; echo "APK_SIG_ALLOW=$(printf '%s' "$APK_SIG_ALLOW" | tr -d ': ' | tr a-f A-F)" >> "$ENV_FILE"
fi
SIG_OK=1; grep -qiE '^APK_SIG_ALLOW=([^#]*[^A-F0-9])?[A-F0-9]{64}' "$ENV_FILE" || SIG_OK=0

bash /root/media.sh

echo "==> Bot server packages"
cd "$APP"
npm install --omit=dev --fund=false
npm update --omit=dev --fund=false
npm audit --omit=dev --audit-level=high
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

if [ "$SIG_OK" = 0 ]; then
  echo "!! APK_SIG_ALLOW is missing: the server does not start without it. From Termux:"
  echo "   ~/zanebot-repo/tools/vps.sh env APK_SIG_ALLOW=THE_64_LETTERS_AND_NUMBERS"
elif [ -f "$DATA/sessions/.migrated" ]; then
  systemctl restart ms-bot
  echo "==> ms-bot started"
else
  echo "==> Setup done. ms-bot is NOT started yet: run 'tools/vps.sh move NEW_IP' from Termux to bring everything from the old VPS (new project: tools/vps.sh restart)."
fi
