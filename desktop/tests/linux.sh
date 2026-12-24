#!/bin/bash
# Runs the real app against a real GTK window on a virtual screen.
#
#   tests/linux.sh x11        X11 with a compositor
#   tests/linux.sh x11-plain  X11 without a compositor
#   tests/linux.sh wayland    Sway
#
# Needs: xvfb openbox xcompmgr xdotool sway grim at-spi2-core dbus python3-gi gir1.2-gtk-3.0
set -euo pipefail
mode=${1:?choose x11, x11-plain or wayland}
here=$(cd "$(dirname "$0")" && pwd)
auphen=${AUPHEN:-$here/../target/release/auphen}

if [ -z "${AUPHEN_TEST_SESSION:-}" ]; then
  AUPHEN_TEST_SESSION=1 exec dbus-run-session -- "$0" "$mode"
fi

work=$(mktemp -d)
clicks=$work/clicks
trap 'kill $(jobs -p) 2>/dev/null || true; rm -rf "$work"' EXIT
export XDG_RUNTIME_DIR=$work XDG_CONFIG_HOME=$work/config GTK_MODULES=gail:atk-bridge
unset DISPLAY WAYLAND_DISPLAY SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE
chmod 700 "$work"

if [ "$mode" = wayland ]; then
  cat > "$work/sway.conf" <<'CONF'
output HEADLESS-1 resolution 1280x800
default_border pixel 2
for_window [title="Auphen sample"] floating enable, resize set 1000 640, move position 140 80
CONF
  WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 sway -c "$work/sway.conf" 2> "$work/sway.log" &
  sleep 2
  SWAYSOCK=$(ls "$work"/sway-ipc.*)
  export SWAYSOCK GDK_BACKEND=wayland
  WAYLAND_DISPLAY=$(basename "$(ls -d "$work"/wayland-? | head -1)")
  export WAYLAND_DISPLAY
  move() { swaymsg -q seat seat0 cursor set "$1" "$2"; }
  toggle() { "$auphen" toggle; }
  picture() { grim "$1"; }
else
  export DISPLAY=:${AUPHEN_TEST_DISPLAY:-93}
  Xvfb "$DISPLAY" -screen 0 1280x800x24 2> /dev/null &
  sleep 1
  openbox 2> /dev/null &
  [ "$mode" = x11-plain ] || xcompmgr 2> /dev/null &
  move() { xdotool mousemove "$1" "$2"; }
  toggle() { xdotool key Control_L; }
  picture() { import -window root "$1" 2> /dev/null || true; }
fi

python3 "$here/sample_app.py" "$clicks" 2> "$work/app.log" &
if [ "$mode" != wayland ]; then
  for _ in $(seq 40); do
    window=$(xdotool search --name "Auphen sample" 2> /dev/null | tail -1 || true)
    [ -z "$window" ] || break
    sleep 0.5
  done
  if [ -z "$window" ]; then
    echo "FAILED: the sample app did not start"
    cat "$work/app.log"
    exit 1
  fi
  xdotool windowactivate "$window" windowmove "$window" 140 60
fi
sleep 3

expect() {
  if [ "$1" != "$2" ]; then
    echo "FAILED ($mode): $3. Expected \"$2\", got \"$1\""
    picture "${AUPHEN_TEST_PICTURE:-/tmp/auphen-failed.png}"
    exit 1
  fi
  echo "ok: $3"
}
clicked() { paste -sd, "$clicks"; }

found=$("$auphen" targets)
for title in New Share Redo Delete Send "Wrap lines"; do
  grep -q "	$title	" <<< "$found" || expect "missing" "$title" "finds every button"
done
expect "$(tail -1 <<< "$found" | cut -d' ' -f1)" 14 "finds every button"

# Middle of a button from the list, as "x y".
middle() { grep "	$1	" <<< "$found" | tr ',x' '  ' | awk -F'\t' '{split($3, a, " "); print int(a[1] + a[3] / 2), int(a[2] + a[4] / 2)}'; }

"$auphen" &
sleep 1
if [ "$mode" != wayland ]; then
  move 640 400
  xdotool key ctrl+c
  sleep 2.5
  expect "$(clicked)" "" "Ctrl+C does not open the overlay"
fi

move 640 400
toggle
sleep 3
expect "$(clicked)" "" "opening never clicks by itself"

# A short move from the dial toward Save. Nothing goes near the button itself.
read -r x y <<< "$(middle Save)"
move $((640 + (x - 640) / 5)) $((400 + (y - 400) / 5))
sleep 2.5
picture "$work/aim.png"
expect "$(clicked)" "Save" "aiming from the dial clicks by direction"

sleep 4
expect "$(clicked)" "Save" "resting does not click again"

read -r x y <<< "$(middle Send)"
move "$x" "$y"
sleep 3
expect "$(clicked)" "Save" "Send asks first"
move 900 500
sleep 0.6
move "$x" "$y"
sleep 2.5
expect "$(clicked)" "Save,Send" "coming back confirms"

toggle
sleep 0.5
read -r x y <<< "$(middle Cancel)"
move "$x" "$y"
sleep 2.5
expect "$(clicked)" "Save,Send" "closing the overlay stops clicks"
"$auphen" quit
[ -z "${AUPHEN_TEST_PICTURE:-}" ] || cp "$work/aim.png" "$AUPHEN_TEST_PICTURE" 2>/dev/null || true
echo "all good on $mode"
