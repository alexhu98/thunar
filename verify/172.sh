#!/bin/bash
# Issue #172: every test starts Thunar with the owner's settings (.github/scripts/verify-thunar.xml): split view, both
# panes in the detailed list view. This test sets nothing itself.
set -euo pipefail
. .github/scripts/verify-lib.sh

W=1000
H=700
SETTINGS=.github/scripts/verify-thunar.xml
DIR="$WORK/files"

mkdir -p "$DIR/left" "$DIR/right"
echo hello > "$DIR/notes.txt"
echo left > "$DIR/left/in-left.txt"
echo right > "$DIR/right/in-right.txt"

setting() { xfconf-query -c thunar -p "/$1" 2>/dev/null || echo unset; }

go() {  # path
  focus "$WID"
  xdotool key ctrl+l
  sleep 0.3
  xdotool key Home shift+End
  xdotool type --delay 5 "$1"
  xdotool key Return
  wait_title "$WID" "$(basename "$1")"
  xdotool key Escape
  sleep 0.5
}

click_pane() {  # x
  focus "$WID"
  xdotool mousemove --window "$WID" "$1" $((H - 100)) click 1
  sleep 0.5
}

count=0
while IFS=$'\t' read -r name type value; do
  got=$(setting "$name")
  [[ $got == "$value" ]] || fail "$name ($type) is '$got' before Thunar starts, expected '$value' from $SETTINGS"
  count=$((count + 1))
done < <(sed -n 's/.*<property name="\([^"]*\)" type="\([^"]*\)" value="\([^"]*\)".*/\1\t\2\t\3/p' "$SETTINGS")
(( count == $(grep -c '<property ' "$SETTINGS") && count > 0 )) || fail "read $count properties from $SETTINGS"

open_thunar "$DIR"
xdotool windowsize --sync "$WID" "$W" "$H"
wait_title "$WID" files
sleep 1

for want in misc-always-enable-split-view=true misc-open-new-windows-in-split-view=true last-view=ThunarDetailsView; do
  got=$(setting "${want%%=*}")
  [[ $got == "${want#*=}" ]] || fail "${want%%=*} is '$got' with Thunar running, expected '${want#*=}'"
done
shot "$WID" two-detailed-panes "With no setting changed by the test, a new window opens with two panes, with last-view set to the detailed list view"

click_pane $((W * 9 / 10))
go "$DIR/right"
click_pane $((W * 4 / 10))
wait_title "$WID" files
go "$DIR/left"
click_pane $((W * 9 / 10))
wait_title "$WID" right
click_pane $((W * 4 / 10))
wait_title "$WID" left
shot "$WID" panes-apart "The two panes are independent: the left one shows folder left with in-left.txt, the right one folder right with in-right.txt"
