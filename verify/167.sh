#!/bin/bash
# Issue #167: Esc in the file list ends an open search before it clears the selection.
set -euo pipefail
. .github/scripts/verify-lib.sh

W=1000
H=700
DIR="$WORK/files"

mkdir -p "$DIR"
for f in apple1.txt apple2.txt banana.txt; do
  echo "$f" > "$DIR/$f"
done

go() {  # path
  focus "$WID"
  xdotool key ctrl+l
  sleep 0.3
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

click_view() {
  focus "$WID"
  xdotool mousemove --window "$WID" $((W / 2)) $((H - 100)) click 1
  sleep 0.5
}

esc() {
  focus "$WID"
  xdotool key Escape
  sleep 1.5
}

pasted_is() {  # check name, the files the clipboard must hold
  local dest="$WORK/check-$1" got want i
  shift
  mkdir -p "$dest"
  go "$dest"
  xdotool key ctrl+v
  want=$(printf '%s\n' "$@" | sort | tr '\n' ' ')
  for ((i = 0; i < 25; i++)); do
    got=$(ls -A "$dest" | sort | tr '\n' ' ')
    [[ $got == "$want" ]] && return 0
    sleep 0.2
  done
  fail "the clipboard held '$got', expected '$want'"
}

listing_is() {  # check name, the files the folder view must list
  local name=$1
  shift
  click_view
  xdotool key ctrl+a ctrl+c
  sleep 0.5
  pasted_is "$name" "$@"
  go "$DIR"
}

open_thunar "$DIR"
xdotool windowsize --sync "$WID" "$W" "$H"
wait_title "$WID" files
focus "$WID"
xdotool key ctrl+2
sleep 0.5

G='Esc in the file list'

search apple
click_view
xdotool key Down
sleep 0.5
shot "$WID" before-end "Searching files for apple lists apple1.txt and apple2.txt, the focus is in the file list and apple1.txt is selected"
esc
shot "$WID" after-end "One Esc in the file list ended the search: the search box is gone, the Search button is released and files lists apple1.txt, apple2.txt and banana.txt"
pair end "Pressed Esc with the focus in the file list and apple1.txt selected" "Esc in the file list ends an open search, even with a file selected" "Search for apple, apple1.txt selected" "search ended, all three files listed" "$G"
listing_is ended apple1.txt apple2.txt banana.txt

search apple
click_view
xdotool key ctrl+a
sleep 0.5
esc
listing_is ended-all-selected apple1.txt apple2.txt banana.txt

search apple
click_view
xdotool key ctrl+a
sleep 0.5
esc
xdotool key ctrl+c
sleep 0.5
pasted_is kept apple1.txt apple2.txt
go "$DIR"

search apple
esc
listing_is search-box apple1.txt apple2.txt banana.txt

click_view
xdotool key Down
sleep 0.5
xdotool key ctrl+c
sleep 0.5
xdotool key Down
sleep 0.5
shot "$WID" before-unselect "No search open: files lists all three files and apple2.txt is selected (status bar: \"apple2.txt\" selected)"
esc
shot "$WID" after-unselect "Esc with no search open cleared the selection: no row is highlighted and the status bar shows the folder's 3 items"
pair unselect "Pressed Esc with no search open and apple2.txt selected" "With no search open, Esc still clears the selection" "no search, apple2.txt selected" "nothing selected" "$G"
xdotool key ctrl+c
sleep 0.5
pasted_is unselected apple1.txt
