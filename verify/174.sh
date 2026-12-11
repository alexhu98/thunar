#!/bin/bash
# Issue #174: Down in the location bar, in path mode (Ctrl+L) or search mode (Ctrl+F), moves the focus to the
# active pane's file list and selects its first row; with the path completion popup open, the popup keeps Down.
set -euo pipefail
. .github/scripts/verify-lib.sh

W=1000
H=700
LX=$((W / 4))
DIR="$WORK/files"
EMPTY="$WORK/empty"
G='Down in the location bar selects the first row (#174)'

mkdir -p "$DIR" "$EMPTY" "$WORK/pick-a" "$WORK/pick-b"
for f in apple1.txt apple2.txt banana.txt; do
  echo "$f" > "$DIR/$f"
done

xfconf-query -c thunar -p /misc-always-enable-split-view -n -t bool -s true
xfconf-query -c thunar -p /misc-open-new-windows-in-split-view -n -t bool -s true
xfconf-query -c thunar -p /last-view -n -t string -s ThunarDetailsView
xfconf-query -c thunar -p /misc-recursive-search -n -t string -s THUNAR_RECURSIVE_SEARCH_ALWAYS
xfconf-query -c thunar -p /misc-expandable-folders -n -t bool -s true
xfconf-query -c thunar -p /misc-single-click -n -t bool -s false
xfconf-query -c thunar -p /last-side-pane -n -t string -s THUNAR_SIDEPANE_TYPE_HIDDEN_SHORTCUTS
xfconf-query -c thunar -p /last-location-bar -n -t string -s ThunarLocationButtons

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

search() {  # query
  focus "$WID"
  xdotool key ctrl+f
  sleep 0.5
  xdotool type --delay 20 "$1"
  sleep 2
}

down() {
  xdotool key Down
  sleep 0.5
}

click_view() {
  focus "$WID"
  xdotool mousemove --window "$WID" "$LX" $((H - 100)) click 1
  sleep 0.5
}

wait_files() {  # folder, the files it must hold
  local dest=$1 got want i
  shift
  want=$(printf '%s\n' "$@" | sort | tr '\n' ' ')
  for ((i = 0; i < 25; i++)); do
    got=$(ls -A "$dest" | sort | tr '\n' ' ')
    [[ $got == "$want" ]] && return 0
    sleep 0.2
  done
  fail "$dest holds '$got', expected '$want'"
}

pasted_is() {  # check name, the files the clipboard must hold
  local dest="$WORK/check-$1"
  shift
  mkdir -p "$dest"
  go "$dest"
  xdotool key ctrl+v
  wait_files "$dest" "$@"
  go "$DIR"
}

open_thunar "$DIR"
xdotool windowsize --sync "$WID" "$W" "$H"
wait_title "$WID" files
focus "$WID"
sleep 0.5

search apple
shot "$WID" before-search-down "Split view, detailed list: the left pane's search for apple lists apple1.txt and apple2.txt, the focus is in the search box and no file is selected"
down
shot "$WID" after-search-down "After Down in the search box the search for apple is still open and the first result, apple1.txt, is selected in the left pane's file list"
pair search-down "Typed apple in the search box (Ctrl+F) and pressed Down" "Down in the search box moves the focus to the results and selects the first one, keeping the search open" "Search for apple, nothing selected" "search open, apple1.txt selected" "$G"
xdotool key ctrl+c
sleep 0.5
pasted_is search apple1.txt

search apple
down
xdotool key ctrl+a ctrl+c
sleep 0.5
pasted_is search-open apple1.txt apple2.txt

search apple
down
xdotool key Escape
sleep 1
xdotool key Escape
sleep 1.5
click_view
xdotool key ctrl+a ctrl+c
sleep 0.5
pasted_is search-esc apple1.txt apple2.txt banana.txt

focus "$WID"
xdotool key ctrl+l
sleep 0.5
xdotool key ctrl+f
sleep 0.5
xdotool type --delay 20 apple
sleep 2
down
shot "$WID" search-from-path "After Ctrl+L, Ctrl+F, apple and Down, the search box still shows apple and apple1.txt is selected in the left pane's file list, which lists only apple1.txt and apple2.txt"
xdotool key ctrl+a ctrl+c
sleep 0.5
pasted_is search-from-path apple1.txt apple2.txt

focus "$WID"
xdotool key ctrl+l
sleep 0.5
down
xdotool key ctrl+c
sleep 0.5
pasted_is path apple1.txt

focus "$WID"
xdotool key ctrl+l
sleep 0.3
xdotool key Home shift+End
windows=$(xdotool search --onlyvisible --pid "$THUNAR_PID" "" 2>/dev/null | sort)
xdotool type --delay 20 "$WORK/pick-"
for ((i = 0; i < 50; i++)); do
  [[ -n $(comm -13 <(echo "$windows") <(xdotool search --onlyvisible --pid "$THUNAR_PID" "" 2>/dev/null | sort)) ]] && break
  sleep 0.2
done
((i < 50)) || fail "the path completion popup did not open within 10 s of typing $WORK/pick-"
sleep 0.5
down
xdotool key Return
sleep 0.5
[[ $(xdotool getwindowname "$WID") == *pick-a* ]] || xdotool key Return
wait_title "$WID" pick-a
xdotool key Escape
sleep 0.5

go "$DIR"
click_view
xdotool key Home
sleep 0.3
xdotool key ctrl+c
sleep 0.5
go "$EMPTY"
focus "$WID"
xdotool key ctrl+l
sleep 0.5
down
kill -0 "$THUNAR_PID" 2>/dev/null || fail "Thunar exited after Down in the location bar of an empty folder"
xdotool key ctrl+v
wait_files "$EMPTY" apple1.txt
