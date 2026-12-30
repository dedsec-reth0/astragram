set -u
mkdir -p /tmp/shots
adb root; sleep 5; adb wait-for-device
adb shell wm size 720x1600; adb shell wm density 280
adb install -r -g /tmp/apk/astragram.apk || exit 1
adb shell settings put global hide_error_dialogs 1
for s in window_animation_scale transition_animation_scale animator_duration_scale; do adb shell settings put global $s 1; done
adb shell settings put secure show_ime_with_hard_keyboard 0
adb shell cmd locale set-app-locales org.astragram.messenger --locales ru-RU
adb shell settings put global sysui_demo_allowed 1
D="adb shell am broadcast -a com.android.systemui.demo -e command"
$D enter; $D clock -e hhmm 1402; $D battery -e level 100 -e plugged false; $D notifications -e visible false; $D network -e wifi show -e level 4
timeout 2700 python3 promo-android/record.py
