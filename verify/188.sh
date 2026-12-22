#!/bin/bash
# Issue #188: going up with a double-click no longer crashes Thunar when the parent folder opens in another view type.
set -euo pipefail
. .github/scripts/verify-lib.sh

W=1000
H=700
BLANK_X=$((W / 2 - 40))
BLANK_Y=$((H - 120))
LEVELS=6
ERR="$WORK/thunar.err"

for view in icon compact; do
  dir="$WORK/$view"
  for ((i = 1; i <= LEVELS; i++)); do
    dir+="/$view-$i"
    mkdir -p "$dir"
    echo note > "$dir/note-$i.txt"
  done
done

alive() {
  kill -0 "$THUNAR_PID" 2>/dev/null || fail "Thunar crashed $1; its stderr: $(tail -n 5 "$ERR" | tr '\n' ' ')"
}

open_folder() {  # path
  focus "$WID"
  xdotool key ctrl+l
  sleep 0.3
  xdotool key Home shift+End
  xdotool type --delay 5 "$1"
  xdotool key Return
  wait_title "$WID" "$(basename "$1")"
  xdotool key Escape
  sleep 0.3
}

double_click() {  # seconds the button stays down on the second press
  xdotool click 1
  sleep 0.08
  xdotool mousedown 1
  sleep "$1"
  xdotool mouseup 1
}

go_up() {  # expected folder, seconds the button stays down
  local i
  double_click "$2"
  for ((i = 0; i < 50; i++)); do
    alive "on the double-click that opens $1"
    [[ $(xdotool getwindowname "$WID" 2>/dev/null) == *"$1"* ]] && break
    sleep 0.1
  done
  wait_title "$WID" "$1"
  sleep 0.5
  alive "after the double-click that opened $1"
}

open_thunar "$WORK" 2>"$ERR"
xdotool windowsize --sync "$WID" "$W" "$H"
sleep 1

for view in icon compact; do
  [[ $view == icon ]] && key=1 || key=3
  deepest=$(find "$WORK/$view" -type d -name "$view-$LEVELS")
  open_folder "$deepest"
  for ((i = LEVELS; i >= 2; i--)); do
    focus "$WID"
    xdotool key "ctrl+$key"
    sleep 0.5
    xdotool mousemove --window "$WID" "$BLANK_X" "$BLANK_Y"
    sleep 0.6
    if (( i == LEVELS )); then
      shot "$WID" "before-$view" "The left pane shows folder $view-$LEVELS (note-$LEVELS.txt) in $view view; the right pane is in the detailed list"
    fi
    (( i % 2 )) && held=0.4 || held=0.05
    go_up "$view-$((i - 1))" "$held"
    if (( i == LEVELS )); then
      shot "$WID" "after-$view" "Thunar is still running and the left pane shows the parent folder $view-$((LEVELS - 1)) (folder $view-$LEVELS and note-$((LEVELS - 1)).txt) in the detailed list"
    fi
  done
  pair "$view" "Double-clicked the blank space below the file in the left pane" "Going up from $view view to a parent that opens in the detailed list no longer crashes Thunar" "$view-$LEVELS in $view view" "parent $view-$((LEVELS - 1)) in the detailed list" "The parent folder opens in another view type"
done

! grep -q "GTK_IS_WIDGET" "$ERR" || fail "GTK still used a destroyed widget: $(grep -m 2 GTK_IS_WIDGET "$ERR" | tr '\n' ' ')"
