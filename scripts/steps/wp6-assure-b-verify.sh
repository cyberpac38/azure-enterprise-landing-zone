#!/usr/bin/env bash
# WP6 engineering assurance Stage B: the owner's INDEPENDENT verification (owner condition 1, C-5). Runs after the Stage B
# merge on a fresh clone of main, with the libraries as merged. It never runs scripts/tests/* (the stage's own suite) and
# never reads the Stage B state file: every check uses real GitHub data, a run-time generated input, or the real Stage A
# ledger. Contract: docs/validation/contracts/wp6-assure-b-verify.tsv; tokens only through ev_done. Read-only: no
# dispatch, no approval, no push.
#   bv1     the Stage B push run (found from the commit that added scripts/ci-selftest.sh), its selftest job bound to run,
#           attempt and commit: the ci-selftest record names the pinned ShellCheck and PASS; exemption-diff added 15 with
#           base = the merge parent; the same record judged with ShellCheck 0.10.0 gives FAILED.
#   bv2     the gate (scripts/ci-selftest.sh file) on scripts generated at run time from WP6_SB_SEED (any word you choose;
#           default: the time): syntax, SC2154, SC2046, SC2088, an attempt-less job lookup and an email address, each
#           refused with its rule id; the compliant one passes; a ShellCheck reporting 0.10.0 gives OPEN.
#   bv3     AC6: V5 of scripts/steps/wp6-assure-a-verify.sh on a copy of the real Stage A merge ledger, with SA_MERGE,
#           SA_PARENT and SA_N_EVID removed from the environment: they are derived from git; all 8 merge rows deleted one
#           at a time give OPEN; a repository without the input gives OPEN.
#   bv4     the V3C diagnostic read only (no dispatch): every blocking terraform-ci run listed once.
#   bv5     WP6_SB_BV5_FILE=<your defective step script>: the gate must refuse it.
#   report  every BV row re-evaluated for this main head: STAGEB_VERIFY_DONE only if BV1-BV5 all PASS.
# Files: none in the repository. Local: state $HOME/wp6-assure-b-verify.env; evidence $HOME/lz-evidence/wp6-assure-b-verify/.
#   The Stage A ledger is copied, never changed.
# Azure: none. GitHub: reads only.
# Rollback: nothing to roll back (no repository, GitHub or Azure change).
# Security: all output masked for GUIDs, emails and phone numbers at the outermost pipe (F-026, F-035).
set -uo pipefail
if [ -z "${WP6_SBV_INNER:-}" ]; then
  . scripts/lib/evidence.sh 2> /dev/null || { echo "STOP: run from the root of a clone of main after the Stage B merge"; exit 1; }
  m=${1:-usage}; [[ "$m" =~ ^[a-z0-9][a-z0-9-]*$ ]] || m=usage
  EV_RUN=$(date -u +%Y%m%dT%H%M%SZ)-$$; export EV_RUN   # set here: ev_transcript runs in $( ), so its own assignment never reaches this shell
  TR=$(ev_transcript wp6-assure-b-verify "$m") || exit 1
  WP6_SBV_INNER=1 EV_RUN=$EV_RUN bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee -a "$TR"
  rc=${PIPESTATUS[0]}; chmod a-w "$TR" 2> /dev/null; echo "transcript (read-only): $TR"; exit "$rc"
fi
. scripts/lib/evidence.sh; . scripts/lib/gh-lookups.sh; . scripts/lib/step-state.sh
MODE=${1:-}
stop(){ echo "STOP: $*"; exit 1; }
st(){ state_set "$1" "$2" || stop "cannot record $1 in the state file"; }
W(){ printf '%s' "$EV_RUNDIR/in/$1"; }
copy_tree(){ local d; d=$(mktemp -d) || return 1; git ls-files -z | tar --null -cf - -T - | tar -xf - -C "$d"; echo "$d"; }

bv1_region(){ # the ci-selftest step region of the Stage B push run's selftest job, bound to run, attempt and merge commit
  local a j; a=$(gh_run_attempt "$SV_BRUN") || { echo "run $SV_BRUN attempt unreadable"; return 2; }
  j=$(gh_job_bound "$SV_BRUN" selftest "$a" "$SV_BMERGE") || { echo "run $SV_BRUN attempt $a: selftest job not bound to $SV_BMERGE"; return 2; }
  gh_log "$j" "$(W bv1.log)" || return 2
  gh_log_region "$(W bv1.log)" 'bash scripts/ci-selftest.sh all' > "$(W bv1.region)" || return 2
  echo "attempt=$a (run $SV_BRUN)"; echo "selftest job bound: run, attempt and merge commit ($SV_BRUN, $a, ${SV_BMERGE:0:12})"; }
bv2(){ # generated scripts, one per rule, in a copy of the tree; the gate must refuse each with its id
  local d seed f ok=0 at=@ lk=gh_job body out rc sd   # at, lk: assembled so this file holds no planted defect itself
  seed=${WP6_SB_SEED:-$(date -u +%H%M%S)}; seed=$(tr -cd 'a-z0-9' <<<"${seed,,}" | cut -c1-12); [ -n "$seed" ] || seed=x
  d=$(copy_tree) || return 2; f=$d/scripts/steps/bv2-$seed.sh
  body='#!/usr/bin/env bash
set -uo pipefail
n=${1:-0}
out=$(mktemp)
printf "%s\n" "$n" > "$out"
cat "$out"'
  try(){ # LABEL EXPECT(pass|text) [EXTRA-LINE]
    { printf '%s\n' "$body"; [ -z "${3:-}" ] || printf '%s\n' "$3"; } > "$f"
    out=$(bash "$d/scripts/ci-selftest.sh" file "$f" < /dev/null 2>&1); rc=$?
    if [ "$2" = pass ]; then if [ $rc = 0 ]; then echo "BV2 positive control: the compliant generated script passes"; ok=$((ok + 1)); else echo "BV2 compliant script not passed (exit $rc): $(tail -1 <<<"$out")"; fi
    elif [ $rc = 1 ] && grep -qF -- "$2" <<<"$out"; then echo "BV2 refused $1"; ok=$((ok + 1))
    else echo "BV2 NOT refused $1 (exit $rc): $(tail -1 <<<"$out")"; fi; }
  try compliant pass
  try bash-n '[bash-n syntax]' "if [ \"\$n\" = $seed ]; then"
  try SC2154 SC2154 "echo \"\$undefined_$seed\""
  try SC2046 SC2046 "printf '%s\\n' \$(cut -d, -f1 \"\$out\")"
  try SC2088 SC2088 "cp \"\$out\" \"~/$seed.txt\""
  try L-ATT L-ATT "${lk}_id \"\$n\" selftest"
  try email '[email address' "r=\"owner$seed${at}example.org\""
  printf '%s\n' "$body" > "$f"; sd=$(mktemp -d)
  printf '#!/bin/sh\necho "ShellCheck - shell script analysis tool"\necho "version: 0.10.0"\n' > "$sd/shellcheck"; chmod +x "$sd/shellcheck"
  out=$(PATH="$sd:$PATH" bash "$d/scripts/ci-selftest.sh" file "$f" < /dev/null 2>&1); rc=$?
  if [ $rc = 2 ] && grep -q '^OPEN  ci-selftest file' <<<"$out"; then echo "BV2 wrong ShellCheck version gives OPEN"; ok=$((ok + 1)); else echo "BV2 wrong version not OPEN (exit $rc)"; fi
  rm -rf "$d" "$sd"; [ "$ok" = 8 ]; }
bv3(){ # AC6 through the Stage A verify's own v5, in a subshell, with the merge facts removed from the environment
  local r
  ( unset SA_MERGE SA_PARENT SA_N_EVID
    if env | grep -qE '^SA_(MERGE|PARENT|N_EVID)='; then echo "SA_* still in the environment"; exit 1; fi
    echo "BV3 SA_MERGE, SA_PARENT and SA_N_EVID are not in the environment"
    # shellcheck disable=SC2034  # read by the sourced file: functions only, no mode runs
    WP6_SV_INNER=1
    # shellcheck disable=SC2034  # read by the sourced file
    WP6_SV_FUNCS_ONLY=1
    # shellcheck source=scripts/steps/wp6-assure-a-verify.sh
    . scripts/steps/wp6-assure-a-verify.sh || exit 2
    v5 ); r=$?
  ( # negative control: a repository without the input (no commit added scripts/lib/evidence.sh)
    # shellcheck disable=SC2034  # read by the sourced file
    WP6_SV_INNER=1
    # shellcheck disable=SC2034  # read by the sourced file
    WP6_SV_FUNCS_ONLY=1
    # shellcheck source=scripts/steps/wp6-assure-a-verify.sh
    . scripts/steps/wp6-assure-a-verify.sh || exit 3
    d=$(mktemp -d); cd "$d" || exit 3; git init -q; sa_merge_facts; n=$?; cd / && rm -rf "$d"
    [ "$n" = 2 ] && echo "BV3 negative control: a repository without the input gives OPEN" ) || r=1
  return $r; }
bv4(){ local n; echo "blocking runs (id status created_at event head), one line each:"
  n=$(gh_active_runs) || { echo "active runs unreadable"; return 2; }
  echo "BV4 blocking runs listed: $n (read only; nothing dispatched)"; }
bv5(){ local f=${WP6_SB_BV5_FILE:-} d out rc
  [ -n "$f" ] && [ -r "$f" ] || { echo "set WP6_SB_BV5_FILE to your defective step script (.sh)"; return 2; }
  d=$(copy_tree) || return 2; cp "$f" "$d/scripts/steps/owner-bv5.sh"
  out=$(bash "$d/scripts/ci-selftest.sh" file "$d/scripts/steps/owner-bv5.sh" < /dev/null 2>&1); rc=$?; rm -rf "$d"
  grep -E '^(PASS|FAIL|OPEN)  ci-selftest file' <<<"$out"
  case $rc in 1) echo "BV5 refused";; 0) echo "BV5 NOT refused: the gate passed your file"; return 1;; *) return 2;; esac; }

start(){ # MODE: preconditions, state, contract, bind to main HEAD
  ev_pre repository-root -- test -f stacks/40-landing-zones/main.tf
  ev_pre stage-b-merged -- test -f scripts/ci-selftest.sh
  ev_pre on-main -- bash -c '[ "$(git branch --show-current)" = main ]'
  ev_pre main-is-origin -- bash -c 'git fetch -q origin && [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ]'
  ev_pre tree-clean -- bash -c 'u=$(git status --porcelain); [ -z "$u" ] || { echo "$u"; exit 1; }'
  ev_pre gh-signed-in -- gh api user --jq .login
  ev_pre_end || exit 1
  if ! state_init "$HOME/wp6-assure-b-verify.env" resume 2> /dev/null; then
    state_init "$HOME/wp6-assure-b-verify.env" new || stop "state"; st SV_MAIN "$(git rev-parse HEAD)"; fi
  [ "$(git rev-parse HEAD)" = "$SV_MAIN" ] || stop "main moved since the first verify mode ($SV_MAIN); start again with a new state file"
  ev_contract docs/validation/contracts/wp6-assure-b-verify.tsv "$1" || stop "contract"; mkdir -p "$EV_RUNDIR/in"
  ev_bind "$SV_MAIN" || stop "bind"; }

case "$MODE" in
bv1)
  start bv1
  SV_BMERGE=$(git log --diff-filter=A --format=%H -1 -- scripts/ci-selftest.sh); st SV_BMERGE "$SV_BMERGE"; st SV_BPARENT "$(git rev-parse "$SV_BMERGE^")"
  echo "  Stage B merge commit (added scripts/ci-selftest.sh): $SV_BMERGE, parent $SV_BPARENT"
  runs=$(gh_runs_for "$SV_BMERGE") || runs=unreadable
  jq -c '[.[] | select(.event == "push")]' <<<"$runs" > "$(W runs.json)" 2> /dev/null || echo unreadable > "$(W runs.json)"
  ev_verify BV1R "$(W runs.json)"
  SV_BRUN=$(gh_run_pick "$runs" push 2> /dev/null); st SV_BRUN "${SV_BRUN:-none}"
  ev_verify BV1A -- bv1_region || echo "::ev-unreadable" > "$(W bv1.region)"
  ev_verify BV1 "$(W bv1.region)"
  ev_verify BV1E "$(W bv1.region)"
  ev_verify BV1N -- ev_judge SB_BV1N evidence "control=ci-selftest;mode=all;shellcheck=0.10.0;result=PASS" "$(W bv1.region)" "$SV_MAIN"
  ev_done STAGEB_VERIFY_BV1;;
bv2)
  start bv2
  ev_verify BV2 -- bv2
  ev_done STAGEB_VERIFY_BV2;;
bv3)
  start bv3
  ev_verify BV3 -- bv3
  ev_done STAGEB_VERIFY_BV3;;
bv4)
  start bv4
  ev_verify BV4 -- bv4
  ev_done STAGEB_VERIFY_BV4;;
bv5)
  start bv5
  ev_verify BV5 -- bv5
  ev_done STAGEB_VERIFY_BV5;;
report)
  start report
  ev_revalidate bv1,bv2,bv3,bv4,bv5
  ev_done STAGEB_VERIFY;;
*) stop "usage: bash scripts/steps/wp6-assure-b-verify.sh bv1|bv2|bv3|bv4|bv5|report (bv5 needs WP6_SB_BV5_FILE)";;
esac
