#!/bin/bash
# The APK was 68 MB: it held the program three times (two kinds of phone processors and one that only computers have) and all of it
# unpacked. This makes it small.
#   small_apk.sh gradle          before the build: the libraries go into the APK packed
#   small_apk.sh split V OUTDIR  after the build: OUTDIR/Zanebot-V.apk (all phones), Zanebot-V-arm64.pkg and Zanebot-V-arm32.pkg
#                                (one kind each; the app picks its own). Not named .apk: the license Worker takes the first .apk.
set -euo pipefail
if [ "$1" = gradle ]; then
  command -v cwebp >/dev/null && command -v advzip >/dev/null || (sudo apt-get update -q; sudo apt-get install -yq webp advancecomp) >/dev/null 2>&1 || true
  # the pictures of the icon as WebP: the same look, a third of the size (the small white sign stays as it is)
  if command -v cwebp >/dev/null; then
    for p in android/app/src/main/res/{mipmap,drawable}-*/ic_launcher*.png; do
      [ -f "$p" ] || continue
      case $p in *foreground*|*monochrome*) q="-lossless";; *) q="-q 92";; esac
      cwebp -quiet $q -alpha_q 100 "$p" -o "${p%.png}.webp" && rm "$p"
    done
  fi
  # words of the libraries only in the languages of the app, and nothing that only programmers need
  F=android/app/build.gradle.kts; K=1; [ -f "$F" ] || { F=android/app/build.gradle; K=; }
  X="META-INF/*.version META-INF/*.kotlin_module META-INF/**/*.kotlin_module kotlin/** google/protobuf/** DebugProbesKt.bin org/mozilla/javascript/resources/Messages_*.properties"
  if [ -n "$K" ]; then
    L=$(for x in $X; do printf '"%s", ' "$x"; done)
    printf '\nandroid {\n    androidResources {\n        localeFilters += listOf("en", "si", "ta")\n    }\n    packaging {\n        jniLibs {\n            useLegacyPackaging = true\n        }\n        resources {\n            excludes += setOf(%s)\n        }\n    }\n}\n' "${L%, }" >> "$F"
  else
    L=$(for x in $X; do printf "'%s', " "$x"; done)
    printf '\nandroid {\n    androidResources {\n        localeFilters += ["en", "si", "ta"]\n    }\n    packagingOptions {\n        jniLibs {\n            useLegacyPackaging true\n        }\n        resources {\n            excludes += [%s]\n        }\n    }\n}\n' "${L%, }" >> "$F"
  fi
  exit 0
fi
V=$2; OUT=$3; APK=build/app/outputs/flutter-apk/app-release.apk
BT=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
prop() { sed -n "s/^$1=//p" android/key.properties; }
export KS_PASS="$(prop storePassword)" KEY_PASS="$(prop keyPassword)"
# packed once more, slowly and tighter. resources.arsc has to stay unpacked (Android 11 and later refuse the app otherwise).
if command -v advzip >/dev/null; then
  cp "$APK" /tmp/tight.apk
  if timeout 1500 advzip -z -4 -q /tmp/tight.apk && unzip -tq /tmp/tight.apk >/dev/null; then
    T=$(mktemp -d); (cd "$T" && unzip -q /tmp/tight.apk resources.arsc && zip -q -d /tmp/tight.apk resources.arsc && zip -q -X -0 /tmp/tight.apk resources.arsc)
    unzip -v /tmp/tight.apk resources.arsc | grep -q Stored && [ "$(stat -c %s /tmp/tight.apk)" -lt "$(stat -c %s "$APK")" ] && { echo "packed tighter: $(stat -c %s "$APK") -> $(stat -c %s /tmp/tight.apk)"; APK=/tmp/tight.apk; }
  fi
fi
# what changes with every version is packed so that a small update can make it again on the phone (tools/ci/delta)
J=android/app/src/main/java; mkdir -p /tmp/delta
javac -nowarn -d /tmp/delta $J/com/jcraft/jzlib/*.java $J/com/shamar/videosaver/Delta.java tools/ci/delta/Repack.java
java -cp /tmp/delta Repack "$APK" /tmp/again.apk && unzip -tq /tmp/again.apk > /dev/null
echo "for small updates: $(stat -c %s "$APK") -> $(stat -c %s /tmp/again.apk)"; APK=/tmp/again.apk
one() {   # $1 = file to make, the rest = library folders to take out
  local to=$1; shift
  cp "$APK" /tmp/part.apk
  local del=(); for a in "$@"; do del+=("lib/$a/*"); done
  zip -q -d /tmp/part.apk "${del[@]}" "META-INF/*.SF" "META-INF/*.RSA" "META-INF/MANIFEST.MF" || [ $? = 12 ]
  "$BT/zipalign" -f -p 4 /tmp/part.apk /tmp/aligned.apk
  OLD_KS="android/app/$(prop storeFile)" OLD_ALIAS="$(prop keyAlias)" bash tools/ci/sign_apk.sh /tmp/aligned.apk "$to"
  rm -f /tmp/part.apk /tmp/aligned.apk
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
