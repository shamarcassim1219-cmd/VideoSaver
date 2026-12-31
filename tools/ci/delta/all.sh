#!/bin/bash
# all.sh OUTDIR: small updates to the files in OUTDIR from the last releases (and from the owner's test APK), as OUTDIR/<first 16 of the
# SHA-256 of the APK that is installed>.patch. The phone knows its own SHA-256 and asks for that name; none there = the whole APK.
# Every one is tried here with the phone's own code. A small update that fails is left out; it never stops a release.
OUT=$1; D=$(mktemp -d); HERE=$(dirname "$0")
pip install -q bsdiff4 --break-system-packages 2>/dev/null || pip install -q bsdiff4 || exit 0
one() {   # old file, new file
  [ -s "$1" ] && [ -s "$2" ] || return 0
  local id; id=$(sha256sum "$1" | cut -c1-16)
  [ -e "$OUT/$id.patch" ] && return 0
  python3 "$HERE/make.py" "$1" "$2" "$D/p" && java -cp /tmp/delta com.shamar.videosaver.Delta "$1" "$D/p" "$D/back" && cmp -s "$D/back" "$2" || { echo "::warning::no small update from $3"; return 0; }
  # hardly smaller than the whole file: not worth it
  [ "$(stat -c %s "$D/p")" -lt $(( $(stat -c %s "$2") * 7 / 10 )) ] || { echo "$3: not smaller"; return 0; }
  cp "$D/p" "$OUT/$id.patch"; echo "small update from $3: $(stat -c %s "$D/p") bytes instead of $(stat -c %s "$2")"
}
new() { ls "$OUT"/Zanebot-*"$1" 2>/dev/null | head -1; }
gh api "repos/$GITHUB_REPOSITORY/releases?per_page=30" --jq '[.[]|select(.tag_name|startswith("msbot-v"))][0:6]|.[].assets[]|select(.name|test("apk$|pkg$"))|.name+" "+.browser_download_url' > "$D/list" || exit 0
while read -r name url; do
  curl -sfL --retry 3 -o "$D/old" "$url" || continue
  case $name in *arm64.pkg) n=$(new -arm64.pkg);; *arm32.pkg) n=$(new -arm32.pkg);; *) n=$(new .apk);; esac
  one "$D/old" "$n" "$name"
done < "$D/list"
if git fetch -q --depth 1 origin test-apk; then f=$(git ls-tree --name-only FETCH_HEAD | grep apk$ | head -1); git show "FETCH_HEAD:$f" > "$D/old" && one "$D/old" "$(new .apk)" "test $f"; fi
ls -l "$OUT"; exit 0
