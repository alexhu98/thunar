#!/bin/bash
# Issue #175: with split view and the detailed list in both panes, deleting the selected file from outside Thunar
# while the list is scrolled away brings the newly selected next file into view; deleting a file above the selected
# one leaves the scroll position alone, and deleting an expanded folder that holds the selected file brings the next
# row into view.
set -euo pipefail
. .github/scripts/verify-lib.sh

W=1000
H=700
ROW0=$((103 + (EUID == 0 ? 34 : 0)))
ROW_H=${ROW_H:-26}
NAME_X=100
DIR="$WORK/files"
G='Deleting the selected file while scrolled away (#175)'

mkdir -p "$DIR"
for f in AAA.txt ABC.txt XYZ.txt; do
  echo "$f" > "$DIR/$f"
done
for ((i = 1; i <= 200; i++)); do
  printf -v f 'z-%03d.txt' "$i"
  echo "$f" > "$DIR/$f"
done

xfconf-query -c thunar -p /misc-always-enable-split-view -n -t bool -s true
xfconf-query -c thunar -p /misc-open-new-windows-in-split-view -n -t bool -s true
xfconf-query -c thunar -p /last-view -n -t string -s ThunarDetailsView
xfconf-query -c thunar -p /misc-single-click -n -t bool -s false
xfconf-query -c thunar -p /misc-expandable-folders -n -t bool -s true
xfconf-query -c thunar -p /last-side-pane -n -t string -s THUNAR_SIDEPANE_TYPE_HIDDEN_SHORTCUTS

click_row() {
  focus "$MAIN"
  xdotool mousemove --window "$MAIN" "$NAME_X" $((ROW0 + $1 * ROW_H))
  sleep 0.3
  xdotool click 1
  sleep 0.5
}

scroll() {  # wheel button: 4 up, 5 down
  focus "$MAIN"
  xdotool mousemove --window "$MAIN" "$NAME_X" $((H / 2))
  sleep 0.3
  xdotool click --repeat 150 --delay 10 "$1"
  sleep 1
}

scroll_to_bottom() { scroll 5; }
scroll_to_top() { scroll 4; }

N=0
selected() {
  local dest i
  N=$((N + 1))
  dest="$WORK/check-$N"
  mkdir -p "$dest"
  focus "$MAIN"
  xdotool key ctrl+c
  sleep 0.5
  open_thunar "$dest"
  wait_title "$WID" "check-$N"
  focus "$WID"
  xdotool key ctrl+v
  for ((i = 0; i < 25; i++)); do
    [[ -n $(ls -A "$dest") ]] && break
    sleep 0.2
  done
  SELECTED=$(ls -A "$dest" | tr '\n' ' ')
  SELECTED=${SELECTED% }
  xdotool key ctrl+q
  for ((i = 0; i < 25; i++)); do
    xdotool getwindowname "$WID" >/dev/null 2>&1 || break
    sleep 0.2
  done
  WID=$MAIN
}

selected_is() {
  selected
  [[ $SELECTED == "$1" ]] || fail "$2: the selection is '$SELECTED', expected $1"
}

open_thunar "$DIR"
MAIN=$WID
xdotool windowsize --sync "$MAIN" "$W" "$H"
wait_title "$MAIN" files
sleep 1

click_row 1
selected_is ABC.txt "after clicking the second row"
scroll_to_bottom
shot "$MAIN" before-delete "Split view, detailed list: the left pane is scrolled to the bottom of its 203 files, z-200.txt in the last row, while ABC.txt, the second row, is selected out of view"
rm "$DIR/ABC.txt"
sleep 2
shot "$MAIN" after-delete "After ABC.txt was deleted from outside Thunar the left pane scrolled back up: XYZ.txt is its top row, fully visible and selected"
pair delete "Deleted the selected ABC.txt with rm while the left pane was scrolled to the bottom" \
  "The file that takes the deleted file's place is selected and scrolled fully into view" \
  "ABC.txt selected, list scrolled to the bottom" "XYZ.txt selected, scrolled into view" "$G"

selected_is XYZ.txt "after ABC.txt was deleted"
click_row 0
selected_is XYZ.txt "after clicking the top visible row once ABC.txt was deleted"

focus "$MAIN"
xdotool key F2
sleep 0.5
xdotool type --delay 5 "XYZ-renamed"
xdotool key Return
for ((i = 0; i < 25; i++)); do
  [[ -e $DIR/XYZ-renamed.txt ]] && break
  sleep 0.2
done
[[ -e $DIR/XYZ-renamed.txt ]] || fail "F2 after the delete did not rename XYZ.txt (files has: $(ls -A "$DIR" | head -5 | tr '\n' ' '))"
sleep 1

click_row 0
selected_is XYZ-renamed.txt "after clicking the top visible row once XYZ.txt was renamed"

click_row 5
selected
[[ $SELECTED == z-005.txt ]] || fail "after clicking the sixth visible row the selection is '$SELECTED', expected z-005.txt"
scroll_to_bottom
shot "$MAIN" before-above "The left pane is scrolled to the bottom again, z-200.txt in the last row, while z-005.txt is selected out of view"
rm "$DIR/AAA.txt"
sleep 2
shot "$MAIN" after-above "After AAA.txt, above the selected z-005.txt, was deleted from outside Thunar the left pane stayed at the bottom, z-200.txt still in the last row"
pair above "Deleted AAA.txt, a file above the selected z-005.txt, with rm while the left pane was scrolled to the bottom" \
  "Deleting a file that isn't the selected one doesn't scroll the list" \
  "z-005.txt selected, list scrolled to the bottom" "list still at the bottom" "$G"

selected_is z-005.txt "after AAA.txt was deleted"
click_row 0
selected
[[ $SELECTED =~ ^z-(1[0-9][0-9]|200)\.txt$ ]] || fail "after deleting AAA.txt the top visible row is '$SELECTED'; the list scrolled away from the bottom"

mkdir -p "$DIR/dir"
echo child > "$DIR/dir/child.txt"
sleep 2
scroll_to_top
click_row 0
selected_is dir "after clicking the first row once the folder dir was created"
focus "$MAIN"
xdotool key Right
sleep 1
click_row 1
selected_is child.txt "after expanding dir and clicking the row under it"
scroll_to_bottom
shot "$MAIN" before-folder "The left pane is scrolled to the bottom, z-200.txt in the last row, while child.txt inside the expanded folder dir, at the top of the list, is selected out of view"
rm -r "$DIR/dir"
sleep 2
shot "$MAIN" after-folder "After the expanded folder dir was deleted from outside Thunar the left pane scrolled back to the top: XYZ-renamed.txt is its top row, fully visible and selected"
pair folder "Deleted the expanded folder dir, which holds the selected child.txt, with rm -r while the left pane was scrolled to the bottom" \
  "Deleting an expanded folder that holds the selected file brings the next row into view" \
  "child.txt in dir selected, list at the bottom" "XYZ-renamed.txt selected, scrolled into view" "$G"

selected_is XYZ-renamed.txt "after the expanded folder dir was deleted"
click_row 0
selected_is XYZ-renamed.txt "after clicking the top visible row once dir was deleted"
