#!/bin/bash
# Issue #209: CI's review fixes only confirmed medium and high findings, lists the ones that don't block the merge, and
# narrows from round 3 on. This test plays the reviewer's answers through plan, collect and report on a small repo with a
# fake GitHub, and reads the state they leave. It opens no Thunar window, so it saves no shot.
set -euo pipefail
. .github/scripts/verify-lib.sh

REVIEW=$PWD/.github/scripts/review-proof.sh
export COMMENT=$WORK/comment.md
unset RUN_ID RUN_NUMBER RUN_URL GITHUB_OUTPUT BASE IN OUT REVIEW_RESULT SUGGESTIONS_POSTED SUGGESTIONS_FAILED
export PR=1 GH_REPO=o/r HEAD_REF=test DRY_RUN=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com

mkdir "$WORK/bin"
cat > "$WORK/bin/gh" <<'GH'
#!/bin/bash
case "$*" in
  *'<!-- pr-proof -->'*) ;;
  *issues/1/comments*) [[ ! -s $COMMENT ]] || echo "1 review $(base64 -w0 "$COMMENT")" ;;
esac
GH
printf '#!/bin/bash\n' > "$WORK/bin/sleep"
chmod +x "$WORK/bin/gh" "$WORK/bin/sleep"
export PATH=$WORK/bin:$PATH

git init -q --bare "$WORK/origin.git"
git init -q -b main "$WORK/repo"
cd "$WORK/repo"
git remote add origin "$WORK/origin.git"
mkdir explainers
seq 1 20 > a.c
git add -A
git commit -qm base
git push -q origin main
git fetch -q origin
git checkout -q -b test

commit() {  # file, line, [trailer]
  echo "$2" >> "$1"
  git add -A
  git commit -qm "Change $1" ${3:+--trailer "$3"}
  git push -q origin HEAD:refs/heads/test
}

finding() {  # line, severity, verdict, [more JSON]
  jq -nc --argjson line "$1" --arg s "$2" --arg v "$3" --argjson more "${4:-{\}}" \
    '{file: "a.c", line: $line, severity: $s, verdict: $v, summary: "\($s) \($v) at \($line)", failure_scenario: "x", fixed: false, checked: true} + $more'
}

plan() {  # name
  DIR=$WORK/$1
  HEAD_SHA=$(git rev-parse HEAD)
  export HEAD_SHA
  OUT=$DIR "$REVIEW" plan > "$DIR.plan.log" 2>&1 || { cat "$DIR.plan.log"; fail "$1: plan failed"; }
}

review() {  # name, expected exit code of report, findings (JSON lines), previous (JSON lines), [text the reviewer adds to a.c]
  local status=0 agents
  plan "$1"
  if [[ $(jq .skip "$DIR/plan.json") == false ]]; then
    [[ -z ${5:-} ]] || echo "$5" >> a.c
    agents=$(( $(jq -s length <<< "$3") + $(jq length "$DIR/open.json") ))
    jq -n --argjson n "$agents" '[range($n) | "a\(.)" as $id
      | {type: "assistant", message: {content: [{type: "tool_use", name: "Agent", id: $id}]}},
        {type: "user", message: {content: [{type: "tool_result", tool_use_id: $id, content: "done"}]}}]
      + [{type: "assistant", message: {content: [{type: "tool_use", name: "StructuredOutput", id: "s"}]}}, {type: "result"}]' > "$DIR.log.json"
    OUT=$DIR EXEC_LOG=$DIR.log.json FINDINGS=$(jq -n --slurpfile f <(echo "$3") --slurpfile p <(echo "$4") '{findings: $f, previous: $p}') \
      "$REVIEW" collect > "$DIR.collect.log" 2>&1 || { cat "$DIR.collect.log"; fail "$1: collect failed"; }
    git checkout -q -- .
  fi
  IN=$DIR OUT=$DIR/report "$REVIEW" report > "$DIR.report.log" 2>&1 || status=$?
  (( status == $2 )) || { cat "$DIR.report.log"; fail "$1: report exited $status, expected $2"; }
  cp "$DIR/report/section.md" "$COMMENT"
  STATE=$(sed -n 's/^<!-- review:state \(.*\) -->$/\1/p' "$COMMENT")
}

is() {  # what, got, expected
  [[ $2 == "$3" ]] || fail "$1 is '$2', expected '$3'"
}

statuses() { jq -r '[.findings[] | "\(.id)=\(.status)"] | join(" ")' <<< "$STATE"; }
rounds() { jq .rounds <<< "$STATE"; }
planned() { jq -c '[.round, .full, .only_high, .skip]' "$DIR/plan.json"; }
ids() { jq -r 'map(.id) | join(" ")' "$DIR/$1.json"; }

commit a.c one
review first 0 "$(finding 21 low CONFIRMED '{"suggestion": "uno", "reason": "write uno"}')
$(finding 21 medium PLAUSIBLE '{"suggestion": "eins"}')
$(finding 21 high PLAUSIBLE)
$(finding 21 medium CONFIRMED '{"fixed": true}')
$(finding 21 low CONFIRMED '{"reason": "drop it"}')" "" fixed
is "round 1's plan" "$(planned)" '[1,true,false,false]'
is "round 1's findings" "$(statuses)" 'R1=listed R2=listed R3=not fixed R4=fixed R5=listed'
is "the listed findings' reasons" "$(jq -r '[.findings[] | select(.status == "listed") | .detail] | join("|")' <<< "$STATE")" \
  'write uno|suggested change on the PR|drop it'
is "the suggested changes" "$(jq -r '[.comments[].id] | join(" ")' "$DIR/report/suggestions.json")" 'R1 R2'
grep -q '^would push' "$DIR.report.log" || fail "the fix of a confirmed medium finding in round 1 isn't pushed"
grep -q 'This is' "$DIR/prompt.md" && fail "round 1's prompt has a later round's limits"
git push -q origin HEAD:refs/heads/test

review own-fix 0 "" ""
is "the plan for CI's own fix commit" "$(planned)" '[2,true,false,true]'
is "the round count after a skipped review" "$(rounds)" 1

commit a.c two
review second 1 "$(finding 23 medium CONFIRMED)" '{"id": "R3", "resolved": false, "checked": true, "note": "still there"}'
is "round 2's plan" "$(planned)" '[2,false,false,false]'
is "the open findings round 2 checks" "$(ids open)" 'R3'
is "the settled findings round 2 leaves out" "$(ids settled)" 'R1 R2 R5'
grep -q 'crash, lose data' "$DIR/prompt.md" || fail "round 2's prompt doesn't limit the medium findings it fixes"
is "round 2's findings" "$(statuses)" 'R1=listed R2=listed R3=not fixed R4=fixed R5=listed R6=not fixed'
is "the round R6 was found in" "$(jq '.findings[] | select(.id == "R6") | .round' <<< "$STATE")" 2

commit explainers/1.html page 'Review-accept: R3, R6'
review accepted 0 "" ""
is "the findings after the trailer" "$(statuses)" 'R1=listed R2=listed R3=accepted R4=fixed R5=listed R6=accepted'
is "the round count after an explainer push" "$(rounds)" 2

git checkout -q main
sed -i '1i zero' a.c
git commit -qam "Add a line at the top of a.c"
git push -q origin main
git fetch -q origin
git checkout -q test
git merge -q --no-ff -m "Merge main" main
plan updated
is "the plan after a merge of main alone" "$(planned)" '[2,true,false,false]'
echo four >> a.c
git commit -qam "Change a.c"
plan updated-and-changed
is "the plan after a merge of main and a change" "$(planned)" '[3,true,true,false]'
git reset -q --hard HEAD^^

commit a.c three
review third 1 "$(finding 24 medium CONFIRMED)
$(finding 24 high CONFIRMED)
$(finding 24 low CONFIRMED)" ""
is "round 3's plan" "$(planned)" '[3,false,true,false]'
grep -q 'reports only `high` findings' "$DIR/prompt.md" || fail "round 3's prompt doesn't ask for high findings only"
grep -q 'counting a `medium` one that can crash' "$DIR/prompt.md" || fail "round 3's prompt drops a medium finding that can crash"
is "round 3's new findings" "$(jq -r '[.findings[] | select(.round == 3) | "\(.id) \(.severity) \(.status)"] | join(", ")' <<< "$STATE")" 'R7 high not fixed'

git commit -q --allow-empty -m "Re-review" --trailer 'Review: auto-fix'
plan forced
is "the plan of a forced review" "$(planned)" '[3,true,false,false]'
grep -q 'This is' "$DIR/prompt.md" && fail "a forced review's prompt has a later round's limits"
git reset -q --hard HEAD^

git checkout -q -b upstream main
git commit -q --allow-empty -m release
git checkout -q test
git merge -q --no-ff -m 'Merge upstream thunar-9.9.9' upstream
plan release
is "the plan of an upstream release merge" "$(jq -c '[.mode, .round, .only_high]' "$DIR/plan.json")" '["suggest",3,false]'
git reset -q --hard HEAD^

old='{"id": "R1", "sha": $sha, "file": "a.c", "line": 21, "severity": "low", "verdict": "PLAUSIBLE", "summary": "x", "status": "unconfirmed"}'
printf '<!-- review:state %s -->\n' "$(jq -nc --arg sha "$(git rev-parse HEAD)" "$old"' as $f
  | {sha: $sha, next: 3, mode: "auto-fix", level: "high", model: "m", reason: "r", findings: [$f, $f + {id: "R2", severity: "high"}]}')" > "$COMMENT"
review old-state 0 "" ""
is "the findings of a state from before #209" "$(statuses)" 'R1=listed R2=not fixed'

rm "$COMMENT"
git push -q -f origin HEAD:refs/heads/test
review only-low 0 "$(finding 21 low CONFIRMED '{"fixed": true, "suggestion": "uno"}')" "" fixed
[[ ! -s $DIR/fix.patch ]] || fail "a review with only a low finding leaves a fix to push"
is "the only low finding" "$(statuses)" 'R1=listed'
echo "all checks passed"
