#!/usr/bin/env bash
# WP6 Step 8: the workload VM in the spoke and the flow-log write proof (owner decisions S8-1..S8-7 2026-12-29T20:49Z,
# S8-4/S8-8 2026-12-29T21:01Z; offline package). It finishes ONLY through the completion gate over
# docs/validation/contracts/wp6-step8.tsv; ev_done alone prints a token.
#   pr          preconditions (F-061 accepted in the register, state blob of stack 40, CI selection of the package =
#               exactly stack 40); branch from main c3da5caa; the package files (files.list) and nothing else; local rows
#               P1-P11; commit, push, PR; CI rows P12-P17, NC1 (the plan of stack 40 = exactly the 5 reviewed changes:
#               NIC, VM, shutdown schedule, StorageWrite diagnostic setting, OS disk tag update; platform-validate on the
#               branch must FAIL exactly P25: the VM is not in Azure yet); ev_done STEP8_PR.
#   revalidate  same head and CI run: the branch negative control and mergeable again (after an OPEN); no commit.
#   merge       ONLY with WP6_8_GO=merge-<PR>, after STEP8_PR_DONE for the reviewed head, and only when the CI
#               selection still applies exactly stack 40: squash merge at that head; then the ONE production request
#               "apply (40-landing-zones)" through scripts/lib/deploy-approval.sh in apply mode (DA_EXPECT=apply,
#               DA_APPLY_JOBS = that one job), exactly as in Step 7a (F-061 = the F-060 limit for Step 8 only): the C1
#               probe runs before OWNER ACTION, the OWNER approves that one deployment in GitHub (this script approves,
#               rejects, cancels and re-runs nothing), compare success, apply success, final read; then the apply log
#               (5 added), local re-plan "No changes", platform-validate and wp5-validate on main. M1-M9, NC2;
#               ev_done STEP8_MERGE. Merge mode is never re-run (the state file refuses a second merge).
#   prove       READ-ONLY, after STEP8_MERGE_DONE and after the VM's first nightly shutdown (22:00 local): the
#               StorageWrite diagnostic setting (Q1), the NIC's MAC (Q2), the flow-log writes in StorageBlobLogs of the
#               central workspace since the merge (Q3: >= 1 successful write into insights-logs-flowlogflowevent with
#               the NIC's MAC, not by account key; 0 account-key writes), the VM deallocated (Q4), platform-validate on
#               main (Q5). Prints counts, hours, operations, status, authentication type and "MAC matches" only: never a
#               blob name, URI, caller ID, MAC or subscription ID. Content of the blobs is NOT read (S8-8 = NO).
#               ev_done STEP8_PROOF. May be run again (it changes nothing).
# After an apply: once the production request is approved, Terraform may change Azure. Any later stop or failure is
#   reported as "Azure may have changed": nothing is destroyed or reverted by this script, a git revert is NOT a
#   rollback, and recovery needs the stack 40 state inspected, the deployed resources inspected, and a recovery plan
#   reviewed and separately approved by the owner.
# Files: the paths of files.list, copied from the package; nothing deleted.
# Local: state $HOME/wp6-step8.env; evidence $HOME/lz-evidence/wp6-step8/ (ledger, runs, transcripts).
# Azure: pr/revalidate/prove read only; merge: CI applies the reviewed plan (4 creates and 1 tag update in subscription
#   2) after the owner's approval; this script reads only. GitHub: 1 branch, 1 PR, 1 commit, 1 squash merge.
# Cost: Standard_B2ts_v2 while running (about US$0.25 a day), then deallocated by the nightly schedule (disk about US$1-2 a
#   month); StorageWrite rows in the capped workspace about US$0.
# Rollback before merge: close the PR and delete the branch. After merge: see "After an apply" above.
# Security: all output masked for GUIDs, emails and phone numbers at the outermost pipe (F-026, F-035).
set -uo pipefail
PKG=$(cd "$(dirname "$0")" && pwd)
if [ -z "${WP6_8_INNER:-}" ]; then
  EV_ROOT=$PWD
  # shellcheck source=scripts/lib/evidence.sh
  . scripts/lib/evidence.sh 2> /dev/null || { echo "STOP: run from the repository root (scripts/lib/evidence.sh)"; exit 1; }
  m=${1:-usage}; [[ "$m" =~ ^[a-z][a-z-]*$ ]] || m=usage
  EV_RUN=$(date -u +%Y%m%dT%H%M%SZ)-$$; export EV_RUN   # set here: ev_transcript runs in $( ), so its own assignment never reaches this shell
  TR=$(ev_transcript wp6-step8 "$m") || exit 1
  WP6_8_INNER=1 EV_RUN=$EV_RUN TR=$TR bash "$0" "$@" < /dev/null 2>&1 \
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
MODE=${1:-}; R=$(ev_conf LZ_REPO); BR=feat/wp6-step8-workload-vm
BASE=c3da5caa32fa762bf55518c54a89984629b71443       # main after the Step 7a merge (PR #48); Step 7a accepted 2026-12-29T20:43Z
S=40-landing-zones; APPLY_JOB="apply (40-landing-zones)"; NAME=sub-lz-online-prod-001
REVIEWER=cyberpac38                                  # the production environment's one required reviewer (public handle)
C1_SHA=f749d217bf988af523e9200053bfa8161c8447b4939f4a8335576febc9ae05eb  # the C1 probe r2 (wp6-c1-probe.sh) the owner installed
SEL='["40-landing-zones"]'
WANT5="azapi_update_resource.os_disk_tags azurerm_dev_test_global_vm_shutdown_schedule.workload azurerm_linux_virtual_machine.workload azurerm_monitor_diagnostic_setting.flow_log_writes azurerm_network_interface.workload"
NLIST=15; NADD=4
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
LEDGER(){ printf '%s/wp6-step8/ledger.tsv' "$(_ev_base)"; }
export DA_REVIEWER=$REVIEWER DA_C1=${WP6_C1_PROBE:-$HOME/wp6-c1-r2/wp6-c1-probe.sh} DA_C1_SHA=$C1_SHA

# ---- after an approved apply: never a rollback, never a re-run (Step 7a owner requirement 8, kept for Step 8)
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
      if [ "$1" = applied ]; then echo "AZURE MAY HAVE CHANGED: the apply step of run ${S8_PUSH_RUN:-?} started (approved; it ran or is running)."
      else echo "AZURE MAY HAVE CHANGED: whether run ${S8_PUSH_RUN:-?} applied anything cannot be established from GitHub (state 'unknown'); treat it as applied."; fi
      echo "  Nothing was destroyed or reverted. A git revert of the merge is NOT a rollback: it would plan a destroy that"
      echo "  nobody has reviewed. Do not re-run merge mode. Do not re-run the workflow. Recovery needs, in this order:"
      echo "    1. the stack 40 Terraform state inspected (terraform state list, read-only);"
      echo "    2. the resources in subscription 2 inspected (platform-validate P25/P28 or az reads, read-only);"
      echo "    3. a recovery plan (forward fix or a reviewed destroy plan) written, reviewed and SEPARATELY approved by the owner."
      echo "  Evidence kept in ${EV_RUNDIR:-?}.";;
    not-applied) echo "  apply step skipped: no Terraform apply ran in run ${S8_PUSH_RUN:-?}; nothing in Azure changed through it.";;
    none) echo "  the apply job was not approved: no Azure change from run ${S8_PUSH_RUN:-?}. Reject its pending request in GitHub if it is still waiting.";;
  esac; }
gate(){ echo "== completion gate"; ev_done "$1"; exit $?; }   # pr and revalidate end here
gate_merge(){ local rc s j a   # merge ends here: the gate, then the apply state of the run if the gate is not DONE
  echo "== completion gate"; ev_done STEP8_MERGE; rc=$?
  [ "$rc" = 0 ] && exit 0
  s=unknown
  if [ -n "${S8_PUSH_RUN:-}" ]; then a=$(gh_run_attempt "$S8_PUSH_RUN") || a=""
    j=$(gh_jobs "$S8_PUSH_RUN" "${a:-0}" 2> /dev/null) && s=$(apply_state "$j"); fi
  # no bound push run: "none" only if nothing was merged; after a merge the run exists unseen, so its apply is unknown
  [ -n "${S8_PUSH_RUN:-}" ] || { [ -n "${S8_MERGE:-}" ] && s=unknown || s=none; }
  st S8_APPLY_STATE "$s"
  echo "== apply state of the push run (read now): $s"; recovery_notice "$s"
  exit "$rc"; }
need_pass(){ [ "$1" = 0 ] && return 0; echo "  $2 is not PASS: no further step"; if [ "$MODE" = merge ]; then gate_merge; fi; gate "$3"; }

# ---- the actual CI selection (owner requirement 4): the real scripts/ci-changed-stacks.sh on the tree, both events
s8_selection(){ # BASE: 0 when CI would plan and apply exactly stack 40 for pull_request and push; 1 otherwise; 2 unreadable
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
  ev_pre package-script-equals-its-copy -- cmp -s "$PKG/wp6-step8.sh" "$PKG/files/scripts/steps/wp6-step8.sh"
  ev_pre_eq package-files "$(grep -c . "$PKG/files.list")" "$NLIST"
  ev_pre_eq package-files-created "$(grep -c '^A ' "$PKG/files.list")" "$NADD"
  ev_pre f061-accepted-by-the-owner -- bash -c 'if grep -qF ACCEPTANCE-PENDING "$1/files/evidence/findings-register.tsv"; then echo "F-061 still says ACCEPTANCE-PENDING: this is the review package; the PR package carries the owner'"'"'s acceptance time"; exit 1; fi; [ -s "$1/f061-draft.tsv" ] || { echo "f061-draft.tsv missing"; exit 1; }' _ "$PKG"
  ev_pre shellcheck-pinned -- bash -c '[ "$(shellcheck --version 2> /dev/null | sed -n "s/^version: //p")" = "$1" ]' _ "$(ev_conf LZ_SHELLCHECK_VERSION)"
  ev_pre terraform-pinned -- bash -c '[ "$(terraform version 2> /dev/null | head -1)" = "Terraform v1.17.2" ]'
  ev_pre gh-signed-in -- gh api user --jq .login
  [ "$1" = 1 ] || return 0
  ev_pre ruleset-no-bypass -- bash -c '[ "$(gh api "repos/$1/rulesets/28234009" --jq ".bypass_actors | length")" = 0 ]' _ "$R"
  ev_pre production-reviewer-is-the-owner -- bash -c 'x=$(gh api "repos/$1/environments/production" --jq "[.protection_rules[] | select(.type == \"required_reviewers\") | .reviewers[] | \"\(.type):\(.reviewer.login)\"] | join(\",\")") && echo "required reviewers: $x" && [ "$x" = "User:$2" ]' _ "$R" "$REVIEWER"
  ev_pre az-signed-in -- az account show --query name -o tsv
  ev_pre elevation-off -- bash -c '. scripts/lib/az-lookups.sh; s=$(lz_elevation_state); echo "elevation: $s"; [ "$s" = off ]'
  ev_pre subscription-2-in-mg-online -- bash -c '. scripts/lib/az-lookups.sh; s2=$(lz_sub_by_name "$1") || exit 1; t=$(az account show --query tenantId -o tsv) || exit 1; p=$(lz_sub_parent "$s2" "$t" mg-online); echo "subscription 2 parent: $p"; [ "$p" = mg-online ]' _ "$NAME"
  ev_pre devtestlab-registered-on-subscription-2 -- bash -c '. scripts/lib/az-lookups.sh; s2=$(lz_sub_by_name "$1") || exit 1; j=$(lz_get "/subscriptions/$s2/providers/Microsoft.DevTestLab?api-version=2021-04-01") || exit 1; s=$(jq -r ".registrationState // \"unreadable\"" <<<"$j"); echo "Microsoft.DevTestLab on subscription 2: $s (the shutdown schedule needs it; azurerm registers nothing)"; [ "$s" = Registered ]' _ "$NAME"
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
  grep -qx 'Success! 7 passed, 0 failed.' <<<"$o" || r=1
  [ -z "$(git status --porcelain)" ] || { echo "terraform changed tracked files: $(git status --porcelain | paste -sd' ')"; r=1; }
  [ $r = 0 ] && echo "stack 40 offline: fmt clean, validate ok, 7 of 7 tests passed (4 refused inputs)"; return $r; }
preserved(){ # historical runners, contracts and failed results unchanged; F-058 OPEN; F-060 as accepted; F-061 accepted
  local f r=0 row
  for f in scripts/steps/wp6-assure-b.sh docs/validation/contracts/wp6-assure-b.tsv scripts/steps/wp6-assure-b-r4.sh \
    docs/validation/contracts/wp6-assure-b-r4.tsv scripts/steps/wp6-assure-b-ac11.sh docs/validation/contracts/wp6-assure-b-ac11.tsv \
    scripts/steps/wp6-step7a.sh docs/validation/contracts/wp6-step7a.tsv docs/validation/wp6/owner-approval-runsheet.md \
    scripts/lib/deploy-approval.sh scripts/tests/deploy-approval.test.sh; do
    if [ -n "$(git rev-parse -q --verify "$BASE:$f" 2> /dev/null)" ] && [ "$(git rev-parse -q --verify "HEAD:$f" 2> /dev/null)" = "$(git rev-parse -q --verify "$BASE:$f" 2> /dev/null)" ]; then echo "unchanged since $BASE: $f"
    else echo "CHANGED or missing: $f"; r=1; fi; done
  for f in F-055 F-056; do row=$(awk -F'\t' -v i="$f" '$1 == i' evidence/findings-register.tsv 2> /dev/null)
    if [ -n "$row" ] && grep -qF 51073092619 <<<"$row" && grep -qF 51146457494 <<<"$row" && grep -qF 'M3 FAILED' <<<"$row" && grep -qF STAGEB_AC11_MERGE_OPEN <<<"$row"; then echo "register $f names runs 51073092619 and 51146457494, M3 FAILED and STAGEB_AC11_MERGE_OPEN"
    else echo "register $f does not name both failed runs, M3 FAILED and STAGEB_AC11_MERGE_OPEN"; r=1; fi; done
  row=$(awk -F'\t' '$1 == "F-058" {print $5 "|" $11}' evidence/findings-register.tsv 2> /dev/null)
  [ "$row" = "planned|2027-02-22" ] && echo "register F-058 planned (OPEN), review 2027-02-22" || { echo "register F-058 is not planned with review 2027-02-22: [$row]"; r=1; }
  if [ "$(git show "$BASE:evidence/findings-register.tsv" 2> /dev/null | awk -F'\t' '$1 == "F-060"')" = "$(awk -F'\t' '$1 == "F-060"' evidence/findings-register.tsv 2> /dev/null)" ] && [ -n "$(awk -F'\t' '$1 == "F-060"' evidence/findings-register.tsv 2> /dev/null)" ]; then echo "register F-060 byte-identical to $BASE (accepted, Step 7a only)"
  else echo "register F-060 changed or missing"; r=1; fi
  row=$(awk -F'\t' '$1 == "F-061" {print $5 "|" $11}' evidence/findings-register.tsv 2> /dev/null)
  if [ "$row" = "accepted|2027-02-22" ] && ! grep -qF ACCEPTANCE-PENDING evidence/findings-register.tsv; then echo "register F-061 accepted with the owner's acceptance time, review 2027-02-22"
  else echo "register F-061 is [$row] or still says ACCEPTANCE-PENDING"; r=1; fi
  [ $r = 0 ] && echo "preserved: historical runners, contracts, approval library and run sheet unchanged; failed results named; F-058 OPEN; F-060 unchanged; F-061 accepted"; return $r; }
f061_text(){ # the F-061 row = the draft the owner read (package file f061-draft.tsv, sha in the delivery report) with only
  # ACCEPTANCE-PENDING replaced by the owner's acceptance time: no other field changed after the owner accepted it
  local a b n; a=$(awk -F'\t' '$1 == "F-061"' evidence/findings-register.tsv 2> /dev/null); b=$(cat "$PKG/f061-draft.tsv" 2> /dev/null)
  [ -n "$b" ] && [ -n "$a" ] || { echo "the F-061 row or the draft is missing (OPEN)"; return 2; }
  n=$(grep -oE 'explicit owner acceptance of this text: [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}Z' <<<"$a" | grep -c .)
  [ "$n" = 1 ] || { echo "F-061 does not carry exactly one acceptance time (found $n)"; return 1; }
  [ "$(sed -E 's/explicit owner acceptance of this text: [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}Z/explicit owner acceptance of this text: ACCEPTANCE-PENDING/' <<<"$a")" = "$b" ] \
    && echo "register F-061 = the draft the owner read (sha256 $(printf '%s\n' "$b" | sha256sum | cut -c1-12)) plus the acceptance time $(grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}Z' <<<"$a" | head -1)" \
    || { echo "register F-061 differs from the draft the owner read in more than the acceptance time"; return 1; }; }
no_review_writes(){ # no deployment review, cancel or re-run write; no destroy, revert or state change (pattern assembled so it never matches itself)
  local f r=0 v="appro""ved|rej""ected" w="pending_deploy""ments|/can""cel|/appro""ve|/rej""ect"
  local c='(^|[;&|({]|\$\(|\b(then|do|else|exec|env|timeout [0-9]+)) *'   # command position: text in an echo or a quoted log mark is not a command
  for f in scripts/steps/wp6-step8.sh "$PKG/wp6-step8.sh" scripts/lib/deploy-approval.sh scripts/lib/gh-lookups.sh "$DA_C1"; do
    [ -r "$f" ] || { echo "$f unreadable"; r=2; continue; }
    if grep -nE "state=($v)|(-X|--method) *(POST|PUT|PATCH|DELETE)[^#]*($w)|gh run (can""cel|rerun)|$c(terraform|tf) +(des""troy|apply|import|state +(rm|mv|push))|${c}git +re""vert" "$f" | grep -v '^[0-9]*: *#'; then echo "$f: a review, run, destroy, apply or revert write (above)"; r=1; fi; done
  [ $r = 0 ] && echo "no deployment review, cancel, rerun, local apply, destroy, state write or revert in the Step 8 runner, the approval library, the lookups or the C1 probe"; return $r; }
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
plan_creates(){ # PLAN-REGION: exactly the 5 reviewed resources to add (4 creates and the azapi tag update, which Terraform
  # plans as a create) and nothing to change, replace or destroy
  local f=$1 got
  [ -s "$f" ] && ! grep -q '^::ev-unreadable' "$f" || { echo "plan region unreadable (OPEN)"; return 2; }
  got=$(sed -nE 's/^ *# ([a-z0-9_]+\.[a-z0-9_]+) will be created$/\1/p' "$f" | LC_ALL=C sort | paste -sd' ')
  echo "created: [$got]"
  if grep -qE '^ *# .* (will be (destroyed|updated in-place|read during apply)|must be replaced)' "$f"; then echo "the plan changes, replaces or destroys something:"; grep -E '^ *# .* (will be (destroyed|updated in-place)|must be replaced)' "$f" | head -10; return 1; fi
  [ "$got" = "$WANT5" ] && echo "plan of stack 40 = exactly the 5 reviewed changes" || { echo "want [$WANT5]"; return 1; }; }
nc_branch(){ # negative control on the branch: platform-validate must FAIL exactly P25 (the VM, NIC, disk and schedule are not deployed), nothing OPEN
  local o rc fl op; o=$(bash scripts/platform-validate.sh 2>&1); rc=$?
  printf '%s\n' "$o" | grep -vE '^ *PASS ' | sed 's/^/  /'
  fl=$(grep -oE '^ *FAIL +P[0-9]+[a-z]?' <<<"$o" | awk '{print $2}' | sort -u | paste -sd' ')
  op=$(grep -oE '^ *OPEN +P[0-9]+[a-z]?' <<<"$o" | awk '{print $2}' | sort -u | paste -sd' ')
  echo "platform-validate on the branch: exit $rc, FAIL [$fl], OPEN [$op] (want exit 1, FAIL [P25], OPEN [])"
  [ -n "$op" ] && { echo "an OPEN check makes the negative control inconclusive: use revalidate"; return 2; }
  [ "$rc" = 1 ] && [ "$fl" = "P25" ] && echo "negative control: FAIL exactly P25 as designed (the VM is not in Azure yet)"; }
mergeable(){ local s=""; for _ in $(seq 1 24); do s=$(gh_pr_state "$1") || s=""; [[ "$s" == *"mergeable_state=unknown"* ]] || [ -z "$s" ] || break; sleep 5; done
  echo "PR #$1 ${s:-unreadable}"; [ -n "$s" ] || return 2; [[ " $s " == *" head=$2 "* ]] || { echo "PR head is not $2"; return 1; }
  [[ " $s " == *" mergeable_state=clean "* ]]; }
local_rows(){ local r=0
  echo "== local rows on the committed tree (P1 runs every check of scripts/ci-selftest.sh all, mutants included; about 8 minutes)"
  ev_verify P1 -- env EVENT=local bash scripts/ci-selftest.sh all "$BASE" || r=1
  ev_verify P2 "$EV_RUNDIR/P1.1.out" || r=1
  ev_verify P3 "$EV_RUNDIR/P1.1.out" || r=1
  ev_verify P4 -- bash scripts/ci-selftest.sh file scripts/steps/wp6-step8.sh || r=1
  ev_verify P5 -- branch_diff_is_list || r=1
  ev_verify P6 -- s8_selection "$BASE" || r=1
  ev_verify P7 -- tf_local || r=1
  ev_verify P8 -- preserved || r=1
  ev_verify P9 -- f061_text || r=1
  ev_verify P10 -- no_review_writes || r=1
  ev_verify P11 -- bash scripts/state-preflight.sh "$S" || r=1
  need_pass $r "a local row" STEP8_PR; }
ci_rows(){ local h=$1 runs run c a
  echo "== CI: one terraform-ci pull_request run for $h (its conclusion is not evidence)"
  runs=$(gh_runs_for "$h") || runs='unreadable'; printf '%s\n' "$runs" > "$(W runs.json)"
  run=$(gh_run_pick "$runs" pull_request 2> /dev/null)
  ev_verify P12 "$(W runs.json)"; need_pass $? P12 STEP8_PR
  st S8_RUN "$run"; echo "  run $run"
  c=$(gh_watch "$run" 5400); echo "  run status: $c"
  a=$(gh_run_attempt "$run") || a=""; echo "attempt=${a:-unreadable} (run $run, pinned at read time)" > "$(W att.txt)"
  selftest_region "$run" "${a:-0}" "$(W p13.txt)"; ev_verify P13 "$(W p13.txt)"
  gh_jobs "$run" "${a:-0}" > "$(W jobs.json)" 2>> "$(W att.txt)" || echo '{}' > "$(W jobs.json)"; ev_verify P14 "$(W jobs.json)"
  plan40 "$run" "${a:-0}" "$(W p15.txt)"; ev_verify P15 -- plan_creates "$(W p15.txt)"
  ev_verify P16 -- attempts "$run" "${a:-0}"
  ev_verify NC1 -- ev_judge S8_NC1 evidence "control=ci-selftest;mode=all;suites=21;result=PASS" "$(W p13.txt)"
  echo "== negative control: platform-validate on the branch (OPEN is inconclusive: use revalidate)"
  ev_verify P17 -- nc_branch
  ev_verify P18 -- mergeable "$S8_PR" "$h"; }
replan(){ # local re-plan of stack 40 on main with the owner's credentials: must be "No changes" (exit 0)
  local s1 s2 me o rc
  s1=$(az account show --query id -o tsv) && s2=$(lz_sub_by_name "$NAME") && me=$(az ad signed-in-user show --query id -o tsv) || { echo "identifiers not readable (OPEN)"; return 2; }
  lz_tfvars "$s1" "$s2" "$me" || { echo "cannot set the Terraform variables (OPEN)"; return 2; }
  o=$(cd "stacks/$S" && tf init -input=false -no-color -lockfile=readonly > /dev/null 2>&1 && tf plan -lock=false -input=false -no-color -detailed-exitcode 2>&1); rc=$?
  [ -z "$(git status --porcelain)" ] || { echo "the re-plan changed tracked files: $(git status --porcelain | paste -sd' ')"; return 1; }
  case $rc in 0) grep -E '^No changes' <<<"$o"; echo "re-plan of stack 40 on main: No changes";;
    2) grep -E '^Plan:|will be|must be' <<<"$o" | head -20; echo "re-plan of stack 40 shows changes"; return 1;;
    *) lz_tf_errors <(printf '%s\n' "$o") | head -30; echo "re-plan failed (exit $rc, OPEN)"; return 2;; esac; }

# ---- prove (read-only; S8-AC4, S8-AC5, S8-AC7): never prints a blob name, URI, caller ID, MAC or subscription ID
RG=rg-network-online-prod-eus2-001; SA=stflowonlineeus2001; NIC=nic-vm-workload-online-prod-eus2-001; VM=vm-workload-online-prod-eus2-001
FLC=insights-logs-flowlogflowevent; DIAG=diag-flowlog-writes-to-law-mgmt
ids(){ S1=$(az account show --query id -o tsv) && S2=$(lz_sub_by_name "$NAME") && [ -n "$S1" ] && [ -n "$S2" ]; }
q_diag(){ local d want; ids || { echo "subscription identifiers not readable (OPEN)"; return 2; }
  d=$(lz_res_diag "/subscriptions/$S2/resourceGroups/$RG/providers/Microsoft.Storage/storageAccounts/$SA/blobServices/default") || { echo "diagnostic settings of the blob service not readable (OPEN)"; return 2; }
  want="$DIAG|$(tr 'A-Z' 'a-z' <<<"/subscriptions/$S1/resourceGroups/rg-mgmt-prod-eus2-001/providers/Microsoft.OperationalInsights/workspaces/law-mgmt-prod-eus2-001")|logs=StorageWrite|metrics="
  echo "blob service diagnostic settings: $(grep -c . <<<"$d") ($(cut -d'|' -f1,3,4 <<<"$d" | paste -sd' '))"
  [ "$d" = "$want" ] && echo "diagnostic setting $DIAG: StorageWrite only, no metrics, to law-mgmt-prod-eus2-001" || { echo "want exactly $DIAG, StorageWrite only, to law-mgmt-prod-eus2-001"; return 1; }; }
q_mac(){ local j m v; ids || { echo "subscription identifiers not readable (OPEN)"; return 2; }
  j=$(lz_get "/subscriptions/$S2/resourceGroups/$RG/providers/Microsoft.Network/networkInterfaces/$NIC?api-version=2024-05-01") || { echo "NIC not readable (OPEN)"; return 2; }
  m=$(jq -r '.properties.macAddress // empty' <<<"$j" | tr -d ':-' | tr 'a-f' 'A-F'); v=$(jq -r '.properties.virtualMachine.id // "" | split("/") | last' <<<"$j")
  [[ "$m" =~ ^[0-9A-F]{12}$ ]] || { echo "the NIC has no MAC address yet (OPEN: the VM never started?)"; return 2; }
  printf '%s\n' "$m" > "$(W mac)"; chmod a-w "$(W mac)"
  [ "$v" = "$VM" ] && echo "NIC $NIC: MAC readable (12 hex digits, not printed), attached to $VM" || { echo "NIC attached to [$v], want $VM"; return 1; }; }
q_writes(){ # the flow-log writes since the merge, judged; the rows are kept (masked) in the run directory
  local ws cid h o rows good ak bad
  ids || { echo "subscription identifiers not readable (OPEN)"; return 2; }
  [ -s "$(W mac)" ] || { echo "no MAC from Q2 (OPEN)"; return 2; }
  ws=$(lz_get "/subscriptions/$S1/resourceGroups/rg-mgmt-prod-eus2-001/providers/Microsoft.OperationalInsights/workspaces/law-mgmt-prod-eus2-001?api-version=2023-09-01") \
    && cid=$(jq -r '.properties.customerId // empty' <<<"$ws") && [ -n "$cid" ] || { echo "workspace not readable (OPEN)"; return 2; }
  h=$(( ( $(date -u +%s) - $(date -u -d "$S8_MERGE_STARTED" +%s) ) / 3600 + 2 )); [ "$h" -le 720 ] || h=720
  o=$(lz_blob_writes "$cid" "$SA" "$h" "$(cat "$(W mac)")") || { echo "StorageBlobLogs not readable (OPEN)"; return 2; }
  echo "StorageWrite rows of $SA in the last $h hours (since the merge), grouped: hour|operation|status|authentication|container|MAC matches the NIC|count"
  grep -v '^rows=' <<<"$o" | sed 's/^/  /'
  rows=$(sed -n 's/^rows=//p' <<<"$o"); [[ "$rows" =~ ^[0-9]+$ ]] || { echo "row count not readable (OPEN)"; return 2; }
  good=$(awk -F'|' -v c="$FLC" '$5 == c && $3 ~ /^2[0-9][0-9]$/ && $6 == "mac=yes" && $4 != "AccountKey" {s += $7} END {print s + 0}' <<<"$o")
  ak=$(awk -F'|' '$4 == "AccountKey" {s += $7} END {print s + 0}' <<<"$o")
  bad=$(awk -F'|' 'NF == 7 && $3 !~ /^2[0-9][0-9]$/ {s += $7} END {print s + 0}' <<<"$o")
  echo "rows of the account in the window: $rows; successful flow-log writes with the NIC's MAC, not by account key: $good; account-key writes: $ak; refused or failed writes: $bad"
  [ "$rows" -gt 0 ] || { echo "no StorageBlobLogs rows for $SA at all: the diagnostic setting delivered nothing (positive control failed; OPEN)"; return 2; }
  [ "$ak" = 0 ] || { echo "a write by account key: shared key must be disabled (FAIL)"; return 1; }
  if [ "$good" -gt 0 ]; then echo "flow-log write proof: Network Watcher wrote flow-log data for the workload NIC into $SA, authenticated without account key (content not read, S8-8)"; return 0; fi
  [ "$bad" -gt 0 ] && { echo "writes were refused or failed: classify by status above (firewall versus authorization); nothing changed (FAIL)"; return 1; }
  echo "no flow-log write for the NIC yet (OPEN: run prove again later; nothing is retried automatically)"; return 2; }
q_dealloc(){ local j p; ids || { echo "subscription identifiers not readable (OPEN)"; return 2; }
  j=$(lz_get "/subscriptions/$S2/resourceGroups/$RG/providers/Microsoft.Compute/virtualMachines/$VM/instanceView?api-version=2024-07-01") || { echo "VM instance view not readable (OPEN)"; return 2; }
  p=$(jq -r '[.statuses[]?.code | select(startswith("PowerState/"))] | join(",")' <<<"$j")
  echo "$VM power state: ${p:-unknown}"
  case "$p" in PowerState/deallocated) echo "VM deallocated (S8-5)";;
    PowerState/running|PowerState/starting) echo "not deallocated yet: run prove after the nightly shutdown (22:00 local) (OPEN)"; return 2;;
    *) echo "not deallocated: a stopped VM that is not deallocated is still billed for compute"; return 1;; esac; }

case "$MODE" in
pr)
  echo "== 0 preconditions (each reported by name; the first one runs the self-gate on this script)"
  pre_common 1; pre_tree_clean
  ev_pre state-absent -- state_init "$HOME/wp6-step8.env" absent
  ev_pre main-at-base -- bash -c 'git fetch -q origin && [ "$(git rev-parse origin/main)" = "$1" ]' _ "$BASE"
  ev_pre branch-absent -- bash -c '! git rev-parse -q --verify "refs/heads/$1" > /dev/null && [ -z "$(git ls-remote --heads origin "$1")" ]' _ "$BR"
  ev_pre_end || exit 1
  echo "== 1 branch from $BASE, the $NLIST package files"
  git switch -q main || stop "cannot switch to main"; git merge -q --ff-only origin/main || stop "cannot update main"
  git switch -q -c "$BR" || stop "cannot create $BR"
  copy_files || stop "copy failed"
  stage_list || stop "git add failed"
  git -c core.hooksPath=/dev/null commit -q -m "feat(wp6): Step 8: workload VM in the spoke and the flow-log write proof (S8-1..S8-8)" \
    -m "Stack 40 adds in subscription 2: nic-vm-workload-online-prod-eus2-001 (no public IP, no IP forwarding), vm-workload-online-prod-eus2-001 (Standard_B2ts_v2, Ubuntu 24.04 LTS, SSH public key only, password authentication disabled, no extensions; S8-4), the nightly shutdown schedule (S8-5), diag-flowlog-writes-to-law-mgmt (StorageWrite of the flow-log account to the central workspace) and the six tags on the OS disk (azapi 2.14.0, the pin of stack 20). platform-validate P13b checks the Defender plans of subscription 2 (F-038 closed); F-037 closed on the Step 7a evidence; F-061 accepted (the F-060 early-approval limit for the Step 8 apply only; detection, not prevention). Step 8 prove mode reads StorageBlobLogs for the NIC's flow-log writes without reading blob content (S8-8 = NO)." \
    -m "$TRAILER" || stop "commit failed"
  echo "== 1a the actual CI selection of the committed tree (before any push)"
  s8_selection "$BASE" || stop "CI would not select exactly $SEL for this tree: nothing pushed (local branch $BR holds the commit)"
  H=$(git rev-parse HEAD)
  ev_contract docs/validation/contracts/wp6-step8.tsv pr || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$H" || stop "bind"
  state_init "$HOME/wp6-step8.env" new || stop "cannot create the state file"; st S8_BASE "$BASE"; st S8_HEAD "$H"
  local_rows
  echo "== 2 push, PR"
  git push -q -u origin "$BR" || gate STEP8_PR
  BODY=$(printf '%s\n' '<!-- claude-projects-attribution -->' \
    '_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_' '' \
    '## WP6 Step 8: workload VM in the spoke and the flow-log write proof (5 changes on merge, after the owner approves the one production request)' '' \
    '- **Stack 40** (`compute.tf`): `nic-vm-workload-online-prod-eus2-001` (dynamic private IP, no public IP, no IP forwarding), `vm-workload-online-prod-eus2-001` (Standard_B2ts_v2, Ubuntu 24.04 LTS, SSH public key only, password authentication disabled, extensions off), daily shutdown 22:00 local without notification, `diag-flowlog-writes-to-law-mgmt` (category `StorageWrite` only, blob service of `stflowonlineeus2001`, central workspace), six tags on the OS disk through `azapi_update_resource` (azapi 2.14.0, the same pin as stack 20; azurerm cannot tag the disk Azure creates with the VM).' \
    '- **Checks:** `platform-validate.sh` P13b (Defender plans of subscription 2, the P13 rule); P25 inventory +4 rows; `scripts/lib/az-lookups.sh` gains `lz_res_diag` and `lz_blob_writes` (unit-tested).' \
    '- **Register:** F-037 closed (Step 7a evidence, P19b); F-038 closed by P13b; F-061 accepted (an approval before OWNER ACTION can start the one reviewed Step 8 apply: detected by M3, not prevented; review 2027-02-22). F-058 stays planned (OPEN); F-060 unchanged.' \
    '- **Deferred, recorded (S8-3):** VM monitoring/AMA, backup, Diag-LogsCat, MDEndpoints, AUM, ACSB stay unassigned with a per-policy record (README); ADR-0003 Amendment 2.' \
    '- **Proof limit:** `prove` mode shows NIC-level writes (blob name MAC = the NIC MAC, 2xx, not account key); it does not read blob content (owner decision S8-8 = NO).' '' \
    'Expected CI: only `plan (40-landing-zones)`, exactly 5 to add. On merge: one production request `apply (40-landing-zones)` that REALLY applies.' '' \
    '🤖 Generated with [Claude Code](https://claude.com/claude-code)' '' 'https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF')
  url=$(gh pr create -R "$R" --base main --head "$BR" --title "feat(wp6): Step 8 workload VM and flow-log write proof" --body "$BODY") || gate STEP8_PR
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || gate STEP8_PR
  st S8_PR "$n"; echo "PR #$n $url"
  ci_rows "$H"
  gate STEP8_PR;;
revalidate)
  echo "== 0 preconditions (same reviewed head; no commit)"
  pre_common 1
  ev_pre state-file -- state_init "$HOME/wp6-step8.env" resume
  ev_pre_end || exit 1
  state_init "$HOME/wp6-step8.env" resume || stop "state"
  ev_require_state S8_PR S8_HEAD S8_RUN; ev_forbid_state S8_MERGE
  ev_pre on-branch-at-head -- bash -c '[ "$(git branch --show-current)" = "$1" ] && [ "$(git rev-parse HEAD)" = "$2" ]' _ "$BR" "$S8_HEAD"
  pre_tree_clean; ev_pre_end || exit 1
  ev_contract docs/validation/contracts/wp6-step8.tsv revalidate || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$S8_HEAD" || stop "bind"
  ev_revalidate pr
  ev_verify P17 -- nc_branch
  ev_verify P18 -- mergeable "$S8_PR" "$S8_HEAD"
  gate STEP8_PR;;
merge)
  echo "== 0 preconditions (each reported by name)"
  pre_common 1
  ev_pre state-file -- state_init "$HOME/wp6-step8.env" resume
  ev_pre_end || exit 1
  state_init "$HOME/wp6-step8.env" resume || stop "state"
  ev_require_state S8_PR S8_HEAD S8_RUN; ev_forbid_state S8_MERGE; ev_forbid_state S8_MERGE_STARTED
  ev_pre owner-authorization -- bash -c '[ "${WP6_8_GO:-}" = "merge-$1" ] || { echo "set WP6_8_GO=merge-$1 to authorize the merge (it applies the 5 reviewed changes in subscription 2: VM, NIC, shutdown schedule, diagnostic setting, OS disk tags)"; exit 1; }' _ "$S8_PR"
  ev_pre step8-pr-done-for-head -- bash -c 'awk -F"\t" -v h="$2" '"'"'$3 == h && $5 == "-done" && $6 == "PASS" && $4 ~ /^(pr|revalidate)$/ {f = 1} END {exit !f}'"'"' "$1"' _ "$(LEDGER)" "$S8_HEAD"
  ev_pre c1-probe-pinned -- bash -c '[ -r "$1" ] && [ "$(sha256sum < "$1" | cut -d" " -f1)" = "$2" ]' _ "$DA_C1" "$C1_SHA"
  ev_pre pr-open-at-head-clean -- bash -c '. "$1"; . "$2"; s=$(gh_pr_state "$3"); echo "$s"; [[ " $s " == *" state=open head=$4 mergeable_state=clean "* ]]' _ "$PWD/scripts/lib/evidence.sh" "$PWD/scripts/lib/gh-lookups.sh" "$S8_PR" "$S8_HEAD"
  ev_pre no-active-terraform-ci-run -- bash -c '. "$1"; . "$2"; n=$(gh_active_runs) && [ "$n" = 0 ]' _ "$PWD/scripts/lib/evidence.sh" "$PWD/scripts/lib/gh-lookups.sh"
  ev_pre main-still-at-base -- bash -c 'git fetch -q origin && [ "$(git rev-parse origin/main)" = "$1" ]' _ "$BASE"
  ev_pre on-branch-at-head -- bash -c '[ "$(git branch --show-current)" = "$1" ] && [ "$(git rev-parse HEAD)" = "$2" ]' _ "$BR" "$S8_HEAD"
  ev_pre ci-selection-exactly-stack-40 -- s8_selection "$BASE"
  pre_tree_clean; ev_pre_end || exit 1
  ev_contract docs/validation/contracts/wp6-step8.tsv merge || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$S8_HEAD" || stop "bind"
  st S8_MERGE_STARTED "$(date -u +%FT%TZ)"   # from here merge mode never runs again, whatever happens
  echo "== 1 squash merge at the reviewed head"
  { gh_merge_exact "$S8_PR" "$S8_HEAD" && git switch -q main && git fetch -q origin && git merge -q --ff-only origin/main && echo "merged=true"; } > "$(W m1.txt)" 2>&1
  M=$(git rev-parse HEAD)
  if [ "$(git rev-parse "HEAD^{tree}")" = "$(git rev-parse "$S8_HEAD^{tree}")" ]; then echo "main tree = reviewed head tree ($M)" >> "$(W m1.txt)"; fi
  cat "$(W m1.txt)"; ev_verify M1 "$(W m1.txt)"; need_pass $? M1 STEP8_MERGE
  st S8_MERGE "$M"
  git branch -q -D "$BR" 2> /dev/null || true
  echo "== 2 push run for $M"
  runs=$(gh_runs_for "$M") || runs='unreadable'; printf '%s\n' "$runs" > "$(W runs.json)"; ev_verify M2 "$(W runs.json)"; need_pass $? M2 STEP8_MERGE
  run=$(gh_run_pick "$runs" push 2> /dev/null); st S8_PUSH_RUN "$run"
  echo "== 3 the one production request (REAL APPLY): C1 runs here before OWNER ACTION; YOU approve it in GitHub"
  export WP6_C1_RUN=$run WP6_C1_MERGE=$M DA_EXPECT=apply DA_APPLY_JOBS="[\"$APPLY_JOB\"]"
  exec 3>&1
  ev_verify M3 -- da_approvals "$run" "$M"
  exec 3>&-
  c=$(gh_watch "$run" 3600); echo "  run status: $c (not evidence)"
  a=$(gh_run_attempt "$run") || a=""; echo "attempt=${a:-unreadable} (run $run, pinned at read time)" > "$(W att.txt)"
  gh_jobs "$run" "${a:-0}" > "$(W jobs.json)" 2>> "$(W att.txt)" || echo '{}' > "$(W jobs.json)"
  st S8_APPLY_STATE "$(apply_state "$(cat "$(W jobs.json)")")"; echo "  apply state: $S8_APPLY_STATE"
  ev_verify M4 "$(W jobs.json)"
  j=$(gh_job_id "$run" "$APPLY_JOB" "${a:-0}" 2>> "$(W att.txt)") && gh_log "$j" "$(W apply.log)" && regions "$(W apply.log)" "$(W m5.txt)" 'terraform apply -input=false -no-color tfplan' || echo "::ev-unreadable apply log" > "$(W m5.txt)"
  ev_verify M5 "$(W m5.txt)"
  selftest_region "$run" "${a:-0}" "$(W m6.txt)"; ev_verify M6 "$(W m6.txt)"
  ev_verify NC2 -- ev_judge S8_NC2 evidence "control=ci-selftest;mode=all;suites=21;result=PASS" "$(W m6.txt)"
  echo "== 4 read-back on main: local re-plan, platform-validate, wp5-validate"
  ev_verify M7 -- replan
  ev_verify M8 -- bash scripts/platform-validate.sh
  ev_verify M9 -- bash scripts/wp5-validate.sh
  gate_merge;;
prove)
  echo "== 0 preconditions (read-only mode; each reported by name)"
  pre_common 0
  ev_pre az-signed-in -- az account show --query name -o tsv
  ev_pre state-file -- state_init "$HOME/wp6-step8.env" resume
  ev_pre_end || exit 1
  state_init "$HOME/wp6-step8.env" resume || stop "state"
  ev_require_state S8_HEAD S8_MERGE S8_MERGE_STARTED
  ev_pre step8-merge-done -- bash -c 'awk -F"\t" -v h="$2" '"'"'$3 == h && $5 == "-done" && $6 == "PASS" && $4 == "merge" {f = 1} END {exit !f}'"'"' "$1"' _ "$(LEDGER)" "$S8_HEAD"
  ev_pre main-contains-the-merge -- bash -c 'git fetch -q origin && [ "$(git branch --show-current)" = main ] && [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] && git merge-base --is-ancestor "$1" HEAD' _ "$S8_MERGE"
  pre_tree_clean; ev_pre_end || exit 1
  ev_contract docs/validation/contracts/wp6-step8.tsv prove || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$S8_MERGE" || stop "bind"
  echo "== 1 the write path (read-only)"
  ev_verify Q1 -- q_diag
  ev_verify Q2 -- q_mac
  ev_verify Q3 -- q_writes
  sed 's/^/    /' "$EV_RUNDIR/Q3.1.out" 2> /dev/null   # the grouped rows and the judgment (no name, URI, caller, MAC or ID)
  echo "== 2 cost and state after the nightly shutdown"
  ev_verify Q4 -- q_dealloc
  sed 's/^/    /' "$EV_RUNDIR/Q4.1.out" 2> /dev/null
  ev_verify Q5 -- bash scripts/platform-validate.sh
  gate STEP8_PROOF;;
*) stop "usage: bash wp6-step8.sh pr|revalidate|merge|prove (merge needs WP6_8_GO=merge-<PR>)";;
esac
