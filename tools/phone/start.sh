#!/bin/bash
# On the emulator: does the packed, obfuscated app start? Then the arm64 file too, where the emulator can run it.
D=/tmp/phone; P=com.shamar.videosaver
go() {   # $1 = apk, $2 = name
  adb uninstall $P > /dev/null 2>&1; adb logcat -c
  timeout 120 adb install -r "$1" > $D/$2.install.txt 2>&1 || { echo "$2: not installed: $(tail -1 $D/$2.install.txt)" >> $D/start.txt; return; }
  adb shell pm grant $P android.permission.POST_NOTIFICATIONS || true
  adb shell am start -W -n $P/.MainActivity > $D/$2.am.txt 2>&1; sleep 14; adb exec-out screencap -p > $D/$2.png
  adb logcat -d | grep -E "AndroidRuntime|FATAL|flutter|dlopen|UnsatisfiedLink" | tail -40 > $D/$2.log.txt
  echo "$2: running pid $(adb shell pidof $P)" >> $D/start.txt
}
go build/app/outputs/flutter-apk/app-release.apk x64
adb shell getprop ro.product.cpu.abilist >> $D/start.txt
cp out/Zanebot-9.9.9-arm64.pkg /tmp/arm64.apk; go /tmp/arm64.apk arm64
exit 0
