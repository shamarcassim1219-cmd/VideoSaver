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
# notifications of messages: the push arrives while the app is closed (only this build may use the plain http of the test server)
adb root > /dev/null; sleep 4; adb wait-for-device
adb shell input keyevent HOME; sleep 2
F=/data/data/$P/shared_prefs/zane.xml; adb shell am kill $P; sleep 1; adb shell "kill \$(pidof $P)" 2>/dev/null; sleep 1
U=$(adb shell stat -c %U /data/data/$P | tr -d '\r')
printf '<?xml version="1.0" encoding="utf-8" standalone="yes" ?>\n<map><string name="wa_keys">{&quot;94772222222&quot;:&quot;%s&quot;}</string><string name="wa_key">%s</string><string name="wa_n">94711234567</string><string name="wa_dev">phone-1</string><string name="wa_server">http://10.0.2.2:8099</string></map>\n' "$(printf 'b%.0s' $(seq 48))" "$(printf 'a%.0s' $(seq 48))" > /tmp/zane.xml
adb push /tmp/zane.xml $F > /dev/null; adb shell "chown $U:$U $F; chmod 660 $F; restorecon $F"
echo "wa: before pid $(adb shell pidof $P)" >> $D/start.txt; adb logcat -c
push() { adb shell am broadcast -a com.google.android.c2dm.intent.RECEIVE -n $P/com.google.firebase.iid.FirebaseInstanceIdReceiver --es from /topics/x --es google.message_id $1 --es type wa >> $D/start.txt 2>&1; }
# our server cannot be reached when the push comes: it is asked again by itself
push 1; sleep 12; adb shell dumpsys jobscheduler | grep -A40 "$P" | head -90 > $D/jobs.txt
python3 tools/phone/wa_server.py & W=$!
sleep 20; for i in $(seq 1 12); do sleep 5; adb shell dumpsys notification --noredact | grep -q Nimali && break; done
echo "after no answer: shown $(adb shell dumpsys notification --noredact | grep -c 'android.title=String (Nimali)') after ~$((20 + i * 5)) s" >> $D/start.txt
push 2
sleep 12; adb shell dumpsys notification --noredact | grep -E "NotificationRecord|android.title=|android.text=|actions|\"(Reply|Mark)" | head -80 > $D/wa_notes.txt
adb logcat -d | grep -E "AndroidRuntime|FATAL|FirebaseMess|ZonaraPush|WaJob|cleartext|$P" | tail -40 > $D/wa_log.txt
adb shell cmd statusbar expand-notifications; sleep 3; adb exec-out screencap -p > $D/wa.png; adb shell cmd statusbar collapse; kill $W
cp out/Zanebot-9.9.9-arm64.pkg /tmp/arm64.apk; go /tmp/arm64.apk arm64
exit 0
