#!/bin/bash
# Capture two things on the emulator: Sona's chart on the 1 minute timeframe,
# and the monochrome status-bar icon of a real Sona notification.
# One file because the emulator runner executes each YAML script line in its
# own shell, which breaks multi-line constructs.
set -x
cd "${GITHUB_WORKSPACE:-/home/runner/work/sona/sona}" || true
pwd
ls ci | head
mkdir -p /tmp/shots

adb install -r /tmp/apk/sona-x64.apk || echo "INSTALL FAILED"
adb shell pm grant com.ambi.gold_paper_trading android.permission.POST_NOTIFICATIONS || true
adb shell monkey -p com.ambi.gold_paper_trading -c android.intent.category.LAUNCHER 1 || true
sleep 20
adb shell am start -n com.ambi.gold_paper_trading/.MainActivity || true

for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
  FOCUS=$(adb shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus || true)
  echo "focus[$i]: $FOCUS"
  case "$FOCUS" in
    *gold_paper_trading*) break ;;
  esac
  sleep 5
done

adb exec-out screencap -p > /tmp/shots/00-launched.png || true

# Trade tab (measured on this profile at 1080x2400).
adb shell input tap 540 2208 || true
sleep 20
adb exec-out screencap -p > /tmp/shots/01-trade.png || true
adb shell uiautomator dump /sdcard/ui1.xml || true
adb pull /sdcard/ui1.xml /tmp/shots/ui1.xml || true
python3 "${GITHUB_WORKSPACE:-.}/ci/tap_bounds.py" /tmp/shots/ui1.xml 1m > /tmp/tap.txt || true
echo "1m chip: $(cat /tmp/tap.txt || true)"

if [ -s /tmp/tap.txt ]; then
  read -r TX TY < /tmp/tap.txt
else
  TX=111
  TY=1791
fi
adb shell input tap "$TX" "$TY" || true
sleep 30
adb exec-out screencap -p > /tmp/shots/02-one-minute.png || true

# A real Sona notification, so the status-bar icon in the shot is the app's own.
adb shell am start-foreground-service -n com.ambi.gold_paper_trading/.OroWatchService --es text "Watching open positions" || true
sleep 10
adb exec-out screencap -p > /tmp/shots/03-statusbar.png || true
adb shell cmd statusbar expand-notifications || true
sleep 6
adb exec-out screencap -p > /tmp/shots/04-notification.png || true

adb logcat -d | grep -iE "flutter|gold_paper_trading|AndroidRuntime" > /tmp/shots/app-logcat.txt || true
ls -la /tmp/shots
