#!/bin/bash
# On the emulator: an installed version gets the small update, makes the new APK of it, and that one installs and runs.
# Then the same with a small update that does not fit: the whole APK has to come.
D=/tmp/phone; P=com.shamar.videosaver; R=$D/upd.txt
python3 tools/phone/upd_server.py & W=$!
adb uninstall $P > /dev/null 2>&1; adb install /tmp/upd/old.apk > /dev/null; adb shell pm grant $P android.permission.POST_NOTIFICATIONS
adb root > /dev/null; sleep 4; adb wait-for-device
adb shell am start -W -n $P/.MainActivity > /dev/null; sleep 10; adb shell input keyevent HOME; sleep 2
try() {
  adb shell am kill $P; adb shell "kill \$(pidof $P)" 2>/dev/null; sleep 2
  U=$(adb shell stat -c %U /data/data/$P | tr -d '\r'); F=/data/data/$P/shared_prefs/update_dl.xml
  echo '<?xml version="1.0" encoding="utf-8" standalone="yes" ?><map><string name="api">http://10.0.2.2:8099/api</string></map>' > /tmp/u.xml
  adb push /tmp/u.xml $F > /dev/null; adb shell "chown $U:$U $F; chmod 660 $F; restorecon $F"; adb logcat -c; : > $D/upd_asked.txt
  adb shell am broadcast -a com.google.android.c2dm.intent.RECEIVE -n $P/com.google.firebase.iid.FirebaseInstanceIdReceiver --es from /topics/x --es google.message_id u$1 --es type update --es code 99999 --es name 9.9.9 > /dev/null
  for i in $(seq 1 30); do sleep 3; adb shell dumpsys notification --noredact | grep -q "update is downloaded" && break; done
  echo "$1: after $((i * 3)) s, told to install: $(adb shell dumpsys notification --noredact | grep -c 'update is downloaded')" >> $R
  cat $D/upd_asked.txt >> $R
  adb shell "ls -l /sdcard/Android/data/$P/files; sha256sum /sdcard/Android/data/$P/files/update-99999.apk" >> $R 2>&1
  adb logcat -d | grep -E "ZonaraUpdate|AndroidRuntime|FATAL|DownloadManager" | tail -15 >> $R
}
sha256sum /tmp/upd/whole.apk >> $R
try fits
adb pull /sdcard/Android/data/$P/files/update-99999.apk /tmp/made.apk > /dev/null
adb shell cmd notification cancel_all 2>/dev/null; adb shell service call notification 1 > /dev/null 2>&1
head -c 5000 /tmp/upd/good.patch > /tmp/upd/$(cat /tmp/upd/id).patch; adb shell rm -f /sdcard/Android/data/$P/files/update-99999.apk
try broken
rm /tmp/upd/*.patch; adb shell rm -f /sdcard/Android/data/$P/files/update-99999.apk
sleep 5; adb shell service call notification 1 > /dev/null 2>&1
try none; sleep 15
# "Update" in the app: the new version comes without another question (Android 12+)
selfinstall() {
  adb push "$1" /data/local/tmp/n.apk > /dev/null; U=$(adb shell stat -c %U /data/data/$P | tr -d '\r')
  adb shell "cp /data/local/tmp/n.apk /data/data/$P/cache/update-99999.apk; chown $U:$U /data/data/$P/cache/update-99999.apk; restorecon /data/data/$P/cache/update-99999.apk"
  adb shell appops set $P REQUEST_INSTALL_PACKAGES allow; adb shell am force-stop $P; adb logcat -c; # not running: the test door is in onCreate
  adb shell am start -W -n $P/.MainActivity --es selftest /data/data/$P/cache/update-99999.apk > /dev/null
  for i in $(seq 1 30); do sleep 2; adb shell dumpsys package $P | grep -q "versionCode=99999" && break; done
  echo "by itself after $((i * 2)) s: $(adb shell dumpsys package $P | grep -m1 versionCode | tr -d '\r')" >> $R
  adb exec-out screencap -p > $D/self.png; sleep 6
  echo "told: $(adb shell dumpsys notification --noredact | grep -c 'Zonara is updated') asks: $(adb shell dumpsys activity activities | grep -ci packageinstaller)" >> $R
  adb logcat -d | grep -E "ZonaraUpdate|PackageInstaller|AndroidRuntime|FATAL" | tail -12 >> $R
}
selfinstall /tmp/made.apk
echo "install: $(adb install -r /tmp/made.apk 2>&1 | tail -1)" >> $R
adb shell am start -W -n $P/.MainActivity > /dev/null; sleep 25; adb exec-out screencap -p > $D/upd.png
adb logcat -d | grep -E "ZonaraChats|AndroidRuntime|FATAL" | tail -20 >> $R; kill $W; exit 0
