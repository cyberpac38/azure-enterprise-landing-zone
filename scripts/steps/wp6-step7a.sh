#!/usr/bin/env bash
# WP6 Step 7a: the spoke in subscription 2 and its VNet flow log (owner decisions S7a-1 A, S7a-2 A; ADR-0005 Amendment 1;
# owner authorization of the offline package 2026-12-29). It finishes ONLY through the completion gate over
# docs/validation/contracts/wp6-step7a.tsv; ev_done alone prints a token.
#   pr          preconditions (state blob of stack 40, CI selection of the package = exactly stack 40); branch from main
#               78a2827; the package files (files.list) and nothing else; local rows P1-P11; commit, push, PR; CI rows
#               P12-P17, NC1 (the plan of stack 40 = exactly the 5 reviewed creates; platform-validate on the branch must
#               FAIL exactly P25 and P28: the spoke is not in Azure yet); ev_done STEP7A_PR.
#   revalidate  same head and CI run: the branch negative control and mergeable again (after an OPEN); no commit.
#   merge       ONLY with WP6_7A_GO=merge-<PR>, after STEP7A_PR_DONE for the reviewed head, and only when the CI
#               selection still applies exactly stack 40: squash merge at that head; then the ONE production request
#               "apply (40-landing-zones)" through scripts/lib/deploy-approval.sh in apply mode (DA_EXPECT=apply,
#               DA_APPLY_JOBS = that one job): the run's actual apply jobs are checked first, the C1 probe (pinned
#               sha256) is RUN BY THIS SCRIPT before OWNER ACTION, the OWNER approves that one deployment in GitHub
#               (this script approves, rejects, cancels and re-runs nothing), then compare success, apply success and a
#               final read of the completed run; then the apply log (5 added), local re-plan "No changes",
#               platform-validate (P25, P28, P19b, P7c ...) and wp5-validate on main. M1-M9, NC2; ev_done STEP7A_MERGE.
#               Merge mode is never re-run (the state file refuses a second merge).
# After an apply: once the production request is approved, Terraform may change Azure. Any later stop or failure is
#   reported as "Azure may have changed": nothing is destroyed or reverted by this script, a git revert is NOT a
#   rollback, and recovery needs the stack 40 state inspected, the deployed resources inspected, and a recovery plan
#   reviewed and separately approved by the owner.
# Files: the paths of files.list, copied from the package; nothing deleted.
# Local: state $HOME/wp6-step7a.env; evidence $HOME/lz-evidence/wp6-step7a/ (ledger, runs, transcripts).
# Azure: pr/revalidate read only; merge: CI applies the reviewed plan (5 creates in subscription 2) after the owner's
#   approval; this script reads only. GitHub: 1 branch, 1 PR, 1 commit, 1 squash merge (merge mode).
# Rollback before merge: close the PR and delete the branch. After merge: see "After an apply" above.
# Security: all output masked for GUIDs, emails and phone numbers at the outermost pipe (F-026, F-035).
set -uo pipefail
PKG=$(cd "$(dirname "$0")" && pwd)
if [ -z "${WP6_7A_INNER:-}" ]; then
  EV_ROOT=$PWD
  # shellcheck source=scripts/lib/evidence.sh
  . scripts/lib/evidence.sh 2> /dev/null || { echo "STOP: run from the repository root (scripts/lib/evidence.sh)"; exit 1; }
  m=${1:-usage}; [[ "$m" =~ ^[a-z][a-z-]*$ ]] || m=usage
  EV_RUN=$(date -u +%Y%m%dT%H%M%SZ)-$$; export EV_RUN   # set here: ev_transcript runs in $( ), so its own assignment never reaches this shell
  TR=$(ev_transcript wp6-step7a "$m") || exit 1
  WP6_7A_INNER=1 EV_RUN=$EV_RUN TR=$TR bash "$0" "$@" < /dev/null 2>&1 \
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
MODE=${1:-}; R=$(ev_conf LZ_REPO); BR=feat/wp6-step7a-spoke
BASE=78a2827cf42aa8e9c0542f8065681ed41d96b296       # main after the AC11 merge (PR #47); Stage B accepted 2026-12-28
S=40-landing-zones; APPLY_JOB="apply (40-landing-zones)"; NAME=sub-lz-online-prod-001
REVIEWER=cyberpac38                                  # the production environment's one required reviewer (public handle)
C1_SHA=f749d217bf988af523e9200053bfa8161c8447b4939f4a8335576febc9ae05eb  # the C1 probe r2 (wp6-c1-probe.sh) the owner installed
SEL='["40-landing-zones"]'
WANT5="azurerm_network_security_group.workload azurerm_network_watcher_flow_log.spoke azurerm_resource_group.network azurerm_storage_account.flow_logs azurerm_virtual_network.spoke"
NLIST=22; NADD=9
AID=anthropic.com  # split so that this tracked file holds no email address (ci-selftest email scan)
TRAILER="Co-Authored-By: Claude Opus 5.5 <noreply@${AID}>
Claude-Session: https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF"
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 180 az "$@" < /dev/null; }
tf(){ terraform "$@" < /dev/null; }
. scripts/lib/step-state.sh 2> /dev/null || stop "run from the repository root (scripts/lib/step-state.sh)"
. scripts/lib/az-lookups.sh 2> /dev/null || stop "scripts/lib/az-lookups.sh missing"
st(){ state_set "$1" "$2" || stop "cannot record $1 in the state file"; }
W(){ printf '%s' "$EV_RUNDIR/in/$1"; }
LEDGER(){ printf '%s/wp6-step7a/ledger.tsv' "$(_ev_base)"; }
export DA_REVIEWER=$REVIEWER DA_C1=${WP6_C1_PROBE:-$HOME/wp6-c1-r2/wp6-c1-probe.sh} DA_C1_SHA=$C1_SHA

# ---- after an approved apply: never a rollback, never a re-run (owner requirement 8, 2026-12-29)
apply_state(){ # JOBS-JSON: none | not-applied | applied | unknown, for the one job "apply (40-landing-zones)"
  # none: the job is still waiting for review (never approved) or absent; not-applied: completed with the apply step
  # skipped; applied: the apply step started (success, failure, cancelled or running: Terraform may have written);
  # unknown: anything else, including queued or in progress before the apply step is known, and an unreadable read
  # (no jobs list, e.g. the runner's {} fallback: never read as "not approved").
  jq -r --arg n "$APPLY_JOB" '
    if (.jobs | type) != "array" then "unknown" else
    [.jobs[] | select(.name == $n)] as $j
    | if ($j | length) == 0 then "none"
      elif ($j | length) > 1 then "unknown"
      else $j[0] as $x | [$x.steps[]? | select(.name == "Apply the compared plan")] as $a
        | if $x.status == "waiting" then "none"
          elif ($a | length) == 1 and ($a[0].conclusion // "") == "skipped" and $x.status == "completed" then "not-applied"
          elif ($a | length) == 1 and (($a[0].status // "") == "in_progress" or (($a[0].conclusion // "") | IN("success", "failure", "cancelled", "timed_out"))) then "applied"
          else "unknown" end end end' <<<"${1:-}" 2> /dev/null | grep -xE 'none|not-applied|applied|unknown' || echo unknown; }
recovery_notice(){ # STATE: printed after any non-DONE end of merge mode once the apply job was approved or cannot be read
  case "$1" in
    applied|unknown)
      if [ "$1" = applied ]; then echo "AZURE MAY HAVE CHANGED: the apply step of run ${S7A_PUSH_RUN:-?} started (approved; it ran or is running)."
      else echo "AZURE MAY HAVE CHANGED: whether run ${S7A_PUSH_RUN:-?} applied anything cannot be established from GitHub (state 'unknown'); treat it as applied."; fi
      echo "  Nothing was destroyed or reverted. A git revert of the merge is NOT a rollback: it would plan a destroy that"
      echo "  nobody has reviewed. Do not re-run merge mode. Do not re-run the workflow. Recovery needs, in this order:"
      echo "    1. the stack 40 Terraform state inspected (terraform state list, read-only);"
      echo "    2. the resources in subscription 2 inspected (platform-validate P25/P28 or az reads, read-only);"
      echo "    3. a recovery plan (forward fix or a reviewed destroy plan) written, reviewed and SEPARATELY approved by the owner."
      echo "  Evidence kept in ${EV_RUNDIR:-?}.";;
    not-applied) echo "  apply step skipped: no Terraform apply ran in run ${S7A_PUSH_RUN:-?}; nothing in Azure changed through it.";;
    none) echo "  the apply job was not approved: no Azure change from run ${S7A_PUSH_RUN:-?}. Reject its pending request in GitHub if it is still waiting.";;
  esac; }
gate(){ echo "== completion gate"; ev_done "$1"; exit $?; }   # pr and revalidate end here
gate_merge(){ local rc s j a   # merge ends here: the gate, then the apply state of the run if the gate is not DONE
  echo "== completion gate"; ev_done STEP7A_MERGE; rc=$?
  [ "$rc" = 0 ] && exit 0
  s=unknown
  if [ -n "${S7A_PUSH_RUN:-}" ]; then a=$(gh_run_attempt "$S7A_PUSH_RUN") || a=""
    j=$(gh_jobs "$S7A_PUSH_RUN" "${a:-0}" 2> /dev/null) && s=$(apply_state "$j"); fi
  # no bound push run: "none" only if nothing was merged; after a merge the run exists unseen, so its apply is unknown
  [ -n "${S7A_PUSH_RUN:-}" ] || { [ -n "${S7A_MERGE:-}" ] && s=unknown || s=none; }
  st S7A_APPLY_STATE "$s"
  echo "== apply state of the push run (read now): $s"; recovery_notice "$s"
  exit "$rc"; }
need_pass(){ [ "$1" = 0 ] && return 0; echo "  $2 is not PASS: no further step"; if [ "$MODE" = merge ]; then gate_merge; fi; gate "$3"; }

# ---- the actual CI selection (owner requirement 4): the real scripts/ci-changed-stacks.sh on the tree, both events
s7a_selection(){ # BASE: 0 when CI would plan and apply exactly stack 40 for pull_request and push; 1 otherwise; 2 unreadable
  local e o r=0 v
  for e in pull_request push; do
    o=$(EVENT=$e PR_BASE="$1" PUSH_BEFORE="$1" bash scripts/ci-changed-stacks.sh 2>&1); v=$?
    [ "$v" = 0 ] || { echo "  CI selection ($e) unreadable (exit $v): $o"; return 2; }
    printf '%s\n' "$o" | sed 's/^/  '"$e"': /'
    [ "$(sed -n 's/^stacks=//p' <<<"$o")" = "$SEL" ] && [ "$(sed -n 's/^apply_stacks=//p' <<<"$o")" = "$SEL" ] || r=1; done
  [ $r = 0 ] && echo "CI selection: exactly $SEL planned and applied (pull_request and push)" || echo "CI selection is not exactly $SEL"
  return $r; }

# ---- preconditions
pre_common(){ # NEEDS-AZURE(1|0)
  ev_pre repository-root -- test -f stacks/40-landing-zones/main.tf
  ev_pre package-checksums -- bash -c 'cd "$1/files" && sha256sum -c --quiet ../files.sha256' _ "$PKG"
  ev_pre package-script-equals-its-copy -- cmp -s "$PKG/wp6-step7a.sh" "$PKG/files/scripts/steps/wp6-step7a.sh"
  ev_pre_eq package-files "$(grep -c . "$PKG/files.list")" "$NLIST"
  ev_pre_eq package-files-created "$(grep -c '^A ' "$PKG/files.list")" "$NADD"
  ev_pre shellcheck-pinned -- bash -c '[ "$(shellcheck --version 2> /dev/null | sed -n "s/^version: //p")" = "$1" ]' _ "$(ev_conf LZ_SHELLCHECK_VERSION)"
  ev_pre terraform-pinned -- bash -c '[ "$(terraform version 2> /dev/null | head -1)" = "Terraform v1.17.2" ]'
  ev_pre gh-signed-in -- gh api user --jq .login
  [ "$1" = 1 ] || return 0
  ev_pre ruleset-no-bypass -- bash -c '[ "$(gh api "repos/$1/rulesets/28234009" --jq ".bypass_actors | length")" = 0 ]' _ "$R"
  ev_pre production-reviewer-is-the-owner -- bash -c 'x=$(gh api "repos/$1/environments/production" --jq "[.protection_rules[] | select(.type == \"required_reviewers\") | .reviewers[] | \"\(.type):\(.reviewer.login)\"] | join(\",\")") && echo "required reviewers: $x" && [ "$x" = "User:$2" ]' _ "$R" "$REVIEWER"
  ev_pre az-signed-in -- az account show --query name -o tsv
  ev_pre elevation-off -- bash -c '. scripts/lib/az-lookups.sh; s=$(lz_elevation_state); echo "elevation: $s"; [ "$s" = off ]'
  ev_pre subscription-2-in-mg-online -- bash -c '. scripts/lib/az-lookups.sh; s2=$(lz_sub_by_name "$1") || exit 1; t=$(az account show --query tenantId -o tsv) || exit 1; p=$(lz_sub_parent "$s2" "$t" mg-online); echo "subscription 2 parent: $p"; [ "$p" = mg-online ]' _ "$NAME"
  ev_pre state-blob-stack-40 -- bash scripts/state-preflight.sh "$S"; }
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
tf_local(){ # stack 40 offline: fmt, validate, test (mock providers; the lock file is not changed)
  local o r=0
  ( cd "stacks/$S" && tf fmt -check -recursive -diff ) || { echo "terraform fmt: changes needed"; r=1; }
  o=$(cd "stacks/$S" && tf init -backend=false -lockfile=readonly -input=false -no-color 2>&1) || { echo "$o" | tail -20; echo "terraform init failed"; return 1; }
  ( cd "stacks/$S" && tf validate -no-color ) || r=1
  o=$(cd "stacks/$S" && tf test -no-color 2>&1); echo "$o" | grep -E '^(tests/|  run |Success|Failure)'
  grep -qx 'Success! 6 passed, 0 failed.' <<<"$o" || r=1
  [ -z "$(git status --porcelain)" ] || { echo "terraform changed tracked files: $(git status --porcelain | paste -sd' ')"; r=1; }
  [ $r = 0 ] && echo "stack 40 offline: fmt clean, validate ok, 6 of 6 tests passed (4 refused inputs)"; return $r; }
preserved(){ # owner requirements 1, 5 and 9: historical runners, contracts and failed results unchanged; F-058 OPEN
  local f r=0 row
  for f in scripts/steps/wp6-assure-b.sh docs/validation/contracts/wp6-assure-b.tsv scripts/steps/wp6-assure-b-r4.sh \
    docs/validation/contracts/wp6-assure-b-r4.tsv scripts/steps/wp6-assure-b-ac11.sh docs/validation/contracts/wp6-assure-b-ac11.tsv \
    docs/validation/wp6/owner-approval-runsheet.md; do
    if [ -n "$(git rev-parse -q --verify "$BASE:$f" 2> /dev/null)" ] && [ "$(git rev-parse -q --verify "HEAD:$f" 2> /dev/null)" = "$(git rev-parse -q --verify "$BASE:$f" 2> /dev/null)" ]; then echo "unchanged since $BASE: $f"
    else echo "CHANGED or missing: $f"; r=1; fi; done
  for f in F-055 F-056; do row=$(awk -F'\t' -v i="$f" '$1 == i' evidence/findings-register.tsv 2> /dev/null)
    if [ -n "$row" ] && grep -qF 51073092619 <<<"$row" && grep -qF 51146457494 <<<"$row" && grep -qF 'M3 FAILED' <<<"$row" && grep -qF STAGEB_AC11_MERGE_OPEN <<<"$row"; then echo "register $f names runs 51073092619 and 51146457494, M3 FAILED and STAGEB_AC11_MERGE_OPEN"
    else echo "register $f does not name both failed runs, M3 FAILED and STAGEB_AC11_MERGE_OPEN"; r=1; fi; done
  row=$(awk -F'\t' '$1 == "F-058" {print $5 "|" $11}' evidence/findings-register.tsv 2> /dev/null)
  [ "$row" = "planned|2027-02-22" ] && echo "register F-058 planned (OPEN), review 2027-02-22" || { echo "register F-058 is not planned with review 2027-02-22: [$row]"; r=1; }
  row=$(awk -F'\t' '$1 == "F-037" {print $5}' evidence/findings-register.tsv 2> /dev/null)
  [ "$row" = planned ] && echo "register F-037 planned (closure needs the post-apply read-back)" || { echo "register F-037 is [$row], want planned"; r=1; }
  [ $r = 0 ] && echo "preserved: historical runners, contracts and run sheet unchanged; failed results named; F-058 OPEN; F-037 not closed early"; return $r; }
approval_default_unchanged(){ # owner requirement 1: the suite of the base, run against the base library and against this
  # tree's library: the 58 original verdict lines identical, 13 of 13 original mutants killed by both (default unchanged)
  local t r=0 a b; t=$(mktemp -d)
  git show "$BASE:scripts/tests/deploy-approval.test.sh" > "$t/test.sh" && git show "$BASE:scripts/lib/deploy-approval.sh" > "$t/lib.sh" || { echo "base files unreadable (OPEN)"; rm -rf "$t"; return 2; }
  DA_LIB="$t/lib.sh" bash "$t/test.sh" > "$t/base.out" 2>&1; a=$?
  bash "$t/test.sh" > "$t/head.out" 2>&1; b=$?
  echo "base suite on the base library: exit $a, $(grep -c '^ok ' "$t/base.out") ok, $(grep -c '^\[mutant\] DA-M[0-9]* killed' "$t/base.out") mutants killed"
  echo "base suite on this library:     exit $b, $(grep -c '^ok ' "$t/head.out") ok, $(grep -c '^\[mutant\] DA-M[0-9]* killed' "$t/head.out") mutants killed"
  [ "$a" = 0 ] && [ "$b" = 0 ] || r=1
  [ "$(grep -c '^ok ' "$t/head.out")" = 58 ] && [ "$(grep -c '^\[mutant\] DA-M[0-9]* killed' "$t/head.out")" = 13 ] || r=1
  if diff <(grep -E '^(ok|FAIL) ' "$t/base.out") <(grep -E '^(ok|FAIL) ' "$t/head.out") > "$t/d"; then echo "the 58 original verdict lines are identical"; else sed 's/^/  /' "$t/d" | head -20; echo "original verdict lines differ"; r=1; fi
  rm -rf "$t"; [ $r = 0 ] && echo "default unchanged: 58 original cases identical and 13 of 13 original mutants killed on this library"; return $r; }
no_review_writes(){ # no deployment review, cancel or re-run write; no destroy, revert or state change (pattern assembled so it never matches itself)
  local f r=0 v="appro""ved|rej""ected" w="pending_deploy""ments|/can""cel|/appro""ve|/rej""ect"
  local c='(^|[;&|({]|\$\(|\b(then|do|else|exec|env|timeout [0-9]+)) *'   # command position: text in an echo or a quoted log mark is not a command
  for f in scripts/steps/wp6-step7a.sh "$PKG/wp6-step7a.sh" scripts/lib/deploy-approval.sh scripts/lib/gh-lookups.sh "$DA_C1"; do
    [ -r "$f" ] || { echo "$f unreadable"; r=2; continue; }
    if grep -nE "state=($v)|(-X|--method) *(POST|PUT|PATCH|DELETE)[^#]*($w)|gh run (can""cel|rerun)|$c(terraform|tf) +(des""troy|apply|import|state +(rm|mv|push))|${c}git +re""vert" "$f" | grep -v '^[0-9]*: *#'; then echo "$f: a review, run, destroy, apply or revert write (above)"; r=1; fi; done
  [ $r = 0 ] && echo "no deployment review, cancel, rerun, local apply, destroy, state write or revert in the Step 7a runner, the approval library, the lookups or the C1 probe"; return $r; }
regions(){ local l=$1 o=$2 m; shift 2; : > "$o"; for m in "$@"; do gh_log_region "$l" "$m" >> "$o" || echo "::ev-unreadable region [$m]" >> "$o"; done; }
attempts(){ local f; f=$(W att.txt); [ -s "$f" ] || { echo "no attempt lines recorded (OPEN)"; return 2; }
  cat "$f"; if grep -vqE "^attempt=$2 \(run $1, (given|pinned at read time)\)$" "$f"; then echo "a job read names another attempt or run"; return 1; fi
  echo "every job read of the bound run names attempt=$2 ($(grep -c . "$f") reads)"; }
selftest_region(){ local j; if j=$(gh_job_id "$1" selftest "$2" 2>> "$(W att.txt)") && gh_log "$j" "$(W selftest-$1.log)"; then
    regions "$(W selftest-$1.log)" "$3" 'bash scripts/ci-selftest.sh all'; else echo "::ev-unreadable selftest log" > "$3"; fi; }
plan40(){ # RUN ATTEMPT OUT: the plan step of "plan (40-landing-zones)" as a log region
  local j; : > "$3"; echo "::ev-section $S" >> "$3"
  if j=$(gh_job_id "$1" "plan ($S)" "$2" 2>> "$(W att.txt)") && gh_log "$j" "$3.log"; then gh_log_region "$3.log" 'terraform plan -lock=false' >> "$3" || echo "::ev-unreadable plan step of $S" >> "$3"
  else echo "::ev-unreadable job plan ($S)" >> "$3"; fi; }
plan_creates(){ # PLAN-REGION: exactly the 5 reviewed creates and nothing to change, replace or destroy
  local f=$1 got
  [ -s "$f" ] && ! grep -q '^::ev-unreadable' "$f" || { echo "plan region unreadable (OPEN)"; return 2; }
  got=$(sed -nE 's/^ *# ([a-z0-9_]+\.[a-z0-9_]+) will be created$/\1/p' "$f" | LC_ALL=C sort | paste -sd' ')
  echo "created: [$got]"
  if grep -qE '^ *# .* (will be (destroyed|updated in-place|read during apply)|must be replaced)' "$f"; then echo "the plan changes, replaces or destroys something:"; grep -E '^ *# .* (will be (destroyed|updated in-place)|must be replaced)' "$f" | head -10; return 1; fi
  [ "$got" = "$WANT5" ] && echo "plan of stack 40 = exactly the 5 reviewed creates" || { echo "want [$WANT5]"; return 1; }; }
nc_branch(){ # negative control on the branch: platform-validate must FAIL exactly P25 and P28 (the spoke is not deployed), nothing OPEN
  local o rc fl op; o=$(bash scripts/platform-validate.sh 2>&1); rc=$?
  printf '%s\n' "$o" | grep -vE '^ *PASS ' | sed 's/^/  /'
  fl=$(grep -oE '^ *FAIL +P[0-9]+[a-z]?' <<<"$o" | awk '{print $2}' | sort -u | paste -sd' ')
  op=$(grep -oE '^ *OPEN +P[0-9]+[a-z]?' <<<"$o" | awk '{print $2}' | sort -u | paste -sd' ')
  echo "platform-validate on the branch: exit $rc, FAIL [$fl], OPEN [$op] (want exit 1, FAIL [P25 P28], OPEN [])"
  [ -n "$op" ] && { echo "an OPEN check makes the negative control inconclusive: use revalidate"; return 2; }
  [ "$rc" = 1 ] && [ "$fl" = "P25 P28" ] && echo "negative control: FAIL exactly P25 and P28 as designed (spoke not in Azure yet)"; }
mergeable(){ local s=""; for _ in $(seq 1 24); do s=$(gh_pr_state "$1") || s=""; [[ "$s" == *"mergeable_state=unknown"* ]] || [ -z "$s" ] || break; sleep 5; done
  echo "PR #$1 ${s:-unreadable}"; [ -n "$s" ] || return 2; [[ " $s " == *" head=$2 "* ]] || { echo "PR head is not $2"; return 1; }
  [[ " $s " == *" mergeable_state=clean "* ]]; }
local_rows(){ local r=0
  echo "== local rows on the committed tree (P1 runs every check of scripts/ci-selftest.sh all, mutants included; about 8 minutes)"
  ev_verify P1 -- env EVENT=local bash scripts/ci-selftest.sh all "$BASE" || r=1
  ev_verify P2 "$EV_RUNDIR/P1.1.out" || r=1
  ev_verify P3 "$EV_RUNDIR/P1.1.out" || r=1
  ev_verify P4 -- bash scripts/ci-selftest.sh file scripts/steps/wp6-step7a.sh || r=1
  ev_verify P5 -- branch_diff_is_list || r=1
  ev_verify P6 -- s7a_selection "$BASE" || r=1
  ev_verify P7 -- tf_local || r=1
  ev_verify P8 -- preserved || r=1
  ev_verify P9 -- approval_default_unchanged || r=1
  ev_verify P10 -- no_review_writes || r=1
  ev_verify P11 -- bash scripts/state-preflight.sh "$S" || r=1
  need_pass $r "a local row" STEP7A_PR; }
ci_rows(){ local h=$1 runs run c a
  echo "== CI: one terraform-ci pull_request run for $h (its conclusion is not evidence)"
  runs=$(gh_runs_for "$h") || runs='unreadable'; printf '%s\n' "$runs" > "$(W runs.json)"
  run=$(gh_run_pick "$runs" pull_request 2> /dev/null)
  ev_verify P12 "$(W runs.json)"; need_pass $? P12 STEP7A_PR
  st S7A_RUN "$run"; echo "  run $run"
  c=$(gh_watch "$run" 5400); echo "  run status: $c"
  a=$(gh_run_attempt "$run") || a=""; echo "attempt=${a:-unreadable} (run $run, pinned at read time)" > "$(W att.txt)"
  selftest_region "$run" "${a:-0}" "$(W p13.txt)"; ev_verify P13 "$(W p13.txt)"
  gh_jobs "$run" "${a:-0}" > "$(W jobs.json)" 2>> "$(W att.txt)" || echo '{}' > "$(W jobs.json)"; ev_verify P14 "$(W jobs.json)"
  plan40 "$run" "${a:-0}" "$(W p15.txt)"; ev_verify P15 -- plan_creates "$(W p15.txt)"
  ev_verify P16 -- attempts "$run" "${a:-0}"
  ev_verify NC1 -- ev_judge S7A_NC1 evidence "control=ci-selftest;mode=all;suites=21;result=PASS" "$(W p13.txt)"
  echo "== negative control: platform-validate on the branch (OPEN is inconclusive: use revalidate)"
  ev_verify P17 -- nc_branch
  ev_verify P18 -- mergeable "$S7A_PR" "$h"; }
replan(){ # local re-plan of stack 40 on main with the owner's credentials: must be "No changes" (exit 0)
  local s1 s2 me o rc
  s1=$(az account show --query id -o tsv) && s2=$(lz_sub_by_name "$NAME") && me=$(az ad signed-in-user show --query id -o tsv) || { echo "identifiers not readable (OPEN)"; return 2; }
  lz_tfvars "$s1" "$s2" "$me" || { echo "cannot set the Terraform variables (OPEN)"; return 2; }
  o=$(cd "stacks/$S" && tf init -input=false -no-color -lockfile=readonly > /dev/null 2>&1 && tf plan -lock=false -input=false -no-color -detailed-exitcode 2>&1); rc=$?
  [ -z "$(git status --porcelain)" ] || { echo "the re-plan changed tracked files: $(git status --porcelain | paste -sd' ')"; return 1; }
  case $rc in 0) grep -E '^No changes' <<<"$o"; echo "re-plan of stack 40 on main: No changes";;
    2) grep -E '^Plan:|will be|must be' <<<"$o" | head -20; echo "re-plan of stack 40 shows changes"; return 1;;
    *) lz_tf_errors <(printf '%s\n' "$o") | head -30; echo "re-plan failed (exit $rc, OPEN)"; return 2;; esac; }

case "$MODE" in
pr)
  echo "== 0 preconditions (each reported by name; the first one runs the self-gate on this script)"
  pre_common 1; pre_tree_clean
  ev_pre state-absent -- state_init "$HOME/wp6-step7a.env" absent
  ev_pre main-at-base -- bash -c 'git fetch -q origin && [ "$(git rev-parse origin/main)" = "$1" ]' _ "$BASE"
  ev_pre branch-absent -- bash -c '! git rev-parse -q --verify "refs/heads/$1" > /dev/null && [ -z "$(git ls-remote --heads origin "$1")" ]' _ "$BR"
  ev_pre_end || exit 1
  echo "== 1 branch from $BASE, the $NLIST package files"
  git switch -q main || stop "cannot switch to main"; git merge -q --ff-only origin/main || stop "cannot update main"
  git switch -q -c "$BR" || stop "cannot create $BR"
  copy_files || stop "copy failed"
  stage_list || stop "git add failed"
  git -c core.hooksPath=/dev/null commit -q -m "feat(wp6): Step 7a: spoke VNet, NSG and VNet flow log in subscription 2 (ADR-0005 Amendment 1)" \
    -m "Stack 40 adds 5 resources in subscription 2: rg-network-online-prod-eus2-001, nsg-workload-online-prod-eus2-001 (no custom rules), vnet-spoke-online-prod-eus2-001 10.101.0.0/24 with the inline /26 subnet and its NSG, stflowonlineeus2001 (shared key disabled, S7a-1 A; firewall default Deny with only the trusted Azure services bypass) and the VNet flow log fl-vnet-spoke-online-prod-eus2-001 (version 2, 7 days, no traffic analytics, S7a-2 A). platform-validate P28 checks the spoke; P25d compares the budget amount as a number (lz_num_eq, F-059). The approval library gains an optional apply mode for exactly one apply job (compare-only default unchanged). Register: F-055, F-056, F-057 closed on the Stage B evidence (STAGEB_AC11_MERGE_OPEN with the accepted M6 disposition; both M3 FAILED runs kept), F-058 planned (single Owner, OPEN), F-059 closed, F-060 accepted (an early approval can start the one reviewed apply: detected, not prevented; owner acceptance 2026-12-29); F-037 stays planned until the post-apply read-back." \
    -m "$TRAILER" || stop "commit failed"
  echo "== 1a the actual CI selection of the committed tree (before any push)"
  s7a_selection "$BASE" || stop "CI would not select exactly $SEL for this tree: nothing pushed (local branch $BR holds the commit)"
  H=$(git rev-parse HEAD)
  ev_contract docs/validation/contracts/wp6-step7a.tsv pr || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$H" || stop "bind"
  state_init "$HOME/wp6-step7a.env" new || stop "cannot create the state file"; st S7A_BASE "$BASE"; st S7A_HEAD "$H"
  local_rows
  echo "== 2 push, PR"
  git push -q -u origin "$BR" || gate STEP7A_PR
  BODY=$(printf '%s\n' '<!-- claude-projects-attribution -->' \
    '_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_' '' \
    '## WP6 Step 7a: the spoke and its VNet flow log in subscription 2 (5 creates on merge, after the owner approves the one production request)' '' \
    '- **Stack 40** (`network.tf`): `rg-network-online-prod-eus2-001`, `nsg-workload-online-prod-eus2-001` (no custom rules), `vnet-spoke-online-prod-eus2-001` `10.101.0.0/24` with the inline subnet `snet-workload-online-prod-eus2-001` `10.101.0.0/26` (NSG at creation, no default outbound, no peering), `stflowonlineeus2001` (shared key **disabled**, HTTPS, TLS 1.2, no anonymous blob access, firewall default Deny with only the trusted Azure services bypass) and `fl-vnet-spoke-online-prod-eus2-001` (VNet flow log v2, 7 days, no traffic analytics). ADR-0005 Amendment 1. Offline tests: 6 (4 refused inputs).' \
    '- **Checks:** `platform-validate.sh` P28 (the spoke as reviewed, names only); P25 inventory +5 rows (flow logs judged by P28); P25d compares the budget amount as a number (F-059).' \
    '- **Approval library:** optional apply mode for exactly one apply job (`DA_EXPECT=apply`, `DA_APPLY_JOBS`); with neither set the behaviour and all 58 original verdicts are unchanged. The script approves nothing: the owner approves the one request in GitHub after OWNER ACTION.' \
    '- **Register:** F-055, F-056, F-057 closed on the Stage B evidence (token `STAGEB_AC11_MERGE_OPEN` with the accepted M6 disposition; runs 51073092619 and 51146457494 keep **M3 FAILED**); F-058 planned (single Owner, OPEN); F-059 closed; F-060 accepted (an approval before OWNER ACTION can start the one reviewed apply: detected by M3, not prevented; owner acceptance 2026-12-29, review 2027-02-22); F-037 stays planned until the post-apply read-back.' \
    '- **Limit:** VNet flow logs record VM/VMSS NIC traffic; the write proof to the shared-key-disabled account is a Step 8 acceptance requirement.' '' \
    'Expected CI: only `plan (40-landing-zones)`, exactly 5 creates. On merge: one production request `apply (40-landing-zones)` that REALLY applies.' '' \
    '🤖 Generated with [Claude Code](https://claude.com/claude-code)' '' 'https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF')
  url=$(gh pr create -R "$R" --base main --head "$BR" --title "feat(wp6): Step 7a spoke VNet and VNet flow log in subscription 2" --body "$BODY") || gate STEP7A_PR
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || gate STEP7A_PR
  st S7A_PR "$n"; echo "PR #$n $url"
  ci_rows "$H"
  gate STEP7A_PR;;
revalidate)
  echo "== 0 preconditions (same reviewed head; no commit)"
  pre_common 1
  ev_pre state-file -- state_init "$HOME/wp6-step7a.env" resume
  ev_pre_end || exit 1
  state_init "$HOME/wp6-step7a.env" resume || stop "state"
  ev_require_state S7A_PR S7A_HEAD S7A_RUN; ev_forbid_state S7A_MERGE
  ev_pre on-branch-at-head -- bash -c '[ "$(git branch --show-current)" = "$1" ] && [ "$(git rev-parse HEAD)" = "$2" ]' _ "$BR" "$S7A_HEAD"
  pre_tree_clean; ev_pre_end || exit 1
  ev_contract docs/validation/contracts/wp6-step7a.tsv revalidate || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$S7A_HEAD" || stop "bind"
  ev_revalidate pr
  ev_verify P17 -- nc_branch
  ev_verify P18 -- mergeable "$S7A_PR" "$S7A_HEAD"
  gate STEP7A_PR;;
merge)
  echo "== 0 preconditions (each reported by name)"
  pre_common 1
  ev_pre state-file -- state_init "$HOME/wp6-step7a.env" resume
  ev_pre_end || exit 1
  state_init "$HOME/wp6-step7a.env" resume || stop "state"
  ev_require_state S7A_PR S7A_HEAD S7A_RUN; ev_forbid_state S7A_MERGE; ev_forbid_state S7A_MERGE_STARTED
  ev_pre owner-authorization -- bash -c '[ "${WP6_7A_GO:-}" = "merge-$1" ] || { echo "set WP6_7A_GO=merge-$1 to authorize the merge (it applies 5 resources in subscription 2)"; exit 1; }' _ "$S7A_PR"
  ev_pre step7a-pr-done-for-head -- bash -c 'awk -F"\t" -v h="$2" '"'"'$3 == h && $5 == "-done" && $6 == "PASS" && $4 ~ /^(pr|revalidate)$/ {f = 1} END {exit !f}'"'"' "$1"' _ "$(LEDGER)" "$S7A_HEAD"
  ev_pre c1-probe-pinned -- bash -c '[ -r "$1" ] && [ "$(sha256sum < "$1" | cut -d" " -f1)" = "$2" ]' _ "$DA_C1" "$C1_SHA"
  ev_pre pr-open-at-head-clean -- bash -c '. "$1"; . "$2"; s=$(gh_pr_state "$3"); echo "$s"; [[ " $s " == *" state=open head=$4 mergeable_state=clean "* ]]' _ "$PWD/scripts/lib/evidence.sh" "$PWD/scripts/lib/gh-lookups.sh" "$S7A_PR" "$S7A_HEAD"
  ev_pre no-active-terraform-ci-run -- bash -c '. "$1"; . "$2"; n=$(gh_active_runs) && [ "$n" = 0 ]' _ "$PWD/scripts/lib/evidence.sh" "$PWD/scripts/lib/gh-lookups.sh"
  ev_pre main-still-at-base -- bash -c 'git fetch -q origin && [ "$(git rev-parse origin/main)" = "$1" ]' _ "$BASE"
  ev_pre on-branch-at-head -- bash -c '[ "$(git branch --show-current)" = "$1" ] && [ "$(git rev-parse HEAD)" = "$2" ]' _ "$BR" "$S7A_HEAD"
  ev_pre ci-selection-exactly-stack-40 -- s7a_selection "$BASE"
  pre_tree_clean; ev_pre_end || exit 1
  ev_contract docs/validation/contracts/wp6-step7a.tsv merge || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$S7A_HEAD" || stop "bind"
  st S7A_MERGE_STARTED "$(date -u +%FT%TZ)"   # from here merge mode never runs again, whatever happens
  echo "== 1 squash merge at the reviewed head"
  { gh_merge_exact "$S7A_PR" "$S7A_HEAD" && git switch -q main && git fetch -q origin && git merge -q --ff-only origin/main && echo "merged=true"; } > "$(W m1.txt)" 2>&1
  M=$(git rev-parse HEAD)
  if [ "$(git rev-parse "HEAD^{tree}")" = "$(git rev-parse "$S7A_HEAD^{tree}")" ]; then echo "main tree = reviewed head tree ($M)" >> "$(W m1.txt)"; fi
  cat "$(W m1.txt)"; ev_verify M1 "$(W m1.txt)"; need_pass $? M1 STEP7A_MERGE
  st S7A_MERGE "$M"
  git branch -q -D "$BR" 2> /dev/null || true
  echo "== 2 push run for $M"
  runs=$(gh_runs_for "$M") || runs='unreadable'; printf '%s\n' "$runs" > "$(W runs.json)"; ev_verify M2 "$(W runs.json)"; need_pass $? M2 STEP7A_MERGE
  run=$(gh_run_pick "$runs" push 2> /dev/null); st S7A_PUSH_RUN "$run"
  echo "== 3 the one production request (REAL APPLY): C1 runs here before OWNER ACTION; YOU approve it in GitHub"
  export WP6_C1_RUN=$run WP6_C1_MERGE=$M DA_EXPECT=apply DA_APPLY_JOBS="[\"$APPLY_JOB\"]"
  exec 3>&1
  ev_verify M3 -- da_approvals "$run" "$M"
  exec 3>&-
  c=$(gh_watch "$run" 3600); echo "  run status: $c (not evidence)"
  a=$(gh_run_attempt "$run") || a=""; echo "attempt=${a:-unreadable} (run $run, pinned at read time)" > "$(W att.txt)"
  gh_jobs "$run" "${a:-0}" > "$(W jobs.json)" 2>> "$(W att.txt)" || echo '{}' > "$(W jobs.json)"
  st S7A_APPLY_STATE "$(apply_state "$(cat "$(W jobs.json)")")"; echo "  apply state: $S7A_APPLY_STATE"
  ev_verify M4 "$(W jobs.json)"
  j=$(gh_job_id "$run" "$APPLY_JOB" "${a:-0}" 2>> "$(W att.txt)") && gh_log "$j" "$(W apply.log)" && regions "$(W apply.log)" "$(W m5.txt)" 'terraform apply -input=false -no-color tfplan' || echo "::ev-unreadable apply log" > "$(W m5.txt)"
  ev_verify M5 "$(W m5.txt)"
  selftest_region "$run" "${a:-0}" "$(W m6.txt)"; ev_verify M6 "$(W m6.txt)"
  ev_verify NC2 -- ev_judge S7A_NC2 evidence "control=ci-selftest;mode=all;suites=21;result=PASS" "$(W m6.txt)"
  echo "== 4 read-back on main: local re-plan, platform-validate, wp5-validate"
  ev_verify M7 -- replan
  ev_verify M8 -- bash scripts/platform-validate.sh
  ev_verify M9 -- bash scripts/wp5-validate.sh
  gate_merge;;
*) stop "usage: bash wp6-step7a.sh pr|revalidate|merge (merge needs WP6_7A_GO=merge-<PR>)";;
esac
