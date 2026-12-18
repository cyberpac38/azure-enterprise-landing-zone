#!/usr/bin/env bash
# WP6 engineering assurance Stage A: deliver the evidence-contract framework (ADR-0006, register F-051, F-052, F-053) and
# finish ONLY through the shared completion gate: every row of docs/validation/contracts/wp6-assure-a.tsv is verified from
# evidence this script retrieves, and ev_done alone prints the token. CI success is never read as evidence.
#   pr          preconditions; branch from 33168f5; the 43 package files (files.list) and nothing else; local rows P1, P2,
#               P9, NC3 (stop before push unless all PASS); commit, push, PR; CI rows P3-P6, P11, P12, NC1, NC2; validators
#               P7, P8; P10. Then ev_done STAGEA_PR. Never merges.
#   update      after an owner-reviewed fix: re-copy the package onto the open PR (the branch diff must still be exactly the
#               43 files), commit, push, all pr rows again for the new head.
#   revalidate  after an OPEN validator or PR state: same head and CI run; P7, P8, P10 again; no commit. Rows already PASS
#               for this head are taken from the ledger (age limit LZ_MAX_AGE_SECONDS).
#   merge       ONLY with WP6_SA_GO=merge-<PR> (the owner's authorization) and after STAGEA_PR_DONE for the reviewed head:
#               squash merge at that head; the push run needs the owner's 4 production approvals, which can only run the
#               compare (rows M3, P12: the apply step runs only on a compared plan, and no plan changed); M1-M7, NC4; then
#               ev_done STAGEA_MERGE.
# Files: the 43 in files.list (26 created, 17 modified), copied from the package; nothing deleted.
# Local: state $HOME/wp6-assure-a.env (scripts/lib/step-state.sh); evidence $HOME/lz-evidence/wp6-assure-a/ (ledger,
#   runs/<run>/ read-only after ev_done, transcripts/<mode>-<run>.txt never overwritten).
# Azure: reads only (validators). GitHub: reads, 1 branch, 1 PR, commits on that branch, 1 squash merge (merge mode only).
# Rollback: before merge close the PR and delete the branch. After merge a revert PR removes controls: it needs a new
#   register finding and the owner's approval (F-050 rule, ADR-0006).
# Security: all output masked for GUIDs, emails and phone numbers at the outermost pipe (F-026, F-035).
set -uo pipefail
PKG=$(cd "$(dirname "$0")" && pwd)
if [ -z "${WP6_SA_INNER:-}" ]; then
  EV_ROOT=$PKG/files
  # shellcheck source=scripts/lib/evidence.sh
  . "$PKG/files/scripts/lib/evidence.sh" || { echo "STOP: package library missing ($PKG/files)"; exit 1; }
  m=${1:-usage}; [[ "$m" =~ ^[a-z][a-z-]*$ ]] || m=usage
  EV_RUN=$(date -u +%Y%m%dT%H%M%SZ)-$$; export EV_RUN   # set here: ev_transcript runs in $( ), so its own assignment never reaches this shell
  TR=$(ev_transcript wp6-assure-a "$m") || exit 1
  WP6_SA_INNER=1 EV_RUN=$EV_RUN TR=$TR bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee -a "$TR"
  rc=${PIPESTATUS[0]}; chmod a-w "$TR" 2> /dev/null; echo "transcript (read-only): $TR"; exit "$rc"
fi
# shellcheck disable=SC2034  # EV_ROOT is read by the sourced library (ev_conf)
EV_ROOT=$PKG/files
# shellcheck source=scripts/lib/evidence.sh
. "$PKG/files/scripts/lib/evidence.sh"
# shellcheck source=scripts/lib/gh-lookups.sh
. "$PKG/files/scripts/lib/gh-lookups.sh"
MODE=${1:-}; R=$(ev_conf LZ_REPO); BR=feat/wp6-assure-a-evidence-contracts
BASE=33168f5016164e3d18d95d009b38a77e313cc950       # main after B-0 (F-039 closed)
F9=f9dbdca94d6d7f92e08022d80100ce267fdd8a93         # a wrong base, for NC1 and the verify script's V2A
E33=e33c66c6d74051696faed7961a584f3f01f93146        # head of run 49862058579 (pre-Stage-A, no record)
OLD_RUN=49862058579; OLD_ATT=1; NJUST=52
STACKS="00-bootstrap 10-management 20-alz-core 30-connectivity 40-landing-zones"
# the 21 evidence-lint exemptions approved by the owner (A-2, 2026-12-17; final package section 6). Not read from the TSV:
# P9 compares the TSV with this list, so a changed list is a FAIL, not a new expectation.
APPROVED="wp6-f039 wp6-step0 wp6-step0b wp6-step0c wp6-step1 wp6-step2 wp6-step2r wp6-step3a wp6-step3b-diag wp6-step3b
wp6-step3c wp6-step4 wp6-step4a wp6-step5 wp6-step5a wp6-step5d wp6-step5e wp6-step5f1 wp6-step6 wp6-step6a wp6-step6s"
# fixture | run | attempt | commit | jobs (comma list) for P11: every stored line must occur in the live log of that run
# ATTEMPT, read from the job the API reports with exactly that attempt and commit (S-16: 49360257497 and 49645213751 were
# re-run and their failure lines exist only in attempt 1; owner check 2026-12-18 18:49Z). Attempts and commits below
# were read from GitHub by the owner on 2026-12-18 (19:14Z: all 6 fixture jobs are attempt 1 at these commits; 49360257497 and 49645213751 also have a successful attempt 2), not assumed.
FIXTURES="apply-49360257497.log|49360257497|1|bb78aae539312e3c7556d3ba5116edfb58945d52|apply (20-alz-core)
changes-50130578570.log|50130578570|1|85d2416406e347b4f07fbbf53632c30f2589fae1|changes
f024-49643402510.log|49643402510|1|fe4c927d344289cb4725f763b567eaa63e2a31a6|plan (40-landing-zones)
f024-49645213751.log|49645213751|1|9c5e05bbf0344cb3a35355acaf14faf171971262|plan (40-landing-zones)
selftest-49862058579.log|49862058579|1|e33c66c6d74051696faed7961a584f3f01f93146|selftest
selftest-50155510397.log|50155510397|1|9ba265d5bd8dfb6ca843bfb884c0a1e47a595982|changes,selftest"
AID=anthropic.com  # split so that this tracked file holds no email address (P15c)
TRAILER="Co-Authored-By: Claude Opus 5.5 <noreply@${AID}>
Claude-Session: https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF"
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 120 az "$@" < /dev/null; }
. scripts/lib/step-state.sh 2> /dev/null || stop "run from the repository root (scripts/lib/step-state.sh)"
. scripts/lib/az-lookups.sh 2> /dev/null || stop "scripts/lib/az-lookups.sh missing"
st(){ state_set "$1" "$2" || stop "cannot record $1 in the state file"; }
gate(){ echo "== completion gate"; ev_done "$1"; exit $?; }   # after the contract is loaded, the only way this script ends
need_pass(){ # ROW-RESULT LABEL: stop through the gate (never a bare stop) when a row is not PASS
  [ "$1" = 0 ] && return 0; echo "  $2 is not PASS: no further step"; gate "$3"; }
W(){ printf '%s' "$EV_RUNDIR/in/$1"; }   # input files kept with the run

# ---- preconditions (each reported by name: ev_pre, B-0 D2)
pre_common(){
  ev_pre repository-root -- test -f stacks/40-landing-zones/main.tf
  ev_pre package-checksums -- bash -c 'cd "$1/files" && sha256sum -c --quiet ../files.sha256' _ "$PKG"
  ev_pre package-script-equals-its-copy -- cmp -s "$PKG/wp6-assure-a.sh" "$PKG/files/scripts/steps/wp6-assure-a.sh"
  ev_pre package-43-files -- bash -c '[ "$(grep -c . "$1/files.list")" = 43 ] && [ "$(grep -c "^A " "$1/files.list")" = 26 ]' _ "$PKG"
  ev_pre gh-signed-in -- gh api user --jq .login
  ev_pre ruleset-no-bypass -- bash -c '[ "$(gh api "repos/$1/rulesets/28234009" --jq ".bypass_actors | length")" = 0 ]' _ "$R"
  ev_pre az-signed-in -- az account show --query name -o tsv
  ev_pre elevation-off -- bash -c '. scripts/lib/az-lookups.sh; s=$(lz_elevation_state); echo "elevation: $s"; [ "$s" = off ]'; }
pre_tree_clean(){ ev_pre tree-clean -- bash -c 'u=$(git status --porcelain); [ -z "$u" ] || { echo "$u"; exit 1; }'; }

# ---- the work of each row (each prints what it checked; ev_verify keeps the output as the row's artifact)
copy_files(){ local s p; while read -r s p; do [ -n "$p" ] || continue; mkdir -p "$(dirname "$p")"; cp "$PKG/files/$p" "$p" || return 1
    case "$p" in scripts/steps/*.sh) chmod +x "$p";; esac; done < "$PKG/files.list"; }
stage_list(){ # stage exactly the 43 listed paths. -f: the 6 fixtures end in .log, which .gitignore ignores (*.log); a
  # plain "git add -A" would leave them out silently. Anything else changed or untracked afterwards is a stop.
  local u; cut -d' ' -f2 "$PKG/files.list" | xargs git add -f -- || return 1
  u=$(git status --porcelain | grep -vE '^[AM]  ' || true); [ -z "$u" ] || { echo "unexpected changes outside the list: $u"; return 1; }; }
branch_diff_is_list(){ # the branch diff against BASE is exactly files.list (name and A/M status)
  local got want; got=$(git diff --name-status "$BASE" HEAD | awk '{print $1, $2}' | LC_ALL=C sort)
  want=$(awk '{print $1, $2}' "$PKG/files.list" | LC_ALL=C sort)
  if [ "$got" = "$want" ]; then echo "branch diff = files.list (43 files: 26 A, 17 M)"; return 0; fi
  diff <(echo "$want") <(echo "$got") | sed 's/^/  /'; echo "branch diff differs from files.list"; return 1; }
suites(){ # P1: every local check and self-test on the committed tree; plan-tools prints "N/N passed", labelled here
  local f t o rc bad=0
  for f in scripts/*.sh scripts/lib/*.sh scripts/tests/*.sh scripts/steps/*.sh; do bash -n "$f" || { echo "FAIL  syntax $f"; bad=1; }; done
  for t in "scripts/register-check.sh" "scripts/tests/register-check.test.sh" "scripts/step-lint.sh" "scripts/tests/step-lint.test.sh" \
    "scripts/rehearsal-check.sh" "scripts/tests/rehearsal-check.test.sh" "scripts/tests/ci-names.test.sh" "scripts/lookup-lint.sh" \
    "scripts/tests/lookup-lint.test.sh" "scripts/tests/az-lookups.test.sh" "scripts/state-lint.sh" "scripts/tests/state-lint.test.sh" \
    "scripts/tests/step-state.test.sh" "scripts/tests/exemption-diff.test.sh" "scripts/evidence-lint.sh" "scripts/tests/evidence.test.sh" \
    "scripts/tests/evidence-lint.test.sh" "scripts/tests/gh-lookups.test.sh"; do
    o=$(bash "$t" 2>&1); rc=$?; grep -E '^(PASS|FAIL|ok    \[mutant\]|ok    mutant|EVIDENCE) ' <<<"$o"; [ $rc = 0 ] || { echo "FAIL  $t exit $rc"; bad=1; }; done
  o=$(EVENT=local bash scripts/exemption-diff.sh "$BASE" 2>&1); rc=$?; echo "$o"; [ $rc = 0 ] || bad=1
  o=$(bash scripts/tests/plan-tools.test.sh 2>&1); rc=$?; t=$(tail -1 <<<"$o")
  if [ $rc = 0 ] && [[ "$t" =~ ^([0-9]+)/([0-9]+)\ passed$ ]] && [ "${BASH_REMATCH[1]}" = "${BASH_REMATCH[2]}" ]; then echo "PASS  plan-tools self-test: $t"
  else echo "FAIL  plan-tools self-test: exit $rc, $t"; bad=1; fi
  return $bad; }
inventory(){ # P9 / M7: evidence-lint exemptions = the approved 21 paths exactly; one justification row per exemption row
  local got want nj d
  got=$(awk -F'\t' 'NR > 1 && $1 == "evidence-lint" {print $2 " " $3}' docs/validation/lint-exemptions.tsv | LC_ALL=C sort)
  want=$(for s in $APPROVED; do echo "scripts/steps/$s.sh F-052"; done | LC_ALL=C sort)
  nj=$(tail -n +2 docs/validation/exemption-justifications.tsv | grep -c .)
  d=$(comm -3 <(tail -n +2 docs/validation/lint-exemptions.tsv | grep . | LC_ALL=C sort) <(tail -n +2 docs/validation/exemption-justifications.tsv | grep . | cut -f1-3 | LC_ALL=C sort))
  [ "$got" = "$want" ] || { diff <(echo "$want") <(echo "$got") | sed 's/^/  /'; echo "exempt inventory differs from the approved list"; return 1; }
  echo "exempt inventory = approved list ($(grep -c . <<<"$got") paths)"
  [ "$nj" = "$NJUST" ] && [ -z "$d" ] || { echo "justification rows $nj (want $NJUST), unmatched: ${d:-none}"; return 1; }
  echo "justification rows $nj, one per exemption row"; }
counts(){ # independent scope counts on the committed tree (not taken from the lints' own output)
  ex(){ awk -F'\t' -v l="$1" 'NR > 1 && $1 == l {print $2}' docs/validation/lint-exemptions.tsv; }
  SC_STEP=$(find scripts/steps -maxdepth 1 -name '*.sh' | grep -c .)
  SC_LOOK=$(printf '%s\n' scripts/*.sh scripts/lib/*.sh scripts/steps/*.sh | grep -vxE 'scripts/lib/az-lookups.sh|scripts/lookup-lint.sh' | grep -vxFf <(ex lookup-lint) | grep -c .)
  SC_STATE=$(printf '%s\n' scripts/*.sh scripts/lib/*.sh scripts/steps/*.sh | grep -vxE 'scripts/lib/step-state.sh|scripts/state-lint.sh' | grep -vxFf <(ex state-lint) | grep -c .)
  SC_EVID=$(find scripts/steps -maxdepth 1 -name '*.sh' | sed 's|^\./||' | grep -vxFf <(ex evidence-lint) | grep -c .); }
mergeable(){ local s=""; for _ in $(seq 1 24); do s=$(gh_pr_state "$1") || s=""; [[ "$s" == *"mergeable_state=unknown"* ]] || [ -z "$s" ] || break; sleep 5; done
  echo "PR #$1 ${s:-unreadable}"; [ -n "$s" ] || return 2; [[ " $s " == *" head=$2 "* ]] || { echo "PR head is not $2"; return 1; }
  [[ " $s " == *" mergeable_state=clean "* ]]; }
regions(){ # JOBLOG OUT MARK...: the output regions of the steps holding each MARK, concatenated
  local l=$1 o=$2 m; shift 2; : > "$o"
  for m in "$@"; do gh_log_region "$l" "$m" >> "$o" || echo "::ev-unreadable region [$m]" >> "$o"; done; }
plans(){ # RUN OUT: "::ev-section <stack>" + the plan step's output, for each of the 5 plan jobs
  local run=$1 o=$2 s j; : > "$o"
  for s in $STACKS; do echo "::ev-section $s" >> "$o"
    if j=$(gh_job_id "$run" "plan ($s)") && gh_log "$j" "$o.$s"; then gh_log_region "$o.$s" 'terraform plan -lock=false' >> "$o" || echo "::ev-unreadable plan step of $s" >> "$o"
    else echo "::ev-unreadable job plan ($s)" >> "$o"; fi; done; }
fixtures(){ # P11
  local f run att sha jobs j n=0 cmp=0 bad=0 opn=0 got miss idf l all
  while IFS='|' read -r f run att sha jobs; do [ -n "$f" ] || continue; n=$((n + 1)); all=$(W "fx-$run-$n"); : > "$all"; got=0; miss=0; idf=0
    grep -q "^#fixture: run $run attempt $att commit $sha " "scripts/tests/fixtures/rendered/$f" \
      || { echo "  $f: header does not name run $run attempt $att commit $sha (OPEN: identity not established)"; opn=1; continue; }
    IFS=',' read -ra js <<<"$jobs"
    for j in "${js[@]}"; do
      if ! l=$(gh_job_bound "$run" "$j" "$att" "$sha" 2> "$all.why"); then echo "  $f: $(cat "$all.why") (OPEN)"; idf=1; continue; fi
      if gh_log "$l" "$all.part"; then ev_mask < "$all.part" >> "$all"; got=$((got + 1)); fi; done
    [ "$idf" = 0 ] || { opn=1; continue; }   # identity not established: never compared
    # every job log of the bound attempt must be read; an empty or unreadable log is OPEN, never counted (S-17: it was
    # counted as "pasted-source", so a failed read passed as checked)
    [ "$got" = "${#js[@]}" ] || { echo "  $f: only $got of ${#js[@]} job logs readable in run $run attempt $att (OPEN)"; opn=1; continue; }
    while IFS= read -r l; do case "$l" in '#fixture:'*|'##[group]'*|'##[endgroup]'*|'') continue;; esac
      l=$(gh_norm <<<"$l"); grep -qF -- "$l" "$all" || { echo "  fixture line not found: $f: ${l:0:140}"; miss=$((miss + 1)); }
    done < "scripts/tests/fixtures/rendered/$f"
    [ "$miss" = 0 ] && { echo "  $f: every stored line found in run $run attempt $att"; cmp=$((cmp + 1)); } || bad=1; done <<<"$FIXTURES"
  echo "fixtures: $cmp of $n checked (each compared line by line with its bound job log)"
  [ $bad = 0 ] || return 1; [ $opn = 0 ] || return 2; [ "$cmp" = 6 ]; }
jobblock(){ awk -v j="  $1:" '$0 == j {p = 1; print; next} p && /^  [a-z][a-z-]*:$/ {exit} p' .github/workflows/terraform-ci.yml; }
barriers(){ # P12 / M7 (item 8): the workflow text that makes plan jobs read-only and approvals unable to change resources
  local pl ap n=0 k=0
  # shellcheck disable=SC2034  # pl is read inside the eval'd checks below
  pl=$(jobblock plan)
  # shellcheck disable=SC2034  # ap is read inside the eval'd checks below
  ap=$(jobblock apply)
  chk(){ n=$((n + 1)); if eval "$2"; then k=$((k + 1)); echo "  ok    B$n $1"; else echo "  FAIL  B$n $1"; fi; }
  chk "workflow default permissions are empty" 'grep -qx "permissions: {}" .github/workflows/terraform-ci.yml'
  chk "plan runs only on a pull_request from this repository" 'grep -qF "github.event_name == '"'"'pull_request'"'"' &&" <<<"$pl" && grep -qF "github.event.pull_request.head.repo.full_name == github.repository" <<<"$pl"'
  chk "plan has no environment and only contents: read and id-token: write" '! grep -q "environment:" <<<"$pl" && [ "$(awk "/^    permissions:/{p=1;next} p && /^      /{print; next} p{exit}" <<<"$pl" | tr -d " " | paste -sd,)" = "contents:read,id-token:write" ]'
  chk "plan signs in as the plan identity only" '[ "$(grep -c "ARM_CLIENT_ID: \${{ secrets.AZURE_CLIENT_ID_PLAN }}" <<<"$pl")" = 1 ] && ! grep -q AZURE_CLIENT_ID_APPLY <<<"$pl"'
  chk "plan uses -lock=false and contains no terraform apply" 'grep -q "terraform plan -lock=false" <<<"$pl" && ! grep -q "terraform apply" <<<"$pl"'
  chk "plan deletes the plan file on its success path and uploads only the ID-free summary" 'grep -qxE " *rm -f tfplan plan.log" <<<"$pl" && [ "$(grep -c "uses: actions/upload-artifact" <<<"$pl")" = 1 ] && grep -q "path: \${{ runner.temp }}/plan-summary-" <<<"$pl"'
  chk "apply runs only on push to main after selftest and static, in environment production" 'grep -qF "github.event_name == '"'"'push'"'"' &&" <<<"$ap" && grep -qF "github.ref == '"'"'refs/heads/main'"'"' &&" <<<"$ap" && grep -qx "    environment: production" <<<"$ap"'
  chk "apply applies only a plan that equals the reviewed one (rc 2 after plan-compare)" 'grep -qF "if: steps.compare.outputs.rc == '"'"'2'"'"'" <<<"$ap" && awk "/plan-compare.sh/{c=NR} /rc=\\\$rc.*GITHUB_OUTPUT/{o=NR} END{exit !(c && o && c < o)}" <<<"$ap" && grep -q "terraform apply -input=false -no-color tfplan" <<<"$ap"'
  chk "apply signs in as the apply identity; plan-compare refuses a difference" 'grep -q "ARM_CLIENT_ID: \${{ secrets.AZURE_CLIENT_ID_APPLY }}" <<<"$ap" && grep -q "Not applying" scripts/plan-compare.sh'
  echo "safety barriers: $k of $n hold"; [ "$k" = 9 ] && [ "$n" = 9 ]; }
old_region(){ # the exemption-diff step region of the real pre-Stage-A run; proves the log was read (its PASS line)
  local j; j=$(gh_job_bound "$OLD_RUN" selftest "$OLD_ATT" "$E33") || { echo "run $OLD_RUN attempt $OLD_ATT selftest job not bound"; return 2; }
  gh_log "$j" "$(W old.log)" || return 2
  gh_log_region "$(W old.log)" 'bash scripts/exemption-diff.sh' > "$(W old.region)" || return 2
  grep -q '^PASS  exemption-diff: 31 exemptions added since f9dbdca' "$(W old.region)" || { echo "old PASS line not found: log not read as expected"; return 2; }
  echo "run $OLD_RUN read: its exemption-diff step printed PASS and no EVIDENCE record"; }

# ---- pr rows from the push on (shared by pr and update)
ci_rows(){ # HEAD
  local h=$1 runs run c
  echo "== CI: one terraform-ci pull_request run for $h (its conclusion is not evidence)"
  runs=$(gh_runs_for "$h") || runs='unreadable'; printf '%s\n' "$runs" > "$(W runs.json)"
  run=$(gh_run_pick "$runs" pull_request 2> /dev/null)
  ev_verify P3 "$(W runs.json)"; need_pass $? P3 STAGEA_PR
  st SA_RUN "$run"; echo "  run $run"
  c=$(gh_watch "$run" 5400); echo "  run status: $c"
  gh_jobs "$run" > "$(W jobs.json)" || echo '{}' > "$(W jobs.json)"
  if j=$(gh_job_id "$run" selftest) && gh_log "$j" "$(W selftest.log)"; then
    regions "$(W selftest.log)" "$(W p4.txt)" 'bash scripts/exemption-diff.sh'
    regions "$(W selftest.log)" "$(W p6.txt)" 'bash scripts/step-lint.sh' 'bash scripts/lookup-lint.sh' 'bash scripts/state-lint.sh' 'bash scripts/evidence-lint.sh'
  else echo "::ev-unreadable selftest log" | tee "$(W p4.txt)" > "$(W p6.txt)"; fi
  ev_verify P4 "$(W p4.txt)"
  plans "$run" "$(W p5.txt)"; ev_verify P5 "$(W p5.txt)"
  counts; st SA_N_STEP "$SC_STEP"; st SA_N_LOOKUP "$SC_LOOK"; st SA_N_STATE "$SC_STATE"; st SA_N_EVID "$SC_EVID"
  echo "  scope counts on the committed tree: step $SC_STEP, lookup $SC_LOOK, state $SC_STATE, evidence $SC_EVID"
  ev_verify P6 "$(W p6.txt)"
  ev_verify P11 -- fixtures
  ev_verify P12 -- barriers
  ev_verify NC1 -- ev_judge SA_NC1 evidence "control=exemption-diff;event=pull_request;base=$F9;head=$h;added=21;result=PASS" "$(W p4.txt)"
  ev_verify NC2 -- nc2
  echo "== validators on the branch (about 40 minutes; OPEN is inconclusive, use revalidate)"
  ev_verify P7 -- bash scripts/platform-validate.sh
  ev_verify P8 -- bash scripts/wp5-validate.sh
  ev_verify P10 -- mergeable "$SA_PR" "$h"; }
nc2(){ old_region || return 3; ev_judge SA_NC2 evidence "control=exemption-diff;event=push;base=$F9;head=$E33;result=PASS" "$(W old.region)"; }
main_checks(){ local a b c d; bash scripts/state-lint.sh; a=$?; bash scripts/evidence-lint.sh; b=$?; inventory; c=$?; barriers; d=$?
  [ "$a$b$c$d" = 0000 ]; }
local_rows(){ # P1, P2, P9, NC3 on the committed tree; stop through the gate before push unless all PASS
  local r=0
  echo "== local rows on the committed tree (P1 runs every suite, including the 13 mutants; about 3 minutes)"
  ev_verify P1 -- suites || r=1
  ev_verify P2 "$EV_RUNDIR/P1.1.out" || r=1
  ev_verify P9 -- inventory || r=1
  ev_verify NC3 -- env EVIDENCE_LINT_NO_EXEMPT=1 bash scripts/evidence-lint.sh || r=1
  need_pass $r "a local row" STAGEA_PR; }

case "$MODE" in
pr)
  echo "== 0 preconditions (each reported by name)"
  pre_common; pre_tree_clean
  ev_pre state-absent -- state_init "$HOME/wp6-assure-a.env" absent
  ev_pre main-at-base -- bash -c 'git fetch -q origin && [ "$(git rev-parse origin/main)" = "$1" ]' _ "$BASE"
  ev_pre branch-absent -- bash -c '! git rev-parse -q --verify "refs/heads/$1" > /dev/null && [ -z "$(git ls-remote --heads origin "$1")" ]' _ "$BR"
  ev_pre_end || exit 1
  echo "== 1 branch from $BASE, the 43 package files"
  git switch -q main || stop "cannot switch to main"; git merge -q --ff-only origin/main || stop "cannot update main"
  git switch -q -c "$BR" || stop "cannot create $BR"
  copy_files || stop "copy failed"
  stage_list || stop "git add failed"
  git -c core.hooksPath=/dev/null commit -q -m "feat(wp6): engineering assurance Stage A, evidence contracts and the completion gate (F-051, F-052)" \
    -m "Every new step script finishes through scripts/lib/evidence.sh ev_done over a reviewed contract (docs/validation/contracts/); CI success is never evidence. Comparison controls and lints print EVIDENCE records (base, head, counts); a dispatch exemption-diff is NOT_APPLICABLE and satisfies no mandatory row. evidence-lint E1-E7 in CI; the 21 earlier step scripts are exempt under F-052, each with a justification row. ADR-0006 (Proposed), WP6-LL-002, F-051 planned, F-052 accepted, F-053 planned. No stack change; 5 plans must show No changes; the 4 apply jobs can only compare." \
    -m "$TRAILER" || stop "commit failed"
  H=$(git rev-parse HEAD)
  ev_contract docs/validation/contracts/wp6-assure-a.tsv pr || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$H" || stop "bind"
  state_init "$HOME/wp6-assure-a.env" new || stop "cannot create the state file"; st SA_BASE "$BASE"; st SA_HEAD "$H"
  branch_diff_is_list || gate STAGEA_PR
  local_rows
  echo "== 2 push, PR"
  git push -q -u origin "$BR" || gate STAGEA_PR
  BODY=$(cat <<'MD'
<!-- claude-projects-attribution -->
_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_

## WP6 engineering assurance Stage A: evidence contracts and the completion gate. No Azure change

- `scripts/lib/evidence.sh`: contracts, ledger, `ev_done` (every row re-evaluated from its kept artifact; only all-PASS prints the token). PASS / FAIL / OPEN / NOT_APPLICABLE as in ADR-0006.
- `scripts/lib/gh-lookups.sh`: the only place step scripts read runs, jobs and rendered job logs.
- `scripts/evidence-lint.sh` E1-E7 in the CI selftest; 21 earlier step scripts exempt under F-052, one justification row each (52 rows).
- EVIDENCE records from exemption-diff (event, base, head, counts; dispatch NOT_APPLICABLE; base = head FAIL), plan-compare, the lints (scanned > 0) and register-check.
- Contracts: `docs/validation/contracts/` (this stage, its independent verification V1-V6, bootstrap BS1-BS7).
- Register: F-051 planned (closes in Stage R), F-052 accepted (exemption boundary), F-053 planned (Stage E). ADR-0006 Proposed, WP6-LL-002.

43 files (26 created, 17 modified), the exact list reviewed by the owner. The workflow change plans all 5 stacks: each must show "No changes". The 4 apply jobs on merge can only compare (a plan that differs from the reviewed one is refused; an empty one has nothing to apply).

Bootstrap: Stage A is first checked by its own gate (BS1-BS7) and then by the owner's independent verification (V1-V5).

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF
MD
)
  url=$(gh pr create -R "$R" --base main --head "$BR" --title "feat(wp6): engineering assurance Stage A, evidence contracts and the completion gate" --body "$BODY") || gate STAGEA_PR
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || gate STAGEA_PR
  st SA_PR "$n"; echo "PR #$n $url"
  ci_rows "$H"
  gate STAGEA_PR;;
update)
  echo "== 0 preconditions (each reported by name)"
  pre_common
  ev_pre state-file -- state_init "$HOME/wp6-assure-a.env" resume
  ev_pre_end || exit 1
  state_init "$HOME/wp6-assure-a.env" resume || stop "state"
  ev_require_state SA_PR SA_HEAD; ev_forbid_state SA_MERGE
  ev_pre on-branch-at-head -- bash -c '[ "$(git branch --show-current)" = "$1" ] && [ "$(git rev-parse HEAD)" = "$2" ]' _ "$BR" "$SA_HEAD"
  ev_pre pr-open-at-head -- bash -c '. "$1"; . "$2"; s=$(gh_pr_state "$3"); echo "$s"; [[ " $s " == *" state=open head=$4 "* ]]' _ "$PKG/files/scripts/lib/evidence.sh" "$PKG/files/scripts/lib/gh-lookups.sh" "$SA_PR" "$SA_HEAD"
  pre_tree_clean; ev_pre_end || exit 1
  copy_files || stop "copy failed"
  stage_list || stop "git add failed"
  if git diff --cached --quiet; then stop "the package holds no change for the branch (nothing to update)"; fi
  git diff --cached --stat | sed 's/^/  /'
  git -c core.hooksPath=/dev/null commit -q -m "fix(wp6): Stage A update after owner review" -m "$TRAILER" || stop "commit failed"
  H=$(git rev-parse HEAD)
  ev_contract docs/validation/contracts/wp6-assure-a.tsv update || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$H" || stop "bind"
  st SA_HEAD "$H"
  branch_diff_is_list || gate STAGEA_PR
  local_rows
  git push -q origin "$BR" || gate STAGEA_PR
  ci_rows "$H"
  gate STAGEA_PR;;
revalidate)
  echo "== 0 preconditions (same reviewed head; no commit)"
  pre_common
  ev_pre state-file -- state_init "$HOME/wp6-assure-a.env" resume
  ev_pre_end || exit 1
  state_init "$HOME/wp6-assure-a.env" resume || stop "state"
  ev_require_state SA_PR SA_HEAD SA_RUN; ev_forbid_state SA_MERGE
  ev_pre on-branch-at-head -- bash -c '[ "$(git branch --show-current)" = "$1" ] && [ "$(git rev-parse HEAD)" = "$2" ]' _ "$BR" "$SA_HEAD"
  pre_tree_clean; ev_pre_end || exit 1
  ev_contract docs/validation/contracts/wp6-assure-a.tsv revalidate || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$SA_HEAD" || stop "bind"
  ev_revalidate pr,update
  ev_verify P7 -- bash scripts/platform-validate.sh
  ev_verify P8 -- bash scripts/wp5-validate.sh
  ev_verify P10 -- mergeable "$SA_PR" "$SA_HEAD"
  gate STAGEA_PR;;
merge)
  echo "== 0 preconditions (each reported by name)"
  pre_common
  ev_pre state-file -- state_init "$HOME/wp6-assure-a.env" resume
  ev_pre_end || exit 1
  state_init "$HOME/wp6-assure-a.env" resume || stop "state"
  ev_require_state SA_PR SA_HEAD SA_RUN; ev_forbid_state SA_MERGE
  ev_pre owner-authorization -- bash -c '[ "${WP6_SA_GO:-}" = "merge-$1" ] || { echo "set WP6_SA_GO=merge-$1 to authorize the merge"; exit 1; }' _ "$SA_PR"
  ev_pre stagea-pr-done-for-head -- bash -c 'awk -F"\t" -v h="$2" '"'"'$3 == h && $5 == "-done" && $6 == "PASS" && $4 ~ /^(pr|update|revalidate)$/ {f = 1} END {exit !f}'"'"' "$1"' _ "$(_ev_base)/wp6-assure-a/ledger.tsv" "$SA_HEAD"
  ev_pre pr-open-at-head-clean -- bash -c '. "$1"; . "$2"; s=$(gh_pr_state "$3"); echo "$s"; [[ " $s " == *" state=open head=$4 mergeable_state=clean "* ]]' _ "$PKG/files/scripts/lib/evidence.sh" "$PKG/files/scripts/lib/gh-lookups.sh" "$SA_PR" "$SA_HEAD"
  pre_tree_clean; ev_pre_end || exit 1
  ev_contract docs/validation/contracts/wp6-assure-a.tsv merge || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$SA_HEAD" || stop "bind"
  echo "== 1 squash merge at the reviewed head"
  { gh_merge_exact "$SA_PR" "$SA_HEAD" && git switch -q main && git fetch -q origin && git merge -q --ff-only origin/main && echo "merged=true"; } > "$(W m1.txt)" 2>&1
  M=$(git rev-parse HEAD)
  if [ "$(git rev-parse "HEAD^{tree}")" = "$(git rev-parse "$SA_HEAD^{tree}")" ]; then echo "main tree = reviewed head tree ($M)" >> "$(W m1.txt)"; fi
  cat "$(W m1.txt)"; ev_verify M1 "$(W m1.txt)"; need_pass $? M1 STAGEA_MERGE
  st SA_MERGE "$M"; st SA_PARENT "$(git rev-parse "$M^")"
  git branch -q -D "$BR" 2> /dev/null || true
  echo "== 2 push run for $M. Approve the 4 production deployments in GitHub when asked: they can only compare (no plan changed)."
  runs=$(gh_runs_for "$M") || runs='unreadable'; printf '%s\n' "$runs" > "$(W runs.json)"; ev_verify M2 "$(W runs.json)"
  run=$(gh_run_pick "$runs" push 2> /dev/null); st SA_PUSH_RUN "${run:-none}"
  c=$(gh_watch "$run" 7200); echo "  run status: $c (not evidence)"
  gh_jobs "$run" > "$(W jobs.json)" || echo '{}' > "$(W jobs.json)"; ev_verify M3 "$(W jobs.json)"
  if j=$(gh_job_id "$run" selftest) && gh_log "$j" "$(W selftest.log)"; then
    regions "$(W selftest.log)" "$(W m4.txt)" 'bash scripts/exemption-diff.sh'
    regions "$(W selftest.log)" "$(W m5.txt)" 'bash scripts/evidence-lint.sh'
  else echo "::ev-unreadable selftest log" | tee "$(W m4.txt)" > "$(W m5.txt)"; fi
  counts; st SA_N_EVID "$SC_EVID"
  ev_verify M4 "$(W m4.txt)"
  ev_verify M5 "$(W m5.txt)"
  ev_verify NC4 -- ev_judge SA_NC4 evidence "control=exemption-diff;event=push;base=$M;head=$M;added=21;result=PASS" "$(W m4.txt)"
  echo "== 3 main: platform-validate, lints, inventory, safety barriers"
  ev_verify M7 -- main_checks
  ev_verify M6 -- bash scripts/platform-validate.sh
  gate STAGEA_MERGE;;
*) stop "usage: bash wp6-assure-a.sh pr|update|revalidate|merge (merge needs WP6_SA_GO=merge-<PR>)";;
esac
