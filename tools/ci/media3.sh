#!/bin/bash
# Adds Google's Media3 Transformer (cuts and shrinks a picked video on the phone). All parts of Media3 must have ONE version,
# so it takes the one the video player of the app brings. Runs after "flutter create" and "flutter pub get".
set -euo pipefail
root=$(python3 - <<'PY'
import json, urllib.parse
for p in json.load(open('.dart_tool/package_config.json'))['packages']:
    if p['name'] == 'video_player_android': print(urllib.parse.unquote(p['rootUri'].replace('file://', '')))
PY
)
v=$(cat "$root"/android/build.gradle* | grep -iE 'exoplayer|media3' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
[ -n "$v" ] || { echo "::error::Media3 version of the video player not found in $root"; exit 1; }
echo "Media3 $v (video player: $(basename "$root"))"
if [ -f android/app/build.gradle.kts ]; then f=android/app/build.gradle.kts; else f=android/app/build.gradle; fi
printf '\ndependencies {\n' >> $f
for m in transformer effect common; do
  if [[ $f == *.kts ]]; then echo "    implementation(\"androidx.media3:media3-$m:$v\")"; else echo "    implementation 'androidx.media3:media3-$m:$v'"; fi
done >> $f
echo '}' >> $f
