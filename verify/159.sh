#!/bin/bash
# Issue #159: a folder opened through a symlink keeps updating after the same folder is opened under its real path in
# another tab and that tab is closed. Thunar watches every native folder under its symlink-resolved path, so both
# tabs share one GLib watch, and maps the events back to the path the tab shows.
set -euo pipefail
. .github/scripts/verify-lib.sh

LINK="$WORK/link/d"
REAL="$WORK/real/d"
G='Folder opened through a symlink keeps updating (#159)'

mkdir -p "$REAL"
ln -s real "$WORK/link"
echo a > "$REAL/a.txt"
xfconf-query -c thunar -p /default-view -n -t string -s ThunarDetailsView
xfconf-query -c thunar -p /misc-window-title-style -n -t string -s THUNAR_WINDOW_TITLE_STYLE_FULL_PATH_WITH_THUNAR_SUFFIX

last_row_is() {  # name context
  local d='' i
  focus "$WID"
  xdotool key End alt+Return
  for ((i = 0; i < 50; i++)); do
    d=$(xdotool search --onlyvisible --name ' - Properties$' 2>/dev/null | head -1) || true
    [[ -n $d ]] && break
    sleep 0.2
  done
  [[ -n $d ]] || fail "$2: Alt+Return on the last row opened no Properties dialog"
  local title
  title=$(xdotool getwindowname "$d")
  focus "$d"
  xdotool key Escape
  for ((i = 0; i < 25; i++)); do
    xdotool getwindowname "$d" >/dev/null 2>&1 || break
    sleep 0.2
  done
  [[ $title == "$1 - Properties" ]] || fail "$2: the last row of $LINK is not $1 (its Properties dialog is titled '$title')"
}

open_thunar "$LINK"
xdotool windowsize --sync "$WID" 1000 600
wait_title "$WID" "$LINK"
focus "$WID"
sleep 0.5

xdotool key ctrl+t
sleep 0.5
xdotool key ctrl+l
xdotool type --delay 5 "$REAL"
xdotool key Return
wait_title "$WID" "$REAL"
sleep 1
shot "$WID" real-tab "A second tab shows the same folder under its real path, $REAL, next to the first tab on $LINK"

xdotool key ctrl+w
wait_title "$WID" "$LINK"
sleep 1
xdotool key Home
sleep 0.5
shot "$WID" before-new-file "After the tab on the real path was closed, the tab on $LINK lists only a.txt"

echo new > "$REAL/new-file"
sleep 2
last_row_is new-file "after new-file was created on disk"
focus "$WID"
xdotool key End
sleep 0.5
shot "$WID" after-new-file "Without a reload, new-file created in $REAL shows in the tab on $LINK, below a.txt (the script asserts it is the last row)"
pair new-file "Opened $REAL in a new tab and closed it, then created new-file in $REAL on disk" \
  "The folder opened through the symlink still gets file events after its real path was opened and left" \
  "link/d lists only a.txt" "new-file listed without a reload" "$G"

mv "$REAL/new-file" "$REAL/renamed-file"
sleep 2
last_row_is renamed-file "after new-file was renamed to renamed-file on disk"
[[ -e $REAL/renamed-file ]] || fail "renamed-file is missing on disk"
focus "$WID"
xdotool key End
sleep 0.5
shot "$WID" renamed-file "A rename on disk, new-file to renamed-file, shows in the tab on $LINK, mapped from the real path's event (the script asserts the last row)"

kill -0 "$THUNAR_PID" 2>/dev/null || fail "Thunar is no longer running"
