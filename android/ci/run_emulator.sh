#!/bin/bash
# Installs the emulator build and drives it (drive.py): screenshots, the screens' texts and the log go to /tmp/shots.
set -u
mkdir -p /tmp/shots
APK=$(find "$APK_DIR" -name '*.apk' | head -1)
[ "${RELEASE:-}" = 1 ] && { adb root; sleep 5; adb wait-for-device; }
adb install -r -g "$APK" || exit 1
adb shell settings put global hide_error_dialogs 1
adb logcat -G 16M
adb logcat -c
adb shell settings put secure show_ime_with_hard_keyboard 0
for i in 1 2 3 4 5 6; do # the first tries may come before the system is ready
  adb shell cmd locale set-app-locales org.astragram.messenger --user 0 --locales ru-RU
  adb shell cmd locale get-app-locales org.astragram.messenger --user 0 | tee /dev/stderr | grep -q ru && break
  sleep 5
done
# Telegram's own Russian texts: the app gets them from Telegram's server, which does not always answer the emulator.
curl -sfL -m 60 -o /tmp/ru.xml https://translations.telegram.org/ru/android/export; ls -la /tmp/ru.xml; head -c 300 /tmp/ru.xml
if [ "${PART:-}" = scenes-round ]; then # paintings with a face, for the search of faces
  curl -sfL -m 60 -A 'ci-check/1.0' -o /tmp/mona.jpg 'https://commons.wikimedia.org/wiki/Special:FilePath/Mona_Lisa,_by_Leonardo_da_Vinci,_from_C2RMF_retouched.jpg?width=640'
  curl -sfL -m 60 -A 'ci-check/1.0' -o /tmp/pearl.jpg 'https://commons.wikimedia.org/wiki/Special:FilePath/1665_Girl_with_a_Pearl_Earring.jpg?width=640'
  ls -la /tmp/*.jpg
fi
python3 android/ci/drive.py
CODE=$?
timeout 90 adb logcat -d > /tmp/logcat.txt
grep -A25 'FATAL EXCEPTION' /tmp/logcat.txt | head -200 > /tmp/shots/fatal.txt
grep -E 'FATAL EXCEPTION|AndroidRuntime|AstraGram|tombstoned|F DEBUG' -A3 /tmp/logcat.txt | head -400 > /tmp/shots/crashes.txt
grep -A30 'FATAL EXCEPTION' /tmp/logcat.txt | head -90
exit $CODE
