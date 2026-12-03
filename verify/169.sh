#!/bin/bash
# Issue #169: with /misc-always-enable-split-view and /misc-directory-specific-settings on, a tab dropped on the
# other pane's file list moves into that pane (its last tab too, which closes the split), a tab dropped on its own
# pane's file list stays where it is, and a tab dropped outside the window opens in a new window, without the crash.
# A file dropped on the other pane's file list is still moved there.
set -euo pipefail
. .github/scripts/verify-lib.sh

W=1000
H=700
G='Tab dropped on a file list (#169)'

mkdir -p "$WORK/alpha" "$WORK/bravo" "$WORK/charlie"
echo f > "$WORK/bravo/f.txt"

xfconf-query -c thunar -p /misc-always-enable-split-view -n -t bool -s true
xfconf-query -c thunar -p /misc-directory-specific-settings -n -t bool -s true
xfconf-query -c thunar -p /misc-always-show-tabs -n -t bool -s true
xfconf-query -c thunar -p /default-view -n -t string -s ThunarDetailsView
xfconf-query -c thunar -p /last-side-pane -n -t string -s THUNAR_SIDEPANE_TYPE_HIDDEN_SHORTCUTS

title() { xdotool getwindowname "$WID"; }

starts() { [[ $(title) == "$1" || $(title) == "$1 "* ]]; }

wait_start() {  # name
  local i
  for ((i = 0; i < 50; i++)); do
    starts "$1" && return 0
    sleep 0.2
  done
  fail "window title is '$(title)', expected it to start with '$1'"
}

park() { xdotool mousemove --window "$WID" $((W / 2)) 5; }

click_at() {  # x y
  xdotool mousemove --window "$WID" "$1" "$2"
  sleep 0.2
  xdotool click 1
  park
}

click_wait() {  # x y expected-title
  click_at "$1" "$2"
  wait_start "$3"
  sleep 0.3
}

windows() {  # the file manager windows, not GTK's 1x1 drag helper windows
  local w
  for w in $(xdotool search --all --onlyvisible --pid "$THUNAR_PID" --class Thunar 2>/dev/null || true); do
    [[ $(xdotool getwindowname "$w" 2>/dev/null) == *" - Thunar" ]] && echo "$w"
  done
  true
}

alive() {  # what
  kill -0 "$THUNAR_PID" 2>/dev/null || fail "Thunar is no longer running after $1"
}

one_window() {  # what
  alive "$1"
  local n
  n=$(windows | wc -l)
  (( n == 1 )) || fail "$n Thunar windows after $1, expected 1"
}

goto() {  # folder
  xdotool key ctrl+l
  sleep 0.3
  xdotool type --delay 5 "$WORK/$1"
  xdotool key Return
  wait_start "$1"
  xdotool key Escape
  sleep 0.3
}

drag() {  # from-x from-y to-x to-y, relative to the window; the first steps go straight down out of the tab bar
  local s
  focus "$WID"
  xdotool mousemove --window "$WID" "$1" "$2"
  sleep 0.3
  xdotool mousedown 1
  for ((s = 1; s <= 4; s++)); do
    xdotool mousemove --window "$WID" "$1" $(($2 + 15 * s))
    sleep 0.08
  done
  for ((s = 1; s <= 10; s++)); do
    xdotool mousemove --window "$WID" $(($1 + ($3 - $1) * s / 10)) $(($2 + 60 + ($4 - $2 - 60) * s / 10))
    sleep 0.08
  done
  sleep 0.5
  xdotool mouseup 1
  park
  sleep 1.5
}

open_thunar "$WORK/alpha"
xdotool windowmove --sync "$WID" 0 0
xdotool windowsize --sync "$WID" "$W" "$H"
wait_start alpha
focus "$WID"
sleep 1

# Split view is forced on, both panes on alpha. Make the right pane bravo with a second tab charlie.
click_wait $((W * 7 / 8)) $((H - 80)) alpha
goto bravo
xdotool key ctrl+t
sleep 0.5
goto charlie

# Find the tab row: click upward in the right pane's first tab column until bravo's tab is hit
TY=''
for ((y = 240; y > 40; y -= 6)); do
  click_at $((W * 5 / 8)) "$y"
  sleep 0.3
  if starts bravo; then TY=$((y - 6)); break; fi
done
[[ -n $TY ]] || fail "could not find the tab bar"
echo "tab row y=$TY"
click_wait $((W * 5 / 8)) "$TY" bravo

# A file dropped on the other pane's file list is still moved there
shot "$WID" before-file-drop "Split view: the right pane is active on bravo, which holds f.txt; the left pane shows alpha, empty"
dropped=''
for ((ry = TY + 30; ry < TY + 130; ry += 6)); do
  drag $((W / 2 + 60)) "$ry" $((W / 4)) $((H / 2 + 100))
  if [[ -e $WORK/alpha/f.txt ]]; then dropped=$ry; break; fi
done
[[ -n $dropped ]] || fail "dragging f.txt from the right pane to the left pane's file list never moved it into alpha"
echo "f.txt row y=$dropped"
[[ ! -e $WORK/bravo/f.txt ]] || fail "f.txt is still in bravo after the drop: it was copied, not moved"
one_window "the file drop"
shot "$WID" after-file-drop "f.txt is now in the left pane's alpha and gone from bravo (the script asserts both on disk)"
pair file-drop "Dragged f.txt from bravo in the right pane onto the left pane's file list" "File drops on the other pane's file list still move the files" "f.txt in bravo (right)" "f.txt in alpha (left)" "$G"

# A tab dropped on the other pane's file list moves into that pane, which becomes the active one
click_wait $((W * 7 / 8)) "$TY" charlie
shot "$WID" before-move-tab "Split view: the left pane has one tab, alpha; the right pane has bravo and charlie, and is active on charlie"
drag $((W * 7 / 8)) "$TY" $((W * 3 / 8)) $((H / 2))
one_window "dropping the charlie tab on the left pane's file list"
wait_start charlie
shot "$WID" after-move-tab "The charlie tab is now the left pane's second tab and current, the left pane is active, and the right pane keeps only bravo"
pair move-tab "Dragged the right pane's charlie tab onto the left pane's file list" "A tab dropped on the other pane's file list moves into that pane, which becomes active" "right: bravo, charlie; left: alpha" "left: alpha, charlie; right: bravo" "$G"
click_wait $((W * 7 / 8)) $((H - 80)) bravo
click_wait $((W / 4)) $((H - 80)) charlie
click_wait $((W / 8)) "$TY" alpha
click_wait $((W * 3 / 8)) "$TY" charlie

# The last tab of a pane dropped on the other pane's file list moves there and closes the split
shot "$WID" before-last-tab "Split view: the left pane is active on charlie, its second tab after alpha; the right pane has one tab, bravo"
drag $((W * 3 / 4)) "$TY" $((W * 7 / 16)) $((H / 2))
one_window "dropping the right pane's last tab on the left pane's file list"
wait_start bravo
shot "$WID" after-last-tab "Split view closed: one pane with the tabs alpha, charlie and bravo, bravo current"
pair last-tab "Dragged bravo, the right pane's only tab, onto the left pane's file list" "The last tab of a pane moves into the other pane and the split closes" "left: alpha, charlie; right: bravo" "one pane: alpha, charlie, bravo" "$G"
click_wait $((W / 6)) "$TY" alpha
click_wait $((W / 2)) "$TY" charlie
click_wait $((W * 5 / 6)) "$TY" bravo

# A tab dropped on its own pane's file list stays where it is
shot "$WID" before-own-pane "One pane with three tabs, alpha, charlie and bravo, bravo current"
drag $((W * 5 / 6)) "$TY" $((W / 2)) $((H / 2))
one_window "dropping the bravo tab on its own pane's file list"
starts bravo || fail "after dropping bravo on its own file list the window shows '$(title)', expected bravo"
shot "$WID" after-own-pane "Nothing changed: still one window with alpha, charlie and bravo, bravo current (the script asserts the tab order)"
pair own-pane "Dragged the bravo tab onto its own pane's file list" "A tab dropped on its own pane's file list stays put, with no new window" "alpha, charlie, bravo; bravo current" "unchanged, still one window" "$G"
click_wait $((W / 6)) "$TY" alpha
click_wait $((W / 2)) "$TY" charlie
click_wait $((W * 5 / 6)) "$TY" bravo

# A tab dropped outside the window opens in a new window, not split, and Thunar keeps running
shot "$WID" before-outside "The window before the drag: alpha, charlie and bravo, bravo current, split view forced on by the settings"
before=$(windows)
drag $((W * 5 / 6)) "$TY" $((W + 150)) $((H / 2))
NEW=''
for ((i = 0; i < 50; i++)); do
  alive "dropping the bravo tab outside the window"
  for w in $(windows); do
    grep -qx "$w" <<<"$before" || NEW=$w
  done
  [[ -n $NEW ]] && break
  sleep 0.2
done
[[ -n $NEW ]] || fail "dropping the bravo tab outside the window opened no new window"
sleep 1
alive "the new window opened"
[[ $(xdotool getwindowname "$NEW") == bravo* ]] || fail "the new window shows '$(xdotool getwindowname "$NEW")', expected bravo"
! starts bravo || fail "the first window still shows bravo after it moved to the new window"
shot "$NEW" after-outside "A new window with just the bravo tab, in one pane (not split); Thunar is still running and the first window no longer shows bravo (the script asserts both)"
pair outside "Dragged the bravo tab out of the window and dropped it on the desktop" "A tab dropped outside opens in a new window without the crash, not forced into split view" "bravo in the first window" "bravo alone in a new window" "$G"
focus "$NEW"
xdotool key ctrl+w
for ((i = 0; i < 25; i++)); do
  grep -qx "$NEW" <<<"$(windows)" || break
  sleep 0.2
done
! grep -qx "$NEW" <<<"$(windows)" || fail "Ctrl+W left the new window open, so it has more than one pane: it was forced into split view"
alive "closing the new window"
