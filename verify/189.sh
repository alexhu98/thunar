#!/bin/bash
# Issue #189: with Expandable Folders on and nothing selected, Up and Down select the file at the cursor
# instead of moving on from it, so Enter then Down in the search box selects the first match.
set -euo pipefail
. .github/scripts/verify-lib.sh

W=1000
H=700
DIR="$WORK/files"

mkdir -p "$DIR/adir"
echo inner > "$DIR/adir/inner.txt"
for f in apple1.txt apple2.txt banana.txt; do
  echo "$f" > "$DIR/$f"
done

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

keys() {
  focus "$WID"
  local k
  for k in "$@"; do
    xdotool key "$k"
    sleep 0.3
  done
}

deselect() {
  focus "$WID"
  xdotool mousemove --window "$WID" 400 $((H - 100)) click 1
  sleep 0.5
}

search() {  # query
  keys ctrl+f
  sleep 0.5
  xdotool type --delay 20 "$1"
  sleep 2
}

selected_is() {  # check name, the files that must be selected
  local dest="$WORK/check-$1" got want i
  local name=$1
  shift
  mkdir -p "$dest"
  keys ctrl+c
  go "$dest"
  xdotool key ctrl+v
  want=$(printf '%s\n' "$@" | sort | tr '\n' ' ')
  for ((i = 0; i < 25; i++)); do
    got=$(ls -A "$dest" | sort | tr '\n' ' ')
    [[ $got == "$want" ]] && break
    sleep 0.2
  done
  [[ $got == "$want" ]] || fail "$name: '$got' was selected, expected '$want'"
  go "$DIR"
}

open_thunar "$DIR"
xdotool windowsize --sync "$WID" "$W" "$H"
wait_title "$WID" files
sleep 0.5

G='Up and Down with nothing selected'

search apple
keys Return
shot "$WID" before-search-down "Searching files for apple lists apple1.txt and apple2.txt; Enter moved the focus to the results and nothing is selected"
keys Down
shot "$WID" after-search-down "Down selected apple1.txt, the first match, not apple2.txt; the search is still open"
pair search-down "Pressed Down in the results after Enter in the search box" "With expandable folders on, Down after Enter selects the first match" "Search for apple, Enter: nothing selected" "Down: apple1.txt selected" "$G"
selected_is search-down apple1.txt

search apple
keys Return Down Down
selected_is search-down-twice apple2.txt

search apple
keys Return Up
selected_is search-up apple1.txt

deselect
keys Home Down Down
deselect
keys Up
selected_is blank-up apple2.txt

deselect
keys Home Down
deselect
shot "$WID" before-blank-down "Home and Down selected apple1.txt in the left pane, then a click on blank space cleared the selection: no row is selected"
keys Down
shot "$WID" after-blank-down "Down selected apple1.txt, the file at the cursor, instead of apple2.txt below it"
pair blank-down "Selected apple1.txt, clicked blank space, then pressed Down" "With nothing selected, Down selects the file at the cursor" "nothing selected, cursor on apple1.txt" "apple1.txt selected" "$G"
selected_is blank-down apple1.txt

deselect
keys Home Down
deselect
keys Up Up Down Down
selected_is moves-on apple2.txt

deselect
keys Home Right
sleep 1
keys Down
deselect
keys Down
shot "$WID" expanded-child "In the expanded folder adir, Down after a blank-space click selected inner.txt, the row the cursor was on"
selected_is expanded-child inner.txt

deselect
keys Home Down
deselect
keys shift+Down
selected_is shift-down apple1.txt apple2.txt

xfconf-query -c thunar -p /misc-expandable-folders -s false
sleep 1
deselect
keys Home Down
deselect
keys Down
selected_is expandable-off apple1.txt
