#!/bin/bash
# Which files build and verify depend on, and whether they already passed: code-key.sh files | key | reused <key>
#   files         keeps the lines of stdin whose path (the last tab-separated field) counts as code: everything but
#                 explainers/, .claude/, *.md and narration files, except that debian/, verify/ and the root README.md
#                 always count
#   key           prints a hash of every such file in HEAD's tree. For a PR, HEAD is its merge with main, so the key
#                 changes when main's code does.
#   reused <key>  prints the head SHA whose tests this PR's head can reuse: the one the verify comment is for, when that
#                 run passed completely, with every shot published, and recorded the same key. Prints nothing otherwise.
# Env: PR, GH_REPO, GH_TOKEN (reused).
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)

files() {
  awk -F'\t' '$NF ~ /^(debian|verify)\// || $NF == "README.md" || $NF !~ /^(explainers|\.claude)\/|\.md$|\.narration\.json$/'
}

key() {
  git ls-tree -r HEAD | files | sha256sum | cut -c1-64
}

reused() {
  local key=${1:?key}
  [[ -n ${PR:-} ]] || return 0
  OUT=$(mktemp -d) "$HERE/pr-comment.sh" get verify \
    | awk '!found && sub(/^<!-- pr-proof:status /, "") { sub(/ -->$/, ""); print; found = 1 }' \
    | jq -r --arg k "$key" 'select(.state == "pass" and .key == $k) | .sha'
}

case ${1:-} in
  files) files ;;
  key) key ;;
  reused) shift; reused "$@" ;;
  *) echo "usage: $0 files | key | reused <key>" >&2; exit 2 ;;
esac
