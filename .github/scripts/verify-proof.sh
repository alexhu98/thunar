#!/bin/bash
# Installs the built .debs and proves them under Xvfb: verify-proof.sh install | run | merge | publish
#   install  installs thunar, thunar-data and libthunarx-3-0 from dist/ and the test tools: from the debs cached in
#            $DEBS when they install cleanly and provide every tool, otherwise with apt from ppa:zorinos/stable,
#            which repairs what dpkg left, may downgrade the built debs, and skips them when the same version is
#            installed, so dpkg -i then installs them over whatever is there. $DEBS then keeps exactly the
#            installed versions of everything apt and dpkg added. Prints cached=true|false (for $GITHUB_OUTPUT).
#   run [<issue>...] | run --shard <i>/<n>
#            runs the smoke test (Thunar is still running 10 s after launch) and each verify/<issue>.sh, or only the
#            smoke test and the ones named, $JOBS at a time, each with its own Xvfb, xfwm4 and D-Bus session, a fresh
#            HOME and XDG folders, the owner's Thunar settings (verify-thunar.xml), and a $TIMEOUT s limit. A test that
#            could end after $BUDGET s of the run's wall-clock time is reported as not run, and one that passes with a
#            before/after pair that has no pair call fails. results.tsv keeps the serial order. Writes the shots, the
#            logs, $OUT/results.tsv and, last, $OUT/complete, and fails if any test failed.
#            With --shard, runs only every <n>th test of the serial order, from the <i>th on, writes $OUT/shard
#            ("<i>/<n>") and leaves the numbering to merge. Without it, numbers every shot and makes each pair's 1920px
#            image (verify-shots.py build), in $OUT/pairs/, $OUT/numbered.json and the manifest $OUT/verify.tsv.
#   merge <folder>
#            puts the results, logs and shots of every --shard run, each in its own folder in <folder>, together in $OUT
#            in the serial order, then numbers the shots of the smoke test, of the tests in $OWN (space-separated issues)
#            and of every test that failed, and makes the pair images. A test in verify/ that no shard has a result for
#            is reported as not run. Fails if any test failed or wasn't run, or if a shard is missing or stopped early,
#            or if $RESULT (the shard jobs' result) isn't success; $OUT/stopped then says what is missing, a line each,
#            and $OUT/complete isn't written.
#   publish  commits the numbered shots, the pair images and the manifest to the shots branch under pr-$PR/
#            (verify-<test>-<shot>.png, pair-<test>-<what>.png, verify.tsv) in one commit through shots.sh, writes
#            the verify comment through pr-comment.sh and then the summary through pr-summary.py. Run it whether or
#            not run passed. Does nothing when HEAD_SHA is no longer the PR's head. A complete pass records $CODE_KEY
#            (code-key.sh) in the comment, for later pushes to reuse. When the first commit lands but verify.tsv or a shot is lost, verify.tsv is uploaded again
#            in a second commit; a lost file is marked in the comment, and publish fails if any file stays lost.
# Env: PR, HEAD_SHA, HEAD_REF, GH_REPO, RUN_ID, RUN_URL, OUT, DEBS, OWN, RESULT, CODE_KEY, TIMEOUT (default 120),
# BUDGET (default 1500), JOBS (default 4).
# DRY_RUN=1 makes publish print the comment instead of uploading and posting it.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/verify-proof}
DEBS=${DEBS:-$HOME/verify-debs}
TIMEOUT=${TIMEOUT:-120}
BUDGET=${BUDGET:-1500}
JOBS=${JOBS:-4}
names=()
declare -A running=()
TOOLS=(xvfb xfwm4 xdotool xclip imagemagick x11-utils dbus gvfs gvfs-daemons zorin-desktop-themes mergerfs)
mkdir -p "$OUT"

install() {
  local debs=(dist/thunar_*.deb dist/thunar-data_*.deb dist/libthunarx-3-0_*.deb) deb
  for deb in "${debs[@]}"; do
    [[ -f $deb ]] || { echo "::error::no $deb; the build job's debs artifact goes in dist/" >&2; exit 1; }
  done
  sudo rm -f /var/lib/man-db/auto-update
  local repair=0
  if compgen -G "$DEBS/*.deb" >/dev/null; then
    if sudo dpkg -i "$DEBS"/*.deb "${debs[@]}" >"$OUT/dpkg.log" 2>&1 && dpkg -s "${TOOLS[@]}" >/dev/null 2>&1; then
      echo "installed from $(compgen -G "$DEBS/*.deb" | wc -l) cached debs" >&2
      echo cached=true
      return
    fi
    echo "::warning::the cached debs did not install cleanly; installing with apt" >&2
    tail -n 5 "$OUT/dpkg.log" >&2
    repair=1
  fi
  sudo add-apt-repository -y ppa:zorinos/stable >&2
  mkdir -p "$DEBS"
  local apt=(sudo apt-get -y --no-install-recommends -o Dir::Cache::Archives="$DEBS" -o APT::Sandbox::User=root)
  (( repair == 0 )) || "${apt[@]}" -f install >&2
  "${apt[@]}" install --allow-downgrades "${debs[@]/#/./}" "${TOOLS[@]}" >&2
  sudo dpkg -i "${debs[@]}" >&2
  sudo rm -rf "$DEBS/partial" "$DEBS/lock"
  sudo chown -R "$(id -u):$(id -g)" "$DEBS"
  local pkg ver
  for deb in "$DEBS"/*.deb; do
    [[ -f $deb ]] || continue
    read -r pkg ver < <(dpkg-deb --show --showformat='${Package} ${Version}\n' "$deb")
    [[ $(dpkg-query -W -f='${db:Status-Abbrev}${Version}' "$pkg" 2>/dev/null) == "ii $ver" ]] || rm -f "$deb"
  done
  echo "cached $(compgen -G "$DEBS/*.deb" | wc -l) debs in $DEBS" >&2
  echo cached=false
}

theme() {
  if [[ -d /usr/share/themes/ZorinBlue-Dark/gtk-3.0 ]]; then echo ZorinBlue-Dark; else echo Adwaita:dark; fi
}

smoke() {
  . "$HERE/verify-lib.sh"
  mkdir -p "$WORK/Documents" "$WORK/Pictures"
  echo hello > "$WORK/notes.txt"
  open_thunar "$WORK"
  wait_title "$WID" "$(basename "$WORK")"
  sleep 10
  kill -0 "$THUNAR_PID" 2>/dev/null || fail "Thunar exited within 10 s of launch"
  shot "$WID" window "Thunar is still running 10 s after launch, with its window open on a folder of 2 folders and a file"
}

session() {
  local i
  Xvfb -displayfd 3 -screen 0 1280x800x24 -nolisten tcp -noreset 3>"$XDG_RUNTIME_DIR/display" >"$XVFB_LOG" 2>&1 &
  for ((i = 0; i < 100; i++)); do
    [[ -s $XDG_RUNTIME_DIR/display ]] && break
    sleep 0.1
  done
  [[ -s $XDG_RUNTIME_DIR/display ]] || { cat "$XVFB_LOG" >&2; echo "FAIL: Xvfb did not start" >&2; return 1; }
  DISPLAY=:$(cat "$XDG_RUNTIME_DIR/display")
  export DISPLAY
  dbus-update-activation-environment DISPLAY || echo "warning: services that D-Bus starts won't get DISPLAY" >&2
  xfwm4 --compositor=off --sm-client-disable &
  for ((i = 0; i < 50; i++)); do
    xprop -root _NET_SUPPORTING_WM_CHECK 2>/dev/null | grep -q 'window id' && break
    sleep 0.1
  done
  "$@"
}

test_one() {  # name, command...
  local name=$1 dir="$OUT/run/$1" start pid status
  shift
  rm -rf "$dir" "$OUT/shots/$name"
  mkdir -p "$dir/home" "$dir/work" "$dir/runtime" "$OUT/shots/$name" "$dir/home/.config/xfce4/xfconf/xfce-perchannel-xml"
  cp "$HERE/verify-thunar.xml" "$dir/home/.config/xfce4/xfconf/xfce-perchannel-xml/thunar.xml"
  chmod 700 "$dir/runtime"
  start=$SECONDS
  HOME=$dir/home XDG_CONFIG_HOME=$dir/home/.config XDG_CACHE_HOME=$dir/home/.cache XDG_DATA_HOME=$dir/home/.local/share \
    XDG_STATE_HOME=$dir/home/.local/state XDG_RUNTIME_DIR=$dir/runtime \
    WORK=$dir/work SHOTS=$OUT/shots/$name XVFB_LOG=$OUT/logs/$name.xvfb.log GTK_THEME=$(theme) NO_AT_BRIDGE=1 \
    timeout -k 5 "$TIMEOUT" dbus-run-session -- "$HERE/verify-proof.sh" session "$@" >"$OUT/logs/$name.log" 2>&1 </dev/null &
  pid=$!
  echo "$pid" > "$dir.pid"
  wait "$pid" && status=0 || status=$?
  if (( status == 0 )) && ! python3 "$HERE/verify-shots.py" check "$OUT/shots/$name" >>"$OUT/logs/$name.log" 2>&1; then
    status="pairs incomplete"
  elif (( status == 0 )); then
    status=pass
  elif (( status == 124 || status == 137 )); then
    status="timeout ${TIMEOUT}s"
  else
    status="exit $status"
  fi
  kill -- -"$pid" 2>/dev/null || true
  rm -f "$dir.pid"
  printf '%s\t%s\t%s\n' "$name" "$status" $((SECONDS - start)) > "$OUT/run/$name.row"
  echo "$name: $status in $((SECONDS - start)) s"
  [[ $status == pass ]] || sed 's/^/  | /' "$OUT/logs/$name.log" | tail -n 30
}

not_run() {  # name, status, reason
  echo "FAIL: $3" > "$OUT/logs/$1.log"
  printf '%s\t%s\t0\n' "$1" "$2" > "$OUT/run/$1.row"
  echo "$1: $2"
}

collect() {  # [status for tests with no result]
  local n
  for n in "${names[@]}"; do
    if [[ -f $OUT/run/$n.row ]]; then
      cat "$OUT/run/$n.row"
    elif (( $# )); then
      printf '%s\t%s\t0\n' "$n" "$1"
    fi
  done > "$OUT/results.tsv.new"
  mv "$OUT/results.tsv.new" "$OUT/results.tsv"
}

reap() {
  local done=''
  wait -n -p done "${!running[@]}" || true
  if [[ -z ${done:-} ]]; then
    running=()
    return 0
  fi
  cat "$OUT/run/${running[$done]}.console"
  unset "running[$done]"
  collect
}

all_tests() {  # every test in the serial order: the smoke test, then verify/*.sh, a misnamed one with its .sh
  local script name
  echo smoke
  for script in verify/*.sh; do
    [[ -f $script ]] || continue
    name=$(basename "$script" .sh)
    [[ $name =~ ^[0-9]+$ ]] && echo "$name" || echo "$name.sh"
  done
}

clear_out() {
  rm -rf "$OUT/logs" "$OUT/run" "$OUT/shots" "$OUT/pairs" "$OUT/complete" "$OUT/verify.tsv" "$OUT/numbered.json" \
    "$OUT/own" "$OUT/shard" "$OUT/stopped" "$OUT/theme"
  mkdir -p "$OUT/logs" "$OUT/run" "$OUT/shots"
  : > "$OUT/results.tsv"
}

finish() {
  local failed
  failed=$(awk -F'\t' '$2 != "pass"' "$OUT/results.tsv" | wc -l)
  echo "$(( $(wc -l < "$OUT/results.tsv") - failed )) of $(wc -l < "$OUT/results.tsv") passed"
  (( failed == 0 ))
}

run() {
  [[ $JOBS =~ ^[1-9][0-9]*$ ]] || { echo "JOBS must be a positive number, not '$JOBS'" >&2; exit 2; }
  local nth=1 of=1 shard=
  if [[ ${1:-} == --shard ]]; then
    [[ ${2:-} =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ ]] && (( BASH_REMATCH[1] <= BASH_REMATCH[2] )) ||
      { echo "--shard needs <i>/<n>, not '${2:-}'" >&2; exit 2; }
    shard=$2 nth=${BASH_REMATCH[1]} of=${BASH_REMATCH[2]}
    shift 2
  fi
  clear_out
  theme > "$OUT/theme"
  [[ -z $shard ]] || echo "$shard" > "$OUT/shard"
  local i name begin=$SECONDS tests=() cmd listed want=" $* "
  names=()
  running=()
  trap 'kill $(jobs -p) 2>/dev/null || true; for f in "$OUT"/run/*.pid; do [[ -f $f ]] && kill -- -"$(<"$f")" 2>/dev/null || true; done; [[ -e $OUT/complete ]] || collect "cut short"' EXIT
  trap 'exit 143' TERM
  trap 'exit 130' INT
  mapfile -t listed < <(all_tests)
  for i in "${!listed[@]}"; do
    (( i % of == nth - 1 )) || continue
    name=${listed[i]}
    if [[ $name == *.sh ]]; then
      names+=("$name")
      not_run "$name" misnamed "verify/$name is not named verify/<issue>.sh, so it was not run"
    elif (( $# == 0 )) || [[ $name == smoke || $want == *" $name "* ]]; then
      names+=("$name")
      tests+=("$name")
    fi
  done
  echo "running ${#tests[@]} of ${#listed[@]} tests${shard:+ (shard $shard)}: ${tests[*]}"
  for name in "${tests[@]}"; do
    while (( ${#running[@]} >= JOBS )); do reap; done
    if [[ $name == smoke ]]; then
      cmd=(smoke)
    elif (( SECONDS - begin + TIMEOUT > BUDGET )); then
      not_run "$name" "not run (time budget)" "verify/$name.sh could end after the run's ${BUDGET} s budget, so it was not run"
      collect
      continue
    else
      cmd=(bash "verify/$name.sh")
    fi
    test_one "$name" "${cmd[@]}" > "$OUT/run/$name.console" 2>&1 &
    running[$!]=$name
  done
  while (( ${#running[@]} > 0 )); do reap; done
  collect error
  echo "all tests ended in $((SECONDS - begin)) s, $JOBS at a time"
  [[ -n $shard ]] || python3 "$HERE/verify-shots.py" build "$OUT" || echo "::warning::some pair images could not be made" >&2
  : > "$OUT/complete"
  finish || exit 1
}

merge() {  # folder holding one folder per shard
  local in=${1:?folder with the shards} file dir i of=0 name row
  declare -A shards=()
  clear_out
  : > "$OUT/stopped"
  while read -r file; do
    IFS=/ read -r i of < "$file"
    dir=$(dirname "$file")
    shards[$i]=$dir
    [[ -s $OUT/theme || ! -s $dir/theme ]] || cp "$dir/theme" "$OUT/theme"
    [[ -e $dir/complete ]] || echo "Runner $i of $of stopped before it finished its tests." >> "$OUT/stopped"
  done < <(find "$in" -mindepth 1 -maxdepth 2 -name shard -type f 2>/dev/null | sort)
  (( ${#shards[@]} )) || echo "No runner sent any results." >> "$OUT/stopped"
  for ((i = 1; i <= of; i++)); do
    [[ -n ${shards[$i]-} ]] || echo "Runner $i of $of sent no results: it was cancelled or stopped, or its upload is missing." >> "$OUT/stopped"
  done
  while read -r name; do
    row=
    for dir in "${shards[@]}"; do
      row=$(awk -F'\t' -v t="$name" '$1 == t { print; exit }' "$dir/results.tsv" 2>/dev/null) || row=
      [[ -n $row ]] && break
    done
    if [[ -z $row ]]; then
      not_run "$name" "not run" "no runner sent a result for this test"
      cat "$OUT/run/$name.row" >&3
      continue
    fi
    printf '%s\n' "$row" >&3
    cp "$dir/logs/$name".* "$OUT/logs/" 2>/dev/null || true
    [[ ! -d $dir/shots/$name ]] || cp -r "$dir/shots/$name" "$OUT/shots/"
  done < <(all_tests) 3> "$OUT/results.tsv"
  if [[ ${RESULT:-success} != success && ! -s $OUT/stopped ]] && ! awk -F'\t' '$2 != "pass" { found = 1 } END { exit !found }' "$OUT/results.tsv"; then
    echo "The runners' result is $RESULT, though every test passed." >> "$OUT/stopped"
  fi
  printf '%s\n' smoke ${OWN:-} > "$OUT/own"
  python3 "$HERE/verify-shots.py" build "$OUT" || echo "::warning::some pair images could not be made" >&2
  if [[ -s $OUT/stopped ]]; then
    sed 's/^/::error::/' "$OUT/stopped"
  else
    : > "$OUT/complete"
  fi
  finish && [[ -e $OUT/complete ]] || exit 1
}

superseded() {
  local head
  [[ ${DRY_RUN:-0} != 1 && -n ${HEAD_SHA:-} ]] || return 1
  head=$(gh api "repos/{owner}/{repo}/pulls/$PR" --jq .head.sha) && [[ -n $head && $head != "$HEAD_SHA" ]]
}

publish() {
  [[ -n ${PR:-} || ${DRY_RUN:-0} == 1 ]] || { echo "publish needs PR" >&2; exit 1; }
  : "${GH_REPO:?}"
  if superseded; then
    echo "not publishing: ${HEAD_SHA::12} is no longer the head of PR #$PR"
    return 0
  fi
  : > "$OUT/urls.tsv"
  local file sha cause failed=0 manifest_lost=0 dir="pr-${PR:-0}"
  export SHOTS_DEADLINE=$(( $(date +%s) + 300 ))
  if [[ -s $OUT/results.tsv && ! -s $OUT/numbered.json ]]; then
    python3 "$HERE/verify-shots.py" build "$OUT" || echo "::warning::some pair images could not be made" >&2
  fi
  if [[ -s $OUT/results.tsv && -s $OUT/numbered.json ]]; then
    python3 "$HERE/verify-shots.py" manifest "$OUT" > "$OUT/verify-shots.tsv"
    {
      jq -r --arg o "$OUT/" --arg d "$dir/" '.[] | (.test as $t | .shots[] | [$o + .file, $d + "verify-\($t)-\(.name).png"]), (select(.kind == "pair" and .image) | [$o + .image, $d + "pair-\(.test)-\(.what).png"]) | @tsv' "$OUT/numbered.json"
      printf '%s\t%s\n' "$OUT/verify-shots.tsv" "$dir/verify.tsv"
    } > "$OUT/upload.tsv"
    rm -f "$OUT/upload/reason" "$OUT/manifest/reason"
    OUT="$OUT/upload" "$HERE/shots.sh" "$OUT/upload.tsv" "Verify screenshots for PR #${PR:-0}" > "$OUT/committed.tsv" </dev/null || failed=1
    while IFS=$'\t' read -r file sha; do
      if [[ $file == "$OUT/verify-shots.tsv" ]]; then
        [[ $sha != - ]] || manifest_lost=1
        continue
      fi
      [[ $sha == - ]] || sha="https://github.com/$GH_REPO/blob/$sha/$(awk -F'\t' -v f="$file" '$1 == f { print $2; exit }' "$OUT/upload.tsv")?raw=true"
      printf '%s\t%s\n' "${file#"$OUT/"}" "$sha" >> "$OUT/urls.tsv"
    done < <(awk -F'\t' 'FILENAME == ARGV[1] { sha[$1] = $2; next } { print $1 "\t" ($1 in sha ? sha[$1] : "-") }' "$OUT/committed.tsv" "$OUT/upload.tsv")
    if (( failed )); then
      if [[ -s $OUT/committed.tsv ]] && { (( manifest_lost )) || awk -F'\t' '$1 ~ /^shots\// && $2 == "-" { found = 1 } END { exit !found }' "$OUT/urls.tsv"; }; then
        python3 "$HERE/verify-shots.py" manifest "$OUT" > "$OUT/verify-shots.tsv"
        printf '%s\t%s\n' "$OUT/verify-shots.tsv" "$dir/verify.tsv" > "$OUT/manifest.tsv"
        if OUT="$OUT/manifest" "$HERE/shots.sh" "$OUT/manifest.tsv" "Verify manifest for PR #${PR:-0}" >/dev/null </dev/null; then
          manifest_lost=0
          awk -F'\t' '$2 == "-" { found = 1 } END { exit !found }' "$OUT/urls.tsv" || failed=0
        else
          echo "$( (( manifest_lost )) || echo '::error::')could not upload $dir/verify.tsv$( (( manifest_lost )) || echo ' with the lost files marked')" >&2
        fi
      fi
    fi
    (( ! manifest_lost )) || printf 'verify-shots.tsv\t-\n' >> "$OUT/urls.tsv"
    cause=$(cat "$OUT/manifest/reason" 2>/dev/null || cat "$OUT/upload/reason" 2>/dev/null || true)
    (( ! failed )) || echo "::error::the shots could not all be committed to the shots branch${cause:+ ($cause)}; lost: $(awk -F'\t' -v m="$dir/verify.tsv" '$2 == "-" { n++; if (n <= 10) { printf "%s%s", sep, ($1 == "verify-shots.tsv" ? m : $1); sep = ", " } } END { if (n > 10) printf " and %d more", n - 10 }' "$OUT/urls.tsv")" >&2
  fi
  python3 "$HERE/verify-shots.py" comment "$OUT" > "$OUT/comment.md"
  OUT="$OUT/comment" "$HERE/pr-comment.sh" put verify "$OUT/comment.md"
  OUT="$OUT/summary" python3 "$HERE/pr-summary.py" || echo "::warning::could not update the summary comment" >&2
  return "$failed"
}

case ${1:-} in
  install) install ;;
  run) shift; run "$@" ;;
  merge) shift; merge "$@" ;;
  publish) publish ;;
  session) shift; session "$@" ;;
  smoke) smoke ;;
  *) echo "usage: $0 install | run [<issue>... | --shard <i>/<n>] | merge <folder> | publish" >&2; exit 2 ;;
esac
