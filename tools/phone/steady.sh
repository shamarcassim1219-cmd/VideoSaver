#!/bin/bash
# On the emulator, with mobile data only: SteadyNet asks, Airplane mode goes on and off (asked, and by itself when the line is dead).
D=/tmp/phone; P=com.shamar.videosaver
# nothing may wait for ever when the phone does not answer any more
adb() { command timeout 60 adb "$@"; }
adb logcat -c
command timeout 180 adb install -r build/app/outputs/flutter-apk/app-release.apk > $D/install.txt 2>&1
adb shell pm grant $P android.permission.POST_NOTIFICATIONS || true
adb shell svc wifi disable; adb shell svc data enable; sleep 6
# first the app alone: does the pretend phone itself live with it?
alive() { echo "$1 $(date +%T) devices: $(command timeout 20 adb devices | sed -n 2p) air: $(adb shell settings get global airplane_mode_on 2>&1) qemu: $(pgrep -fc qemu-system)" >> $D/alive.txt; }
alive before
adb shell am start -W -n $P/.MainActivity > $D/am.txt 2>&1; sleep 6; alive app
adb exec-out screencap -p > $D/0_app.png; alive picture
adb shell cmd role add-role-holder android.app.role.ASSISTANT $P > $D/role.txt 2>&1 || { adb shell settings put secure assistant $P/$P.SteadyAssist; adb shell settings put secure voice_interaction_service $P/$P.SteadyAssist; adb shell settings put secure voice_recognition_service $P/$P.SteadySpeech; }
adb shell settings get secure voice_interaction_service >> $D/role.txt
sleep 4; alive role
adb shell am force-stop $P; adb logcat -c; adb shell am start -W -n $P/.MainActivity >> $D/am.txt 2>&1; sleep 4; alive again
(sudo dmesg | tail -40; free -m; ls -la ~/.android/avd /tmp/android-* 2>/dev/null) > $D/host.txt 2>&1
[ "$(pgrep -fc qemu-system)" != 0 ] || { echo "the emulator itself died" >> $D/role.txt; exit 0; }
(while true; do echo "$(date +%T) $(adb shell settings get global airplane_mode_on) $(adb shell dumpsys activity activities | grep -m1 -oE 'ResumedActivity.*' | cut -c1-90)"; sleep .5; done) > $D/air.txt &
W=$!
tick() { for i in $(seq 1 75); do adb logcat -d | grep -qE "STEADYTEST $1 " && return; sleep 1; done; }
tick 14; adb exec-out screencap -p > $D/1_on.png
adb shell cmd statusbar expand-notifications; sleep 2; adb exec-out screencap -p > $D/2_notice.png; adb shell cmd statusbar collapse
tick 47; for i in 1 2 3 4 5 6; do adb exec-out screencap -p > $D/3_refresh$i.png; sleep 1; done
tick 80; adb exec-out screencap -p > $D/4_after.png
adb shell dumpsys activity services $P | grep -E "ServiceRecord|isForeground|types=" > $D/service.txt
tick 125
# the line is dead although the bars are there: nothing answers any more
adb root >/dev/null 2>&1; sleep 3; adb shell 'iptables -I OUTPUT -p udp --dport 53 -j DROP; iptables -I OUTPUT -p tcp --dport 443 -j DROP'; echo "dead $(date +%T)" >> $D/steps.log
sleep 45; adb exec-out screencap -p > $D/5_auto.png
adb shell 'iptables -D OUTPUT -p udp --dport 53 -j DROP; iptables -D OUTPUT -p tcp --dport 443 -j DROP'; echo "alive $(date +%T)" >> $D/steps.log
sleep 40; adb exec-out screencap -p > $D/6_back.png
adb shell cmd statusbar add-tile $P/$P.SteadyTile; sleep 1; adb shell cmd statusbar expand-settings; sleep 3; adb exec-out screencap -p > $D/7_tile.png
adb shell cmd statusbar click-tile $P/$P.SteadyTile; sleep 3; adb shell cmd statusbar collapse
adb shell input keyevent 26; sleep 4; adb shell input keyevent 26; sleep 2
adb shell dumpsys voiceinteraction | head -30 > $D/touch.txt
kill $W
adb logcat -d | grep -E "STEADYTEST|SteadyNet|AndroidRuntime|FATAL" | tail -400 > $D/log.txt
exit 0
