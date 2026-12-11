#!/bin/bash
# Issue #178: Insert and F12 always move the selection, across filesystems too, and the actions are named
# Move to Other Pane / Previous Tab / Next Tab in the Edit menu and in Preferences > Shortcuts.
set -euo pipefail
. .github/scripts/verify-lib.sh

W=1000
H=700
LEFT=$((W / 4))
RIGHT=$((W * 3 / 4))
G='Move to Other Pane / Next Tab across filesystems (#178)'

SHM=$(mktemp -d /dev/shm/thunar-178.XXXXXX) || fail "could not create a folder under /dev/shm"
trap 'rm -rf "$SHM"' EXIT
SRC=$SHM/usb
mkdir -p "$SRC" "$WORK/gamma" "$WORK/delta"
[[ $(stat -c %d "$SRC") != $(stat -c %d "$WORK") ]] \
  || fail "/dev/shm is on the same filesystem as \$WORK ($WORK), so this test can't prove a cross-filesystem move"
echo a > "$SRC/a.txt"

xfconf-query -c thunar -p /misc-always-enable-split-view -n -t bool -s true
xfconf-query -c thunar -p /default-view -n -t string -s ThunarDetailsView

title() { xdotool getwindowname "$WID"; }

starts() { [[ $(title) == "$1" || $(title) == "$1 "* ]]; }

wait_start() {
  local i
  for ((i = 0; i < 50; i++)); do
    starts "$1" && return 0
    sleep 0.2
  done
  fail "window title is '$(title)', expected it to start with '$1'"
}

wait_file() {
  local i
  for ((i = 0; i < 50; i++)); do
    if [[ $2 == present ]]; then [[ -e $1 ]] && return 0; else [[ ! -e $1 ]] && return 0; fi
    sleep 0.2
  done
  fail "expected $1 to be $2"
}

only_in() {
  local d
  for d in "$SRC" "$WORK/gamma" "$WORK/delta"; do
    if [[ $d == "$2" ]]; then
      [[ -e $d/$1 ]] || fail "$1 is missing from $d"
    else
      [[ ! -e $d/$1 ]] || fail "$1 is in $d, expected it only in $2"
    fi
  done
}

find_window() {
  local i w
  for ((i = 0; i < 50; i++)); do
    w=$(xdotool search --onlyvisible --name "$1" 2>/dev/null | head -1) || true
    [[ -n $w ]] && { echo "$w"; return 0; }
    sleep 0.2
  done
  return 1
}

park() { xdotool mousemove --window "$WID" $((W / 2)) 5; }

pane() {
  xdotool mousemove --window "$WID" "$1" $((H - 80))
  sleep 0.2
  xdotool click 1
  park
  wait_start "$2"
  sleep 0.3
}

select_all() {
  xdotool key ctrl+a
  sleep 0.5
}

open_thunar --split=50 -t "$SRC" -T "$WORK/gamma" "$WORK/delta"
xdotool windowsize --sync "$WID" "$W" "$H"
wait_start usb
focus "$WID"
sleep 1

pane "$RIGHT" gamma
xdotool key ctrl+Page_Down
wait_start delta
pane "$LEFT" usb
select_all
shot "$WID" before-insert "Split view: the left pane is active on usb (on /dev/shm) with a.txt selected; the right pane shows delta, empty"
xdotool key Insert
wait_file "$WORK/delta/a.txt" present
wait_file "$SRC/a.txt" absent
sleep 1
only_in a.txt "$WORK/delta"
starts usb || fail "after Insert the active pane is '$(title)', expected focus to stay on usb"
shot "$WID" after-insert "a.txt is now in delta in the right pane and gone from usb (the script asserts both folders)"
pair insert "Selected a.txt in usb, a folder on /dev/shm, and pressed Insert" "Insert moves across filesystems: the file is gone from the source, not copied" "usb has a.txt, delta empty" "delta has a.txt, usb empty" "$G"

echo b > "$SRC/b.txt"
sleep 1.5
pane "$RIGHT" delta
xdotool key ctrl+Page_Up
wait_start gamma
pane "$LEFT" usb
select_all
shot "$WID" before-f12 "The left pane is active on its last tab, usb, with b.txt selected; the right pane shows its first tab, gamma, empty"
xdotool key F12
wait_file "$WORK/gamma/b.txt" present
wait_file "$SRC/b.txt" absent
sleep 1
only_in b.txt "$WORK/gamma"
starts usb || fail "after F12 the active tab is '$(title)', expected focus to stay on usb"
shot "$WID" after-f12 "b.txt is now in gamma in the right pane and gone from usb (the script asserts both folders)"
pair f12 "Selected b.txt in usb, the left pane's last tab on /dev/shm, and pressed F12" "F12 (Move to Next Tab) moves across filesystems to gamma, the right pane's first tab" "usb has b.txt, gamma empty" "gamma has b.txt, usb empty" "$G"

echo c > "$SRC/c.txt"
sleep 1.5
pane "$LEFT" usb
select_all
xdotool key alt+e
sleep 1
shot root edit-menu "The Edit menu, opened with c.txt selected in usb, lists Move to Other Pane (Insert), Move to Previous Tab (Alt+Page Up) and Move to Next Tab (Alt+Page Down), and no Drop on item"
xdotool key Escape
sleep 0.5

dbus-send --session --print-reply --dest=org.xfce.FileManager /org/xfce/FileManager \
  org.xfce.FileManager.DisplayPreferencesDialog string:"" string:"" >/dev/null 2>&1 || fail "could not open the preferences over D-Bus"
P=$(find_window '^Thunar Preferences$') || fail "the preferences dialog did not open"
focus "$P"
xdotool key ctrl+Page_Down ctrl+Page_Down ctrl+Page_Down ctrl+Page_Down
sleep 0.5
eval "$(xdotool getwindowgeometry --shell "$P")"
xdotool mousemove --window "$P" $((WIDTH / 2)) $((HEIGHT / 2))
for ((i = 0; i < 2; i++)); do
  xdotool click 5
  sleep 0.05
done
park
shot "$P" shortcuts "Preferences > Shortcuts, scrolled down two wheel steps, lists Move to Other Pane (Insert), Move to Previous Tab (Alt+Page Up, F11) and Move to Next Tab (Alt+Page Down, F12), and no Drop on rows"
xdotool key Escape
