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
for m in transformer effect common exoplayer exoplayer-hls session datasource datasource-okhttp database; do
  if [[ $f == *.kts ]]; then echo "    implementation(\"androidx.media3:media3-$m:$v\")"; else echo "    implementation 'androidx.media3:media3-$m:$v'"; fi
done >> $f
# Game Mode: Shizuku's own small library, and the reader of the line icons
for m in dev.rikka.shizuku:api:13.1.5 dev.rikka.shizuku:provider:13.1.5 androidx.core:core:1.13.1; do
  if [[ $f == *.kts ]]; then echo "    implementation(\"$m\")"; else echo "    implementation '$m'"; fi
done >> $f
echo '}' >> $f

# Zane Music finds the sound of a song with NewPipeExtractor (GPL-3.0). It is on JitPack, and uses parts of Java that
# older phones do not have: "desugaring" packs those into the app.
python3 - <<'PY'
import os, re
kts = os.path.exists('android/app/build.gradle.kts')
f = 'android/app/build.gradle.kts' if kts else 'android/app/build.gradle'
s = open(f).read()
on = 'isCoreLibraryDesugaringEnabled = true' if kts else 'coreLibraryDesugaringEnabled true'
s, n = re.subn(r'(compileOptions\s*\{)', lambda m: m.group(1) + '\n        ' + on, s, count=1)
assert n, 'compileOptions not found in ' + f
if kts:
    s += """
dependencies {
    implementation("com.github.teamnewpipe:NewPipeExtractor:v0.27.1")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.5")
}
"""
else:
    s += """
dependencies {
    implementation 'com.github.teamnewpipe:NewPipeExtractor:v0.27.1'
    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs_nio:2.1.5'
}
"""
open(f, 'w').write(s)
g = 'android/build.gradle.kts' if os.path.exists('android/build.gradle.kts') else 'android/build.gradle'
s = open(g).read()
# only this one library may come from JitPack
if g.endswith('.kts'):
    s += """
allprojects {
    repositories {
        maven {
            url = uri("https://jitpack.io")
            content { includeGroupByRegex("com\\\\.github\\\\.(teamnewpipe|TeamNewPipe).*") }
        }
    }
}
"""
else:
    s += """
allprojects { repositories { maven { url 'https://jitpack.io'; content { includeGroupByRegex 'com\\\\.github\\\\.(teamnewpipe|TeamNewPipe).*' } } } }
"""
open(g, 'w').write(s)
PY
