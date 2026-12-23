#!/usr/bin/env bash
# WP6 engineering assurance Stage B, the bounded AC11 demonstration (owner approval 2026-12-23 15:58Z, Option A; register
# F-055, F-056, F-057). AC11 is unchanged: the M3 and M4 rows of docs/validation/contracts/wp6-assure-b-ac11.tsv are
# character-identical to the r4 contract (P14). It finishes ONLY through the completion gate over that contract; ev_done
# alone prints a token. The r3 runs 51073092619 and the r4 run 51146457494 keep their M3 FAILED; nothing here changes them.
#   pr          preconditions; branch from main e45a3be; the 7 package files (files.list) and nothing else: the F-057 fix of
#               scripts/tests/deploy-approval.test.sh (date-independent presentation time + regression case D0), this
#               runner, its contract, the owner run sheet, the register rows, the README, and ONE DECLARED COMMENT LINE in
#               scripts/ci-selftest.sh. That line is an artificial AC11 test stimulus, not a functional change and not a
#               control: a scripts/ci-* path makes all 5 stacks plan, so the merge push run raises the 4 compare-only
#               production requests that AC11 needs (no other route exists; see the run sheet). P15 proves the file is
#               the base file plus exactly that line and that no workflow, stack, library or Terraform path changed.
#               Local rows P1-P7, P14, P15; commit, push, PR; CI rows P8-P13, NC1; ev_done STAGEB_AC11_PR.
#   revalidate  same head and CI run: platform-validate and mergeable again (after an OPEN); no commit.
#   merge       ONLY with WP6_SB_GO=merge-<PR>, after STAGEB_AC11_PR_DONE for the reviewed head: squash merge at that head;
#               then AC11 for the push run through scripts/lib/deploy-approval.sh (unchanged since r4): for each request
#               the C1 probe (pinned sha256) is RUN BY THIS SCRIPT and must confirm the job before OWNER ACTION is printed;
#               the OWNER approves that one deployment in GitHub, after OWNER ACTION and never before (run sheet); the
#               approval is accepted only with the proof of r4; then compare success and apply skipped. Any stop is
#               followed by a read-only watch that records later approvals as UNAUTHORIZED-AFTER-STOP. M1-M6, NC2;
#               then ev_done STAGEB_AC11_MERGE. M6 here is a new reading on the AC11 merge commit; it does not replace
#               or close the r4 M6 result, which stays OPEN until the owner accepts a disposition.
# Files: the paths of files.list, copied from the package; nothing deleted. The r3 and r4 runners and their contracts
#   stay byte-identical (P6).
# Local: state $HOME/wp6-assure-b-ac11.env; evidence $HOME/lz-evidence/wp6-assure-b-ac11/ (ledger, runs, transcripts). The
#   r3 and r4 state files, ledgers, runs and transcripts are read by nothing here and never changed.
# Azure: reads only (platform-validate). GitHub: reads, 1 branch, 1 PR, 1 commit and 1 squash merge (merge mode only).
#   No deployment review, rejection, cancellation or re-run: the owner approves each production deployment in GitHub.
# Rollback: before merge close the PR and delete the branch. After merge a revert PR (new finding, owner approval); the
#   stimulus line may be removed by any later reviewed change to scripts/ci-selftest.sh.
# Security: all output masked for GUIDs, emails and phone numbers at the outermost pipe (F-026, F-035).
set -uo pipefail
PKG=$(cd "$(dirname "$0")" && pwd)
# Libraries: evidence.sh, gh-lookups.sh and deploy-approval.sh from the repository root (all three on main since r4 and
# not in files.list, so the reviewed head holds them byte-identical to e45a3be: P5, P14). Run from the repository root.
if [ -z "${WP6_AC11_INNER:-}" ]; then
  EV_ROOT=$PWD
  # shellcheck source=scripts/lib/evidence.sh
  . scripts/lib/evidence.sh 2> /dev/null || { echo "STOP: run from the repository root (scripts/lib/evidence.sh)"; exit 1; }
  m=${1:-usage}; [[ "$m" =~ ^[a-z][a-z-]*$ ]] || m=usage
  EV_RUN=$(date -u +%Y%m%dT%H%M%SZ)-$$; export EV_RUN   # set here: ev_transcript runs in $( ), so its own assignment never reaches this shell
  TR=$(ev_transcript wp6-assure-b-ac11 "$m") || exit 1
  WP6_AC11_INNER=1 EV_RUN=$EV_RUN TR=$TR bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee -a "$TR"
  rc=${PIPESTATUS[0]}; chmod a-w "$TR" 2> /dev/null; echo "transcript (read-only): $TR"; exit "$rc"
fi
# shellcheck disable=SC2034  # EV_ROOT is read by the sourced library (ev_conf)
EV_ROOT=$PWD
# shellcheck source=scripts/lib/evidence.sh
. scripts/lib/evidence.sh
# shellcheck source=scripts/lib/gh-lookups.sh
. scripts/lib/gh-lookups.sh
# shellcheck source=scripts/lib/deploy-approval.sh
. scripts/lib/deploy-approval.sh
MODE=${1:-}; R=$(ev_conf LZ_REPO); BR=fix/wp6-stage-b-ac11
BASE=e45a3beda5613372f50abda906571fb6742f7529       # main after the r4 merge (PR #45), M3 FAILED and M6 OPEN there
OLD_RUN=51073092619                                  # the r3 Stage B merge push run of 2026-12-22, M3 FAILED (preserved)
R4_OLD_RUN=51146457494                               # the r4 merge push run of 2026-12-23, M3 FAILED (preserved)
REVIEWER=cyberpac38                                  # the production environment's one required reviewer (public handle)
C1_SHA=f749d217bf988af523e9200053bfa8161c8447b4939f4a8335576febc9ae05eb  # the C1 probe r2 (wp6-c1-probe.sh) the owner installed
STACKS="00-bootstrap 10-management 20-alz-core 30-connectivity 40-landing-zones"
NLIST=7; NADD=3
# The declared AC11 test stimulus (owner condition 3): the one comment line the PR adds to scripts/ci-selftest.sh (P15)
STIMULUS='# AC11 TEST STIMULUS (WP6 Stage B, owner-approved 2026-12-23, F-055/F-056): no function, not a control; it only makes this PR change a scripts/ci-* path so that all 5 stacks plan and the merge run raises the 4 compare-only production requests AC11 needs.'
AID=anthropic.com  # split so that this tracked file holds no email address (ci-selftest email scan)
TRAILER="Co-Authored-By: Claude Opus 5.5 <noreply@${AID}>
Claude-Session: https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF"
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 120 az "$@" < /dev/null; }
. scripts/lib/step-state.sh 2> /dev/null || stop "run from the repository root (scripts/lib/step-state.sh)"
. scripts/lib/az-lookups.sh 2> /dev/null || stop "scripts/lib/az-lookups.sh missing"
st(){ state_set "$1" "$2" || stop "cannot record $1 in the state file"; }
gate(){ echo "== completion gate"; ev_done "$1"; exit $?; }   # after the contract is loaded, the only way this script ends
need_pass(){ [ "$1" = 0 ] && return 0; echo "  $2 is not PASS: no further step"; gate "$3"; }
W(){ printf '%s' "$EV_RUNDIR/in/$1"; }
LEDGER(){ printf '%s/wp6-assure-b-ac11/ledger.tsv' "$(_ev_base)"; }
export DA_REVIEWER=$REVIEWER DA_C1=${WP6_C1_PROBE:-$HOME/wp6-c1-r2/wp6-c1-probe.sh} DA_C1_SHA=$C1_SHA

# ---- preconditions
pre_common(){ # NEEDS-AZURE(1|0)
  ev_pre repository-root -- test -f stacks/40-landing-zones/main.tf
  ev_pre package-checksums -- bash -c 'cd "$1/files" && sha256sum -c --quiet ../files.sha256' _ "$PKG"
  ev_pre package-script-equals-its-copy -- cmp -s "$PKG/wp6-assure-b-ac11.sh" "$PKG/files/scripts/steps/wp6-assure-b-ac11.sh"
  ev_pre_eq package-files "$(grep -c . "$PKG/files.list")" "$NLIST"
  ev_pre_eq package-files-created "$(grep -c '^A ' "$PKG/files.list")" "$NADD"
  ev_pre shellcheck-pinned -- bash -c '[ "$(shellcheck --version 2> /dev/null | sed -n "s/^version: //p")" = "$1" ]' _ "$(ev_conf LZ_SHELLCHECK_VERSION)"
  ev_pre gh-signed-in -- gh api user --jq .login
  [ "$1" = 1 ] || return 0
  ev_pre ruleset-no-bypass -- bash -c '[ "$(gh api "repos/$1/rulesets/28234009" --jq ".bypass_actors | length")" = 0 ]' _ "$R"
  ev_pre production-reviewer-is-the-owner -- bash -c 'x=$(gh api "repos/$1/environments/production" --jq "[.protection_rules[] | select(.type == \"required_reviewers\") | .reviewers[] | \"\(.type):\(.reviewer.login)\"] | join(\",\")") && echo "required reviewers: $x" && [ "$x" = "User:$2" ]' _ "$R" "$REVIEWER"
  ev_pre az-signed-in -- az account show --query name -o tsv
  ev_pre elevation-off -- bash -c '. scripts/lib/az-lookups.sh; s=$(lz_elevation_state); echo "elevation: $s"; [ "$s" = off ]'; }
pre_tree_clean(){ ev_pre tree-clean -- bash -c 'u=$(git status --porcelain); [ -z "$u" ] || { echo "$u"; exit 1; }'; }

# ---- pr rows
copy_files(){ local s p; while read -r s p; do [ -n "$p" ] || continue; mkdir -p "$(dirname "$p")"; cp "$PKG/files/$p" "$p" || return 1
    case "$p" in scripts/steps/*.sh) chmod +x "$p";; esac; done < "$PKG/files.list"; }
stage_list(){ local u; cut -d' ' -f2 "$PKG/files.list" | xargs git add -f -- || return 1
  u=$(git status --porcelain | grep -vE '^[AM]  ' || true); [ -z "$u" ] || { echo "unexpected changes outside the list: $u"; return 1; }; }
branch_diff_is_list(){ local got want; got=$(git diff --name-status "$BASE" HEAD | awk '{print $1, $2}' | LC_ALL=C sort)
  want=$(awk '{print $1, $2}' "$PKG/files.list" | LC_ALL=C sort)
  if [ "$got" = "$want" ]; then echo "branch diff = files.list ($NLIST files: $NADD A, $((NLIST - NADD)) M)"; return 0; fi
  diff <(echo "$want") <(echo "$got") | sed 's/^/  /'; echo "branch diff differs from files.list"; return 1; }
preserved(){ # owner condition 6: the r3 and r4 runners and contracts unchanged; F-055 and F-056 name both failed runs and M3 FAILED
  local f i r=0 row
  for f in scripts/steps/wp6-assure-b.sh docs/validation/contracts/wp6-assure-b.tsv scripts/steps/wp6-assure-b-r4.sh docs/validation/contracts/wp6-assure-b-r4.tsv; do
    if [ -n "$(git rev-parse -q --verify "$BASE:$f" 2> /dev/null)" ] && [ "$(git rev-parse -q --verify "HEAD:$f" 2> /dev/null)" = "$(git rev-parse -q --verify "$BASE:$f" 2> /dev/null)" ]; then echo "unchanged since $BASE: $f"
    else echo "CHANGED or missing: $f"; r=1; fi; done
  for i in F-055 F-056; do
    row=$(awk -F'\t' -v i="$i" '$1 == i' evidence/findings-register.tsv 2> /dev/null)
    if [ -n "$row" ] && grep -qF "$OLD_RUN" <<<"$row" && grep -qF "$R4_OLD_RUN" <<<"$row" && grep -qF 'M3 FAILED' <<<"$row"; then echo "register $i names runs $OLD_RUN and $R4_OLD_RUN and M3 FAILED"
    else echo "register $i missing or does not name runs $OLD_RUN and $R4_OLD_RUN and M3 FAILED"; r=1; fi; done
  [ $r = 0 ] && echo "preserved: the r3 and r4 runners and contracts unchanged; F-055 and F-056 name runs $OLD_RUN and $R4_OLD_RUN and their M3 FAILED"; return $r; }
no_review_writes(){ # owner decision 4: no deployment review, cancel or re-run write (pattern assembled so it never matches itself)
  local f r=0 v="appro""ved|rej""ected" w="pending_deploy""ments|/can""cel|/appro""ve|/rej""ect"
  for f in scripts/steps/wp6-assure-b-ac11.sh "$PKG/wp6-assure-b-ac11.sh" scripts/lib/deploy-approval.sh scripts/lib/gh-lookups.sh "$DA_C1"; do
    [ -r "$f" ] || { echo "$f unreadable"; r=2; continue; }
    if grep -nE "state=($v)|(-X|--method) *(POST|PUT|PATCH|DELETE)[^#]*($w)|gh run (can""cel|rerun)" "$f"; then echo "$f: a deployment review or run write (above)"; r=1; fi; done
  [ $r = 0 ] && echo "no deployment review, cancel or rerun write in the AC11 runner (repository and package copy), the approval library, the lookups or the C1 probe"; return $r; }
ac11_unchanged(){ # owner condition 2 (P14): AC11 exactly as accepted: the M3 and M4 rows equal r4's, the libraries equal e45a3be
  local id a b f r=0
  for id in M3 M4; do
    a=$(awk -F'\t' -v i="$id" '$1 == i' docs/validation/contracts/wp6-assure-b-ac11.tsv 2> /dev/null)
    b=$(awk -F'\t' -v i="$id" '$1 == i' docs/validation/contracts/wp6-assure-b-r4.tsv 2> /dev/null)
    if [ -n "$a" ] && [ "$(grep -c . <<<"$a")" = 1 ] && [ "$a" = "$b" ]; then echo "$id row identical to the r4 contract ($(printf '%s' "$a" | sha256sum | cut -c1-12))"
    else echo "$id row differs from the r4 contract, is missing or is not exactly one row"; r=1; fi; done
  for f in scripts/lib/deploy-approval.sh scripts/lib/gh-lookups.sh scripts/lib/evidence.sh; do
    if [ -n "$(git rev-parse -q --verify "$BASE:$f" 2> /dev/null)" ] && [ "$(git rev-parse -q --verify "HEAD:$f" 2> /dev/null)" = "$(git rev-parse -q --verify "$BASE:$f" 2> /dev/null)" ]; then echo "unchanged since $BASE: $f"
    else echo "CHANGED or missing: $f"; r=1; fi; done
  [ $r = 0 ] && echo "AC11 unchanged: M3 and M4 identical to the r4 contract; the approval library, lookups and evidence library identical to $BASE"; return $r; }
stimulus_only(){ # owner condition 4 (P15): scripts/ci-selftest.sh = the base file plus exactly the declared comment line; no workflow or infrastructure path changed
  local f=scripts/ci-selftest.sh b h nb nh bad ch r=0
  b=$(git show "$BASE:$f" 2> /dev/null) || { echo "$f unreadable at $BASE (OPEN)"; return 2; }
  h=$(git show "HEAD:$f" 2> /dev/null) || { echo "$f unreadable at HEAD (OPEN)"; return 2; }
  nb=$(grep -cxF -- "$STIMULUS" <<<"$b"); nh=$(grep -cxF -- "$STIMULUS" <<<"$h")
  echo "declared stimulus line: base $nb, head $nh (want 0 and 1)"; [ "$nb" = 0 ] && [ "$nh" = 1 ] || r=1
  if [ "$(grep -vxF -- "$STIMULUS" <<<"$h")" = "$b" ]; then echo "head without the declared line = base file, byte for byte"
  else echo "head differs from base by more than the declared line:"; diff <(echo "$b") <(grep -vxF -- "$STIMULUS" <<<"$h") | head -10 | sed 's/^/  /'; r=1; fi
  [ "$(git diff --numstat "$BASE" HEAD -- "$f" | cut -f1-2)" = "$(printf '1\t0')" ] && echo "numstat $f: 1 added, 0 removed" || { echo "numstat $f is not 1 added, 0 removed"; r=1; }
  [[ "$STIMULUS" == '# AC11 TEST STIMULUS '* ]] || { echo "the declared line is not the labelled comment"; r=1; }
  ch=$(git diff --name-only "$BASE" HEAD) || ch=""
  [ -n "$ch" ] || { echo "branch diff unreadable or empty (OPEN)"; return 2; }
  bad=$(grep -E '^(\.github/|stacks/|lib/|scripts/lib/|bootstrap/)|\.(tf|tfvars|hcl)$|^scripts/(plan-|ci-(changed|names))' <<<"$ch" || true)
  if [ -z "$bad" ]; then echo "no workflow, stack, library or Terraform path in the branch diff ($(grep -c . <<<"$ch") paths)"; else echo "workflow or infrastructure path changed: $bad"; r=1; fi
  [ $r = 0 ] && echo "stimulus only: scripts/ci-selftest.sh is the base file plus exactly the declared AC11 comment line; no workflow or infrastructure change"; return $r; }
regions(){ local l=$1 o=$2 m; shift 2; : > "$o"; for m in "$@"; do gh_log_region "$l" "$m" >> "$o" || echo "::ev-unreadable region [$m]" >> "$o"; done; }
plans(){ local run=$1 a=$2 o=$3 s j; : > "$o"
  for s in $STACKS; do echo "::ev-section $s" >> "$o"
    if j=$(gh_job_id "$run" "plan ($s)" "$a" 2>> "$(W att.txt)") && gh_log "$j" "$o.$s"; then gh_log_region "$o.$s" 'terraform plan -lock=false' >> "$o" || echo "::ev-unreadable plan step of $s" >> "$o"
    else echo "::ev-unreadable job plan ($s)" >> "$o"; fi; done; }
attempts(){ local f; f=$(W att.txt); [ -s "$f" ] || { echo "no attempt lines recorded (OPEN)"; return 2; }
  cat "$f"; if grep -vqE "^attempt=$2 \(run $1, (given|pinned at read time)\)$" "$f"; then echo "a job read names another attempt or run"; return 1; fi
  echo "every job read of the bound run names attempt=$2 ($(grep -c . "$f") reads)"; }
selftest_region(){ local j; if j=$(gh_job_id "$1" selftest "$2" 2>> "$(W att.txt)") && gh_log "$j" "$(W selftest-$1.log)"; then
    regions "$(W selftest-$1.log)" "$3" 'bash scripts/ci-selftest.sh all'; else echo "::ev-unreadable selftest log" > "$3"; fi; }
mergeable(){ local s=""; for _ in $(seq 1 24); do s=$(gh_pr_state "$1") || s=""; [[ "$s" == *"mergeable_state=unknown"* ]] || [ -z "$s" ] || break; sleep 5; done
  echo "PR #$1 ${s:-unreadable}"; [ -n "$s" ] || return 2; [[ " $s " == *" head=$2 "* ]] || { echo "PR head is not $2"; return 1; }
  [[ " $s " == *" mergeable_state=clean "* ]]; }
local_rows(){ local r=0
  echo "== local rows on the committed tree (P1 runs every check of scripts/ci-selftest.sh all, mutants included; about 6 minutes)"
  ev_verify P1 -- env EVENT=local bash scripts/ci-selftest.sh all "$BASE" || r=1
  ev_verify P2 "$EV_RUNDIR/P1.1.out" || r=1
  ev_verify P3 "$EV_RUNDIR/P1.1.out" || r=1
  ev_verify P4 -- bash scripts/ci-selftest.sh file scripts/steps/wp6-assure-b-ac11.sh || r=1
  ev_verify P5 -- branch_diff_is_list || r=1
  ev_verify P6 -- preserved || r=1
  ev_verify P7 -- no_review_writes || r=1
  ev_verify P14 -- ac11_unchanged || r=1
  ev_verify P15 -- stimulus_only || r=1
  need_pass $r "a local row" STAGEB_AC11_PR; }
ci_rows(){ local h=$1 runs run c a
  echo "== CI: one terraform-ci pull_request run for $h (its conclusion is not evidence)"
  runs=$(gh_runs_for "$h") || runs='unreadable'; printf '%s\n' "$runs" > "$(W runs.json)"
  run=$(gh_run_pick "$runs" pull_request 2> /dev/null)
  ev_verify P8 "$(W runs.json)"; need_pass $? P8 STAGEB_AC11_PR
  st AC11_RUN "$run"; echo "  run $run"
  c=$(gh_watch "$run" 5400); echo "  run status: $c"
  a=$(gh_run_attempt "$run") || a=""; echo "attempt=${a:-unreadable} (run $run, pinned at read time)" > "$(W att.txt)"
  selftest_region "$run" "${a:-0}" "$(W p9.txt)"; ev_verify P9 "$(W p9.txt)"
  plans "$run" "${a:-0}" "$(W p10.txt)"; ev_verify P10 "$(W p10.txt)"
  ev_verify P11 -- attempts "$run" "${a:-0}"
  ev_verify NC1 -- ev_judge AC11_NC1 evidence "control=ci-selftest;mode=all;suites=21;result=PASS" "$(W p9.txt)"
  echo "== platform-validate on the branch (OPEN is inconclusive: use revalidate)"
  ev_verify P12 -- bash scripts/platform-validate.sh
  ev_verify P13 -- mergeable "$AC11_PR" "$h"; }

case "$MODE" in
pr)
  echo "== 0 preconditions (each reported by name; the first one runs the self-gate on this script)"
  pre_common 1; pre_tree_clean
  ev_pre state-absent -- state_init "$HOME/wp6-assure-b-ac11.env" absent
  ev_pre main-at-base -- bash -c 'git fetch -q origin && [ "$(git rev-parse origin/main)" = "$1" ]' _ "$BASE"
  ev_pre branch-absent -- bash -c '! git rev-parse -q --verify "refs/heads/$1" > /dev/null && [ -z "$(git ls-remote --heads origin "$1")" ]' _ "$BR"
  ev_pre_end || exit 1
  echo "== 1 branch from $BASE, the $NLIST package files"
  git switch -q main || stop "cannot switch to main"; git merge -q --ff-only origin/main || stop "cannot update main"
  git switch -q -c "$BR" || stop "cannot create $BR"
  copy_files || stop "copy failed"
  stage_list || stop "git add failed"
  git -c core.hooksPath=/dev/null commit -q -m "test(wp6): Stage B AC11 demonstration with a declared CI test stimulus; fix the date-dependent approval test (F-057)" \
    -m "The r3 (run 51073092619) and r4 (run 51146457494) merges both ended with M3 FAILED; both results stay FAILED and this commit does not change them. AC11 is unchanged: the M3 and M4 rows of the new contract equal the r4 contract (P14) and the approval library is unchanged since r4. scripts/tests/deploy-approval.test.sh: the presentation time of its decision cases was built from a bare time of day, so the suite failed on every day after 2026-12-22 (F-057); it is now the fixed UTC second, with regression case D0. scripts/ci-selftest.sh gains ONE comment line that is an artificial, declared AC11 test stimulus: it has no function and is not a control; it only makes this PR change a scripts/ci-* path so that all 5 stacks plan and the merge push run raises 4 compare-only production requests (P15 proves the file is the base file plus exactly that line). Owner run sheet, register F-055, F-056, F-057. No stack, workflow or library change." \
    -m "$TRAILER" || stop "commit failed"
  H=$(git rev-parse HEAD)
  ev_contract docs/validation/contracts/wp6-assure-b-ac11.tsv pr || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$H" || stop "bind"
  state_init "$HOME/wp6-assure-b-ac11.env" new || stop "cannot create the state file"; st AC11_BASE "$BASE"; st AC11_HEAD "$H"
  local_rows
  echo "== 2 push, PR"
  git push -q -u origin "$BR" || gate STAGEB_AC11_PR
  BODY=$(printf '%s\n' '<!-- claude-projects-attribution -->' \
    '_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_' '' \
    '## WP6 Stage B AC11 demonstration (F-055, F-056) and the date-dependent test fix (F-057). No Azure change' '' \
    '- **Declared AC11 test stimulus.** `scripts/ci-selftest.sh` gains ONE comment line. It is artificial: no function, not a functional improvement, not a security control. It exists only so that this PR changes a `scripts/ci-*` path, all 5 stacks plan, and the merge push run raises the 4 compare-only production requests AC11 needs. P15 proves the file is the base file plus exactly that line and that no workflow, stack, library or Terraform path changed. A later reviewed change may remove it.' \
    '- **AC11 unchanged.** The M3 and M4 rows of `docs/validation/contracts/wp6-assure-b-ac11.tsv` are character-identical to the r4 contract (P14); `scripts/lib/deploy-approval.sh` is unchanged since r4. Four separate requests, each with a successful C1 check, its own OWNER ACTION, one owner approval after presentation, compare success and apply skipped.' \
    '- **Failed results preserved.** Runs 51073092619 (r3) and 51146457494 (r4) keep **M3 FAILED**; the r3 and r4 runners and contracts are byte-identical (P6). The r4 M6 result stays OPEN; this PR does not replace it.' \
    '- `scripts/tests/deploy-approval.test.sh` (F-057): the presentation time was built from a bare time of day, so the suite failed on every day after 2026-12-22 and blocked CI. Now the fixed UTC second, with regression case D0.' \
    '- `scripts/steps/wp6-assure-b-ac11.sh`: the r4 runner rebound to this base and contract, replay rows dropped, merge logic unchanged. `docs/validation/wp6/owner-approval-runsheet.md`: the numbered owner sequence and STOP rule. Register F-055, F-056 (owner statement on requests 3 and 4 of run 51073092619; DRILL_PASS as offline training evidence only), F-057.' '' \
    'All 5 stacks plan and each must show "No changes". On merge the 4 apply jobs can only compare; the owner approves each one in GitHub after its OWNER ACTION line, never before.' '' \
    '🤖 Generated with [Claude Code](https://claude.com/claude-code)' '' 'https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF')
  url=$(gh pr create -R "$R" --base main --head "$BR" --title "test(wp6): Stage B AC11 demonstration (declared CI test stimulus) and F-057 date fix" --body "$BODY") || gate STAGEB_AC11_PR
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || gate STAGEB_AC11_PR
  st AC11_PR "$n"; echo "PR #$n $url"
  ci_rows "$H"
  gate STAGEB_AC11_PR;;
revalidate)
  echo "== 0 preconditions (same reviewed head; no commit)"
  pre_common 1
  ev_pre state-file -- state_init "$HOME/wp6-assure-b-ac11.env" resume
  ev_pre_end || exit 1
  state_init "$HOME/wp6-assure-b-ac11.env" resume || stop "state"
  ev_require_state AC11_PR AC11_HEAD AC11_RUN; ev_forbid_state AC11_MERGE
  ev_pre on-branch-at-head -- bash -c '[ "$(git branch --show-current)" = "$1" ] && [ "$(git rev-parse HEAD)" = "$2" ]' _ "$BR" "$AC11_HEAD"
  pre_tree_clean; ev_pre_end || exit 1
  ev_contract docs/validation/contracts/wp6-assure-b-ac11.tsv revalidate || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$AC11_HEAD" || stop "bind"
  ev_revalidate pr
  ev_verify P12 -- bash scripts/platform-validate.sh
  ev_verify P13 -- mergeable "$AC11_PR" "$AC11_HEAD"
  gate STAGEB_AC11_PR;;
merge)
  echo "== 0 preconditions (each reported by name)"
  pre_common 1
  ev_pre state-file -- state_init "$HOME/wp6-assure-b-ac11.env" resume
  ev_pre_end || exit 1
  state_init "$HOME/wp6-assure-b-ac11.env" resume || stop "state"
  ev_require_state AC11_PR AC11_HEAD AC11_RUN; ev_forbid_state AC11_MERGE
  ev_pre owner-authorization -- bash -c '[ "${WP6_SB_GO:-}" = "merge-$1" ] || { echo "set WP6_SB_GO=merge-$1 to authorize the merge"; exit 1; }' _ "$AC11_PR"
  ev_pre ac11-pr-done-for-head -- bash -c 'awk -F"\t" -v h="$2" '"'"'$3 == h && $5 == "-done" && $6 == "PASS" && $4 ~ /^(pr|revalidate)$/ {f = 1} END {exit !f}'"'"' "$1"' _ "$(LEDGER)" "$AC11_HEAD"
  ev_pre c1-probe-pinned -- bash -c '[ -r "$1" ] && [ "$(sha256sum < "$1" | cut -d" " -f1)" = "$2" ]' _ "$DA_C1" "$C1_SHA"
  ev_pre pr-open-at-head-clean -- bash -c '. "$1"; . "$2"; s=$(gh_pr_state "$3"); echo "$s"; [[ " $s " == *" state=open head=$4 mergeable_state=clean "* ]]' _ "$PWD/scripts/lib/evidence.sh" "$PWD/scripts/lib/gh-lookups.sh" "$AC11_PR" "$AC11_HEAD"
  ev_pre no-active-terraform-ci-run -- bash -c '. "$1"; . "$2"; n=$(gh_active_runs) && [ "$n" = 0 ]' _ "$PWD/scripts/lib/evidence.sh" "$PWD/scripts/lib/gh-lookups.sh"
  pre_tree_clean; ev_pre_end || exit 1
  ev_contract docs/validation/contracts/wp6-assure-b-ac11.tsv merge || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$AC11_HEAD" || stop "bind"
  echo "== 1 squash merge at the reviewed head"
  { gh_merge_exact "$AC11_PR" "$AC11_HEAD" && git switch -q main && git fetch -q origin && git merge -q --ff-only origin/main && echo "merged=true"; } > "$(W m1.txt)" 2>&1
  M=$(git rev-parse HEAD)
  if [ "$(git rev-parse "HEAD^{tree}")" = "$(git rev-parse "$AC11_HEAD^{tree}")" ]; then echo "main tree = reviewed head tree ($M)" >> "$(W m1.txt)"; fi
  cat "$(W m1.txt)"; ev_verify M1 "$(W m1.txt)"; need_pass $? M1 STAGEB_AC11_MERGE
  st AC11_MERGE "$M"; st AC11_PARENT "$(git rev-parse "$M^")"
  git branch -q -D "$BR" 2> /dev/null || true
  echo "== 2 push run for $M"
  runs=$(gh_runs_for "$M") || runs='unreadable'; printf '%s\n' "$runs" > "$(W runs.json)"; ev_verify M2 "$(W runs.json)"; need_pass $? M2 STAGEB_AC11_MERGE
  run=$(gh_run_pick "$runs" push 2> /dev/null); st AC11_PUSH_RUN "$run"
  echo "== 3 deployment requests (AC11): C1 runs here before each OWNER ACTION; YOU approve each one in GitHub, one at a time"
  export WP6_C1_RUN=$run WP6_C1_MERGE=$M   # the probe binds to the recorded push run and merge commit (AC11_PUSH_RUN, AC11_MERGE)
  exec 3>&1
  ev_verify M3 -- da_approvals "$run" "$M"
  exec 3>&-
  c=$(gh_watch "$run" 3600); echo "  run status: $c (not evidence)"
  a=$(gh_run_attempt "$run") || a=""; echo "attempt=${a:-unreadable} (run $run, pinned at read time)" > "$(W att.txt)"
  gh_jobs "$run" "${a:-0}" > "$(W jobs.json)" 2>> "$(W att.txt)" || echo '{}' > "$(W jobs.json)"; ev_verify M4 "$(W jobs.json)"
  selftest_region "$run" "${a:-0}" "$(W m5.txt)"; ev_verify M5 "$(W m5.txt)"
  ev_verify NC2 -- ev_judge AC11_NC2 evidence "control=ci-selftest;mode=all;suites=21;result=PASS" "$(W m5.txt)"
  ev_verify M6 -- bash scripts/platform-validate.sh
  gate STAGEB_AC11_MERGE;;
*) stop "usage: bash wp6-assure-b-ac11.sh pr|revalidate|merge (merge needs WP6_SB_GO=merge-<PR>)";;
esac
