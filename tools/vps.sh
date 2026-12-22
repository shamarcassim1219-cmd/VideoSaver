#!/data/data/com.termux/files/usr/bin/bash
# Zanebot VPS helper, run from Termux.
#   ~/zanebot-repo/tools/vps.sh key       one time: log in with a key instead of the password
#   ~/zanebot-repo/tools/vps.sh deploy    one time: set up the VPS and upload the bot server
#   ~/zanebot-repo/tools/vps.sh move NEW_IP   move everything (bots, wallets, keys, tunnel) from the VPS of now to a new one
#   ~/zanebot-repo/tools/vps.sh migrate   OLD, only for the first move from the phone: refuses when the VPS already has bots
#   ~/zanebot-repo/tools/vps.sh update    after a code change: upload server/bot, update yt-dlp and restart
#   ~/zanebot-repo/tools/vps.sh test      check YouTube Music and yt-dlp on the VPS (add a TikTok link to test it too)
#   ~/zanebot-repo/tools/vps.sh cookies FILE.txt   only if YouTube says "sign in": YouTube cookies (use a spare Google account)
#   ~/zanebot-repo/tools/vps.sh fcmkey FILE.json   put the Firebase service-account key on the VPS (push notifications) and restart
#   ~/zanebot-repo/tools/vps.sh env KEY=VALUE [KEY2=VALUE2 ...]   set any env var(s) in /etc/ms-bot.env and restart
#       e.g. vps.sh env GOOGLE_CLIENT_ID=961476612985-o54uvugbjr0br0r349qujg0pgposv0qe.apps.googleusercontent.com
#            vps.sh env EMAIL_PROVIDER=brevo EMAIL_API_KEY=xkeysib-xxxx EMAIL_FROM=noreply@zanebot.online
#   ~/zanebot-repo/tools/vps.sh sounds FOLDER_OR_ZIP ["Category"]   add sound files to the Sound sticker library (default category: Sri Lanka)
#   ~/zanebot-repo/tools/vps.sh notify "Title" "Text"   push notification to everyone with the app
#   ~/zanebot-repo/tools/vps.sh adminphone add "My phone" | list | remove ID   own password for each phone with the Shamar app
#   ~/zanebot-repo/tools/vps.sh logs | status | restart
set -euo pipefail

# The address of the VPS. "vps.sh move" writes the new one to this file.
VPS_FILE="$HOME/.zanebot-vps"
VPS="root@$(cat "$VPS_FILE" 2>/dev/null || echo 172.104.33.220)"
REPO="$HOME/zanebot-repo"
PHONE_BOT="$HOME/vidro-bot"          # where the bot ran on the phone
RUN="systemd-run --wait --pipe --quiet -p User=msbot -p EnvironmentFile=/etc/ms-bot.env -p WorkingDirectory=/opt/ms-bot/app /usr/bin/node"
SSH="ssh -o StrictHostKeyChecking=accept-new $VPS"

need() { command -v "$1" >/dev/null || pkg install -y "$2"; }
need ssh openssh
need tar tar

upload_code() {
  echo "==> Uploading the bot server"
  tar -czf - -C "$REPO/server/bot" --exclude=node_modules --exclude=sessions --exclude=tg-sessions --exclude=plans.json . \
    | $SSH 'mkdir -p /opt/ms-bot/app && tar -xzf - -C /opt/ms-bot/app'
  tar -czf - -C "$REPO/server/vps" setup.sh media.sh | $SSH 'tar -xzf - -C /root'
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
    # the phone has only the old data: it must never go over the bots of a VPS that is in use
    if $SSH 'test -e /opt/ms-bot/data/sessions/.migrated'; then echo "!! The VPS already has the bots. Nothing was changed. To go to another VPS: vps.sh move NEW_IP"; exit 1; fi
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
      for v in ADMIN_KEY DATA_KEY MAX_SESSIONS; do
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

  move)
    IP="${2:-}"
    [[ "$IP" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || { echo "Usage: vps.sh move NEW_IP"; exit 1; }
    [ "root@$IP" != "$VPS" ] || { echo "That is the VPS of now"; exit 1; }
    OLD="$SSH"
    # Every step stops the script when it fails; until step 4 the old server goes on running.
    echo "==> 1. Both servers"
    $OLD 'test -d /opt/ms-bot/data/sessions && grep -qiE "^APK_SIG_ALLOW=([^#]*[^A-F0-9])?[A-F0-9]{64}" /etc/ms-bot.env && { grep -q "^DATA_KEY=." /etc/ms-bot.env || test -f /opt/ms-bot/data/.vidro-datakey; }' \
      || { echo "!! The old VPS has no data, no APK_SIG_ALLOW or no DATA_KEY. Nothing was changed."; exit 1; }
    [ -f "$HOME/.ssh/id_ed25519.pub" ] || { echo "Run first: vps.sh key"; exit 1; }
    echo "The root password of the NEW VPS may be asked once:"
    NEW="ssh -o StrictHostKeyChecking=accept-new root@$IP"
    $NEW 'mkdir -p ~/.ssh && chmod 700 ~/.ssh && K=$(cat) && { grep -qxF "$K" ~/.ssh/authorized_keys 2>/dev/null || echo "$K" >> ~/.ssh/authorized_keys; } && chmod 600 ~/.ssh/authorized_keys' < "$HOME/.ssh/id_ed25519.pub"
    if $NEW 'test -e /opt/ms-bot/data/sessions/.migrated'; then echo "!! The new VPS already has bots. Nothing was changed."; exit 1; fi

    echo "==> 2. Settings and keys"
    $OLD 'cat /etc/ms-bot.env' | $NEW 'umask 077; cat > /etc/ms-bot.env.tmp && test -s /etc/ms-bot.env.tmp && mv /etc/ms-bot.env.tmp /etc/ms-bot.env'
    # an older server keeps the data key in a file: setup.sh must see it, or it would make a new key
    if $OLD 'test -f /opt/ms-bot/data/.vidro-datakey'; then
      $OLD 'cat /opt/ms-bot/data/.vidro-datakey' | $NEW 'umask 077; mkdir -p /opt/ms-bot/data && cat > /opt/ms-bot/data/.vidro-datakey && test -s /opt/ms-bot/data/.vidro-datakey'
    fi

    echo "==> 3. Setting up the new VPS (a few minutes, the old one still works)"
    SSH="$NEW"; upload_code
    $NEW 'bash /root/setup.sh'

    echo "==> 4. Stopping the old server (a WhatsApp login must run in one place only) and copying the data"
    back() { echo "!! It did not work. Starting the old server again."; $NEW 'systemctl disable --now ms-bot cloudflared' >/dev/null 2>&1 || true; $OLD 'systemctl enable --now ms-bot cloudflared' || true; }
    trap back ERR
    $OLD 'systemctl disable --now ms-bot'
    $OLD 'tar -czf - -C /opt/ms-bot data $(cd /opt/ms-bot && ls -d app/sounds 2>/dev/null)' | $NEW 'tar -xzf - -C /opt/ms-bot && touch /opt/ms-bot/data/sessions/.migrated && chown -R msbot:msbot /opt/ms-bot'

    echo "==> 5. Starting the new server"
    $NEW 'systemctl enable --now ms-bot; for i in $(seq 1 30); do curl -fsS -m 3 http://127.0.0.1:$(grep -oP "^PORT=\K[0-9]+" /etc/ms-bot.env || echo 3000)/health && exit 0; sleep 2; done; journalctl -u ms-bot --no-pager -n 20; exit 1'
    echo

    echo "==> 6. The Cloudflare tunnel"
    # the token of the tunnel stays between the two servers and is not printed
    if $OLD 'systemctl cat cloudflared 2>/dev/null | grep -q -- "--token"'; then
      $OLD 'systemctl cat cloudflared | grep -oE -- "--token[= ]+[A-Za-z0-9_=-]{40,}" | tail -1 | sed -E "s/--token[= ]+//"' \
        | $NEW 'read -r t; test -n "$t"; cloudflared service uninstall >/dev/null 2>&1 || true; cloudflared service install "$t" && systemctl enable --now cloudflared'
    else
      $OLD 'test -d /etc/cloudflared && tar -czf - -C /etc/cloudflared .' | $NEW 'mkdir -p /etc/cloudflared && tar -xzf - -C /etc/cloudflared && { cloudflared --config /etc/cloudflared/config.yml service install 2>/dev/null || true; } && systemctl enable --now cloudflared'
    fi
    $NEW 'sleep 5; systemctl is-active cloudflared'
    $OLD 'systemctl disable --now cloudflared'
    trap - ERR
    echo "$IP" > "$VPS_FILE"
    echo "Done. This phone now uses $IP. Check the app. Keep the old VPS (it is stopped, its data is still there) until everything is right."
    ;;

  update)
    # without these two the new code does not start: look before anything is changed
    $SSH 'grep -qiE "^APK_SIG_ALLOW=([^#]*[^A-F0-9])?[A-F0-9]{64}" /etc/ms-bot.env' || { echo "!! APK_SIG_ALLOW is not set on the VPS. Nothing was changed. Run: vps.sh env APK_SIG_ALLOW=..."; exit 1; }
    $SSH 'grep -q "^DATA_KEY=." /etc/ms-bot.env || test -f /opt/ms-bot/data/.vidro-datakey' || { echo "!! DATA_KEY is not set on the VPS. Nothing was changed."; exit 1; }
    # Remove the old shared app secret and require the official Android certificate fingerprint.
    $SSH 'set -e; sed -i "/^APP_KEY=/d" /etc/ms-bot.env;
      if grep -q "^NODE_ENV=" /etc/ms-bot.env; then sed -i "s/^NODE_ENV=.*/NODE_ENV=production/" /etc/ms-bot.env; else echo NODE_ENV=production >> /etc/ms-bot.env; fi;
      if grep -q "^REQUIRE_SIG=" /etc/ms-bot.env; then sed -i "s/^REQUIRE_SIG=.*/REQUIRE_SIG=1/" /etc/ms-bot.env; else echo REQUIRE_SIG=1 >> /etc/ms-bot.env; fi;
      chmod 600 /etc/ms-bot.env'
    upload_code
    $SSH 'bash /root/media.sh; cd /opt/ms-bot/app && npm install --omit=dev --fund=false >/dev/null && npm update --omit=dev --fund=false >/dev/null && { npm audit --omit=dev --audit-level=high || echo "WARNING: npm audit found vulnerable packages"; } && chown -R msbot:msbot /opt/ms-bot &&
      systemctl restart ms-bot && sleep 4 && journalctl -u ms-bot --no-pager -n 8'
    ;;

  fcmkey)
    F="${2:-}"
    [ -f "$F" ] || { echo "Usage: vps.sh fcmkey /path/to/firebase-adminsdk.json"; exit 1; }
    if ! grep -q '"private_key"' "$F"; then
      grep -q '"project_info"' "$F" && echo "This is google-services.json (for the app). It is not the push key."
      echo "Get the push key: Firebase > Project settings > Service accounts > Generate new private key"; exit 1
    fi
    WANT=$(sed -n 's/.*name="project_id"[^>]*>\([^<]*\)<.*/\1/p' "$REPO/android/app/src/main/res/values/firebase.xml")
    GOT=$(sed -n 's/.*"project_id": *"\([^"]*\)".*/\1/p' "$F" | head -1)
    [ "$GOT" = "$WANT" ] || { echo "Wrong project: this key is from '$GOT' but the app uses '$WANT'. Make the key in '$WANT'."; exit 1; }
    echo "==> Putting the Firebase key on the VPS (project: $(grep -o '"project_id": *"[^"]*"' "$F" | head -1))"
    B64=$(base64 -w0 "$F" 2>/dev/null || base64 "$F" | tr -d '\n')
    printf '%s' "$B64" | $SSH 'read -r v; sed -i "/^FCM_SERVICE_ACCOUNT_JSON=/d" /etc/ms-bot.env;
      printf "FCM_SERVICE_ACCOUNT_JSON=%s\n" "$v" >> /etc/ms-bot.env; chmod 600 /etc/ms-bot.env;
      systemctl restart ms-bot && sleep 3 && echo restarted'
    $SSH "$RUN push.js check"
    echo "Now in the app: Settings > Send test notification."
    ;;

  sounds)
    # Adds audio files (mp3 ogg opus m4a aac wav webm, up to 10 MB each) to the Sound sticker library on the VPS.
    # A folder or a .zip (sub-folders are fine, they are flattened). The category is the folder the sounds go into: the app shows it
    # as a filter chip. The bot does not need a restart (the list refreshes within a minute). Existing files with the same name are kept.
    SRC="${2:-}"; CAT="${3:-Sri Lanka}"
    [ -e "$SRC" ] || { echo 'Usage: vps.sh sounds FOLDER_OR_ZIP ["Category"]   e.g. vps.sh sounds ~/storage/downloads/sl-sounds.zip "Sri Lanka"'; exit 1; }
    CATD=$(printf '%s' "$CAT" | tr -c 'A-Za-z0-9 _-' '_')
    TMP=$(mktemp -d); OUT=$(mktemp -d)
    if [ -f "$SRC" ]; then
      case "$SRC" in
        *.zip|*.ZIP) need unzip unzip; unzip -q -o "$SRC" -d "$TMP" ;;
        *) echo "Give a folder or a .zip file"; exit 1 ;;
      esac
      DIR="$TMP"
    else
      DIR="$SRC"
    fi
    n=0; big=0; dup=0
    while IFS= read -r -d '' f; do
      b=$(basename "$f")
      if [ "$(stat -c %s "$f")" -gt 10485760 ]; then big=$((big+1)); continue; fi
      if [ -e "$OUT/$b" ]; then dup=$((dup+1)); continue; fi
      cp "$f" "$OUT/$b" && n=$((n+1))
    done < <(find "$DIR" -type f \( -iname '*.mp3' -o -iname '*.ogg' -o -iname '*.opus' -o -iname '*.m4a' -o -iname '*.aac' -o -iname '*.wav' -o -iname '*.webm' \) -print0)
    echo "==> $n sound files found (skipped: $big over 10 MB, $dup with a repeated name)"
    [ "$n" -gt 0 ] || { echo "No audio files found"; rm -rf "$TMP" "$OUT"; exit 1; }
    echo "==> Uploading to the library, category \"$CATD\""
    tar -czf - -C "$OUT" . | $SSH "D=\$(grep -E '^SFX_DIR=' /etc/ms-bot.env | tail -1 | cut -d= -f2-); D=\${D:-/opt/ms-bot/app/sounds}; mkdir -p \"\$D/$CATD\" && tar -xzf - -C \"\$D/$CATD\" && chown -R msbot:msbot \"\$D\" && echo \"Library folder: \$D/$CATD (\$(ls \"\$D/$CATD\" | wc -l) files)\""
    rm -rf "$TMP" "$OUT"
    echo "Done. In the app: Sound sticker > Library, the new sounds show within a minute."
    ;;

  notify)
    [ -n "${3:-}" ] || { echo 'Usage: vps.sh notify "Title" "Text"   (goes to everyone with the app)'; exit 1; }
    $SSH "$RUN push.js notify $(printf '%s' "$2" | base64 | tr -d '\n') $(printf '%s' "$3" | base64 | tr -d '\n')"
    ;;

  adminphone)
    case "${2:-list}" in
      add) [ -n "${3:-}" ] || { echo 'Usage: vps.sh adminphone add "Name of the phone"'; exit 1; }
           $SSH "$RUN adminphone.js add $(printf '%s' "$3" | base64 | tr -d '\n')" ;;
      remove) case "${3:-}" in ''|*[!a-f0-9]*) echo "Usage: vps.sh adminphone remove ID   (see: vps.sh adminphone list)"; exit 1 ;; esac
           $SSH "$RUN adminphone.js remove $3" ;;
      *) $SSH "$RUN adminphone.js list" ;;
    esac
    ;;

  test)
    LINK="${2:-}"
    case "$LINK" in *[!A-Za-z0-9:/.@_?=\&%-]*) echo "That does not look like a link"; exit 1 ;; esac
    $SSH "$RUN check.js '$LINK'"
    ;;

  cookies)
    F="${2:-}"
    [ -f "$F" ] || { echo "Usage: vps.sh cookies /path/to/cookies.txt"; exit 1; }
    grep -q 'youtube\.com' "$F" || { echo "That file has no youtube.com cookies"; exit 1; }
    $SSH 'umask 077; cat > /opt/ms-bot/data/yt-cookies.txt && chown msbot:msbot /opt/ms-bot/data/yt-cookies.txt &&
      sed -i "/^YT_COOKIES=/d" /etc/ms-bot.env && echo "YT_COOKIES=/opt/ms-bot/data/yt-cookies.txt" >> /etc/ms-bot.env &&
      systemctl restart ms-bot && echo "Cookies saved, bot restarted"' < "$F"
    ;;

  logs)    $SSH 'journalctl -u ms-bot -f -n 50' ;;
  status)  $SSH 'systemctl --no-pager status ms-bot cloudflared | head -20; free -h; df -h / | tail -1' ;;
  restart) $SSH 'systemctl restart ms-bot && echo restarted' ;;

  env)
    shift || true
    [ "$#" -ge 1 ] || { echo 'Usage: vps.sh env KEY=VALUE [KEY2=VALUE2 ...]   (sets it in /etc/ms-bot.env and restarts)'; exit 1; }
    for kv in "$@"; do
      case "$kv" in
        *=*) : ;;
        *) echo "Skipping '$kv' — not in KEY=VALUE form"; continue ;;
      esac
      k=${kv%%=*}
      printf '%s\n' "$kv" | $SSH "read -r line; k='$k'; sed -i \"/^\$k=/d\" /etc/ms-bot.env; printf '%s\n' \"\$line\" >> /etc/ms-bot.env"
      echo "   $k set"
    done
    $SSH 'chmod 600 /etc/ms-bot.env; systemctl restart ms-bot && sleep 3 && journalctl -u ms-bot --no-pager -n 10'
    ;;

  *) sed -n 2,19p "$0" ;;
esac
