#!/bin/bash
# The APK was 68 MB: it held the program three times (two kinds of phone processors and one that only computers have) and all of it
# unpacked. This makes it small.
#   small_apk.sh gradle          before the build: the libraries go into the APK packed
#   small_apk.sh split V OUTDIR  after the build: OUTDIR/Zanebot-V.apk (all phones), Zanebot-V-arm64.pkg and Zanebot-V-arm32.pkg
#                                (one kind each; the app picks its own). Not named .apk: the license Worker takes the first .apk.
set -euo pipefail
if [ "$1" = gradle ]; then
  if [ -f android/app/build.gradle.kts ]; then
    printf '\nandroid {\n    packaging {\n        jniLibs {\n            useLegacyPackaging = true\n        }\n    }\n}\n' >> android/app/build.gradle.kts
  else
    printf '\nandroid {\n    packagingOptions {\n        jniLibs {\n            useLegacyPackaging true\n        }\n    }\n}\n' >> android/app/build.gradle
  fi
  exit 0
fi
V=$2; OUT=$3; APK=build/app/outputs/flutter-apk/app-release.apk
BT=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
prop() { sed -n "s/^$1=//p" android/key.properties; }
export KS_PASS="$(prop storePassword)" KEY_PASS="$(prop keyPassword)"
one() {   # $1 = file to make, the rest = library folders to take out
  local to=$1; shift
  cp "$APK" /tmp/part.apk
  local del=(); for a in "$@"; do del+=("lib/$a/*"); done
  zip -q -d /tmp/part.apk "${del[@]}" "META-INF/*.SF" "META-INF/*.RSA" "META-INF/MANIFEST.MF" || [ $? = 12 ]
  "$BT/zipalign" -f -p 4 /tmp/part.apk /tmp/aligned.apk
  "$BT/apksigner" sign --ks "android/app/$(prop storeFile)" --ks-key-alias "$(prop keyAlias)" --ks-pass env:KS_PASS --key-pass env:KEY_PASS --out "$to" /tmp/aligned.apk
  rm -f "$to.idsig" /tmp/part.apk /tmp/aligned.apk
  "$BT/apksigner" verify "$to"
  echo "$(basename "$to"): $(stat -c %s "$to") bytes, $(unzip -l "$to" | grep -oE 'lib/[^/]+' | sort -u | tr '\n' ' ')"
}
mkdir -p "$OUT"
one "$OUT/Zanebot-$V.apk" x86 x86_64
one "$OUT/Zanebot-$V-arm64.pkg" x86 x86_64 armeabi-v7a
one "$OUT/Zanebot-$V-arm32.pkg" x86 x86_64 arm64-v8a
# a phone without its libraries would crash at the start: never publish that
for f in "$OUT/Zanebot-$V.apk:arm64-v8a" "$OUT/Zanebot-$V.apk:armeabi-v7a" "$OUT/Zanebot-$V-arm64.pkg:arm64-v8a" "$OUT/Zanebot-$V-arm32.pkg:armeabi-v7a"; do
  for so in libflutter.so libapp.so; do unzip -l "${f%%:*}" "lib/${f##*:}/$so" >/dev/null || { echo "::error::$so is missing in $f"; exit 1; }; done
done
