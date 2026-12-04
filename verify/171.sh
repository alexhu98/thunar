#!/bin/bash
# Issue #171: with split view always on and both panes starting in the detailed list view (the owner's settings),
# Esc in the file list clears the selection first, then ends the search, also after switching panes, and the
# rest of #167 holds under the same settings.
set -euo pipefail
. .github/scripts/verify-lib.sh

W=1000
H=700
LX=$((W / 4))
RX=$((W * 3 / 4))
DIR="$WORK/files"
G='Esc in the file list with split view and the detailed list (#171)'

mkdir -p "$DIR"
for f in apple1.txt apple2.txt banana.txt; do
  echo "$f" > "$DIR/$f"
done

xfconf-query -c thunar -p /misc-always-enable-split-view -n -t bool -s true
xfconf-query -c thunar -p /misc-open-new-windows-in-split-view -n -t bool -s true
xfconf-query -c thunar -p /last-view -n -t string -s ThunarDetailsView
xfconf-query -c thunar -p /misc-recursive-search -n -t string -s THUNAR_RECURSIVE_SEARCH_ALWAYS
xfconf-query -c thunar -p /misc-expandable-folders -n -t bool -s true
xfconf-query -c thunar -p /misc-directory-specific-settings -n -t bool -s true
xfconf-query -c thunar -p /misc-single-click -n -t bool -s false
xfconf-query -c thunar -p /last-side-pane -n -t string -s THUNAR_SIDEPANE_TYPE_HIDDEN_SHORTCUTS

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

click_at() {  # x
  focus "$WID"
  xdotool mousemove --window "$WID" "$1" $((H - 100)) click 1
  sleep 0.5
}

click_view() { click_at "$LX"; }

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

select_second() {
  click_view
  xdotool key Home
  sleep 0.5
  xdotool key ctrl+c
  sleep 0.5
  xdotool key Down
  sleep 0.5
}

start() {
  open_thunar "$DIR"
  xdotool windowsize --sync "$WID" "$W" "$H"
  wait_title "$WID" files
  focus "$WID"
  sleep 0.5
}

start

search apple
select_second
esc
shot "$WID" before-end "Split view, both panes in the detailed list: after the first Esc the left pane's search for apple is still open with apple1.txt and apple2.txt listed and nothing selected"
esc
shot "$WID" after-end "The second Esc ended the left pane's search: the search box is gone and the left pane lists apple1.txt, apple2.txt and banana.txt"
pair end "Pressed Esc a second time with the left pane's search open, the focus in its file list and nothing selected" "With split view and the detailed list from startup, the second Esc ends the search" "Search for apple, nothing selected" "search ended, all three files listed" "$G"
listing_is ended apple1.txt apple2.txt banana.txt

click_at "$RX"
click_at "$LX"
search apple
select_second
esc
shot "$WID" before-end-switched "After switching to the right pane and back, the first Esc kept the left pane's search for apple open with apple1.txt and apple2.txt listed and nothing selected"
esc
shot "$WID" after-end-switched "After the pane switch the second Esc still ended the left pane's search: the search box is gone and all three files are listed"
pair end-switched "Clicked the right pane, then the left one, searched for apple, selected a file and pressed Esc twice" "Switching panes doesn't lose Esc: the second Esc still ends the search" "Search for apple after a pane switch" "search ended, all three files listed" "$G"
listing_is ended-switched apple1.txt apple2.txt banana.txt

search apple
select_second
esc
xdotool key ctrl+c
sleep 0.5
pasted_is cleared apple1.txt
go "$DIR"

search apple
click_view
xdotool key Down
sleep 0.5
esc
listing_is still-open apple1.txt apple2.txt

search apple
click_view
esc
listing_is one-esc apple1.txt apple2.txt banana.txt

search apple
esc
listing_is search-box apple1.txt apple2.txt banana.txt

select_second
esc
xdotool key ctrl+c
sleep 0.5
pasted_is unselected apple1.txt
go "$DIR"

mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/Thunar"
printf '(gtk_accel_path "<Actions>/ThunarStandardView/unselect-all-files" "<Primary><Alt>u")\n' \
  > "${XDG_CONFIG_HOME:-$HOME/.config}/Thunar/accels.scm"
kill "$THUNAR_PID"
for ((i = 0; i < 50; i++)); do kill -0 "$THUNAR_PID" 2>/dev/null || break; sleep 0.2; done
kill -0 "$THUNAR_PID" 2>/dev/null && fail "Thunar did not exit within 10 s of SIGTERM"
unset THUNAR_PID
start

search apple
click_view
xdotool key Home
sleep 0.5
xdotool key ctrl+c
sleep 0.5
esc
xdotool key ctrl+v
for ((i = 0; i < 25; i++)); do [[ -e "$DIR/apple1 (copy 1).txt" ]] && break; sleep 0.2; done
[[ -e "$DIR/apple1 (copy 1).txt" ]] || fail "pasting after Esc made no copy of apple1.txt: Esc left the search open, or apple1.txt wasn't selected when Ctrl+C was pressed (files has: $(ls -A "$DIR" | tr '\n' ' '))"
listing_is remapped apple1.txt "apple1 (copy 1).txt" apple2.txt banana.txt
