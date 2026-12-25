#!/bin/bash
# Issue #210: lane.sh puts small and docs-only PRs in the fast lane, where the explainer job passes without a page. This
# test runs it, the explainer job's steps and the summary on a small repo with a fake GitHub. It opens no Thunar window,
# so it saves no shot.
set -euo pipefail
. .github/scripts/verify-lib.sh

SCRIPTS=$PWD/.github/scripts
MAKE_VIDEO=$PWD/.claude/skills/explainer/make-video.py
unset BASE HEAD_SHA CHECK NARRATION RUN_ID RUN_URL BUILD_RESULT GITHUB_OUTPUT
export PR=1 GH_REPO=o/r HEAD_REF=1-test DRY_RUN=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com

git init -q -b main "$WORK/repo"
cd "$WORK/repo"
mkdir -p thunar verify .github debian .claude/skills/explainer
cp "$MAKE_VIDEO" .claude/skills/explainer/
for f in window file-monitor transfer-job io-jobs-util job-operation simple-job dnd gio-extensions io-scan-directory file renamer-progress application action-manager clipboard-manager dialogs; do seq 1 60 > "thunar/thunar-$f.c"; done
echo x | tee thunar/thunar-job.h .github/a.yml debian/rules README.md > /dev/null
git add -A
git commit -qm base
git update-ref refs/remotes/origin/main HEAD

start() { git checkout -q -B 1-test origin/main; mkdir -p explainers; }
commit() { git add -A && git commit -q --allow-empty -m "${1:-change}" ${2:+--trailer "$2"}; }

lane_is() {  # what, expected start of lane.sh's line
  local got
  got=$("$SCRIPTS/lane.sh") || fail "$1: lane.sh failed"
  [[ $got == "$2"* ]] || fail "$1: the lane is '$got', expected '$2'"
}

start
"$SCRIPTS/lane.sh" > "$WORK/empty" 2>&1 && fail "a branch with no commit has a lane: $(cat "$WORK/empty")"

seq 1 50 >> thunar/thunar-window.c
seq 1 200 > verify/1.sh
seq 1 200 | tee explainers/notes.txt README.md > /dev/null
commit
lane_is "50 changed lines" "fast: changed lines of code: 50,"
sed -i 1d thunar/thunar-window.c
commit
lane_is "51 changed lines" "full: changed lines of code: 51,"

start
sed -i '1,25s/$/x/' thunar/thunar-window.c
commit
lane_is "25 edited lines" "fast: changed lines of code: 50,"
commit "Ask for an explainer" "Lane: full"
commit "A later commit"
lane_is "the trailer on an earlier commit" "full: a commit has the trailer"

start
seq 1 500 | tee README.md .claude/notes explainers/a.html > /dev/null
commit
lane_is "docs only" "fast: it changes only docs"
commit "Ask for an explainer" "Lane: Full"
lane_is "docs only with the trailer" "full: a commit has the trailer"

start
echo y >> thunar/thunar-window.c
commit "A mistyped trailer" "Lane: full (for a video)"
lane_is "an unknown trailer" "fast: changed lines of code: 1," 2> "$WORK/unknown"
grep -q '^::warning::ignoring the unknown Lane: trailer' "$WORK/unknown" || fail "lane.sh doesn't warn about an unknown trailer"

for f in thunar/thunar-{transfer-job,io-jobs-util,job-operation,simple-job,dnd,gio-extensions,io-scan-directory,file,renamer-progress,application,action-manager,clipboard-manager,dialogs}.c thunar/thunar-job.h .github/a.yml debian/rules; do
  start
  echo y >> "$f"
  commit
  lane_is "one line in $f" "full: it changes $f"
done

start
echo y >> thunar/thunar-file-monitor.c
commit
lane_is "one line in thunar-file-monitor.c" "fast: changed lines of code: 1,"

start
git mv thunar/thunar-dnd.c thunar/thunar-drop.c
commit
lane_is "a rename of thunar-dnd.c" "full: it changes thunar/thunar-dnd.c"

start
printf 'a\0b' > thunar/logo.png
commit
lane_is "a binary file" "full: it changes the binary file thunar/logo.png"

git checkout -q -B upstream origin/main
echo z >> thunar/thunar-window.c
commit release
start
git merge -q --no-ff -m "Merge upstream thunar-9.9.9" upstream
lane_is "an upstream merge" "full: it is an upstream merge"

start
echo y >> thunar/thunar-window.c
commit
git checkout -q -B main origin/main
echo y >> .github/a.yml
commit "main moves"
git update-ref refs/remotes/origin/main HEAD
git checkout -q 1-test
lane_is "a branch behind main" "fast: changed lines of code: 1,"
git merge -q --no-ff -m "Merge main" main
lane_is "a branch with main merged in" "fast: changed lines of code: 1,"

explainer() {  # name, expected exit codes of check, narration and publish
  local check=0 narration=0 publish=0
  export OUT=$WORK/$1 HEAD_SHA
  HEAD_SHA=$(git rev-parse HEAD)
  "$SCRIPTS/explainer-proof.sh" check > "$WORK/$1.log" 2>&1 || check=$?
  "$SCRIPTS/explainer-proof.sh" narration >> "$WORK/$1.log" 2>&1 || narration=$?
  printf '%s\n' '#!/bin/bash' 'echo another-head' > "$WORK/bin/gh"
  CHECK=$( (( check )) && echo failure || echo success) NARRATION=$( (( narration )) && echo failure || echo success) \
    "$SCRIPTS/explainer-proof.sh" publish >> "$WORK/$1.log" 2>&1 || publish=$?
  [[ "$check $narration $publish" == "$2" ]] ||
    { cat "$WORK/$1.log"; fail "$1: check, narration and publish exited $check $narration $publish, expected $2"; }
  STATUS=$(sed -n 's/^<!-- pr-proof:status \(.*\) -->$/\1/p' "$OUT/section.md")
}

mkdir "$WORK/bin"
touch "$WORK/bin/gh"
chmod +x "$WORK/bin/gh"
export PATH=$WORK/bin:$PATH

explainer fast-no-page "0 0 0"
grep -q '^### Fast lane: no explainer$' "$OUT/section.md" || fail "the comment doesn't say that the fast lane needs no explainer"
[[ $(jq -r '"\(.state), \(.text), \(.lane)"' <<< "$STATUS") == 'pass, not needed in the fast lane, fast: changed lines of code: 1, within the limit of 50' ]] ||
  fail "the fast lane's status is $STATUS"

HEAD_REF=other explainer other-branch "0 0 0"
grep -q '^### Explainer: not required$' "$OUT/section.md" || fail "a branch without an issue number gets the fast lane's comment"

explainer fast-no-page "0 0 0"
jq -nc --arg body "<!-- pr-proof:explainer -->
$(cat "$OUT/section.md")" '{id: 4, user: "github-actions[bot]", body: $body, html_url: "x", author_association: "NONE"}' > "$WORK/comments"
cat > "$WORK/bin/gh" <<GH
#!/bin/bash
case "\$2" in
  */pulls/1) echo $HEAD_SHA ;;
  */issues/1/comments) cat "$WORK/comments" ;;
  */runs/7/jobs) echo '{"name": "explainer", "status": "completed", "conclusion": "success"}' ;;
esac
GH
RUN_ID=7 OUT=$WORK/summary python3 "$SCRIPTS/pr-summary.py" > "$WORK/summary.log" 2>&1 || { cat "$WORK/summary.log"; fail "the summary failed"; }
grep -q ' · lane: fast: changed lines of code: 1, within the limit of 50$' "$WORK/summary.log" ||
  { cat "$WORK/summary.log"; fail "the summary doesn't show the lane"; }
grep -q '^  | | Explainer | ✅ not needed in the fast lane |' "$WORK/summary.log" ||
  { cat "$WORK/summary.log"; fail "the summary doesn't pass the fast lane's explainer"; }

echo '<!doctype html><title>x</title>' > explainers/1-test.html
commit
explainer fast-page-without-narration "0 1 1"
git reset -q --hard HEAD^

commit "Ask for an explainer" "Lane: full"
explainer full-no-page "1 1 1"
grep -q '^### Explainer: missing$' "$OUT/section.md" || fail "the comment doesn't say that the full lane's explainer is missing"
[[ $(jq -r .lane <<< "$STATUS") == 'full: a commit has the trailer Lane: full' ]] || fail "the full lane's status is $STATUS"
echo "all checks passed"
