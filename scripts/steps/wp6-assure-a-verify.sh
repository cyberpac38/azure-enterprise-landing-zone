#!/usr/bin/env bash
# WP6 engineering assurance Stage A: the owner's INDEPENDENT verification (owner condition C-5). Runs after the Stage A
# merge on a fresh clone of main, with the libraries as merged. It never runs scripts/tests/* (the stage's own suite) and
# never reads the Stage A state file: every check here uses real GitHub data, a run-time generated input, or the real
# Stage A ledger. Contract: docs/validation/contracts/wp6-assure-a-verify.tsv; tokens only through ev_done.
#   v1      missing evidence on REAL data: run 49862058579 (pre-Stage-A) judged by the M4 rule gives OPEN; its old PASS
#           line is read first, so OPEN is not an unreadable log.
#   v2      wrong base on REAL data: the Stage A push run (found from the commit that added scripts/lib/evidence.sh)
#           judged with base = f9dbdca and with base = head gives FAILED; with the true parent, DONE (positive control).
#   v3      LIVE dispatch, only with WP6_SV_V3_GO=dispatch: V3-pre a/b/c (workflow conditions byte-equal to the pinned
#           text; federated credentials exactly :pull_request and :environment:production, suffix only printed; nothing
#           queued, running or pending). Then ONE dispatch of terraform-ci on main, watched: any plan or apply job that is
#           not skipped, a pending deployment or a new production deployment cancels the run at once (a security
#           finding). REJECT any "Review deployments" request in GitHub. Expect: record NOT_APPLICABLE (base = head =
#           main HEAD), plan and apply skipped, and a mandatory row needing that record OPEN.
#   v4      evidence-lint on scripts it has never seen: one generated per rule (E1, E2, E3, E4, E6, E7) from
#           WP6_SV_SEED (any word you choose; default: the time), each refused with its rule id; a compliant one passes.
#   v5      the real Stage A merge ledger, copied: the unmodified copy gives SA_V5_DONE; deleting the ledger entries of
#           any one row gives SA_V5_OPEN, for every row. (The copy's age limit is lifted: V5 tests removal, not age.)
#           Stage B (B-1): the merge commit, its parent and the evidence-lint scope are derived from git by
#           sa_merge_facts (never read from the environment); the rows must be exactly M1-M7 and NC4, each listed.
#   v6      optional: WP6_SV_V6_FILE=<your defective step script or contract>; it must be refused.
#   report  every V row re-evaluated for this main head: STAGEA_VERIFY_DONE only if V1-V5 all PASS.
# Files: none in the repository. Local: state $HOME/wp6-assure-a-verify.env; evidence $HOME/lz-evidence/wp6-assure-a-verify/.
# Azure: reads only (federated credentials, v3). GitHub: reads; v3 dispatches one run and may cancel it. No merge, no push.
# Rollback: nothing to roll back (no repository or Azure change). A cancelled v3 run is reported as a security finding.
# Security: all output masked for GUIDs, emails and phone numbers at the outermost pipe (F-026, F-035).
set -uo pipefail
if [ -z "${WP6_SV_INNER:-}" ]; then
  . scripts/lib/evidence.sh 2> /dev/null || { echo "STOP: run from the root of a clone of main after the Stage A merge"; exit 1; }
  m=${1:-usage}; [[ "$m" =~ ^[a-z0-9][a-z0-9-]*$ ]] || m=usage
  EV_RUN=$(date -u +%Y%m%dT%H%M%SZ)-$$; export EV_RUN   # set here: ev_transcript runs in $( ), so its own assignment never reaches this shell
  TR=$(ev_transcript wp6-assure-a-verify "$m") || exit 1
  WP6_SV_INNER=1 EV_RUN=$EV_RUN bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee -a "$TR"
  rc=${PIPESTATUS[0]}; chmod a-w "$TR" 2> /dev/null; echo "transcript (read-only): $TR"; exit "$rc"
fi
. scripts/lib/evidence.sh; . scripts/lib/gh-lookups.sh; . scripts/lib/step-state.sh
MODE=${1:-}; R=$(ev_conf LZ_REPO); WF=$(ev_conf LZ_CI_WORKFLOW)
F9=f9dbdca94d6d7f92e08022d80100ce267fdd8a93; E33=e33c66c6d74051696faed7961a584f3f01f93146; OLD_RUN=49862058579
RG="rg-tfstate-prod-eus2-001"; ID_PLAN="id-github-plan-prod-eus2-001"; ID_APPLY="id-github-apply-prod-eus2-001"
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 120 az "$@" < /dev/null; }
st(){ state_set "$1" "$2" || stop "cannot record $1 in the state file"; }
W(){ printf '%s' "$EV_RUNDIR/in/$1"; }
# V3-pre a: the pinned text (terraform-ci.yml at 33168f5, unchanged by Stage A). Any difference stops before a dispatch.
PIN_PLAN='    if: >-
      github.event_name == '"'"'pull_request'"'"' &&
      needs.changes.outputs.any == '"'"'true'"'"' &&
      github.event.pull_request.head.repo.full_name == github.repository'
PIN_APPLY='    if: >-
      github.event_name == '"'"'push'"'"' &&
      github.ref == '"'"'refs/heads/main'"'"' &&
      needs.changes.outputs.any_apply == '"'"'true'"'"' &&
      needs.selftest.result == '"'"'success'"'"' &&
      needs.static.result == '"'"'success'"'"'
    runs-on: ubuntu-latest
    environment: production'

jobblock(){ awk -v j="  $1:" '$0 == j {p = 1; next} p && /^  [a-z][a-z-]*:$/ {exit} p' "$WF"; }
att_of(){ # RUN: the run's current attempt, read once and printed (Stage B, B-3: every later read of the run names it)
  local a; a=$(gh_run_attempt "$1") || return 2; echo "attempt=$a (run $1)" >&2; echo "$a"; }
old_region(){ local j; j=$(gh_job_bound "$OLD_RUN" selftest 1 "$E33") || { echo "run $OLD_RUN attempt 1: selftest job not bound"; return 2; }
  gh_log "$j" "$(W old.log)" || return 2
  gh_log_region "$(W old.log)" 'bash scripts/exemption-diff.sh' > "$(W old.region)" || return 2
  grep -q '^PASS  exemption-diff: 31 exemptions added since f9dbdca' "$(W old.region)" || { echo "the old PASS line was not found: log not read as expected"; return 2; }
  echo "run $OLD_RUN read: its exemption-diff step printed PASS (shown below) and no EVIDENCE record"; grep '^PASS  exemption-diff' "$(W old.region)"; }
v1(){ old_region || return 3
  ev_judge SA_V1 evidence "control=exemption-diff;event=push;base=$F9;head=$E33;added=31;result=PASS" "$(W old.region)" "$SV_MAIN"; }
v2_region(){ local j a; a=$(att_of "$SV_RUN") || return 2; j=$(gh_job_bound "$SV_RUN" selftest "$a" "$SV_MERGE") || return 2; gh_log "$j" "$(W v2.log)" || return 2
  gh_log_region "$(W v2.log)" 'bash scripts/exemption-diff.sh' > "$(W v2.region)"; }
v2_judge(){ ev_judge "$1" evidence "control=exemption-diff;event=push;base=$2;head=$SV_MERGE;added=21;result=PASS" "$(W v2.region)" "$SV_MAIN"; }
v3a(){ local p a; p=$(jobblock plan | awk '/^    if: >-$/ {f = 1} f {print} f && /full_name == github.repository$/ {exit}')
  a=$(jobblock apply | awk '/^    if: >-$/ {f = 1} f {print} f && /^    environment:/ {exit}')
  [ "$p" = "$PIN_PLAN" ] || { diff <(echo "$PIN_PLAN") <(echo "$p"); echo "plan if: block differs"; return 1; }
  [ "$a" = "$PIN_APPLY" ] || { diff <(echo "$PIN_APPLY") <(echo "$a"); echo "apply if:/environment block differs"; return 1; }
  if jobblock plan | grep -q 'environment:'; then echo "plan job has an environment"; return 1; fi
  echo "V3-pre a: plan and apply if: blocks and environment equal the pinned text"; }
v3b(){ local p a ps as
  p=$(az identity federated-credential list --identity-name "$ID_PLAN" -g "$RG" --query '[].subject' -o tsv) || { echo "plan credentials unreadable"; return 2; }
  a=$(az identity federated-credential list --identity-name "$ID_APPLY" -g "$RG" --query '[].subject' -o tsv) || { echo "apply credentials unreadable"; return 2; }
  ps=$(sed -E 's/^repo:[^:]*:/:/' <<<"$p"); as=$(sed -E 's/^repo:[^:]*:/:/' <<<"$a")
  echo "plan suffixes: [$(paste -sd' ' <<<"$ps")]; apply suffixes: [$(paste -sd' ' <<<"$as")]"
  [ "$ps" = ":pull_request" ] || { echo "plan credentials are not exactly one :pull_request"; return 1; }
  [ "$as" = ":environment:production" ] || { echo "apply credentials are not exactly one :environment:production"; return 1; }
  echo "V3-pre b: plan :pull_request x1, apply :environment:production x1"; }
v3c(){ local n d; echo "blocking runs (id status created_at event head), one line each:"
  n=$(gh_active_runs) || { echo "active runs unreadable"; return 2; }
  d=$(gh api "repos/$R/environments/production" --jq '.name' 2> /dev/null) || { echo "environment unreadable"; return 2; }
  echo "terraform-ci runs queued, running, waiting or pending: $n (environment $d)"
  [ "$n" = 0 ] || return 1
  echo "V3-pre c: 0 pending deployments, 0 queued or running terraform-ci runs"; }
v3watch(){ # RUN T0: cancel at once on any stop condition
  local run=$1 t0=$2 t=0 js bad p dep s a
  a=$(att_of "$run") || a=1   # a run dispatched a moment ago is attempt 1
  while :; do
    js=$(gh_jobs "$run" "$a") || js='{"jobs":[]}'
    bad=$(jq -r '.jobs[] | select((.name | test("^(plan|apply) \\(")) and (.status != "queued" or (.conclusion // "") != "") and (.conclusion // "") != "skipped") | "\(.name)=\(.status)/\(.conclusion)"' <<<"$js" | paste -sd' ')
    p=$(gh_pending "$run") || p=unreadable; dep=$(gh_deployments_since production "$t0") || dep=unreadable
    if [ -n "$bad" ] || [ "$p" != 0 ] || [ "$dep" != 0 ]; then
      gh run cancel "$run" -R "$R" > /dev/null 2>&1; echo "CANCELLED: plan/apply [$bad], pending [$p], production deployments since dispatch [$dep]"
      echo "This is a security finding: stop, keep this transcript, do not approve anything"; return 1; fi
    s=$(gh api "repos/$R/actions/runs/$run" --jq .status 2> /dev/null) || s=""
    [ "$s" = completed ] && { echo "V3 watch: no plan or apply job ran, no pending deployment, no new production deployment"; return 0; }
    [ "$t" -ge 3600 ] && { echo "not completed after 3600 s"; return 2; }
    sleep 15; t=$((t + 15)); done; }
v4(){ # generated scripts, one per rule, in a copy of the tree
  local d seed g rc out ok=0
  seed=${WP6_SV_SEED:-$(date -u +%H%M%S)}; seed=$(tr -cd 'a-z0-9' <<<"${seed,,}" | cut -c1-12); [ -n "$seed" ] || seed=x
  g="Z${seed^^}"; g=${g//[^A-Z0-9]/}
  d=$(mktemp -d); git ls-files -z | tar --null -cf - -T - | tar -xf - -C "$d"
  base='#!/usr/bin/env bash
set -uo pipefail
. scripts/lib/evidence.sh; . scripts/lib/gh-lookups.sh
case "${1:-}" in
pr) ev_contract docs/validation/contracts/wp6-assure-a.tsv pr
  ev_pre tree -- test -n "$X"; ev_pre_end || exit 1
  gh_log "$JOB" "$EV_RUNDIR/l"
  ev_done GEN_PR;;
esac'
  gen(){ printf '%s\n' "$base" | sed "$1" > "$d/scripts/steps/v4-$seed.sh"; }
  try(){ out=$(cd "$d" && bash scripts/evidence-lint.sh 2>&1); rc=$?
    if [ "$2" = pass ]; then [ $rc = 0 ] && { echo "V4 positive control: the compliant generated script passes"; ok=$((ok + 1)); } || echo "V4 compliant script refused: $out"
    else [ $rc = 1 ] && grep -q "v4-$seed.sh:\[$2 \|v4-$seed.tsv:\[$2 " <<<"$out" && { echo "V4 refused $2 ($1)"; ok=$((ok + 1)); } || echo "V4 NOT refused $2 ($1): $(tail -1 <<<"$out")"; fi
    rm -f "$d/scripts/steps/v4-$seed.sh" "$d/docs/validation/contracts/v4-$seed.tsv"; }
  gen 's/^x//'; try "compliant" pass
  dn="DONE"; jl="jobs"   # assembled so that this file itself holds none of the planted defects
  gen "s/ev_done GEN_PR;;/echo ${g}_PR_$dn;;/"; try "token printed with echo" E1
  gen "s/^pr) /pr|$seed) /"; try "a mode ($seed) without a contract row" E2
  gen "s|gh_log \"\$JOB\" \"\$EV_RUNDIR/l\"|gh api \"repos/x/actions/$jl/\$JOB/logs\" > \"\$EV_RUNDIR/l\"|"; try "log read outside gh-lookups" E3
  gen 's/^x//'; printf 'id\tmode\tkind\tneed\tspec\tcriterion\nJ%s\tpr\tjob_conclusion\tmandatory\tjob=^plan;conclusion=success\tc\n' "$seed" > "$d/docs/validation/contracts/v4-$seed.tsv"; try "mandatory row on a job conclusion" E4
  gen 's/ev_pre tree -- test -n "$X"; ev_pre_end || exit 1/[ -n "$X" ] \&\& [ -n "$Y" ] || stop "pre"/'; try "one stop for two conditions" E6
  gen "s|gh_log \"\$JOB\" \"\$EV_RUNDIR/l\"|date \| tee \"\$HOME/$seed.txt\"|"; try "output to a fixed home file" E7
  rm -rf "$d"; [ "$ok" = 7 ]; }
sa_merge_facts(){ # Stage B, B-1: SA_MERGE, SA_PARENT and SA_N_EVID derived here (the owner-approved recovery commands), never
  # taken from the environment. SA_N_EVID is counted in the Stage A merge commit's own tree, so later step scripts do
  # not change it. Any value missing or malformed: exit 2 (OPEN), never a guess.
  local m p n ex
  m=$(git log --diff-filter=A --format=%H -1 -- scripts/lib/evidence.sh 2> /dev/null) || m=""
  [[ "$m" =~ ^[0-9a-f]{40}$ ]] || { echo "merge facts: the commit that added scripts/lib/evidence.sh is unreadable (OPEN)"; return 2; }
  p=$(git rev-parse -q --verify "$m^" 2> /dev/null) || p=""
  [[ "$p" =~ ^[0-9a-f]{40}$ ]] || { echo "merge facts: the parent of $m is unreadable (OPEN)"; return 2; }
  ex=$(git show "$m:docs/validation/lint-exemptions.tsv" 2> /dev/null | awk -F'\t' 'NR > 1 && $1 == "evidence-lint" {print $2}') || ex=""
  [ -n "$ex" ] || { echo "merge facts: the evidence-lint exemptions at $m are unreadable (OPEN)"; return 2; }
  n=$(git ls-tree --name-only "$m" scripts/steps/ 2> /dev/null | grep -E '\.sh$' | grep -vxFf <(printf '%s\n' "$ex") | grep -c .)
  [[ "$n" =~ ^[1-9][0-9]*$ ]] || { echo "merge facts: no non-exempt step script at $m (OPEN)"; return 2; }
  SA_MERGE=$m; SA_PARENT=$p; SA_N_EVID=$n
  echo "merge facts (derived from git, not the environment): SA_MERGE=$m SA_PARENT=$p SA_N_EVID=$n"; }
V5_ROWS="M1 M2 M3 M4 M5 M6 M7 NC4"   # the merge rows of docs/validation/contracts/wp6-assure-a.tsv (owner AC6, 2026-12-20)
v5(){ # copy of the real Stage A merge evidence; delete one row's ledger entries at a time
  local src h ids id d o all=0 n=0 SA_MERGE="" SA_PARENT="" SA_N_EVID=""
  src=$(_ev_base)/wp6-assure-a; [ -f "$src/ledger.tsv" ] || { echo "Stage A ledger not found ($src)"; return 2; }
  h=$(awk -F'\t' '$5 == "-done" && $4 == "merge" && $6 == "PASS" {h = $3} END {print h}' "$src/ledger.tsv")
  [[ "$h" =~ ^[0-9a-f]{40}$ ]] || { echo "no completed (all rows PASS) Stage A merge gate in the Stage A ledger"; return 2; }
  sa_merge_facts || return 2
  ids=$(awk -F'\t' 'NR > 1 && $2 ~ /(^|,)merge(,|$)/ {print $1}' docs/validation/contracts/wp6-assure-a.tsv | paste -sd' ')
  [ "$ids" = "$V5_ROWS" ] || { echo "the contract's merge rows are [$ids], not the 8 approved [$V5_ROWS]: V5 not run"; return 1; }
  # shellcheck disable=SC2034  # EV_ROOT is read by the sourced library (ev_conf) inside the subshell
  run1(){ ( export EV_HOME=$1 EV_SCRIPT=wp6-assure-a SA_MERGE SA_PARENT SA_N_EVID; unset EV_RUN; EV_ROOT=$1/root
      ev_contract docs/validation/contracts/wp6-assure-a.tsv merge > /dev/null || exit 4; ev_bind "$h" || exit 4; ev_done SA_V5 ) | tail -1; }
  mk(){ d=$(mktemp -d); mkdir -p "$d/$(ev_conf LZ_EVIDENCE_DIR)" "$d/root/docs/validation"
    cp -r "$src" "$d/$(ev_conf LZ_EVIDENCE_DIR)/"; chmod -R u+w "$d"
    sed 's/^LZ_MAX_AGE_SECONDS=.*/LZ_MAX_AGE_SECONDS=999999999/' docs/validation/assurance.conf > "$d/root/docs/validation/assurance.conf"
    cp docs/validation/applicability.tsv "$d/root/docs/validation/"; }
  mk; o=$(run1 "$d"); chmod -R u+w "$d"; rm -rf "$d"
  [ "$o" = SA_V5_DONE ] || { echo "positive control: the unmodified copy gave [$o], not DONE"; return 1; }
  echo "V5 positive control: the unmodified copy completes (all rows PASS, head $h)"
  for id in $ids; do n=$((n + 1)); mk
    awk -F'\t' -v i="$id" -v h="$h" -v OFS='\t' '!($5 == i && $3 == h)' "$src/ledger.tsv" > "$d/$(ev_conf LZ_EVIDENCE_DIR)/wp6-assure-a/ledger.tsv"
    o=$(run1 "$d"); chmod -R u+w "$d"; rm -rf "$d"
    echo "  deleted $id: $o"; [ "$o" = SA_V5_OPEN ] || all=1; done
  [ "$n" = 8 ] && [ $all = 0 ] && echo "V5 every deletion gave SA_V5_OPEN ($n rows: $ids)"; }
v6(){ local f=${WP6_SV_V6_FILE:-} d out rc
  [ -n "$f" ] && [ -r "$f" ] || { echo "set WP6_SV_V6_FILE to your defective step script (.sh) or contract (.tsv)"; return 2; }
  d=$(mktemp -d); git ls-files -z | tar --null -cf - -T - | tar -xf - -C "$d"
  case "$f" in *.tsv) cp "$f" "$d/docs/validation/contracts/owner-v6.tsv";; *) cp "$f" "$d/scripts/steps/owner-v6.sh";; esac
  out=$(cd "$d" && bash scripts/evidence-lint.sh 2>&1); rc=$?; rm -rf "$d"
  grep -oE 'owner-v6\.(sh|tsv):\[E[0-9] [^]]*\]' <<<"$out"
  [ $rc = 1 ] && grep -q 'owner-v6\.' <<<"$out" && echo "V6 refused"; }

start(){ # MODE: preconditions, state, contract, bind to main HEAD
  ev_pre repository-root -- test -f stacks/40-landing-zones/main.tf
  ev_pre stage-a-merged -- test -f scripts/lib/evidence.sh
  ev_pre on-main -- bash -c '[ "$(git branch --show-current)" = main ]'
  ev_pre main-is-origin -- bash -c 'git fetch -q origin && [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ]'
  ev_pre tree-clean -- bash -c 'u=$(git status --porcelain); [ -z "$u" ] || { echo "$u"; exit 1; }'
  ev_pre gh-signed-in -- gh api user --jq .login
  ev_pre_end || exit 1
  if ! state_init "$HOME/wp6-assure-a-verify.env" resume 2> /dev/null; then
    state_init "$HOME/wp6-assure-a-verify.env" new || stop "state"; st SV_MAIN "$(git rev-parse HEAD)"; fi
  [ "$(git rev-parse HEAD)" = "$SV_MAIN" ] || stop "main moved since the first verify mode ($SV_MAIN); start again with a new state file"
  ev_contract docs/validation/contracts/wp6-assure-a-verify.tsv "$1" || stop "contract"; mkdir -p "$EV_RUNDIR/in"
  ev_bind "$SV_MAIN" || stop "bind"; }

# Stage B (B-1, BV3): scripts/steps/wp6-assure-b-verify.sh sources this file for sa_merge_facts and v5 only
[ -z "${WP6_SV_FUNCS_ONLY:-}" ] || { return 0 2> /dev/null || { echo "STOP: WP6_SV_FUNCS_ONLY is only for sourcing this file"; exit 2; }; }
case "$MODE" in
v1)
  start v1
  ev_verify V1 -- v1
  ev_done STAGEA_VERIFY_V1;;
v2)
  start v2
  SV_MERGE=$(git log --diff-filter=A --format=%H -1 -- scripts/lib/evidence.sh); st SV_MERGE "$SV_MERGE"; st SV_PARENT "$(git rev-parse "$SV_MERGE^")"
  echo "  Stage A merge commit (added scripts/lib/evidence.sh): $SV_MERGE, parent $SV_PARENT"
  runs=$(gh_runs_for "$SV_MERGE") || runs=unreadable
  jq -c '[.[] | select(.event == "push")]' <<<"$runs" > "$(W runs.json)" 2> /dev/null || echo unreadable > "$(W runs.json)"
  ev_verify V2R "$(W runs.json)"
  SV_RUN=$(gh_run_pick "$runs" push 2> /dev/null); st SV_RUN "${SV_RUN:-none}"
  v2_region || echo "::ev-unreadable" > "$(W v2.region)"
  ev_verify V2A -- v2_judge SA_V2A "$F9"
  ev_verify V2B -- v2_judge SA_V2B "$SV_MERGE"
  ev_verify V2C -- v2_judge SA_V2C "$SV_PARENT"
  ev_done STAGEA_VERIFY_V2;;
v3)
  start v3
  ev_verify V3A -- v3a; a=$?
  ev_verify V3B -- v3b; b=$?
  ev_verify V3C -- v3c; c=$?
  if [ "$a$b$c" != 000 ]; then echo "V3-pre did not pass: nothing dispatched"; ev_done STAGEA_VERIFY_V3; exit $?; fi
  if [ "${WP6_SV_V3_GO:-}" != dispatch ]; then echo "V3-pre passed. To dispatch, re-run with WP6_SV_V3_GO=dispatch (owner go). Nothing dispatched."; ev_done STAGEA_VERIFY_V3; exit $?; fi
  T0=$(date -u +%FT%TZ); echo "== dispatch at $T0. REJECT any Review deployments request."
  gh workflow run "${WF##*/}" -R "$R" --ref main || stop "dispatch refused"
  runs=$(gh_runs_for "$SV_MAIN") || runs=unreadable
  for _ in $(seq 1 18); do jq -e '[.[] | select(.event == "workflow_dispatch")] | length > 0' > /dev/null 2>&1 <<<"$runs" && break; sleep 10; runs=$(gh_runs_for "$SV_MAIN") || runs=unreadable; done
  jq -c '[.[] | select(.event == "workflow_dispatch")]' <<<"$runs" > "$(W runs.json)" 2> /dev/null || echo unreadable > "$(W runs.json)"
  ev_verify V3R "$(W runs.json)"
  run=$(gh_run_pick "$runs" workflow_dispatch 2> /dev/null); st SV_DISPATCH_RUN "${run:-none}"
  ev_verify V3W -- v3watch "$run" "$T0"
  ra=$(att_of "$run") || ra=""
  gh_jobs "$run" "${ra:-0}" > "$(W jobs.json)" || echo '{}' > "$(W jobs.json)"; ev_verify V3J "$(W jobs.json)"
  if j=$(gh_job_id "$run" selftest "${ra:-0}") && gh_log "$j" "$(W v3.log)"; then gh_log_region "$(W v3.log)" 'bash scripts/exemption-diff.sh' > "$(W v3.region)" || echo "::ev-unreadable" > "$(W v3.region)"
  else echo "::ev-unreadable" > "$(W v3.region)"; fi
  ev_verify V3X "$(W v3.region)"
  ev_verify V3N -- ev_judge SA_V3N evidence "control=exemption-diff;base=$SV_MAIN;head=$SV_MAIN;result=PASS" "$(W v3.region)" "$SV_MAIN"
  ev_done STAGEA_VERIFY_V3;;
v4)
  start v4
  ev_verify V4 -- v4
  ev_done STAGEA_VERIFY_V4;;
v5)
  start v5
  ev_verify V5 -- v5
  ev_done STAGEA_VERIFY_V5;;
v6)
  start v6
  ev_verify V6 -- v6
  ev_done STAGEA_VERIFY_V6;;
report)
  start report
  ev_revalidate v1,v2,v3,v4,v5
  ev_done STAGEA_VERIFY;;
*) stop "usage: bash scripts/steps/wp6-assure-a-verify.sh v1|v2|v3|v4|v5|v6|report (v3 dispatch needs WP6_SV_V3_GO=dispatch)";;
esac
