#!/bin/bash
# Issue #196: a folder whose expanded or drop icon can't be loaded keeps its plain folder icon instead of the
# text-file icon; the theme's own icon for the state is still used when it loads.
set -euo pipefail
. .github/scripts/verify-lib.sh

W=1000
H=700
DIR="$WORK/files"
ICONS="${XDG_DATA_HOME:-$HOME/.local/share}/icons"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/gtk-3.0"
G='The folder icon when the icon for its state is missing'

mkdir -p "$DIR/adir" "$DIR/bdir" "$CONF"
echo inner > "$DIR/adir/inner.txt"
echo note > "$DIR/note.txt"

# Without gdk-pixbuf's SVG loader, as on CI's runner, GTK finds no folder-open: Adwaita only has it as an SVG
: > "$WORK/loaders.cache"
export GDK_PIXBUF_MODULE_FILE="$WORK/loaders.cache"

folder_png() {  # file color
  convert -size 48x48 xc:none -fill "$2" -draw 'roundrectangle 4,8 22,20 3,3 roundrectangle 4,13 44,40 3,3' "$1"
}

make_theme() {  # name
  mkdir -p "$ICONS/$1/48x48/places"
  printf '%s\n' '[Icon Theme]' "Name=$1" Inherits=hicolor Directories=48x48/places '' \
    '[48x48/places]' Size=48 Type=Scalable MinSize=16 MaxSize=256 > "$ICONS/$1/index.theme"
  folder_png "$ICONS/$1/48x48/places/folder.png" '#d0409a'
}

make_theme pink
: > "$ICONS/pink/48x48/places/folder-drag-accept.png"
make_theme pink-green
folder_png "$ICONS/pink-green/48x48/places/folder-open.png" '#2ea043'

launch() {  # theme
  if [[ -n ${THUNAR_PID:-} ]]; then
    thunar -q || true
    wait "$THUNAR_PID" 2>/dev/null || true
    unset THUNAR_PID
  fi
  printf '[Settings]\ngtk-icon-theme-name=%s\n' "$1" > "$CONF/settings.ini"
  open_thunar "$DIR"
  xdotool windowsize --sync "$WID" "$W" "$H"
  wait_title "$WID" files
  deselect
}

deselect() {
  focus "$WID"
  xdotool mousemove --window "$WID" 400 $((H - 100)) click 1
  sleep 1
}

expand_adir() {
  focus "$WID"
  xdotool key Home
  sleep 0.3
  xdotool key Right
  sleep 1
  deselect
}

icons() {  # shot pink|green: one "x y" line, the center of each icon of that color, left to right and top to bottom
  local mask='r-g>0.25&&b-g>0.15'
  [[ $2 == pink ]] || mask='g-r>0.25&&g-b>0.15'
  convert "$SHOTS/$1.png" -alpha off -fx "($mask)?1:0" -threshold 50% -define connected-components:verbose=true \
    -define connected-components:area-threshold=40 -connected-components 8 null: \
    | awk '$NF ~ /255/ { split($3, c, ","); printf "%d %d\n", c[1], c[2] }' | sort -n -k1,1 -k2,2
}

count_is() {  # shot pink|green count message
  local n
  n=$(icons "$1" "$2" | wc -l)
  [[ $n == "$3" ]] || fail "$4: $1 shows $n $2 folder icons, expected $3"
}

launch pink
shot "$WID" before-expand "adir and bdir are collapsed and show the icon theme's folder icon, a pink folder, in both panes"
count_is before-expand pink 4 "two collapsed folders in each pane"
expand_adir
shot "$WID" after-expand "adir is expanded in the left pane and still shows the pink folder icon, though no folder-open icon can be loaded"
[[ $(icons after-expand pink | head -n 1) == "$(icons before-expand pink | head -n 1)" ]] \
  || fail "the expanded adir lost its folder icon: pink icons at $(icons after-expand pink | tr '\n' ';')"
count_is after-expand pink 4 "adir expanded, no loadable folder-open"
pair expand "Expanded adir in the left pane, with an icon theme that has no folder-open" \
  "An expanded folder keeps its folder icon when folder-open can't be loaded" \
  "adir collapsed: folder icon" "adir expanded: same folder icon" "$G"

launch pink
shot "$WID" before-drag-over "Nothing is being dragged; adir and bdir show the pink folder icon in both panes"
read -r X Y < <(icons before-drag-over pink | sed -n 2p)
ROW=$((Y - $(icons before-drag-over pink | awk 'NR == 1 { print $2 }')))
xdotool mousemove --window "$WID" $((X + 40)) $((Y + ROW))
sleep 0.3
xdotool mousedown 1
for ((s = 1; s <= 10; s++)); do
  xdotool mousemove --window "$WID" $((X + 40 + s * 4)) $((Y + ROW - ROW * s / 10))
  sleep 0.08
done
while :; do  # Thunar opens a folder that a drag rests on for 1 s; each motion restarts that
  xdotool mousemove_relative -- 1 0 sleep 0.2 mousemove_relative -- -1 0 sleep 0.2
done &
MOVER=$!
shot "$WID" after-drag-over "note.txt is dragged over bdir in the left pane; bdir still shows the pink folder icon, though the theme's folder-drag-accept is a broken file"
kill "$MOVER"
wait "$MOVER" 2>/dev/null || true
xdotool key Escape
sleep 0.3
xdotool mouseup 1
sleep 0.5
wait_title "$WID" files
[[ -e $DIR/note.txt ]] || fail "cancelling the drag moved note.txt"
cmp -s "$SHOTS/before-drag-over.png" "$SHOTS/after-drag-over.png" && fail "dragging note.txt over bdir changed nothing in the window"
count_is after-drag-over pink 4 "note.txt dragged over bdir, no loadable folder-drag-accept"
pair drag-over "Dragged note.txt over bdir in the left pane, with a broken folder-drag-accept icon" \
  "A folder keeps its folder icon during a drag when folder-drag-accept can't be loaded" \
  "no drag: folder icon" "drag over bdir: same folder icon" "$G"

launch pink-green
shot "$WID" before-own-open "The icon theme now has its own folder-open icon, a green folder; the collapsed adir and bdir show the pink folder icon"
count_is before-own-open pink 4 "two collapsed folders in each pane"
expand_adir
shot "$WID" after-own-open "The expanded adir in the left pane shows the theme's green folder-open icon; the collapsed folders stay pink"
count_is after-own-open pink 3 "adir expanded, folder-open in the theme"
count_is after-own-open green 1 "adir expanded, folder-open in the theme"
pair own-open "Expanded adir in the left pane, with an icon theme that has a green folder-open" \
  "An expanded folder still shows the theme's folder-open icon when it can be loaded" \
  "adir collapsed: pink folder icon" "adir expanded: green folder-open icon" "$G"
