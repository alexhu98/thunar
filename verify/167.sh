#!/bin/bash
# Issue #167: with a search open, Esc in the file list clears the selection first, then ends the search.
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
sleep 0.5

G='Esc in the file list'

select_second() {
  click_view
  xdotool key Home
  sleep 0.5
  xdotool key ctrl+c
  sleep 0.5
  xdotool key Down
  sleep 0.5
}

search apple
select_second
shot "$WID" before-unselect-search "Searching files for apple lists apple1.txt and apple2.txt, the focus is in the file list and apple2.txt is selected"
esc
shot "$WID" after-unselect-search "The first Esc cleared the selection and kept the search: the search box still reads Search: apple, only apple1.txt and apple2.txt are listed and no row is highlighted"
pair unselect-search "Pressed Esc with a search open, the focus in the file list and apple2.txt selected" "With a search open and files selected, the first Esc clears the selection and keeps the search" "Search for apple, apple2.txt selected" "still searching, nothing selected" "$G"
xdotool key ctrl+c
sleep 0.5
pasted_is cleared apple1.txt
go "$DIR"

search apple
click_view
xdotool key Home
sleep 0.5
esc
listing_is still-open apple1.txt apple2.txt

search apple
click_view
xdotool key Home
sleep 0.5
esc
shot "$WID" before-end "After the first Esc the search for apple is still open with apple1.txt and apple2.txt listed, the focus in the file list and nothing selected"
esc
shot "$WID" after-end "The second Esc ended the search: the search box is gone, the Search button is released and files lists apple1.txt, apple2.txt and banana.txt"
pair end "Pressed Esc again with the search open, the focus in the file list and nothing selected" "With nothing selected, Esc in the file list ends the search" "Search for apple, nothing selected" "search ended, all three files listed" "$G"
listing_is ended apple1.txt apple2.txt banana.txt

search apple
click_view
esc
listing_is one-esc apple1.txt apple2.txt banana.txt

search apple
esc
listing_is search-box apple1.txt apple2.txt banana.txt

select_second
shot "$WID" before-unselect "No search open: files lists all three files and apple2.txt is selected (status bar: \"apple2.txt\" selected)"
esc
shot "$WID" after-unselect "Esc with no search open cleared the selection: no row is highlighted and the status bar shows the folder's 3 items"
pair unselect "Pressed Esc with no search open and apple2.txt selected" "With no search open, Esc still clears the selection" "no search, apple2.txt selected" "nothing selected" "$G"
xdotool key ctrl+c
sleep 0.5
pasted_is unselected apple1.txt

mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/Thunar"
printf '(gtk_accel_path "<Actions>/ThunarStandardView/unselect-all-files" "<Primary><Alt>u")\n' \
  > "${XDG_CONFIG_HOME:-$HOME/.config}/Thunar/accels.scm"
kill "$THUNAR_PID"
for ((i = 0; i < 50; i++)); do kill -0 "$THUNAR_PID" 2>/dev/null || break; sleep 0.2; done
unset THUNAR_PID
open_thunar "$DIR"
xdotool windowsize --sync "$WID" "$W" "$H"
wait_title "$WID" files
focus "$WID"

search apple
click_view
xdotool key Home
sleep 0.5
xdotool key ctrl+c
sleep 0.5
esc
xdotool key ctrl+v
for ((i = 0; i < 25; i++)); do [[ -e "$DIR/apple1 (copy 1).txt" ]] && break; sleep 0.2; done
[[ -e "$DIR/apple1 (copy 1).txt" ]] || fail "pasting after Esc made no copy of apple1.txt: Esc left the search open, or apple1.txt wasn't selected when Ctrl+C was pressed"
listing_is remapped apple1.txt "apple1 (copy 1).txt" apple2.txt banana.txt
