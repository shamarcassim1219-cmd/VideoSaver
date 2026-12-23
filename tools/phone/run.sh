#!/bin/bash
# On the emulator: install, start, wait for the results, take pictures while the ends of the bar are pulled.
D=/tmp/phone; P=com.shamar.videosaver
adb install -r build/app/outputs/flutter-apk/app-release.apk || exit 0
adb shell pm grant $P android.permission.POST_NOTIFICATIONS || true
adb logcat -c; adb shell am start -n $P/.MainActivity
for i in $(seq 1 100); do grep -q '^PAGE' $D/phone.txt 2>/dev/null && break; sleep 3; done
if [ -n "$PHOTO" ]; then
  read W H < <(adb shell wm size | tail -1 | grep -oE '[0-9]+x[0-9]+' | tr x ' ')
  s() { sleep 2; adb exec-out screencap -p > $D/$1.png; }
  sleep 4; s shot1; T=$((H * 57 / 1000))   # the row of tools
  adb shell input tap $((W * 91 / 100)) $T; sleep 1
  adb shell input swipe $((W / 4)) $((H * 45 / 100)) $((W * 3 / 4)) $((H * 55 / 100)) 500
  adb shell input swipe $((W * 3 / 4)) $((H * 45 / 100)) $((W / 4)) $((H * 55 / 100)) 500; s shot2
  adb shell input tap $((W * 78 / 100)) $T; sleep 3; adb shell input text Zanebot; s shot3
  adb shell input tap $((W * 90 / 100)) $T; sleep 2; adb shell input swipe $((W / 2)) $((H * 49 / 100)) $((W / 2)) $((H * 34 / 100)) 700; s shot4
  adb shell input tap $((W * 91 / 100)) $((H * 93 / 100)); sleep 6; s shot5
  adb logcat -d | grep -E "AndroidRuntime|FATAL|flutter" | tail -40 > $D/logcat.txt; exit 0
fi
sleep 12; adb exec-out screencap -p > $D/shot1.png
read W H < <(adb shell wm size | tail -1 | grep -oE '[0-9]+x[0-9]+' | tr x ' ')
python3 tools/phone/bar.py $D/shot1.png > $D/bar.txt; read L R Y < $D/bar.txt
if [ -n "$Y" ]; then for i in $(seq 1 25); do grep -q "file" $D/phone.txt && break; sleep 3; done; sleep 2; adb exec-out screencap -p > $D/shot1.png
  M=$(( (L + R) / 2 )); Q=$(( (R - L) / 4 ))
  adb shell input swipe $L $Y $((L + Q)) $Y 700; sleep 2; adb exec-out screencap -p > $D/shot2.png
  adb shell input swipe $R $Y $((R - Q)) $Y 700; sleep 9; adb exec-out screencap -p > $D/shot3.png
  adb shell input swipe $M $Y $((M + Q / 2)) $Y 700; sleep 9; adb exec-out screencap -p > $D/shot4.png
  adb shell input tap $((W / 2)) $((Y - H / 6)); sleep 2; adb exec-out screencap -p > $D/shot5.png
fi
adb logcat -d | grep -E "ZaneClip|AndroidRuntime|FATAL|flutter|Transformer" | tail -80 > $D/logcat.txt
exit 0
