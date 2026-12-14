#!/data/data/com.termux/files/usr/bin/bash
# MS BOT VPS helper, run from Termux.
#   ~/msbot-repo/tools/vps.sh key       one time: log in with a key instead of the password
#   ~/msbot-repo/tools/vps.sh deploy    one time: set up the VPS and upload the bot server
#   ~/msbot-repo/tools/vps.sh migrate   one time: stop the bot on this phone and move bots + tunnel to the VPS
#   ~/msbot-repo/tools/vps.sh update    after a code change: upload server/bot and restart
#   ~/msbot-repo/tools/vps.sh logs | status | restart
set -euo pipefail

VPS="root@172.104.33.220"
REPO="$HOME/msbot-repo"
PHONE_BOT="$HOME/vidro-bot"          # where the bot ran on the phone
SSH="ssh -o StrictHostKeyChecking=accept-new $VPS"

need() { command -v "$1" >/dev/null || pkg install -y "$2"; }
need ssh openssh
need tar tar

upload_code() {
  echo "==> Uploading the bot server"
  tar -czf - -C "$REPO/server/bot" --exclude=node_modules --exclude=sessions --exclude=tg-sessions --exclude=plans.json . \
    | $SSH 'mkdir -p /opt/ms-bot/app && tar -xzf - -C /opt/ms-bot/app'
  tar -czf - -C "$REPO/server/vps" setup.sh | $SSH 'tar -xzf - -C /root'
}

case "${1:-}" in
  key)
    [ -f "$HOME/.ssh/id_ed25519" ] || ssh-keygen -t ed25519 -N "" -f "$HOME/.ssh/id_ed25519"
    echo "Type the VPS root password once:"
    $SSH 'mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys' \
      < "$HOME/.ssh/id_ed25519.pub"
    echo "Done. From now on no password is asked."
    ;;

  deploy)
    upload_code
    echo "==> Setting up the VPS (takes a few minutes the first time)"
    $SSH 'bash /root/setup.sh'
    ;;

  migrate)
    [ -d "$PHONE_BOT" ] || { echo "No $PHONE_BOT folder on this phone"; exit 1; }
    echo "==> Stopping the bot and the tunnel on this phone (a WhatsApp login must run in one place only)"
    pkill -f "node.*server.js" 2>/dev/null || true
    pkill -f cloudflared 2>/dev/null || true
    sleep 2

    echo "==> Copying linked bots, plans and the data key"
    ITEMS=""
    for f in sessions tg-sessions plans.json .vidro-datakey vidro-tools-off.json; do
      [ -e "$PHONE_BOT/$f" ] && ITEMS="$ITEMS $f"
    done
    # shellcheck disable=SC2086
    tar -czf - -C "$PHONE_BOT" $ITEMS | $SSH 'mkdir -p /opt/ms-bot/data && tar -xzf - -C /opt/ms-bot/data'

    echo "==> Copying the keys from start.sh"
    ENV_LINES=""
    if [ -f "$PHONE_BOT/start.sh" ]; then
      for v in APP_KEY ADMIN_KEY DATA_KEY MAX_SESSIONS; do
        raw=$(grep -oE "(^|[[:space:];])(export[[:space:]]+)?$v=(\"[^\"]*\"|'[^']*'|[^[:space:];]+)" "$PHONE_BOT/start.sh" | tail -1 || true)
        [ -z "$raw" ] && continue
        val=${raw#*=}; val=${val#\"}; val=${val%\"}; val=${val#\'}; val=${val%\'}
        ENV_LINES="$ENV_LINES$v=$val"$'\n'
        echo "   $v found"
      done
    fi
    printf '%s' "$ENV_LINES" | $SSH 'while IFS= read -r line; do [ -z "$line" ] && continue; k=${line%%=*};
      sed -i "/^$k=/d" /etc/ms-bot.env; printf "%s\n" "$line" >> /etc/ms-bot.env; done; chmod 600 /etc/ms-bot.env'

    TUNNEL_TOKEN=""
    [ -f "$PHONE_BOT/start.sh" ] && TUNNEL_TOKEN=$(grep -oE -- "--token[= ]+[A-Za-z0-9_=-]{40,}" "$PHONE_BOT/start.sh" | tail -1 | sed -E 's/--token[= ]+//' || true)
    if [ -n "$TUNNEL_TOKEN" ]; then
      echo "==> Moving the Cloudflare tunnel (token) to the VPS"
      printf '%s' "$TUNNEL_TOKEN" | $SSH 'read -r t; cloudflared service uninstall >/dev/null 2>&1 || true; cloudflared service install "$t" && systemctl restart cloudflared'
    elif [ -d "$HOME/.cloudflared" ]; then
      echo "==> Moving the Cloudflare tunnel (bot.handloom.online) to the VPS"
      tar -czf - -C "$HOME/.cloudflared" . | $SSH 'mkdir -p /etc/cloudflared && tar -xzf - -C /etc/cloudflared &&
        cd /etc/cloudflared && for c in config.yml config.yaml; do [ -f "$c" ] && sed -i -E "s#[^[:space:]\"]*/\.cloudflared/#/etc/cloudflared/#g" "$c" && [ "$c" = config.yaml ] && mv config.yaml config.yml; done;
        cloudflared --config /etc/cloudflared/config.yml service install 2>/dev/null || true;
        systemctl restart cloudflared && systemctl --no-pager --lines=0 status cloudflared | head -3'
    else
      echo "!! No ~/.cloudflared on this phone: point bot.handloom.online at the VPS another way (see README)."
    fi

    echo "==> Starting the bots on the VPS"
    $SSH 'touch /opt/ms-bot/data/sessions/.migrated && chown -R msbot:msbot /opt/ms-bot && systemctl restart ms-bot && sleep 6 &&
      journalctl -u ms-bot --no-pager -n 15'
    echo "Done. Check the app: the bot should be online. The phone does not need Termux running any more."
    ;;

  update)
    upload_code
    $SSH 'cd /opt/ms-bot/app && npm install --omit=dev --no-audit --no-fund >/dev/null && chown -R msbot:msbot /opt/ms-bot &&
      systemctl restart ms-bot && sleep 4 && journalctl -u ms-bot --no-pager -n 8'
    ;;

  logs)    $SSH 'journalctl -u ms-bot -f -n 50' ;;
  status)  $SSH 'systemctl --no-pager status ms-bot cloudflared | head -20; free -h; df -h / | tail -1' ;;
  restart) $SSH 'systemctl restart ms-bot && echo restarted' ;;
  *) sed -n 2,8p "$0" ;;
esac
