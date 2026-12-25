#!/usr/bin/env bash
# Puts the caretaker (ops.js, next to this file) on the VPS as its own service. Run as root. Safe to run again: PIN and backup settings stay.
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
node --check "$D/ops.js"
export DEBIAN_FRONTEND=noninteractive
command -v sshpass >/dev/null && command -v rsync >/dev/null && command -v fuser >/dev/null || { apt-get update -q; apt-get install -yq sshpass rsync psmisc; } >/dev/null
mkdir -p /opt/ms-ops /var/lib/ms-ops && chmod 700 /var/lib/ms-ops
install -m 600 "$D/ops.js" /opt/ms-ops/ops.js
printf '{"type":"module"}' > /opt/ms-ops/package.json
cat > /etc/systemd/system/ms-ops.service <<'UNIT'
[Unit]
Description=Zanebot caretaker (Server page in Shamar)
After=network-online.target
Wants=network-online.target

[Service]
ExecStart=/usr/bin/node /opt/ms-ops/ops.js
Restart=always
RestartSec=2
KillMode=mixed
TimeoutStopSec=10

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable ms-ops >/dev/null 2>&1
systemctl restart ms-ops
for i in 1 2 3 4 5 6 7 8 9 10; do [ -S /run/ms-ops/ops.sock ] && systemctl is-active --quiet ms-ops && { echo "Caretaker: on"; exit 0; }; sleep 1; done
journalctl -u ms-ops --no-pager -n 10 -o cat; echo "!! The caretaker did not start"; exit 1
