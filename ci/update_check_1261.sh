#!/bin/bash
# Prove the in-app updater offers 1.2.61: install the previous build (1.2.60),
# open Sona, and capture the update popup the app itself shows.
set -x
cd "${GITHUB_WORKSPACE:-/home/runner/work/sona/sona}" || true
mkdir -p /tmp/shots

adb install -r /tmp/apk/sona-x64-1260.apk || echo "INSTALL FAILED"
adb shell pm grant com.ambi.gold_paper_trading android.permission.POST_NOTIFICATIONS || true
adb shell monkey -p com.ambi.gold_paper_trading -c android.intent.category.LAUNCHER 1 || true
sleep 25
adb shell am start -n com.ambi.gold_paper_trading/.MainActivity || true

for i in 1 2 3 4 5 6 7 8 9 10; do
  FOCUS=$(adb shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus || true)
  echo "focus[$i]: $FOCUS"
  case "$FOCUS" in
    *gold_paper_trading*) break ;;
  esac
  sleep 5
done

sleep 20
adb exec-out screencap -p > /tmp/shots/10-open.png || true
adb shell uiautomator dump /sdcard/u10.xml || true
adb pull /sdcard/u10.xml /tmp/shots/u10.xml || true
python3 "${GITHUB_WORKSPACE:-.}/ci/dump_text.py" /tmp/shots/u10.xml > /tmp/shots/10-open-text.txt || true
cat /tmp/shots/10-open-text.txt || true

adb shell input tap 1001 210 || true
sleep 8
adb shell uiautomator dump /sdcard/u11.xml || true
adb pull /sdcard/u11.xml /tmp/shots/u11.xml || true
python3 "${GITHUB_WORKSPACE:-.}/ci/dump_text.py" /tmp/shots/u11.xml > /tmp/shots/11-settings-text.txt || true
python3 "${GITHUB_WORKSPACE:-.}/ci/tap_bounds.py" /tmp/shots/u11.xml "Check for updates" > /tmp/tap.txt || true
echo "check button: $(cat /tmp/tap.txt || true)"
if [ -s /tmp/tap.txt ]; then
  read -r TX TY < /tmp/tap.txt
  adb shell input tap "$TX" "$TY" || true
else
  adb shell input swipe 540 1800 540 600 300 || true
  sleep 3
  adb shell input tap 540 1560 || true
fi
sleep 15
adb exec-out screencap -p > /tmp/shots/12-update-popup.png || true
adb shell uiautomator dump /sdcard/u12.xml || true
adb pull /sdcard/u12.xml /tmp/shots/u12.xml || true
python3 "${GITHUB_WORKSPACE:-.}/ci/dump_text.py" /tmp/shots/u12.xml > /tmp/shots/12-popup-text.txt || true
cat /tmp/shots/12-popup-text.txt || true
adb logcat -d | grep -iE "flutter|gold_paper_trading" > /tmp/shots/app-logcat.txt || true
ls -la /tmp/shots
