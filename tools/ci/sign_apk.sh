#!/bin/bash
# sign_apk.sh IN OUT      signs a zip-aligned APK.
# OLD_KS, OLD_ALIAS, KS_PASS, KEY_PASS   the key every installed app knows (needed for every update, also after the change of keys)
# NEW_KS, NEW_ALIAS, NEW_KS_PASS         the new key. Not set = signed with the old key only, as always.
# With both, the APK carries a proof, signed by the old key, that the new key takes over: Android 9 and later then trust the new
# key and refuse an update that has only the old one. Android 8 and earlier do not know this and go on with the old key.
set -euo pipefail
IN=$1; OUT=$2
BT=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
OLD=(--ks "$OLD_KS" --ks-key-alias "$OLD_ALIAS" --ks-pass env:KS_PASS --key-pass env:KEY_PASS)
if [ -z "${NEW_KS:-}" ]; then
  "$BT/apksigner" sign "${OLD[@]}" --out "$OUT" "$IN"
  rm -f "$OUT.idsig"; "$BT/apksigner" verify "$OUT"; exit 0
fi
export NEW_KS_PASS
NEW=(--ks "$NEW_KS" --ks-key-alias "$NEW_ALIAS" --ks-pass env:NEW_KS_PASS --key-pass env:NEW_KS_PASS)
L=$(mktemp -u)
"$BT/apksigner" rotate --out "$L" --old-signer "${OLD[@]}" --set-rollback false --new-signer "${NEW[@]}"
"$BT/apksigner" sign --lineage "$L" --rotation-min-sdk-version 28 "${OLD[@]}" --next-signer "${NEW[@]}" --out "$OUT" "$IN"
rm -f "$OUT.idsig" "$L"
"$BT/apksigner" verify "$OUT"
# never publish an APK that installed apps would refuse: old phones must see the old key, new ones the new key with the proof
fp() { keytool -exportcert -keystore "$1" -alias "$2" -storepass "$3" 2>/dev/null | sha256sum | cut -c1-64; }
A=$(fp "$OLD_KS" "$OLD_ALIAS" "$KS_PASS"); B=$(fp "$NEW_KS" "$NEW_ALIAS" "$NEW_KS_PASS")
"$BT/apksigner" verify --print-certs --min-sdk-version 24 --max-sdk-version 27 "$OUT" | grep -qi "$A" || { echo "::error::the old key is missing in $OUT"; exit 1; }
"$BT/apksigner" verify --print-certs --min-sdk-version 28 "$OUT" | grep -qi "$B" || { echo "::error::the new key is missing in $OUT"; exit 1; }
P=$("$BT/apksigner" lineage --in "$OUT" --print-certs)
grep -qi "$A" <<<"$P" && grep -qi "$B" <<<"$P" || { echo "::error::the proof of the new key is missing in $OUT"; exit 1; }
echo "$(basename "$OUT"): signed with the old key and the new key"
