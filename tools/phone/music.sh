#!/bin/bash
# On the emulator: Zane Music plays, goes on with the screen off, and its notification is there.
D=/tmp/phone; P=com.shamar.videosaver
adb logcat -c
timeout 120 adb install -r build/app/outputs/flutter-apk/app-release.apk > $D/install.txt 2>&1
adb shell pm grant $P android.permission.POST_NOTIFICATIONS || true
adb shell am start -W -n $P/.MainActivity > $D/am.txt 2>&1
sleep 9; adb exec-out screencap -p > $D/1_home.png
sleep 24; adb exec-out screencap -p > $D/2_player.png
sleep 14; adb exec-out screencap -p > $D/3_vinyl.png
adb shell input keyevent 26; echo "screen off $(date +%T)" >> $D/steps.log; sleep 22
adb shell dumpsys media_session | grep -A14 "$P" | head -40 > $D/session.txt
adb shell dumpsys activity services $P | grep -E "ServiceRecord|isForeground|foregroundServiceType" > $D/service.txt
adb shell input keyevent 26; adb shell input keyevent 82; adb shell cmd statusbar expand-notifications; sleep 3; adb exec-out screencap -p > $D/4_notification.png
for i in $(seq 1 130); do adb logcat -d | grep -q "MUSICTEST LINE cut" && break; sleep 2; done
adb shell svc wifi disable; adb shell svc data disable; echo "line off $(date +%T)" >> $D/steps.log; sleep 20
adb shell svc wifi enable; adb shell svc data enable; echo "line on $(date +%T)" >> $D/steps.log
for i in $(seq 1 60); do adb logcat -d | grep -q "MUSICTEST STALE" && break; sleep 1; done
for p in $(sudo ss -tnpH state established | grep qemu | grep -E ':443 ' | awk '{print $3}' | sed 's/.*://' | sort -u); do sudo iptables -I OUTPUT -p tcp --sport $p -j DROP; sudo iptables -I INPUT -p tcp --dport $p -j DROP; echo "dropped $p" >> $D/steps.log; done
adb shell cmd statusbar collapse; adb shell wm dismiss-keyguard
for t in 0 1 2; do
  for i in $(seq 1 60); do adb logcat -d | grep -q "MUSICTEST TOUR $t" && break; sleep 1.5; done
  for k in a b c; do adb exec-out screencap -p > $D/tour_$t$k.png; adb shell input swipe 540 1500 540 700 700; sleep 1.6; done
done
for i in $(seq 1 30); do adb logcat -d | grep -q "MUSICTEST END" && break; sleep 2; done
adb logcat -d | grep -E "MUSICTEST|ZaneMusic|AndroidRuntime|FATAL" | grep -vE "ZaneMusic: +(at |Caused|\.\.\.)" | tail -220 > $D/log.txt
exit 0
