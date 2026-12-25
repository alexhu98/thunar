#!/bin/bash
# Prints a PR's lane and the reason, as "fast: <reason>" or "full: <reason>" (CLAUDE.md, "Lanes"). The session runs it on
# its commits before each push and CI's explainer job runs it on the PR's head, so both get the same answer.
#   full  a commit has the trailer Lane: full, or the PR is an upstream merge, changes .github/ or debian/, changes a file
#         in FILE_OPS (the list of the code that copies, moves, deletes or renames the user's files), changes a binary
#         file outside verify/ and the docs, or changes more than LIMIT lines of code
#   fast  every other PR
# Lines of code are the added and removed lines outside verify/ and the docs (*.md, .claude/ and explainers/).
# Env: BASE (default origin/main), HEAD_SHA (default HEAD). Fails when nothing is committed on top of BASE.
set -euo pipefail

BASE=${BASE:-origin/main}
HEAD=${HEAD_SHA:-HEAD}
LIMIT=50
FILE_OPS='^thunar/thunar-(transfer-job|io-jobs[^/]*|job[^/]*|simple-job|dnd|gio-extensions|io-scan-directory|file|renamer-progress|application|action-manager|clipboard-manager|dialogs)\.[ch]$'

lane() {
  echo "$1: $2"
  exit 0
}

mb=$(git merge-base "$BASE" "$HEAD")
trailers=$(git log --format='%(trailers:key=Lane,valueonly,separator=%x0A)' "$mb..$HEAD" | tr -d ' ' | tr '[:upper:]' '[:lower:]')
merges=$(git log --first-parent --merges --format=%s "$mb..$HEAD")
rows=$(git diff --no-renames --numstat -z "$mb" "$HEAD" | tr '\n\0' ' \n')
[[ -n $rows ]] || { echo "no committed change on top of $BASE" >&2; exit 1; }

! grep -qx full <<< "$trailers" || lane full "a commit has the trailer Lane: full"
unknown=$(grep -vx '' <<< "$trailers" | sort -u | paste -sd ' ') || unknown=
[[ -z $unknown ]] || echo "::warning::ignoring the unknown Lane: trailer \"$unknown\"; only Lane: full counts" >&2
! grep -qE '^Merge upstream thunar-[0-9]' <<< "$merges" || lane full "it is an upstream merge"

lines=0 code=0 binary=
while IFS=$'\t' read -r added deleted path; do
  [[ ! $path =~ ^(\.github|debian)/ ]] || lane full "it changes $path"
  [[ ! $path =~ $FILE_OPS ]] || lane full "it changes $path, which handles the user's files"
  [[ ! $path =~ ^(explainers|\.claude)/|\.md$ ]] || continue
  code=1
  [[ $path != verify/* ]] || continue
  if [[ $added == - ]]; then binary=$path; else lines=$((lines + added + deleted)); fi
done <<< "$rows"

[[ -z $binary ]] || lane full "it changes the binary file $binary"
(( code )) || lane fast "it changes only docs"
(( lines <= LIMIT )) || lane full "changed lines of code: $lines, over the limit of $LIMIT"
lane fast "changed lines of code: $lines, within the limit of $LIMIT"
