#!/bin/bash
# Issue #184: Ctrl+V with a "Loading..." row in the detailed-list selection pastes instead of crashing Thunar.
set -euo pipefail
. .github/scripts/verify-lib.sh

W=1000
H=700
LEFT=$((W / 4))
RIGHT=$((W * 3 / 4))
N_HIDDEN=${N_HIDDEN:-150000}
DEST="$WORK/dest"
BIG="$DEST/big"
ERR="$WORK/thunar.err"

mkdir -p "$BIG" "$WORK/src"
echo top > "$DEST/top.txt"
echo new > "$WORK/src/new.txt"
(cd "$BIG" && seq "$N_HIDDEN" | sed 's/^/./' | xargs touch)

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
    [[ $(readlink "$fd" 2>/dev/null) == "$BIG" ]] && return 0
  done
  return 1
}

alive() {
  kill -0 "$THUNAR_PID" 2>/dev/null || fail "Thunar exited $1; its stderr: $(tail -n 5 "$ERR" | tr '\n' ' ')"
}

G='Paste with a Loading... row selected'

open_thunar --split=50 -t "$DEST" -T "$WORK/src" 2>"$ERR"
MAIN=$WID
xdotool windowsize --sync "$MAIN" "$W" "$H"
sleep 1

pane_click "$RIGHT"
wait_title "$MAIN" src
keys Home ctrl+c

pane_click "$LEFT"
wait_title "$MAIN" dest
keys Home Right Down shift+End
big_is_loading || fail "big finished loading before the selection was made; raise N_HIDDEN"
shot "$MAIN" before-paste "Split view, both panes in the detailed list; in the left pane big is expanded and its Loading... row and top.txt are selected"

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
shot "$MAIN" after-paste "After Ctrl+V and the end of big's loading, the window is still open, new.txt is in dest and selected, and big's Loading... row is gone"
pair paste "Copied new.txt in the right pane, selected big's Loading... row and top.txt in the left pane, pressed Ctrl+V" "Ctrl+V with a Loading... row in the selection pastes the file and Thunar keeps running" "Loading... and top.txt selected" "new.txt pasted and selected" "$G"

! grep -q "G_IS_OBJECT" "$ERR" || fail "Thunar logged G_IS_OBJECT criticals: $(grep -m 2 G_IS_OBJECT "$ERR" | tr '\n' ' ')"
