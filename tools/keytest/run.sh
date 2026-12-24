#!/bin/bash
API=$1; cd /tmp/keys; R=result.txt; : > $R; bad=0; OLD=$(cat old.txt)
ok() { if [ "$2" = "$3" ]; then echo "OK    $1: $2" >> $R; else echo "WRONG $1: $2, expected $3" >> $R; bad=1; fi; }
put() { local o; o=$(timeout 90 adb install -r "$1" 2>&1); echo "      $1 -> $(echo "$o" | tail -1 | cut -c1-200)" >> $R; if echo "$o" | grep -q Success; then echo in; elif echo "$o" | grep -qi "signature\|UPDATE_INCOMPATIBLE"; then echo refused; else echo broken; fi; }
start() { adb logcat -c; timeout 30 adb shell am start -n zane.keytest/.Main > /dev/null; sleep 5; timeout 20 adb logcat -d -s KEYTEST:I | grep -o 'RUN .*' | tail -1; }
get() { echo "$1" | grep -o "$2=[^ ]*" | cut -d= -f2; }
echo "Android API $API" >> $R
for a in next fake alone; do adb push $a.apk /data/local/tmp/$a.apk > /dev/null; adb shell chmod 644 /data/local/tmp/$a.apk; done
NEWER=refused; [ "$API" -lt 28 ] && NEWER=in
ok "the app people have now" "$(put base.apk)" in
s=$(start); echo "      $s" >> $R
ok "its first certificate is the old key" "$(get "$s" mine)" "$OLD"
ok "its own check takes the new APK" "$(get "$s" next)" true
ok "its own check refuses the new key alone" "$(get "$s" alone)" false
ok "update to both keys" "$(put next.apk)" in
s=$(start); echo "      $s" >> $R
ok "the data is kept (second start)" "$(get "$s" starts)" 2
ok "version after the update" "$(get "$s" code)" 2
ok "the server still sees the old fingerprint" "$(get "$s" mine)" "$OLD"
ok "the next update after that" "$(put later.apk)" in
ok "a false APK with only the old key" "$(put fake.apk)" $NEWER
adb uninstall zane.keytest > /dev/null
ok "somebody new installs it" "$(put next.apk)" in
s=$(start); echo "      $s" >> $R
ok "somebody new: the fingerprint the server knows" "$(get "$s" mine)" "$OLD"
ok "somebody new: the next update" "$(put later.apk)" in
ok "somebody new: a false APK with only the old key" "$(put fake.apk)" $NEWER
[ $bad = 0 ] && echo "KEYS OK" >> $R || echo "KEYS FAILED" >> $R
cat $R; exit $bad
