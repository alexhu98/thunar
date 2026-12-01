#!/bin/bash
# Issue #161: a folder on a mergerfs mount updates when files are created, deleted or renamed directly on a branch.
# Thunar also watches the folder's directory on each branch (from the user.mergerfs.allpaths xattr) and maps the
# events back to the mount path. A delete or rename on one branch keeps a file that another branch still has.
set -euo pipefail
. .github/scripts/verify-lib.sh

B1="$WORK/b1/d"
B2="$WORK/b2/d"
MNT="$WORK/m"
DIR="$MNT/d"
G='Branch changes show in a mergerfs folder (#161)'

mkdir -p "$B1" "$B2" "$MNT"
echo a > "$B1/a-one.txt"
echo 1 > "$B1/both.txt"
echo 2 > "$B2/both.txt"
SUDO=()
((EUID == 0)) || SUDO=(sudo -n)
"${SUDO[@]}" mergerfs -o allow_other,fsname=verify161 "$WORK/b1:$WORK/b2" "$MNT" || fail "could not mount $WORK/b1 and $WORK/b2 with mergerfs"
trap '"${SUDO[@]}" umount -l "$MNT" 2>/dev/null || true' EXIT
[[ -e $DIR/a-one.txt && -e $DIR/both.txt ]] || fail "the mergerfs mount does not list a-one.txt and both.txt"
xfconf-query -c thunar -p /default-view -n -t string -s ThunarDetailsView
xfconf-query -c thunar -p /misc-window-title-style -n -t string -s THUNAR_WINDOW_TITLE_STYLE_FULL_PATH_WITH_THUNAR_SUFFIX

row_is() {  # key name context
  local d='' i title
  focus "$WID"
  [[ -z $1 ]] || xdotool key "$1"
  xdotool key alt+Return
  for ((i = 0; i < 50; i++)); do
    d=$(xdotool search --onlyvisible --name ' - Properties$' 2>/dev/null | head -1) || true
    [[ -n $d ]] && break
    sleep 0.2
  done
  [[ -n $d ]] || fail "$3: Alt+Return opened no Properties dialog"
  title=$(xdotool getwindowname "$d")
  focus "$d"
  xdotool key Escape
  for ((i = 0; i < 25; i++)); do
    xdotool getwindowname "$d" >/dev/null 2>&1 || break
    sleep 0.2
  done
  [[ $title == "$2 - Properties" ]] || fail "$3: the row is not $2 (its Properties dialog is titled '$title')"
}

show_last() {
  focus "$WID"
  xdotool key End
  sleep 0.5
}

open_thunar "$DIR"
xdotool windowsize --sync "$WID" 1000 600
wait_title "$WID" "$DIR"
sleep 1
row_is End both.txt "on open"
show_last
shot "$WID" before-create "The mergerfs folder $DIR lists a-one.txt and both.txt; both.txt is on both branches"

echo new > "$B2/z-new.txt"
sleep 2
row_is End z-new.txt "after z-new.txt was created on branch b2"
show_last
shot "$WID" after-create "Without a reload, z-new.txt created directly on branch b2 shows in $DIR (the script asserts it is the last row)"
pair create "Created z-new.txt directly in branch b2's directory, not through the mount" \
  "A file created on a branch shows in the mergerfs folder" \
  "a-one.txt and both.txt" "z-new.txt listed without a reload" "$G"

shot "$WID" before-delete "$DIR lists z-new.txt, which exists only on branch b2"
rm "$B2/z-new.txt"
sleep 2
row_is End both.txt "after z-new.txt was deleted on branch b2"
show_last
shot "$WID" after-delete "Deleting z-new.txt on branch b2, its only copy, removes it from $DIR (the script asserts both.txt is the last row)"
pair delete "Deleted z-new.txt directly in branch b2's directory" \
  "A file deleted from its only branch leaves the mergerfs folder" \
  "z-new.txt listed" "z-new.txt gone, both.txt last" "$G"

shot "$WID" before-delete-copy "$DIR lists both.txt, which exists on branches b1 and b2"
rm "$B1/both.txt"
sleep 2
[[ -e $DIR/both.txt ]] || fail "both.txt is missing from the mount after deleting only branch b1's copy"
row_is End both.txt "after branch b1's copy of both.txt was deleted"
show_last
shot "$WID" after-delete-copy "Deleting branch b1's copy of both.txt keeps both.txt in $DIR, since branch b2 still has it (the script asserts the last row)"
pair delete-copy "Deleted both.txt in branch b1's directory; branch b2 still has its copy" \
  "Deleting one branch's copy keeps a file another branch still has" \
  "both.txt on b1 and b2" "both.txt still listed, from b2" "$G"

shot "$WID" before-rename "$DIR lists a-one.txt and both.txt before a rename on branch b1"
mv "$B1/a-one.txt" "$B1/zz-renamed.txt"
sleep 2
row_is End zz-renamed.txt "after a-one.txt was renamed to zz-renamed.txt on branch b1"
row_is Home both.txt "after a-one.txt was renamed to zz-renamed.txt on branch b1"
show_last
shot "$WID" after-rename "Renaming a-one.txt to zz-renamed.txt on branch b1 shows in $DIR: a-one.txt is gone and zz-renamed.txt is the last row"
pair rename "Renamed a-one.txt to zz-renamed.txt directly in branch b1's directory" \
  "A rename on a branch shows in the mergerfs folder as a rename" \
  "a-one.txt and both.txt" "both.txt and zz-renamed.txt" "$G"

focus "$WID"
xdotool key End F2
sleep 1
xdotool key ctrl+a
xdotool type --delay 5 "zzz-thunar.txt"
xdotool key Return
for ((i = 0; i < 25; i++)); do
  [[ -e $B1/zzz-thunar.txt ]] && break
  sleep 0.2
done
[[ -e $B1/zzz-thunar.txt && ! -e $B1/zz-renamed.txt ]] || fail "renaming zz-renamed.txt in Thunar did not rename it on branch b1"
sleep 2
row_is '' zzz-thunar.txt "after renaming zz-renamed.txt to zzz-thunar.txt in Thunar"
row_is End zzz-thunar.txt "after renaming zz-renamed.txt to zzz-thunar.txt in Thunar"
row_is Home both.txt "after renaming zz-renamed.txt to zzz-thunar.txt in Thunar"
show_last
shot "$WID" thunar-rename "A rename made in Thunar, reported by both the mount's watch and branch b1's, shows zzz-thunar.txt and keeps it selected (the script asserts the selected, last and first rows)"

shot "$WID" before-branch-gone "$DIR lists both.txt, from branch b2, and zzz-thunar.txt, which only branch b1 has"
mv "$B1" "$WORK/b1/old"
sleep 2
[[ ! -e $DIR/zzz-thunar.txt ]] || fail "zzz-thunar.txt is still in the mount after branch b1's d was moved away"
row_is End both.txt "after branch b1's d was moved away"
row_is Home both.txt "after branch b1's d was moved away"
show_last
shot "$WID" after-branch-gone "Moving branch b1's d away drops zzz-thunar.txt from $DIR and keeps both.txt from b2 (the script asserts both.txt is the first and last row)"
pair branch-gone "Moved branch b1's whole d directory away; branch b2 still has d" \
  "Files only the lost branch had leave the folder; the rest stay" \
  "both.txt and zzz-thunar.txt" "only both.txt, from b2" "$G"

rm -r "$B2"
wait_title "$WID" "$MNT - "
sleep 1
shot "$WID" folder-deleted "Deleting d on branch b2 too, so no branch has it, leaves the folder: the window shows its parent, $MNT"

kill -0 "$THUNAR_PID" 2>/dev/null || fail "Thunar is no longer running"
