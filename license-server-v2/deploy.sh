#!/data/data/com.termux/files/usr/bin/bash
# Deploys worker.js to Cloudflare from Termux (no wrangler needed). Keeps existing secrets + D1 binding.
# Needs: export CF_ACCOUNT_ID=...  and  export CF_API_TOKEN=...   (token: "Edit Cloudflare Workers" template)
set -e
cd "$(dirname "$0")"
: "${CF_ACCOUNT_ID:?set CF_ACCOUNT_ID first}"
: "${CF_API_TOKEN:?set CF_API_TOKEN first}"
cat > /tmp/vidro_meta.json <<'JSON'
{"main_module":"worker.js","compatibility_date":"2024-11-01",
 "bindings":[{"type":"d1","name":"DB","id":"dfe24a0b-ff23-4e86-99d0-362a7ea6b10b"}],
 "keep_bindings":["secret_text","plain_text"]}
JSON
curl -sS -X PUT "https://api.cloudflare.com/client/v4/accounts/$CF_ACCOUNT_ID/workers/scripts/vidro-license" \
  -H "Authorization: Bearer $CF_API_TOKEN" \
  -F "metadata=@/tmp/vidro_meta.json;type=application/json" \
  -F "worker.js=@worker.js;type=application/javascript+module" | head -c 600
echo
