#!/bin/bash
# Issue #180: during a search, Ctrl+F / Ctrl+Shift+F and Go > Search in Subfolders... / Search for Files... end the
# search when the focus is in the search box, and keep it open (#165) when the focus is in the file list.
set -euo pipefail
. .github/scripts/verify-lib.sh

W=1000
H=700
LX=$((W / 4))
RX=$((W * 3 / 4))
DIR="$WORK/top"
G='Ctrl+F and Ctrl+Shift+F in the search box end the search (#180)'

mkdir -p "$DIR/deep"
echo top > "$DIR/match-top.txt"
echo top > "$DIR/other.txt"
echo deep > "$DIR/deep/match-deep.txt"

xfconf-query -c thunar -p /misc-always-enable-split-view -n -t bool -s true
xfconf-query -c thunar -p /misc-open-new-windows-in-split-view -n -t bool -s true
xfconf-query -c thunar -p /last-view -n -t string -s ThunarDetailsView
xfconf-query -c thunar -p /misc-expandable-folders -n -t bool -s false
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

click_view() {  # x
  focus "$WID"
  xdotool mousemove --window "$WID" "$1" $((H - 100)) click 1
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

go_menu() {  # mnemonic
  focus "$WID"
  xdotool key alt+g
  sleep 1
  xdotool key "$1"
  sleep 1.5
}

listed_is() {  # check name, pane x, the files the pane's view must list
  local name=$1 dest="$WORK/check-$1" x=$2 got want i
  shift 2
  mkdir -p "$dest"
  click_view "$x"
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
    [[ $got == "$want" ]] && break
    sleep 0.2
  done
  [[ $got == "$want" ]] || fail "$name: the view listed '$got', expected '$want'"
  go "$DIR"
}

open_thunar "$DIR"
xdotool windowsize --sync "$WID" "$W" "$H"
wait_title "$WID" top
sleep 0.5

click_view "$LX"
press ctrl+f
type_term match
shot "$WID" before-ctrl-f "Split view, detailed lists: the left pane searches for match with Include subfolders on, listing match-top.txt and match-deep.txt, and the focus is in the search box"
press ctrl+f
shot "$WID" after-ctrl-f "After Ctrl+F in the search box the search is closed: the path buttons are back and the left pane lists deep, match-top.txt and other.txt"
pair ctrl-f "Pressed Ctrl+F with the focus in the search box of the left pane's search for match" "Ctrl+F in the search box ends the search, as Esc there does" "Search: match, focus in the box, 2 results" "search closed, top listed normally" "$G"
listed_is ctrl-f "$LX" deep match-top.txt other.txt

click_view "$RX"
go "$DIR"
press ctrl+shift+f
type_term match
shot "$WID" before-ctrl-shift-f "Split view: the right pane searches for match in the current folder only, listing match-top.txt, and the focus is in the search box; the left pane lists top normally"
press ctrl+shift+f
shot "$WID" after-ctrl-shift-f "After Ctrl+Shift+F in the search box the right pane's search is closed: the path buttons are back and both panes list deep, match-top.txt and other.txt"
pair ctrl-shift-f "Pressed Ctrl+Shift+F with the focus in the search box of the right pane's search for match" "Ctrl+Shift+F in the search box ends the active pane's search" "right pane: Search: match, 1 result" "right pane: search closed, top listed" "$G"
listed_is ctrl-shift-f "$RX" deep match-top.txt other.txt

click_view "$LX"
press ctrl+f
type_term match
go_menu u
listed_is go-subfolders "$LX" deep match-top.txt other.txt

click_view "$LX"
press ctrl+shift+f
type_term match
go_menu s
listed_is go-folder "$LX" deep match-top.txt other.txt

click_view "$LX"
press ctrl+shift+f
type_term match
press Down
press ctrl+f
type_term h-deep
listed_is file-list-keeps "$LX" match-deep.txt

kill -0 "$THUNAR_PID" 2>/dev/null || fail "Thunar exited"
