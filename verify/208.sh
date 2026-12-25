#!/bin/bash
# Issue #208: CI splits the tests over several runners and merges their results, and reuses a pass when no code changed.
# This test runs a small suite in four shards and checks that merging them passes only when every test has a result, and
# that only an unchanged key finds an earlier pass. It opens no Thunar window of its own, so it saves no shot.
set -euo pipefail
. .github/scripts/verify-lib.sh

SCRIPTS=$PWD/.github/scripts
SUITE=$WORK/suite
SHARDS=$WORK/shards
unset OWN RESULT CODE_KEY

mkdir -p "$SUITE/verify" "$SHARDS"
for n in 1 2 3 4 5 6 10; do
  echo "echo ran $n" > "$SUITE/verify/$n.sh"
done
cd "$SUITE"

pids=()
for i in 1 2 3 4; do
  OUT=$SHARDS/$i "$SCRIPTS/verify-proof.sh" run --shard "$i/4" > "$WORK/run-$i.log" 2>&1 &
  pids+=($!)
done
for i in 1 2 3 4; do
  wait "${pids[i-1]}" || { cat "$WORK/run-$i.log"; fail "shard $i of the small suite failed"; }
done

merge() {  # name, expected exit code, [RESULT]
  local status=0
  OUT=$WORK/merged-$1 OWN=4 RESULT=${3:-success} "$SCRIPTS/verify-proof.sh" merge "$WORK/$1" > "$WORK/merge-$1.log" 2>&1 || status=$?
  (( status == $2 )) || { cat "$WORK/merge-$1.log"; fail "merging $1 exited $status, expected $2"; }
}

results() { cut -f1,2 "$WORK/merged-$1/results.tsv" | tr '\t\n' '= '; }

merge shards 0
[[ $(results shards) == 'smoke=pass 1=pass 10=pass 2=pass 3=pass 4=pass 5=pass 6=pass ' ]] ||
  fail "the merged results are '$(results shards)', expected every test once, in the serial order"
[[ -e $WORK/merged-shards/complete ]] || fail "the merge of four finished shards is not marked complete"
grep -q 'ran 10' "$WORK/merged-shards/logs/10.log" || fail "the merge lost the log of test 10"
awk -F'\t' '$3 == "smoke" && $5 == "window" && $2 == 1 { found = 1 } END { exit !found }' "$WORK/merged-shards/verify.tsv" ||
  fail "the smoke test's shot is not number 1 in the merged manifest"

cp -r "$SHARDS" "$WORK/missing"
rm -r "$WORK/missing/3"
merge missing 1
[[ $(results missing) == *'10=not run '*'5=not run '* && ! -e $WORK/merged-missing/complete ]] ||
  fail "with shard 3 missing the results are '$(results missing)', expected its tests 10 and 5 as not run"
grep -q '^Runner 3 of 4 sent no results' "$WORK/merged-missing/stopped" || fail "the merge does not say that runner 3 is missing"

cp -r "$SHARDS" "$WORK/stopped"
rm "$WORK/stopped/2/complete"
merge stopped 1
grep -q '^Runner 2 of 4 stopped' "$WORK/merged-stopped/stopped" || fail "the merge does not say that runner 2 stopped early"

mkdir "$WORK/none"
merge none 1

cp -r "$SHARDS" "$WORK/cancelled"
merge cancelled 1 cancelled
[[ ! -e $WORK/merged-cancelled/complete ]] || fail "a cancelled shard job is marked complete"

cp -r "$SHARDS" "$WORK/failed"
sed -i 's/^5\tpass/5\texit 1/' "$WORK/failed/3/results.tsv"
merge failed 1 failure
[[ $(results failed) == *'5=exit 1 '* && -e $WORK/merged-failed/complete ]] ||
  fail "with test 5 failing the results are '$(results failed)', expected 5=exit 1 in a complete run"

got=$(printf '%s\n' explainers/1.html .claude/a.py docs/b.md CLAUDE.md x.narration.json README.md debian/a.md verify/1.sh thunar/a.c .github/b.sh |
  "$SCRIPTS/code-key.sh" files | tr '\n' ' ')
[[ $got == 'README.md debian/a.md verify/1.sh thunar/a.c .github/b.sh ' ]] || fail "the files that count as code are '$got'"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
commit() { git add -A && git commit -qm "$1" && "$SCRIPTS/code-key.sh" key; }
git init -q
first=$(commit first)
mkdir explainers && echo page > explainers/1.html
[[ $(commit explainer) == "$first" ]] || fail "an explainer changes the key"
echo 'echo changed' > verify/1.sh
second=$(commit code)
[[ $second != "$first" ]] || fail "a changed test does not change the key"

mkdir "$WORK/bin"
cat > "$WORK/bin/gh" <<'GH'
#!/bin/bash
printf '1 verify %s\n' "$(printf '<!-- pr-proof:verify -->\n<!-- pr-proof:status %s -->\n### Verify\n' "$STATUS" | base64 -w0)"
GH
chmod +x "$WORK/bin/gh"
reused() { STATUS=$1 PR=1 GH_REPO=o/r PATH=$WORK/bin:$PATH "$SCRIPTS/code-key.sh" reused "$first"; }
[[ $(reused "{\"sha\":\"abc\",\"state\":\"pass\",\"key\":\"$first\"}") == abc ]] || fail "a pass with the same key is not reused"
[[ -z $(reused "{\"sha\":\"abc\",\"state\":\"pass\",\"key\":\"$second\"}") ]] || fail "a pass with another key is reused"
[[ -z $(reused "{\"sha\":\"abc\",\"state\":\"fail\",\"key\":\"$first\"}") ]] || fail "a failure is reused"
[[ -z $(reused '{"sha":"abc","state":"pass"}') ]] || fail "a pass without a key is reused"
echo "all checks passed"
