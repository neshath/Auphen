#!/bin/bash
# Uses the real app on a connected device or emulator. Install the debug build first.
set -euo pipefail
service=app.auphen/app.auphen.AuphenService
fail() {
  echo "FAILED: $1"
  adb exec-out screencap -p > "${AUPHEN_TEST_PICTURES:-/tmp}/auphen-failed.png" || true
  adb logcat -d | grep -E "AndroidRuntime|Auphen" | tail -40 || true
  exit 1
}
pressed() { adb logcat -d -s AuphenSample:I | sed -n 's/.*pressed //p' | tr -d '\r' | paste -sd, -; }
expect() {
  local got
  got=$(pressed)
  [ "$got" = "$1" ] || fail "$2. Expected \"$1\", got \"$got\""
  echo "ok: $2"
}
picture() {
  local file="${AUPHEN_TEST_PICTURES:-/tmp}/$1.png"
  adb exec-out screencap -p > "$file"
  # Lets the picture be read from the log when files cannot be downloaded.
  [ -z "${AUPHEN_TEST_LOG_PICTURE:-}" ] || echo "PICTURE:$(convert "$file" -resize 40% -quality 80 jpg:- | base64 -w0)"
}

adb shell settings put secure enabled_accessibility_services "$service"
adb shell settings put secure accessibility_enabled 1
adb shell am start -W -n app.auphen/.sample.SampleActivity > /dev/null
sleep 4
adb logcat -c
read -r width height <<< "$(adb shell wm size | tail -1 | sed 's/.*: //; s/x/ /' | tr -d '\r')"
density=$(adb shell wm density | tail -1 | sed 's/.*: //' | tr -d '\r')
dp() { echo $(($1 * density / 160)); }
open() { adb shell input tap $((width - $(dp 32))) $((height / 2)); sleep 2.5; }
finger() { adb shell input motionevent "$1" "$2" "$3"; }

adb shell dumpsys accessibility | grep -q "AuphenService" || fail "the service is not running"
open
picture open
# Slide up from the middle of the screen: Save is the button straight above the dial.
x=$((width / 2)) y=$((height * 2 / 3))
finger DOWN $x $y
finger MOVE $x $((y - $(dp 40)))
sleep 1
picture aiming
sleep 3
expect "Save" "sliding up presses the button above"
sleep 4
expect "Save" "holding does not press again"
finger UP $x $((y - $(dp 40)))
sleep 1

# Slide down and to the left toward Delete, which is risky.
aim_delete() {
  finger DOWN $x $y
  finger MOVE $((x - $(dp 22))) $((y + $(dp 58)))
  sleep 3.5
  finger UP $((x - $(dp 22))) $((y + $(dp 58)))
}
aim_delete
expect "Save" "Delete asks first"
aim_delete
expect "Save,Delete" "aiming again confirms"
echo "all good on Android"
