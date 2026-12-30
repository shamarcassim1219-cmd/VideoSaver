#!/data/data/com.termux/files/usr/bin/bash
# Zanebot VPS helper, run from Termux.
#   ~/zanebot-repo/tools/vps.sh key       one time: log in with a key instead of the password
#   ~/zanebot-repo/tools/vps.sh lock      after "key": nobody can log in with a password any more, only this phone's key (unlock = back)
#   ~/zanebot-repo/tools/vps.sh deploy    one time: set up the VPS and upload the bot server
#   ~/zanebot-repo/tools/vps.sh migrate   one time: stop the bot on this phone and move bots + tunnel to the VPS
#   ~/zanebot-repo/tools/vps.sh update    after a code change: upload server/bot, update yt-dlp and restart
#   ~/zanebot-repo/tools/vps.sh test      check YouTube Music and yt-dlp on the VPS (add a TikTok link to test it too)
#   ~/zanebot-repo/tools/vps.sh cookies FILE.txt   only if YouTube says "sign in": YouTube cookies (use a spare Google account)
#   ~/zanebot-repo/tools/vps.sh fcmkey FILE.json   put the Firebase service-account key on the VPS (push notifications) and restart
#   ~/zanebot-repo/tools/vps.sh env KEY=VALUE [KEY2=VALUE2 ...]   set any env var(s) in /etc/ms-bot.env and restart
#       e.g. vps.sh env GOOGLE_CLIENT_ID=961476612985-o54uvugbjr0br0r349qujg0pgposv0qe.apps.googleusercontent.com
#            vps.sh env EMAIL_PROVIDER=brevo EMAIL_API_KEY=xkeysib-xxxx EMAIL_FROM=noreply@zanebot.online
#   ~/zanebot-repo/tools/vps.sh sounds FOLDER_OR_ZIP ["Category"]   add sound files to the Sound sticker library (default category: Sri Lanka)
#   ~/zanebot-repo/tools/vps.sh notify "Title" "Text"   push notification to everyone with the app
#   ~/zanebot-repo/tools/vps.sh ai        does the AI helper's key (GEMINI_API_KEY) work? Never shows the key
#   ~/zanebot-repo/tools/vps.sh logs | status | restart
set -euo pipefail

VPS="root@$(cat "$HOME/.zanebot-vps" 2>/dev/null || true)"   # the address is kept on this phone only: tools/vps.sh use IP
[ "$VPS" != "root@" ] || [ "${1:-}" = use ] || { echo "Tell the address of the server first:  tools/vps.sh use IP"; exit 1; }
REPO="${ZB_REPO:-$HOME/zanebot-repo}"    # ZB_REPO: another copy of the code, to try something before it is released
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

  lock)
    KEYONLY="ssh -o StrictHostKeyChecking=accept-new -o BatchMode=yes -o PasswordAuthentication=no $VPS"
    $KEYONLY true 2>/dev/null || { echo "The key does not work yet. First run: tools/vps.sh key"; exit 1; }
    # undone by itself after 3 minutes, unless a new login with the key works
    $KEYONLY 'set -e
      F=/etc/ssh/sshd_config.d/00-zanebot-lock.conf
      grep -qiE "^\s*Include\s+/etc/ssh/sshd_config.d/" /etc/ssh/sshd_config || { echo "This server reads its settings in another way: nothing was changed."; exit 1; }
      printf "PasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin prohibit-password\n" > $F
      if ! sshd -t; then rm -f $F; echo "Not accepted: nothing was changed."; exit 1; fi
      systemctl stop zanebot-unlock.timer 2>/dev/null || true
      systemd-run --quiet --collect --unit=zanebot-unlock --on-active=180 sh -c "rm -f $F; systemctl reload ssh || systemctl reload sshd"
      systemctl reload ssh 2>/dev/null || systemctl reload sshd'
    sleep 2
    if $KEYONLY 'systemctl stop zanebot-unlock.timer' ; then
      echo "Done. Only this phone's key opens the VPS now."
      echo "KEEP A COPY of $HOME/.ssh/id_ed25519 in a safe place: without it only the Linode console opens the server."
    else
      echo "!! The new login did not work. The old way comes back by itself in 3 minutes."; exit 1
    fi
    ;;

  unlock)
    $SSH 'rm -f /etc/ssh/sshd_config.d/00-zanebot-lock.conf && { systemctl reload ssh 2>/dev/null || systemctl reload sshd; }'
    echo "Passwords work again."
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

  update)
    # Remove the old shared app secret and require the official Android certificate fingerprint.
    $SSH 'set -e; sed -i "/^APP_KEY=/d" /etc/ms-bot.env;
      if grep -q "^NODE_ENV=" /etc/ms-bot.env; then sed -i "s/^NODE_ENV=.*/NODE_ENV=production/" /etc/ms-bot.env; else echo NODE_ENV=production >> /etc/ms-bot.env; fi;
      if grep -q "^REQUIRE_SIG=" /etc/ms-bot.env; then sed -i "s/^REQUIRE_SIG=.*/REQUIRE_SIG=1/" /etc/ms-bot.env; else echo REQUIRE_SIG=1 >> /etc/ms-bot.env; fi;
      chmod 600 /etc/ms-bot.env'
    upload_code
    # npm ci installs only what is in package-lock.json. The video call and Telegram login libraries are optional and not in it,
    # so every update removed them: the second npm install puts them back, and the check says if one is missing.
    $SSH 'bash /root/media.sh; cd /opt/ms-bot/app && { npm ci --omit=dev --fund=false || npm install --omit=dev --fund=false; } >/dev/null &&
      { npm install --omit=dev --no-save --no-audit --fund=false >/dev/null || true; } &&
      { for m in baileys-caller @roamhq/wrtc teleproto; do node -e "import(process.argv[1]).then(() => { console.log(process.argv[1] + \": ready\"); process.exit(0) }, (e) => { console.log(\"WARNING: \" + process.argv[1] + \" is missing: \" + String(e.message).slice(0, 160)); process.exit(0) })" "$m"; done; } &&
      { npm audit --omit=dev --audit-level=high || echo "WARNING: npm audit found vulnerable packages"; } && chown -R msbot:msbot /opt/ms-bot &&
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
  ai)      $SSH "$RUN ai-check.js" ;;
  # which commands of the WhatsApp bot work on this server (nothing is sent to anybody). Names after it: only those
  commands) shift; $SSH "$RUN cmdtest.js $(printf '%s ' "$@" | tr -cd 'a-z0-9 ')" ;;
  vcall)   $SSH 'journalctl -u ms-bot --no-pager -n 3000 | grep "steps:" | tail -1; cut -c1-230 /opt/ms-bot/data/vcall-short.log 2>/dev/null' ;;
  status)  $SSH 'systemctl --no-pager status ms-bot cloudflared | head -20; free -h; df -h / | tail -1' ;;
  restart) $SSH 'systemctl restart ms-bot && echo restarted' ;;

  easy)
    # one time: the Server page in Shamar. Updates the server, puts the caretaker on it and asks for a new PIN
    while :; do
      printf 'New PIN (6 numbers or more, nothing is shown): '; read -rs P1; echo
      printf 'The same PIN again: '; read -rs P2; echo
      case "$P1" in ''|*[!0-9]*) echo 'Only numbers.'; continue ;; esac
      [ "${#P1}" -ge 6 ] || { echo 'Too short.'; continue; }
      [ "$P1" = "$P2" ] && break; echo 'They are not the same. Try again.'
    done
    bash "$0" update
    tar -czf - -C "$REPO/server/vps" ops.js ops-install.sh | $SSH 'tar -xzf - -C /root && bash /root/ops-install.sh'
    printf '%s' "$P1" | $SSH 'node /opt/ms-ops/ops.js pin && systemctl restart ms-ops'
    $SSH "node /opt/ms-ops/ops.js commit $(git -C "$REPO" rev-parse HEAD 2>/dev/null || true); systemctl restart ms-ops"
    unset P1 P2
    echo 'DONE. Open Shamar > Control > Server.'
    ;;

  use)
    [[ "${2:-}" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo 'Usage: vps.sh use IP'; exit 1; }
    echo "$2" > "$HOME/.zanebot-vps"; echo "This phone uses $2 now."
    ;;

  restore)
    # the old VPS is gone: a new, empty one gets the last backup.   tools/vps.sh restore IP
    bash "$0" use "${2:-}" ; VPS="root@$2"; SSH="ssh -o StrictHostKeyChecking=accept-new $VPS"
    printf 'R2 link (https://...r2.cloudflarestorage.com): '; read -r R1
    printf 'R2 bucket (Enter = zanebot-backup): '; read -r R2
    printf 'R2 Access Key ID: '; read -r R3
    printf 'R2 Secret (nothing is shown): '; read -rs R4; echo
    printf 'Backup password (nothing is shown): '; read -rs R5; echo
    bash "$0" key
    upload_code
    $SSH 'rm -f /opt/ms-bot/data/sessions/.migrated; bash /root/setup.sh'
    tar -czf - -C "$REPO/server/vps" ops.js ops-install.sh | $SSH 'tar -xzf - -C /root && bash /root/ops-install.sh'
    printf '%s\n%s\n%s\n%s\n%s' "$R1" "$R2" "$R3" "$R4" "$R5" | $SSH 'node /opt/ms-ops/ops.js restore && systemctl restart ms-ops'
    echo 'Now run: tools/vps.sh easy'
    ;;

  mailkey)
    # the key of Resend (news and offers from Shamar). It is typed here, never shown and never written into a file on this phone
    printf 'Paste the Resend key and press Enter (nothing is shown): '; read -rs K; echo
    case "$K" in re_*) : ;; *) echo 'That does not look like a Resend key (it starts with re_). Nothing was changed.'; exit 1 ;; esac
    printf 'RESEND_API_KEY=%s\n' "$K" | $SSH 'umask 077; read -r line; sed -i "/^RESEND_API_KEY=/d" /etc/ms-bot.env; printf "%s\n" "$line" >> /etc/ms-bot.env; chmod 600 /etc/ms-bot.env; systemctl restart ms-bot && sleep 3 && systemctl is-active ms-bot' && echo 'Key saved.'
    unset K
    ;;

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

  *) sed -n 2,13p "$0" ;;
esac
