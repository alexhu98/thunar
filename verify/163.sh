#!/bin/bash
# Issue #163: the Properties dialog's Name field keeps what the user typed when the file changes on disk, and Enter
# pressed while the dialog's previous rename is still finishing renames once that one is done instead of being dropped.
set -euo pipefail
. .github/scripts/verify-lib.sh

DIR="$WORK/files"
R=5
G='Properties dialog renames keep the typed name (#163)'

mkdir -p "$DIR"
echo q > "$DIR/q00.txt"
xfconf-query -c thunar -p /default-view -n -t string -s ThunarDetailsView

exists() {
  local i
  for ((i = 0; i < 50; i++)); do
    [[ -e $1 ]] && return 0
    sleep 0.1
  done
  fail "$2: $(basename "$1") does not exist; the folder holds: $(ls "$(dirname "$1")" | tr '\n' ' ')"
}

running() {
  kill -0 "$THUNAR_PID" 2>/dev/null || fail "Thunar is no longer running $1"
}

open_thunar "$DIR"
xdotool windowsize --sync "$WID" 1000 600
xdotool windowmove --sync "$WID" 0 0
wait_title "$WID" files
focus "$WID"
xdotool key Home
sleep 0.5
xdotool key alt+Return
D=""
for ((i = 0; i < 50; i++)); do
  D=$(xdotool search --onlyvisible --name '^q00\.txt - Properties$' 2>/dev/null | head -1) || true
  [[ -n $D ]] && break
  sleep 0.2
done
[[ -n $D ]] || fail "Alt+Return on q00.txt did not open its Properties dialog"

focus "$D"
xdotool key ctrl+a
xdotool type --delay 5 q01.txt
shot "$D" before-change "The Properties dialog of q00.txt with q01.txt typed in its Name field and Enter not yet pressed"
echo more >> "$DIR/q00.txt"
sleep 2
shot "$D" after-change "2 s after q00.txt changed on disk, the dialog's Name field still shows the typed q01.txt, not q00.txt"
pair change "Typed q01.txt in the Name field without Enter, then appended a line to q00.txt on disk and waited 2 s" \
  "A change to the file on disk no longer resets a name being typed in the Properties dialog" \
  "q01.txt typed, q00.txt on disk" "file changed, Name still q01.txt" "$G"

focus "$D"
xdotool key Return
exists "$DIR/q01.txt" "Enter after q00.txt changed on disk while q01.txt was typed"
[[ ! -e $DIR/q00.txt ]] || fail "Enter after the on-disk change left q00.txt next to q01.txt"
wait_title "$D" "q01.txt - Properties"
running "after the rename to q01.txt"
shot "$D" before-burst "The Properties dialog renamed its file to q01.txt and is titled q01.txt - Properties"

for ((n = 1; n <= R; n++)); do
  a=$(printf 'q%02d.txt' $((2 * n)))
  b=$(printf 'q%02d.txt' $((2 * n + 1)))
  focus "$D"
  xdotool key ctrl+a
  xdotool type --delay 5 "$a"
  xdotool key Return ctrl+a
  xdotool type --delay 5 "$b"
  xdotool key Return
  exists "$DIR/$b" "round $n: $a then $b entered back to back"
  [[ ! -e $DIR/$a ]] || fail "round $n left $a on disk next to $b"
  running "after round $n, $a then $b"
  wait_title "$D" "$b - Properties"
done

LAST=$(printf 'q%02d.txt' $((2 * R + 1)))
sleep 1
running "1 s after the last rename"
[[ $(ls "$DIR") == "$LAST" ]] || fail "the folder should hold only $LAST; it holds: $(ls "$DIR" | tr '\n' ' ')"
shot "$D" after-burst "After $R rounds of two names entered back to back, the dialog is titled $LAST - Properties and shows $LAST in its Name field"
pair burst "$R times: typed a name and Enter, then at once a second name and Enter, without waiting for the first rename" \
  "Enter pressed while the dialog's previous rename is still finishing renames the file instead of being dropped" \
  "q01.txt" "$LAST on disk and in the title" "$G"
