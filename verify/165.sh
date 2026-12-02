#!/bin/bash
# Issue #165: Ctrl+F / Ctrl+Shift+F during a search keep it open, set its scope and select the term for a new one.
set -euo pipefail
. .github/scripts/verify-lib.sh

W=1000
H=700
TOGGLE_X=$((W - 60))
TOGGLE_Y=45
SEARCH_X=$((W - 20))
SEARCH_Y=45

mkdir -p "$WORK/top/deep"
echo top > "$WORK/top/match-top.txt"
echo top > "$WORK/top/new-top.txt"
echo deep > "$WORK/top/deep/match-deep.txt"
echo deep > "$WORK/top/deep/new-deep.txt"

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

press() {  # keys
  focus "$WID"
  xdotool key "$@"
  sleep 1.5
}

type_term() {  # text
  xdotool type --delay 20 "$1"
  sleep 2
}

click_at() {  # x y
  focus "$WID"
  xdotool mousemove --window "$WID" "$1" "$2"
  sleep 0.5
  xdotool click 1
  xdotool mousemove --window "$WID" $((W / 2)) $((H - 40))
  sleep 1.5
}

click_view() {
  focus "$WID"
  xdotool mousemove --window "$WID" $((W / 2)) $((H - 100)) click 1
  sleep 0.5
}

results_are() {  # check name, the files the folder view must list
  local dest="$WORK/check-$1" got want i
  shift
  mkdir -p "$dest"
  click_view
  xdotool key ctrl+a ctrl+c
  sleep 0.5
  focus "$WID"
  xdotool key Escape
  sleep 1
  go "$dest"
  xdotool key ctrl+v
  want=$(printf '%s\n' "$@" | sort | tr '\n' ' ')
  for ((i = 0; i < 25; i++)); do
    got=$(ls -A "$dest" | sort | tr '\n' ' ')
    [[ $got == "$want" ]] && return 0
    sleep 0.2
  done
  fail "the view listed '$got', expected '$want'"
}

open_thunar "$WORK/top"
xdotool windowsize --sync "$WID" "$W" "$H"
wait_title "$WID" top
focus "$WID"
xdotool key ctrl+2
sleep 0.5

G='Ctrl+F and Ctrl+Shift+F during a search'

press ctrl+shift+f
type_term match
shot "$WID" before-select "Ctrl+Shift+F search for match in top: the entry reads Search: match, the Include subfolders toggle is released and only match-top.txt is listed"
press ctrl+f
shot "$WID" after-select "Ctrl+F during that search: the search stays open, the entry still reads Search: match with only match selected, the toggle is pressed and match-top.txt and deep/match-deep.txt are listed"
pair select "Pressed Ctrl+F during the Ctrl+Shift+F search for match" "Ctrl+F keeps the search open, turns on Include subfolders and selects the term after Search:" "Ctrl+Shift+F: toggle off, only match-top.txt" "Ctrl+F: match selected, toggle on, both files" "$G"

type_term new
shot "$WID" before-folder "Typed new over the selected term: the entry reads Search: new, the toggle is pressed and new-top.txt and deep/new-deep.txt are listed"
press ctrl+shift+f
shot "$WID" after-folder "Ctrl+Shift+F during the Ctrl+F search: the entry still reads Search: new with new selected, the toggle is released and only new-top.txt is listed"
pair folder "Typed new over the selected term, then pressed Ctrl+Shift+F" "Ctrl+Shift+F keeps the search and its term and searches only the current folder" "Search: new, toggle on, both new files" "new selected, toggle off, only new-top.txt" "$G"
results_are folder new-top.txt

go "$WORK/top"
press ctrl+shift+f
type_term match
press ctrl+f
type_term new
results_are replace new-deep.txt new-top.txt

go "$WORK/top"
press ctrl+shift+f
type_term match
press ctrl+f
click_at "$TOGGLE_X" "$TOGGLE_Y"
results_are toggle-synced-on match-top.txt

go "$WORK/top"
press ctrl+f
type_term match
press ctrl+shift+f
click_at "$TOGGLE_X" "$TOGGLE_Y"
results_are toggle-synced-off match-deep.txt match-top.txt

go "$WORK/top"
press ctrl+shift+f
type_term match
press ctrl+t
go "$WORK/top"
press ctrl+f
type_term match
press ctrl+Page_Up
press ctrl+f
results_are other-tab match-deep.txt match-top.txt
press ctrl+w

go "$WORK/top"
press ctrl+shift+f
type_term match
focus "$WID"
xdotool key alt+g
sleep 1
xdotool key u
sleep 1.5
type_term new
results_are go-subfolders new-deep.txt new-top.txt

go "$WORK/top"
press ctrl+f
type_term new
focus "$WID"
xdotool key alt+g
sleep 1
xdotool key s
sleep 1.5
results_are go-folder new-top.txt

go "$WORK/top"
press ctrl+f
type_term new
press Escape
results_are esc-entry deep match-top.txt new-top.txt

go "$WORK/top"
press ctrl+f
type_term new
click_view
press Escape
results_are esc-view deep match-top.txt new-top.txt

go "$WORK/top"
press ctrl+f
type_term new
click_at "$SEARCH_X" "$SEARCH_Y"
results_are toolbar deep match-top.txt new-top.txt
