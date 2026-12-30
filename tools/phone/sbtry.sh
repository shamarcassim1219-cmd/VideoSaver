#!/bin/bash
D=/tmp/phone; P=com.shamar.videosaver
adb install -r --abi arm64-v8a /tmp/z.apk >> $D/r.txt 2>&1
adb shell pm grant $P android.permission.POST_NOTIFICATIONS
adb root >/dev/null; sleep 4; adb wait-for-device
for i in 1 2 3; do
  adb logcat -c; adb shell am start -W -n $P/.MainActivity > /dev/null; sleep 60
  adb exec-out screencap -p > $D/s$i.png
  adb logcat -d | grep -iE "shorebird|updater|patch|AndroidRuntime|FATAL|flutter" | tail -60 > $D/log$i.txt
  echo "start $i: pid $(adb shell pidof $P)" >> $D/r.txt
  adb shell "find /data/data/$P -path '*shorebird*' -type f -exec ls -l {} +" >> $D/r.txt 2>&1
  adb shell "find /data/data/$P -name state.json -path '*shorebird*' -exec cat {} +" >> $D/r.txt 2>&1; echo >> $D/r.txt
  adb shell am force-stop $P; sleep 3
done
exit 0
