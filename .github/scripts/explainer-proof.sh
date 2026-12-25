#!/bin/bash
# Requires, renders and posts a PR's explainer: explainer-proof.sh [check|narration|render [page...]|publish] (no argument: all four).
#   check     a PR from a <n>-<slug> branch must add or change explainers/<n>-*.html, unless lane.sh puts it in the
#             fast lane; other branches are exempt
#   narration make-video.py status <n> for the branch's issue (full lane only) and for every explainer page or narration
#             the PR adds or changes, or for every narration when the PR changes make-video.py: fails when a narration
#             is missing, stale, names keys the page no longer has, or has a video mode problem
#   render   each explainers/<issue>-*.html the PR adds or changes (or each page given) -> 1200px full-page dark PNG
#   publish  commits each PNG to the shots branch as pr-$PR/explainer-<issue>.png and writes the explainer comment,
#            with the narration results, through pr-comment.sh, then the summary through pr-summary.py. Run it
#            whether or not the other steps passed: CHECK and NARRATION carry their outcomes, and a missing explainer,
#            a failed narration, render or upload is marked in the comment, and publish then fails.
# Env: PR (number), HEAD_REF (branch, default the current one), HEAD_SHA, BASE (default origin/main), OUT, CHECK and
# NARRATION (the steps' outcomes: success, failure or skipped), RUN_ID, RUN_URL.
# DRY_RUN=1 runs check, narration and render, then prints the comment instead of uploading and posting.
set -euo pipefail

BASE=${BASE:-origin/main}
OUT=${OUT:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/explainer-proof}
CHROME=${CHROME:-google-chrome}
WIDTH=1200
mkdir -p "$OUT"

lane() {  # lane.sh's line; the full lane when it fails
  "$(dirname "$0")/lane.sh" || { echo "::warning::lane.sh failed, so the full lane applies" >&2; echo "full: lane.sh failed"; }
}

check() {
  local branch=${HEAD_REF:-$(git rev-parse --abbrev-ref HEAD)} changed lane
  changed=$(git diff --name-only --diff-filter=ACMR "$BASE...HEAD" -- 'explainers/*.html')
  grep -E '^explainers/[0-9]+-[A-Za-z0-9._-]+\.html$' <<<"$changed" > "$OUT/list" || true
  if [[ ! $branch =~ ^([0-9]+)-[A-Za-z0-9] ]]; then
    echo "$branch is not an <issue>-<slug> branch; no explainer required"
    return
  fi
  local n=${BASH_REMATCH[1]}
  lane=$(lane)
  if ! grep -q "^explainers/${n}-" "$OUT/list" && [[ $lane != fast:* ]]; then
    echo "::error::Branch $branch must add or change explainers/${n}-<slug>.html (see .claude/skills/explainer/SKILL.md); its lane is $lane" >&2
    exit 1
  fi
  echo "lane: $lane"
  echo "explainers in this PR:"
  sed 's/^/  /' "$OUT/list"
}

narration() {
  local branch=${HEAD_REF:-$(git rev-parse --abbrev-ref HEAD)} lane nums n out failed=0
  lane=$(lane)
  nums=$( {
    git diff --name-only --diff-filter=ACMR "$BASE...HEAD" -- 'explainers/*.html' 'explainers/*.narration.json' \
      | sed -nE 's|^explainers/([0-9]+)-.*|\1|p'
    if [[ $lane != fast:* && $branch =~ ^([0-9]+)-[A-Za-z0-9] ]]; then echo "${BASH_REMATCH[1]}"; fi
    if ! git diff --quiet "$BASE...HEAD" -- .claude/skills/explainer/make-video.py; then
      git ls-files 'explainers/*.narration.json' | sed -nE 's|^explainers/([0-9]+)-.*|\1|p'
    fi
  } | sort -nu)
  : > "$OUT/narration.md"
  for n in $nums; do
    if out=$(CHROME="$CHROME" EXPLAINER_CACHE="$OUT/narration-cache" python3 .claude/skills/explainer/make-video.py status "$n" 2>&1); then
      printf -- '- Narration of #%s: current.\n' "$n" >> "$OUT/narration.md"
      echo "narration of #$n: current"
    else
      printf -- '- Narration of #%s: **fails** `make-video.py status %s`. Write or fix it, or fix the page for a video mode problem, then `make-video.py stamp %s` (see `.claude/skills/explainer/SKILL.md`).\n\n  ```text\n%s\n  ```\n' \
        "$n" "$n" "$n" "$(sed 's/^/  /' <<<"$out")" >> "$OUT/narration.md"
      echo "::error::The narration of #$n fails make-video.py status (missing, stale, the page is not unique, or a video mode problem); see .claude/skills/explainer/SKILL.md" >&2
      failed=1
    fi
    sed 's/^/  /' <<<"$out"
  done
  return "$failed"
}

chrome() {
  timeout -k 5 180 "$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 --force-dark-mode \
    $( [[ -n ${CI:-} || $EUID == 0 ]] && echo --no-sandbox ) --user-data-dir="$OUT/profile" --virtual-time-budget=3000 "$@" </dev/null
}

measure() {  # page URL -> "height scrollWidth" at $WIDTH and "scrollWidth" at 390px, each laid out in an iframe of that width (headless windows are at least 500px)
  printf '%s' "<!doctype html><body style='margin:0'><iframe id=w src='$1' style='border:0;width:${WIDTH}px;height:100px'></iframe><iframe id=n src='$1' style='border:0;width:390px;height:100px'></iframe>
<script>onload = () => { const e = w.contentDocument.documentElement; document.title = ['size', e.scrollHeight, e.scrollWidth, n.contentDocument.documentElement.scrollWidth].join(' '); }</script>" \
    > "$OUT/probe.html"
  chrome --allow-file-access-from-files --window-size=1300,900 --dump-dom "file://$OUT/probe.html" 2>"$OUT/chrome.log" \
    | sed -n 's|.*<title>size \([0-9]*\) \([0-9]*\) \([0-9]*\)</title>.*|\1 \2 \3|p' | head -1
}

render() {
  if (( $# )); then printf '%s\n' "$@" > "$OUT/list"; else check >/dev/null; fi
  local page url issue height width narrow failed=0
  while read -r page; do
    issue=$(basename "$page" | cut -d- -f1)
    rm -f "$OUT/explainer-$issue.png"
    url="file://$(realpath "$page")"
    read -r height width narrow < <(measure "$url") || true
    if [[ -z ${height:-} ]]; then
      cat "$OUT/chrome.log" >&2
      echo "::error::Chrome could not measure $page"
      failed=1
      continue
    fi
    if (( ${narrow:-0} > 390 )); then
      echo "::warning file=$page::$page is ${narrow}px wide at a 390px viewport; diagrams and code must scroll inside their own boxes"
    fi
    chrome --window-size="$WIDTH,$height" --screenshot="$OUT/explainer-$issue.png" "$url" 2>>"$OUT/chrome.log" >/dev/null || true
    if [[ ! -s $OUT/explainer-$issue.png ]]; then
      cat "$OUT/chrome.log" >&2
      echo "::error::Chrome made no image of $page"
      failed=1
      continue
    fi
    echo "$page -> $OUT/explainer-$issue.png (${width}x${height})"
  done < "$OUT/list"
  return "$failed"
}

section() {  # the explainer comment, for each image URL in $OUT/urls; $1 is pass or fail
  local sha=${HEAD_SHA:-$(git rev-parse HEAD)} branch=${HEAD_REF:-$(git rev-parse --abbrev-ref HEAD)} page issue url text lane
  lane=$(lane)
  if [[ ${CHECK:-success} == failure ]]; then
    text="missing"
  elif [[ ! -s $OUT/urls ]]; then
    text="not required"
    [[ ! $branch =~ ^[0-9]+-[A-Za-z0-9] || $lane != fast:* ]] || text="not needed in the fast lane"
  elif grep -qv ' https://' "$OUT/urls"; then
    text="failed"
  else
    text=rendered
    if [[ -s $OUT/narration.md && ${NARRATION:-success} != failure ]]; then text+=', narration current'; fi
  fi
  [[ ${NARRATION:-success} != failure ]] || text+="; narration fails"
  python3 "$(dirname "$0")/verify-shots.py" status "$sha" "$1" "$text" "$lane"
  if [[ ${CHECK:-success} == failure ]]; then
    printf '### Explainer: missing\n\nBranch `%s` must add or change `explainers/%s-<slug>.html` and its narration, as of `%s` (see `.claude/skills/explainer/SKILL.md`). The PR is in the full lane: %s.\n\n' \
      "$branch" "${branch%%-*}" "${sha::12}" "${lane#*: }"
  elif [[ $text == "not needed in the fast lane"* ]]; then
    printf '### Fast lane: no explainer\n\nThe PR needs none, as of `%s`: %s.\n\n' "${sha::12}" "${lane#*: }"
  elif [[ ! -s $OUT/urls ]]; then
    printf '### Explainer: not required\n\n`%s` is not an `<issue>-<slug>` branch and the PR changes no explainer, as of `%s`.\n\n' "$branch" "${sha::12}"
  fi
  while read -r page url; do
    issue=$(basename "$page" | cut -d- -f1)
    if [[ $url == - ]]; then
      printf '### Explainer: `%s`\n\nThe upload of its image failed, as of `%s`. See the run.\n\n' "$page" "${sha::12}"
    elif [[ $url == '!' ]]; then
      printf '### Explainer: `%s`\n\nChrome made no image of it, as of `%s`. See the run.\n\n' "$page" "${sha::12}"
    else
      printf '### Explainer: `%s`\n\nDark mode, %spx wide, full page, as of `%s`.\n\n![Explainer for #%s](%s)\n\n' \
        "$page" "$WIDTH" "${sha::12}" "$issue" "$url"
    fi
  done < "$OUT/urls"
  if [[ -s $OUT/narration.md ]]; then
    printf '### Narration\n\n'
    cat "$OUT/narration.md"
  fi
}

publish() {
  [[ -n ${PR:-} || ${DRY_RUN:-0} == 1 ]] || { echo "publish needs PR" >&2; exit 1; }
  : "${GH_REPO:?}"
  : > "$OUT/urls"
  local page issue path sha cause failed=0
  if [[ ${CHECK:-success} == failure ]]; then
    failed=1
  else
    [[ -f $OUT/list ]] || render || true
    while read -r page; do
      issue=$(basename "$page" | cut -d- -f1)
      path="pr-${PR:-0}/explainer-$issue.png"
      if [[ ! -s $OUT/explainer-$issue.png ]]; then
        echo "::error::no image of $page to upload" >&2
        echo "$page !" >> "$OUT/urls"
        failed=1
      elif rm -f "$OUT/shots/reason" && printf '%s\t%s\n' "$OUT/explainer-$issue.png" "$path" > "$OUT/upload-$issue.tsv" \
        && sha=$(OUT="$OUT/shots" "$(dirname "$0")/shots.sh" "$OUT/upload-$issue.tsv" "Explainer image for PR #${PR:-0}" </dev/null | cut -f 2) \
        && [[ -n $sha && $sha != - ]]; then
        echo "$page https://github.com/$GH_REPO/blob/$sha/$path?raw=true" >> "$OUT/urls"
      else
        cause=$(cat "$OUT/shots/reason" 2>/dev/null || true)
        echo "::error::could not upload $path${cause:+ ($cause)}" >&2
        echo "$page -" >> "$OUT/urls"
        failed=1
      fi
    done < "$OUT/list"
  fi
  [[ ${NARRATION:-success} != failure ]] || failed=1
  section "$( (( failed )) && echo fail || echo pass)" > "$OUT/section.md"
  OUT="$OUT/comment" "$(dirname "$0")/pr-comment.sh" put explainer "$OUT/section.md"
  OUT="$OUT/summary" python3 "$(dirname "$0")/pr-summary.py" || echo "::warning::could not update the summary comment" >&2
  return "$failed"
}

case ${1:-all} in
  check) check ;;
  narration) narration ;;
  render) shift; render "$@" ;;
  publish) publish ;;
  all) check; status=0; narration || { status=1; export NARRATION=failure; }; render || status=1; set +e; (set -e; publish); rc=$?; set -e; (( rc == 0 )) || status=1; exit "$status" ;;
  *) echo "usage: $0 [check|narration|render|publish]" >&2; exit 2 ;;
esac
