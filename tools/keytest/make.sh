#!/bin/bash
# base = the app people have (old key). next, later = signed with the real script and both keys. fake = the old key only. alone = the new key only.
set -euo pipefail
W=/tmp/keys; T="$(cd "$(dirname "$0")" && pwd)"; BT=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1); J=$(ls -d "$ANDROID_HOME"/platforms/android-3[4-9]/android.jar | sort -V | tail -1)
echo "build tools $BT, $J"; cd $W
keytool -genkeypair -keystore old.jks -storetype PKCS12 -alias a -storepass testtest -keyalg RSA -keysize 2048 -validity 9000 -dname CN=old
keytool -genkeypair -keystore new.jks -storetype PKCS12 -alias zanebot -storepass testtest2 -keyalg RSA -keysize 4096 -validity 9000 -dname CN=new
mkdir -p c && javac -source 8 -target 8 -cp "$J" -d c "$T/Main.java" && "$BT/d8" --min-api 24 --lib "$J" --output . $(find c -name '*.class')
raw() { "$BT/aapt2" link -o "$2" --manifest "$T/AndroidManifest.xml" -I "$J" --version-code "$1" --version-name "$1"; zip -q "$2" classes.dex; unzip -l "$2" classes.dex > /dev/null; "$BT/zipalign" -f 4 "$2" "$2.a"; mv "$2.a" "$2"; }
export KS_PASS=testtest KEY_PASS=testtest OLD_KS=$W/old.jks OLD_ALIAS=a NEW_KS_PASS=testtest2 NEW_ALIAS=zanebot
raw 1 r1.apk; raw 2 r2.apk; raw 3 r3.apk; raw 9 r9.apk
bash "$T/../ci/sign_apk.sh" r1.apk base.apk
bash "$T/../ci/sign_apk.sh" r9.apk fake.apk
NEW_KS=$W/new.jks bash "$T/../ci/sign_apk.sh" r2.apk next.apk
NEW_KS=$W/new.jks bash "$T/../ci/sign_apk.sh" r3.apk later.apk
OLD_KS=$W/new.jks OLD_ALIAS=zanebot KS_PASS=testtest2 KEY_PASS=testtest2 bash "$T/../ci/sign_apk.sh" r9.apk alone.apk
keytool -exportcert -keystore old.jks -alias a -storepass testtest 2>/dev/null | sha256sum | cut -c1-64 > old.txt
"$BT/apksigner" verify --print-certs -v next.apk; ls -l *.apk
