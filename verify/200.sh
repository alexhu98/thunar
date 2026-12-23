#!/bin/bash
# Issue #200: a path typed in the location bar stays as typed, and Thunar keeps running, when the folder it names is
# touched, has its permissions changed or is renamed meanwhile, with both location bar styles.
set -euo pipefail
. .github/scripts/verify-lib.sh

press() {
  focus "$WID"
  xdotool key "$1"
  sleep 0.3
}

type_text() {
  focus "$WID"
  xdotool type --delay 5 "$1"
  sleep 0.5
}

running() {
  sleep 1
  kill -0 "$THUNAR_PID" 2>/dev/null || fail "Thunar crashed after $1"
}

copied_text() {
  focus "$WID"
  xdotool key ctrl+a ctrl+c
  sleep 0.3
  xclip -o -selection clipboard 2>/dev/null || true
}

open_path() {  # path
  press ctrl+l
  type_text "$1"
  xdotool key Return
  wait_title "$WID" "$(basename "$1")"
  press Escape
}

rename_last() {  # new name
  press End
  press F2
  xdotool key ctrl+a
  type_text "$1"
  xdotool key Return
  sleep 1
}

finish_typing() {
  type_text es
  xdotool key Return
  wait_title "$WID" files
  press Escape
}

for style in ThunarLocationButtons ThunarLocationEntry; do
  if [[ $style == ThunarLocationButtons ]]; then what=buttons label='path bar'; else what=entry label='location entry'; fi
  G="Location bar style: $label"
  DIR=$(realpath "$WORK")/$what
  mkdir -p "$DIR/start" "$DIR/fil" "$DIR/files" "$HOME/fil"
  echo here > "$DIR/start/here.txt"
  echo there > "$DIR/files/there.txt"
  xfconf-query -c thunar -p /last-location-bar -s "$style"
  sleep 1
  open_thunar "$DIR/start"
  wait_title "$WID" start
  sleep 0.5

  press ctrl+l
  type_text "$DIR/fil"
  shot root "before-touch-$what" "start is open and the path of the folder fil is typed in the location bar, with no slash at the end"
  touch "$DIR/fil"
  running "touching the folder whose path is typed, with the $label style"
  shot root "after-touch-$what" "fil was touched: Thunar is still running and the typed path still ends in fil, with no slash added"
  pair "touch-$what" "Ran touch on fil while its path was typed" "Touching the typed folder neither crashes Thunar nor changes the typed path" \
    "Path of fil typed" "fil touched, path as typed" "$G"
  finish_typing
  shot "$WID" "opened-$what" "Typing es after the touch completed the path to files, so Enter opened the folder files"
  open_path "$DIR/start"

  press ctrl+l
  type_text "$DIR/fil"
  chmod 700 "$DIR/fil"
  running "chmod on the folder whose path is typed, with the $label style"
  finish_typing
  chmod 755 "$DIR/fil"
  open_path "$DIR/start"

  press ctrl+l
  type_text "$DIR/fil"
  mv "$DIR/fil" "$DIR/fil2"
  running "renaming the folder whose path is typed, with the $label style"
  text=$(copied_text)
  [[ $text == "$DIR/fil" ]] || fail "renaming fil to fil2 changed the typed path to '$text', with the $label style"
  press End
  finish_typing
  mv "$DIR/fil2" "$DIR/fil"
  open_path "$DIR/start"

  press ctrl+l
  type_text "~/fil/"
  touch "$HOME/fil"
  running "touching the folder whose path is typed as ~/fil/, with the $label style"
  text=$(copied_text)
  [[ $text == "~/fil/" ]] || fail "touching ~/fil changed the typed path from '~/fil/' to '$text', with the $label style"
  open_path "$DIR/start"

  if [[ $what == entry ]]; then
    press ctrl+l
    type_text "$DIR/fil"
    eval "$(xdotool getwindowgeometry --shell "$WID")"
    xdotool mousemove --window "$WID" $((WIDTH * 2 / 5)) $((HEIGHT - 100)) click 1
    sleep 0.7
    xdotool mousemove --window "$WID" $((WIDTH * 2 / 5)) $((HEIGHT - 150)) click 1
    sleep 0.5
    [[ $(copied_text) != "$DIR/fil" ]] || fail "the focus is still in the location entry after clicking in the file list"
    touch "$DIR/fil"
    running "touching the folder whose path was typed, with the focus in the file list"
    shot "$WID" "unfocused-entry" "fil was touched with the focus in the file list: Thunar is still running and the location entry still shows the typed path, ending in fil"
    xdotool mousemove --window "$WID" $((WIDTH * 5 / 8)) 45 click 1
    text=$(copied_text)
    [[ $text == "$DIR/fil" ]] || fail "touching fil with the focus in the file list changed the typed path to '$text'"
    open_path "$DIR/start"
  fi

  press ctrl+l
  shot "$WID" "before-rename-$what" "Ctrl+L selected the whole path of the open folder start, and nothing is typed"
  first=$WID
  open_thunar "$DIR"
  wait_title "$WID" "$what"
  sleep 0.5
  rename_last start2
  [[ -d $DIR/start2 ]] || fail "renaming start in the second window did not rename it on disk"
  press ctrl+w
  press ctrl+w
  ! xdotool getwindowname "$WID" >/dev/null 2>&1 || fail "the second window is still open after closing both of its panes"
  WID=$first
  running "renaming the open folder in another window, with the $label style"
  focus "$WID"
  shot "$WID" "after-rename-$what" "The open folder was renamed to start2 in another window and the path in the location bar now ends in start2"
  pair "rename-$what" "Renamed the open folder start to start2 in a second Thunar window" "A path nobody is typing in still follows a rename of the open folder" \
    "Path of start selected" "Path now ends in start2" "$G"
  text=$(copied_text)
  [[ $text == "$DIR/start2/" ]] || fail "the location bar shows '$text' after start was renamed to start2, with the $label style"
  press Escape
  open_path "$DIR/files"
done
