#!/bin/bash
# Game Mode on an emulated phone, with the real Shizuku: every tool is tapped like a person does, and what came of it is read.
D=/tmp/phone; P=com.shamar.videosaver; S=moe.shizuku.privileged.api; R=$D/result.txt; : > $R
adb() { command timeout 60 adb "$@"; }
pic() { adb exec-out screencap -p > $D/$1.png; }
ok() { if [ "$1" = 0 ]; then echo "OK   $2" >> $R; else echo "FAIL $2" >> $R; fi; }
has() { case "$1" in *"$2"*) ok 0 "$3";; *) ok 1 "$3: $(echo "$1" | tail -3 | cut -c1-200)";; esac; }
adb unroot > /dev/null 2>&1; sleep 3; adb wait-for-device   # as on a real phone; and Shizuku dies when the line changes
command timeout 200 adb install -r build/app/outputs/flutter-apk/app-release.apk > $D/install.txt 2>&1; adb install -r /tmp/fake.apk >> $D/install.txt 2>&1; adb install -r /tmp/shizuku.apk >> $D/install.txt 2>&1
adb shell pm grant $P android.permission.POST_NOTIFICATIONS 2>/dev/null; adb shell pm grant $P android.permission.RECORD_AUDIO
adb shell settings put secure immersive_mode_confirmations confirmed
# before Shizuku is there: the page must say so
adb shell am start -W -n $P/.MainActivity > /dev/null; sleep 9; pic 01_none
has "$(adb logcat -d | grep GAMETEST | tail -1)" "stopped" "Shizuku is installed but not started"
adb shell am start -W -n $S/moe.shizuku.manager.MainActivity > /dev/null 2>&1; sleep 4
L=$(adb shell pm path $S | head -1 | sed 's/package://; s/base.apk//' | tr -d '\r')
adb shell am start -W -n $P/.MainActivity > /dev/null; sleep 3 # the app is open when Shizuku starts
adb shell "${L}lib/x86_64/libshizuku.so" > $D/shizuku.txt 2>&1 || adb shell sh /sdcard/Android/data/$S/start.sh >> $D/shizuku.txt 2>&1
sleep 3; pic 02_ask
# Shizuku's own question: "Allow all the time"
adb shell settings put global hide_error_dialogs 1 # the home page of the emulator is sometimes too slow and covers everything
allow() { # the page behind it moves, so its words cannot be read: it is tapped where it is
  for i in $(seq 1 10); do
    adb shell dumpsys window | grep -E "mCurrentFocus" | grep -qi "shizuku" && { sleep 1.5; pic 03_question; adb shell input tap 540 1202; sleep 4; return 0; }; sleep 2
  done; return 1
}
allow; ok $? "Shizuku asks while the app was already open"; adb logcat -d | grep -E "GAMETEST ask|hizuku" | tail -25 > $D/ask.txt
has "$(adb logcat -d | grep GAMETEST | tail -2)" "ready" "Shizuku said yes"
adb shell appops set $P SYSTEM_ALERT_WINDOW allow
adb logcat -c; adb shell am force-stop $P; adb shell am start -W -n $P/.MainActivity > /dev/null; sleep 3; adb logcat -d | grep -q "GAMETEST ready" || allow
for i in $(seq 1 25); do adb logcat -d | grep -q "FAKEGAME.*SIZE" && break; sleep 2; done; sleep 7
adb logcat -d | grep GAMETEST | tail -5 >> $R
pic 10_game
has "$(adb logcat -d | grep GAMETEST)" "Fake Game" "the game was found by itself"
adb logcat -d | grep -q 'GAMETEST play true' || { echo 'the game never started' >> $R; pic 10_stuck; adb logcat -d | grep -E 'ZonaraGame|Shizuku|AndroidRuntime' | tail -60 > $D/log.txt; exit 0; }
T() { adb logcat -d -s GAMESLOW:W | grep GAMESLOW >> $D/slow.txt; adb logcat -c; adb shell am startservice -a tell -n $P/.GameService > /dev/null 2>&1 || adb shell am start-foreground-service -a tell -n $P/.GameService > /dev/null; for q in 1 2 3 4 5 6 7 8 9 10 11 12; do sleep .5; adb logcat -d -s GAMEPOS:I | grep -q -- "---" && break; done; sleep .7; adb logcat -d -s GAMEPOS:I | sed 's/^.*GAMEPOS *: //' | tr -d '\r' | awk '/^---/{if (b != "") k=b; b=""; next} {b=b $0 "\n"} END{printf "%s", b != "" ? b : k}'; }
# tap NAME: taps the word where it is
tap() { local l; l=$(T | grep -F -- "$1|" | head -1); [ -n "$l" ] || { echo "     (not on the screen: $1)" >> $R; return 1; }; adb shell input tap $(echo "$l" | cut -d'|' -f2) $(echo "$l" | cut -d'|' -f3); sleep ${2:-1}; }
tool() { tap "ball:Z" 1.2; tap "$1" ${2:-1.5}; }
N=$(T); echo "$N" | head -12 >> $R
has "$N" "fps" "FPS is measured"; echo "$N" | grep -q "ms" ; ok $? "ping is measured"
tap "ball:Z" 1.5; pic 11_panel; tap "ball:Z" 1
# crosshair
tool Crosshair; pic 12_cross; N=$(T); echo "$N" | grep -i "cross\|Middle" | sed 's/^/     /' >> $R; has "$N" "crossmark" "one tap on Crosshair shows it"
tap "→" .6; tap "↓" .6; X1=$(T | grep crossmark); tap Middle .6; X2=$(T | grep crossmark); [ "$X1" != "$X2" ]; ok $? "the crosshair can be moved ($X1 to $X2)"; tap Off 1; N=$(T); echo "$N" | grep -q crossmark; [ $? = 1 ]; ok $? "off takes it away"; tap On 1; has "$(T)" "crossmark" "on brings it back"
tap "ball:Z" 1; pic 13_cross_game
# the finger still reaches the game through the sign and beside the button
W=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | head -1); H=${W#*x}; W=${W%x*}; CX=$((H / 2)); CY=$((W / 2))
adb logcat -c; adb shell input tap $CX $CY; sleep 1; has "$(adb logcat -d -s FAKEGAME:I)" "TOUCH 0 of 1 at $CX $CY" "a tap goes through the crosshair"
# macro: three places
tool Macro; pic 14_macros; tap "+ Macro"; adb shell input tap $((CX - 300)) $((CY + 150)); sleep .6; adb shell input tap $CX $((CY - 100)); sleep .6; adb shell input tap $((CX + 250)) $((CY + 180)); sleep .6; pic 15_points; tap Save 2; pic 16_macro_key
adb logcat -c; tap "ball:M1" 2; M=$(adb logcat -d -s FAKEGAME:I | grep "TOUCH 0"); echo "$M" | tail -4 | sed 's/.*TOUCH/     TOUCH/' >> $R
has "$M" "$((CX - 300)) $((CY + 150))" "macro taps the first place"; has "$M" "$((CX + 250)) $((CY + 180))" "macro taps the last place"
# combo: a swipe is recorded and played
tool Combo; adb shell input swipe $((CX - 200)) $((CY + 100)) $((CX + 200)) $((CY - 100)) 500; sleep .5; pic 17_tape; tap Save 2
adb logcat -c; tap "ball:C1" 2.5; M=$(adb logcat -d -s FAKEGAME:I); n=$(echo "$M" | grep -c "TOUCH 2"); [ "$n" -gt 4 ]; ok $? "combo plays the swipe ($n moves)"; has "$M" "TOUCH 1" "combo lets go at the end"; pic 18_keys
# silence
tool Silence; [ "$(adb shell settings get global heads_up_notifications_enabled | tr -d '\r')" = 0 ]; ok $? "messages do not drop down"; tap "ball:Z" 1
tool "Clean RAM" 3; pic 19_clean; sleep 4
tool Screenshot 4; adb shell ls -l /sdcard/Pictures/Zonara > $D/shots.txt 2>&1; grep -q png $D/shots.txt; ok $? "screenshot is in Pictures/Zonara"; F=$(grep -o 'Zonara-.*png' $D/shots.txt | head -1 | tr -d '\r'); adb pull "/sdcard/Pictures/Zonara/$F" $D/20_shot.png > /dev/null 2>&1
# numbers of the phone itself
A=$(adb shell settings get global private_dns_mode | tr -d '\r'); tool DNS 2; [ "$(adb shell settings get global private_dns_specifier | tr -d '\r')" = one.one.one.one ]; ok $? "DNS is Cloudflare"; tap "ball:Z" 1
tool "Refresh rate" 1.5; pic 21_hz; L1=$(T | grep " Hz|" | head -1 | cut -d'|' -f1); tap "$L1" 2; echo "$(adb shell settings get system peak_refresh_rate)" | grep -qE "[0-9]"; ok $? "refresh rate is set ($L1)"; tap "ball:Z" 1
# screen size: goes back by itself, and stays when it is kept
tool "Screen size" 1.5; pic 22_size; tap Light 4; pic 23_light; adb shell wm size | grep -q Override; ok $? "screen is smaller"; sleep 15; adb shell wm size | grep -q Override; [ $? = 1 ]; ok $? "screen went back by itself"; sleep 2
tool "Screen size" 1.5; tap Stretch 3.5; pic 24_stretch; tap Keep 1; sleep 14; adb shell wm size | grep -q Override; ok $? "kept screen size stays"; pic 25_kept
tool Sound 1.5; pic 26_sound; tap Bass 1.5; tap "ball:Z" 1
# the network: SteadyNet runs with the game, and the page shows it
adb shell dumpsys activity services $P | grep -q SteadyService; ok $? "SteadyNet runs with the game"
tool Network 2.5; pic 26_net; N=$(T); echo "$N" | grep -i "net\|ms\|%\|pro" | sed 's/^/     /' | head -12 >> $R; has "$N" "The network is" "the network is judged"; has "$N" "0%" "lost answers are counted"
has "$N" "Pro" "a Pro tool is marked for somebody without Pro"
adb shell cmd netpolicy get restrict-background | grep -qi enabled; [ $? = 1 ]; ok $? "without Pro other apps are left alone"
# with Pro: the data of other apps waits, Wi-Fi does not sleep
adb shell am startservice -a pro -n $P/.GameService > /dev/null 2>&1; sleep 2; tap "ball:Z" 1; tool Network 2; tap saver 3; pic 26_netpro
adb shell cmd netpolicy get restrict-background | tee -a $R | grep -qi enabled; ok $? "Pro: other apps wait"; adb shell cmd netpolicy list restrict-background-whitelist >> $R 2>&1
adb shell dumpsys wifi | grep -i "zonara:game\|low.latency" | head -4 >> $R; adb shell dumpsys wifi | grep -q "zonara:game"; ok $? "Pro: Wi-Fi is held awake"
tap "ball:Z" 1
# nothing comes through any more
adb shell svc wifi disable; adb shell svc data disable; N=""; for q in $(seq 1 14); do N=$(T); echo "$N" | grep -q "The network is stuck" && break; sleep .5; done; pic 26_stuck; has "$N" "The network is stuck" "a dead line is told"; adb shell svc wifi enable; adb shell svc data enable; sleep 9
# record: Android's own question is answered
yes() { for i in 1 2 3 4 5; do adb shell uiautomator dump /sdcard/u.xml > /dev/null 2>&1; B=$(adb shell cat /sdcard/u.xml | tr '>' '\n' | grep -E 'text="(Start now|Start|Share screen|START NOW|Start recording|Next)"|resource-id="android:id/button1"' | grep -v 'text="Cancel"' | head -1 | grep -oE '\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]' | head -1 | tr -c '0-9' ' '); [ -n "$B" ] && { set -- $B; adb shell input tap $((($1 + $3) / 2)) $((($2 + $4) / 2)); return 0; }; adb shell input swipe $CX $((CY + 200)) $CX $((CY - 250)) 300; sleep 1; done; return 1; }
tool Record 2.5; pic 27_question; yes; ok $? "Android asks about the recording"; sleep 9; pic 28_recording; tool Stop 6; pic 29_saved
adb shell ls -l /sdcard/Movies/Zonara > $D/movies.txt 2>&1; F=$(grep -o 'Zonara-.*mp4' $D/movies.txt | head -1 | tr -d '\r'); [ -n "$F" ]; ok $? "video is in Movies/Zonara"; adb pull "/sdcard/Movies/Zonara/$F" $D/rec.mp4 > /dev/null 2>&1
ffprobe -v error -show_entries stream=codec_name,width,height,nb_frames,duration -of compact $D/rec.mp4 >> $R 2>&1; ffprobe -v error -show_entries stream=codec_type -of csv $D/rec.mp4 | grep -q video; ok $? "video plays"
V=$(ffmpeg -nostdin -i $D/rec.mp4 -af volumedetect -vn -f null - 2>&1 | grep max_volume); echo "     sound: $V" >> $R; ffmpeg -nostdin -v error -ss 3 -i $D/rec.mp4 -frames:v 1 -y $D/30_video.png
tool Magnifier 2.5; yes; sleep 5; pic 31_lens; N=$(adb shell dumpsys display | grep -c zonara-lens); [ "$N" -gt 0 ]; ok $? "magnifier is open"; tool Magnifier 1.5; tap "ball:Z" .5
# another app in front: everything goes away, and comes back with the game
adb shell input keyevent HOME; sleep 9; pic 32_home; T | grep -q "ball:Z"; [ $? = 1 ]; ok $? "the button goes away outside the game"
adb shell am start -n test.fakegame/.A > /dev/null; sleep 8; T | grep -q "ball:Z"; ok $? "the button is back in the game"
# a game on its side and upright
adb shell dumpsys meminfo $P | grep -E "TOTAL( PSS)?:" | head -1 >> $R
# the end: everything goes back
tap "ball:Z" 1.5; tap End 4; pic 33_end
adb shell wm size | grep -q Override; [ $? = 1 ]; ok $? "screen size is back"
[ "$(adb shell settings get global heads_up_notifications_enabled | tr -d '\r')" = 1 ]; ok $? "messages drop down again"
[ "$(adb shell settings get global private_dns_mode | tr -d '\r')" != hostname ]; ok $? "DNS is back (was $A)"
adb logcat -d | grep -cE "FATAL EXCEPTION" | grep -q '^0$'; ok $? "nothing crashed"
adb shell cmd netpolicy get restrict-background | grep -qi enabled; [ $? = 1 ]; ok $? "other apps have their data back"
adb shell dumpsys activity services $P | grep -q SteadyService; [ $? = 1 ]; ok $? "SteadyNet ended with the game"
adb shell dumpsys wifi | grep -q "zonara:game.*held\|WifiLock{zonara:game"; [ $? = 1 ]; ok $? "Wi-Fi is let go"
# the app is killed in the middle: Shizuku's side puts everything back
adb logcat -c; adb shell am force-stop $P; adb shell am start -W -n $P/.MainActivity > /dev/null; for i in $(seq 1 25); do adb logcat -d | grep -q "GAMETEST play" && break; sleep 2; done; sleep 9
tool "Screen size" 1.5; tap Stretch 3.5; tap Keep 1; adb shell wm size | grep -q Override; ok $? "second game: stretched"; adb shell am force-stop $P; sleep 4; adb shell wm size | grep -q Override; [ $? = 1 ]; ok $? "killed in the middle: screen is back"
adb shell am start -W -n $P/.MainActivity > /dev/null; sleep 8; adb logcat -d | grep GAMETEST | tail -2 | cut -c1-600 >> $R; sleep 20; pic 34_page
N=$(T); echo "$N" | grep ball | sed 's/^/     /' >> $R; X=$(echo "$N" | grep '^ball:M1' | cut -d'|' -f2); [ "$(echo "$N" | grep -c '^ball:')" = 3 ] && [ "${X:-0}" -gt 1500 ]; ok $? "after a restart every button is once there, in its place"
adb logcat -d | grep -E "ZonaraGame|AndroidRuntime|FATAL|ShizukuUser|GameShell" | tail -120 > $D/log.txt
echo "DONE $(grep -c ^OK $R) ok, $(grep -c ^FAIL $R) failed" >> $R
exit 0
