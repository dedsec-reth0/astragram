#!/bin/bash
set -u
mkdir -p /tmp/shots
APK=$(find "$APK_DIR" -name '*.apk' | head -1)
ls -la "$APK"
adb install -r -g "$APK" || exit 1
adb logcat -c
adb shell monkey -p org.astragram.messenger -c android.intent.category.LAUNCHER 1
sleep 15
adb exec-out screencap -p > /tmp/shots/start.png
adb shell uiautomator dump /sdcard/u.xml > /dev/null; adb pull /sdcard/u.xml /tmp/shots/start.xml > /dev/null
adb logcat -d > /tmp/shots/logcat.txt
grep -A25 'FATAL EXCEPTION' /tmp/shots/logcat.txt | head -60
python3 - <<'P'
import re
print(re.findall(r'text="([^"]+)"', open('/tmp/shots/start.xml').read()))
P
