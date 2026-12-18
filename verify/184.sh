#!/bin/bash
# Issue #184: selecting a "Loading..." row in the detailed list with the mouse, then pasting, no longer crashes Thunar.
set -euo pipefail
. .github/scripts/verify-lib.sh

W=1000
H=700
LEFT=$((W / 4))
RIGHT=$((W * 3 / 4))
COL_X=$((W / 2 - 40))
ROW0=$((103 + (EUID == 0 ? 34 : 0)))
ROW_H=26
N_HIDDEN=${N_HIDDEN:-6000}
DEST="$WORK/dest"
BIG="$DEST/big"
ERR="$WORK/thunar.err"

mkdir -p "$BIG" "$WORK/src" "$WORK/slow/a"
BIG_REAL=$(realpath "$BIG")
echo top > "$DEST/top.txt"
echo new > "$WORK/src/new.txt"
echo end > "$WORK/slow/end"
python3 -I - "$WORK/slow" "$BIG" "$N_HIDDEN" <<'PY'
import os, sys
slow, big, n = sys.argv[1], sys.argv[2], int(sys.argv[3])
prev = "end"
for i in range(16):
    os.symlink("a/../" * 800 + prev, os.path.join(slow, "c%d" % i))
    prev = "c%d" % i
target = os.path.join(slow, prev)
for i in range(n):
    os.symlink(target, os.path.join(big, ".f%d" % i))
PY

xfconf-query -c thunar -p /default-view -n -t string -s ThunarDetailsView
xfconf-query -c thunar -p /misc-expandable-folders -n -t bool -s true
xfconf-query -c thunar -p /last-sort-column -n -t string -s THUNAR_COLUMN_NAME
xfconf-query -c thunar -p /last-sort-order -n -t string -s GTK_SORT_ASCENDING

pane_click() {
  focus "$MAIN"
  xdotool mousemove --window "$MAIN" "$1" $((H - 80))
  sleep 0.2
  xdotool click 1
  sleep 0.5
}

row_click() {
  xdotool mousemove --window "$MAIN" "$COL_X" $((ROW0 + $2 * ROW_H))
  sleep 0.2
  if [[ $1 == shift ]]; then xdotool keydown shift click 1 keyup shift; else xdotool click 1; fi
  sleep 0.5
  alive "after the $1 click on row $2"
}

keys() {
  local k
  for k in "$@"; do
    xdotool key "$k"
    sleep 0.3
  done
}

big_is_loading() {
  local fd
  for fd in /proc/"$THUNAR_PID"/fd/*; do
    [[ $(readlink "$fd" 2>/dev/null) == "$BIG_REAL" ]] && return 0
  done
  return 1
}

alive() {
  kill -0 "$THUNAR_PID" 2>/dev/null || fail "Thunar exited $1; its stderr: $(tail -n 5 "$ERR" | tr '\n' ' ')"
}

G='A Loading... row in the selection'

open_thunar --split=50 -t "$DEST" -T "$WORK/src" 2>"$ERR"
MAIN=$WID
xdotool windowsize --sync "$MAIN" "$W" "$H"
sleep 1

pane_click "$RIGHT"
wait_title "$MAIN" src
keys Home ctrl+c

pane_click "$LEFT"
wait_title "$MAIN" dest
keys Home Right
row_click plain 1
row_click shift 2
big_is_loading || fail "big finished loading before the selection was made; raise N_HIDDEN"
shot "$MAIN" before-paste "Split view, both panes in the detailed list; in the left pane big is expanded, and its Loading... row (clicked outside the Name column) and top.txt (Shift+clicked) are selected; the status bar counts only top.txt as selected"

keys ctrl+v
big_is_loading || fail "big finished loading before Ctrl+V; raise N_HIDDEN"
for ((i = 0; i < 50; i++)); do
  [[ -e $DEST/new.txt ]] && break
  alive "after Ctrl+V"
  sleep 0.2
done
[[ -e $DEST/new.txt ]] || fail "Ctrl+V did not paste new.txt into dest"

for ((i = 0; i < 300; i++)); do
  big_is_loading || break
  alive "while big was loading"
  sleep 0.2
done
big_is_loading && fail "big was still loading after 60 s"
sleep 3
alive "after big finished loading"
shot "$MAIN" after-paste "After Ctrl+V and the end of big's loading, the window is still open, new.txt is in dest and selected, and big's Loading... row is gone; big shows no expander, as all its files are hidden"
pair paste "Copied new.txt in the right pane; in the left pane expanded big, clicked its Loading... row, Shift+clicked top.txt, pressed Ctrl+V" "Selecting a Loading... row and pasting no longer crashes Thunar: the file is pasted and selected" "Loading... and top.txt selected" "new.txt pasted and selected" "$G"

! grep -q "G_IS_OBJECT" "$ERR" || fail "Thunar logged G_IS_OBJECT criticals: $(grep -m 2 G_IS_OBJECT "$ERR" | tr '\n' ' ')"
