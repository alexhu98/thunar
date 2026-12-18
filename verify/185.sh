#!/bin/bash
# Issue #185: Ctrl+Shift+C copies the full paths and Ctrl+Alt+C the names of the selected files as plain text,
# one per line in the view's sort order, with no trailing newline.
set -euo pipefail
. .github/scripts/verify-lib.sh

W=1000
H=700
LX=$((W / 4))
DIR="$WORK/files"
G='Copy Full Path and Copy Name (#185)'

mkdir -p "$DIR"
DIR=$(realpath "$DIR")
for f in banana.txt apple.txt "my file.txt" cherry.txt; do
  echo "$f" > "$DIR/$f"
done
ASC=(apple.txt banana.txt cherry.txt "my file.txt")
DESC=("my file.txt" cherry.txt banana.txt apple.txt)

xfconf-query -c thunar -p /misc-always-enable-split-view -n -t bool -s true
xfconf-query -c thunar -p /misc-open-new-windows-in-split-view -n -t bool -s true
xfconf-query -c thunar -p /last-view -n -t string -s ThunarDetailsView
xfconf-query -c thunar -p /last-sort-column -n -t string -s THUNAR_COLUMN_NAME
xfconf-query -c thunar -p /last-sort-order -n -t string -s GTK_SORT_ASCENDING
xfconf-query -c thunar -p /misc-single-click -n -t bool -s false
xfconf-query -c thunar -p /last-side-pane -n -t string -s THUNAR_SIDEPANE_TYPE_HIDDEN_SHORTCUTS
xfconf-query -c thunar -p /last-location-bar -n -t string -s ThunarLocationButtons
mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/Thunar"
printf '(gtk_accel_path "<Actions>/ThunarStandardView/sort-descending" "<Primary><Alt>j")\n(gtk_accel_path "<Actions>/ThunarStandardView/sort-ascending" "<Primary><Alt>k")\n' \
  > "${XDG_CONFIG_HOME:-$HOME/.config}/Thunar/accels.scm"

click_view() {
  focus "$WID"
  xdotool mousemove --window "$WID" "$LX" $((H - 100)) click 1
  sleep 0.5
}

clip() {
  local text
  text=$(xclip -o -selection clipboard 2>/dev/null; echo .)
  printf '%s' "${text%.}"
}

clip_is() {  # keys, what it copies, the expected lines
  local keys=$1 what=$2 want got i
  shift 2
  want=$(printf '%s\n' "$@")
  printf 'stale' | xclip -i -selection clipboard
  focus "$WID"
  xdotool key "$keys"
  for ((i = 0; i < 25; i++)); do
    got=$(clip)
    [[ $got != stale ]] && break
    sleep 0.2
  done
  [[ $got == "$want" ]] || fail "after $keys ($what) the clipboard held '$(printf '%q' "$got")', expected '$(printf '%q' "$want")' with no trailing newline"
}

show_clip() {  # shot name, what it proves
  local xm i pid
  clip | xmessage -title "clipboard-$1" -geometry +40+40 -file - &
  pid=$!
  for ((i = 0; i < 50; i++)); do
    xm=$(xdotool search --onlyvisible --name "clipboard-$1" 2>/dev/null | head -n 1) && [[ -n $xm ]] && break
    sleep 0.2
  done
  [[ -n ${xm:-} ]] || fail "the xmessage window showing the clipboard did not open"
  shot "$xm" "$1" "$2"
  kill "$pid" 2>/dev/null || true
  sleep 0.3
}

open_thunar "$DIR"
xdotool windowsize --sync "$WID" "$W" "$H"
wait_title "$WID" files
click_view
xdotool key Home
sleep 0.5

clip_is ctrl+shift+c "Copy Full Path, one file" "$DIR/apple.txt"
show_clip clip-one-path "A window showing the clipboard after Ctrl+Shift+C with apple.txt selected: one line, the full path $DIR/apple.txt"
clip_is ctrl+alt+c "Copy Name, one file" apple.txt

focus "$WID"
xdotool key ctrl+a
sleep 0.5
shot "$WID" before-resort "Split view, detailed list sorted by Name ascending: the left pane lists apple.txt, banana.txt, cherry.txt and my file.txt, all four selected"
paths=()
for f in "${ASC[@]}"; do paths+=("$DIR/$f"); done
clip_is ctrl+shift+c "Copy Full Path, four files, ascending" "${paths[@]}"
show_clip clip-paths-asc "A window showing the clipboard after Ctrl+Shift+C with all four files selected: their full paths on four lines, apple.txt, banana.txt, cherry.txt, my file.txt"
clip_is ctrl+alt+c "Copy Name, four files, ascending" "${ASC[@]}"
show_clip clip-names-asc "A window showing the clipboard after Ctrl+Alt+C with all four files selected: only their names on four lines, apple.txt, banana.txt, cherry.txt, my file.txt"

focus "$WID"
xdotool key ctrl+alt+j
sleep 1.5
shot "$WID" after-resort "The same left pane now sorted by Name descending: my file.txt, cherry.txt, banana.txt, apple.txt, all four still selected"
pair resort "Selected all four files, copied, then switched the sort to Name descending and copied again" "Re-sorting keeps the selection, and the copied lines follow the new order" "Name ascending, four files selected" "Name descending, same four still selected" "$G"
paths=()
for f in "${DESC[@]}"; do paths+=("$DIR/$f"); done
clip_is ctrl+shift+c "Copy Full Path, four files, descending" "${paths[@]}"
show_clip clip-paths-desc "A window showing the clipboard after re-sorting by Name descending and pressing Ctrl+Shift+C: the four full paths in the new order, my file.txt first, apple.txt last"
clip_is ctrl+alt+c "Copy Name, four files, descending" "${DESC[@]}"

focus "$WID"
xdotool key ctrl+alt+k
sleep 1.5
click_view
xdotool key Home
sleep 0.5
mkdir -p "$WORK/paste"
clip_is ctrl+shift+c "Copy Full Path before Ctrl+V" "$DIR/apple.txt"
focus "$WID"
xdotool key ctrl+l
sleep 0.3
xdotool key Home shift+End
xdotool type --delay 5 "$WORK/paste"
xdotool key Return
wait_title "$WID" paste
xdotool key Escape
sleep 0.5
click_view
xdotool key ctrl+v
sleep 1.5
[[ -z $(ls -A "$WORK/paste") ]] || fail "Ctrl+V after Copy Full Path pasted files into $WORK/paste: $(ls -A "$WORK/paste")"
xdotool key Escape
sleep 0.5
xdotool key Escape
sleep 0.5

LAUNCH="$WORK/launch"
mkdir -p "$LAUNCH"
LAUNCH=$(realpath "$LAUNCH")
printf '[Desktop Entry]\nType=Application\nName=My Launcher\nExec=true\n' > "$LAUNCH/app.desktop"
chmod +x "$LAUNCH/app.desktop"
gio set "$LAUNCH/app.desktop" metadata::xfce-exe-checksum "$(sha256sum "$LAUNCH/app.desktop" | cut -d' ' -f1)" \
  || fail "could not mark app.desktop as a trusted launcher"
focus "$WID"
xdotool key ctrl+l
sleep 0.3
xdotool key Home shift+End
xdotool type --delay 5 "$LAUNCH"
xdotool key Return
wait_title "$WID" launch
xdotool key Escape
sleep 0.5
click_view
xdotool key Home
sleep 0.5
shot "$WID" launcher "The left pane lists the trusted launcher app.desktop under its Name, My Launcher, and it is selected"
clip_is ctrl+alt+c "Copy Name, trusted launcher" app.desktop
show_clip clip-launcher-name "A window showing the clipboard after Ctrl+Alt+C on the launcher shown as My Launcher: one line, its file name app.desktop"
clip_is ctrl+shift+c "Copy Full Path, trusted launcher" "$LAUNCH/app.desktop"

kill -0 "$THUNAR_PID" 2>/dev/null || fail "Thunar exited"
