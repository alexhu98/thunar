#!/bin/bash
# Issue #190: Ctrl+L selects the whole path and it stays selected, also right after a search and when the
# folder itself changes meanwhile, so a typed path replaces it, with both location bar styles.
set -euo pipefail
. .github/scripts/verify-lib.sh

DIR="$WORK/files"
mkdir -p "$DIR" "$WORK/target"
DIR=$(realpath "$DIR")
for f in apple1.txt apple2.txt banana.txt; do
  echo "$f" > "$DIR/$f"
done
echo there > "$WORK/target/there.txt"

press() {
  focus "$WID"
  xdotool key "$1"
  sleep 0.5
}

is_location_entry() {
  local text
  focus "$WID"
  xdotool mousemove --window "$WID" 400 45 click 1
  sleep 0.3
  xdotool key ctrl+a ctrl+c
  sleep 0.5
  text=$(xclip -o -selection clipboard 2>/dev/null) || true
  [[ $text == "$DIR/" ]] || fail "a click in the location bar and Ctrl+A Ctrl+C copied '$text', expected '$DIR/': it is not a location entry"
  press Escape
}

type_path() {  # path
  focus "$WID"
  xdotool type --delay 5 "$1"
  xdotool key Return
  wait_title "$WID" "$(basename "$1")"
  xdotool key Escape
  sleep 0.5
}

search() {  # query
  press ctrl+f
  xdotool type --delay 20 "$1"
  sleep 2
}

for style in ThunarLocationButtons ThunarLocationEntry; do
  if [[ $style == ThunarLocationButtons ]]; then what=buttons label='path bar'; else what=entry label='location entry'; fi
  G="Location bar style: $label"
  xfconf-query -c thunar -p /last-location-bar -s "$style"
  sleep 1
  open_thunar "$DIR"
  wait_title "$WID" files
  sleep 0.5
  [[ $what == buttons ]] || is_location_entry

  search apple
  shot "$WID" "before-search-$what" "A search for apple is open in files, with the $label style"
  press ctrl+l
  shot "$WID" "after-search-$what" "Ctrl+L ended the search and the whole path of files is selected in the location bar"
  pair "search-$what" "Pressed Ctrl+L during the search" "Ctrl+L during a search selects the whole path" \
    "Search for apple open" "Search ended, whole path selected" "$G"
  type_path "$WORK/target"
  shot "$WID" "opened-$what" "The path typed after Ctrl+L replaced the old one, so Enter opened target"
  press ctrl+l
  type_path "$DIR"

  press ctrl+l
  shot "$WID" "before-change-$what" "Ctrl+L without a search: the whole path of files is selected"
  echo new > "$DIR/new-$what.txt"
  touch "$DIR"
  sleep 1
  shot "$WID" "after-change-$what" "files changed on disk (new-$what.txt appeared) and its whole path is still selected"
  pair "change-$what" "Created new-$what.txt in the open folder and touched the folder" "A change to the open folder keeps the path selected" \
    "Whole path selected" "Folder changed, path still selected" "$G"
  type_path "$WORK/target"
  press ctrl+l
  type_path "$DIR"
done
