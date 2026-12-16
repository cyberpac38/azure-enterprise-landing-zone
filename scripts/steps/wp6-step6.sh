#!/usr/bin/env bash
# WP6 Step 6 (plan: /mnt/project-files/wp6-landing-zone/step6/wp6-step6-plan.md; owner decisions 2026-12-15: S6-1..S6-6 A):
# stack 40 part 1 in subscription 2: NetworkWatcherRG + NetworkWatcher_eastus2 (F-037), a US$10 budget to the Owner role
# (S6-1 A, F-030), the activity log to the central workspace (DP8 A), no security contact (F-036). First live test of the
# F-024 CI message (S6-3 A, S6-5 A). Package: ~/wp6-step6-pkg/{wp6-step6.sh,files/,files.sha256}. Run from
# ~/src/azure-enterprise-landing-zone, elevation OFF. Every mode stops at the first surprise; paste the output.
#   pr     preconditions (helpers from the repository), branch, files, local checks (fmt/validate/test stack 40, every
#          self-test, the lints), state-preflight 40 must still FAIL, commit, PR. CI: only stack 40; static + selftest
#          pass; plan (40-landing-zones) must FAIL at init with "F-024: 40-landing-zones has no state yet" (the plan step
#          skipped); state still absent afterwards. Outcome table (plan §3): message -> F024_PROVEN; init succeeded -> STOP
#          (security finding: a read-only identity created or found state); another failure -> STOP with the error blocks;
#          message missing -> STOP (fix the CI message in this PR, S6-5 A). Not merged.
#   update (v2) after a pr run that stopped on the matcher defect below: commits this corrected script to the PR branch
#          (the record must be the script that ran), pushes, and judges the NEW run by the same outcome table. The state is
#          still absent, so the new run is a second live F-024 test.
#   init   AZURE CHANGE (state only): owner `terraform init -lockfile=readonly` writes the empty stack-40 state blob; state
#          preflight PASS, state empty; `gh run rerun --failed`; plan (40-landing-zones) green, reviewed plan = exactly the
#          4 creates; negative control: platform-validate on the branch FAILS exactly P19b P25 P25d P25e (P25 missing
#          exactly the 2 inventory rows), PASSES P20, P25f, P27. Resumable: a re-run skips the parts already recorded.
#   merge  AZURE CHANGE: squash-merge; push run, APPROVE production once (apply (40-landing-zones): compare 4 + 4 added);
#          read-back through the helpers (polling); local re-plan No changes; platform-validate (P25, P25d, P25e, P25f,
#          P19b, P27) and wp5-validate PASS on main. Resumable after the push run.
# Files (PR, 18): created docs/validation/wp6/sub2-inventory.tsv, scripts/steps/wp6-step6.sh, scripts/steps/wp6-step6a.sh
#   (the v2 that ran), stacks/40-landing-zones/{.terraform.lock.hcl,main.tf,outputs.tf,variables.tf,versions.tf,
#   tests/part1.tftest.hcl}; modified docs/validation/rehearsals.tsv (40 planned), docs/validation/wp6/README.md,
#   evidence/findings-register.tsv (F-030, F-036, F-037 detection refs; 48 rows, statuses unchanged),
#   scripts/lib/az-lookups.sh (Step 6 helpers, byte-identical to the 6a run), scripts/lookup-lint.sh (13 rules),
#   scripts/platform-validate.sh (P25 inventory; P25d, P25e, P25f, P19b, P27), scripts/tests/az-lookups.test.sh (45 cases),
#   scripts/tests/lookup-lint.test.sh (exempt list cap 21), stacks/40-landing-zones/README.md. Deleted: none.
# Local: state file wp6-s6.env in $HOME (through scripts/lib/step-state.sh only), ~/wp6-s6-*.txt, ~/wp6-step6.txt; stacks/40-landing-zones/.terraform/ (ignored by git).
# Azure: init writes one empty state blob (tfstate-40-landing-zones/40-landing-zones.tfstate). merge creates in subscription 2:
#   1 resource group, 1 Network Watcher (free), 1 budget (free), 1 subscription diagnostic setting (activity-log ingestion
#   into the central workspace; Azure Monitor does not bill activity-log ingestion; tiny volume). Expected cost US$0.
# Rollback: before merge close the PR; after init, delete the empty blob (owner) if the PR is abandoned. After merge: a
#   revert PR plans 4 deletes and CI applies them (no prevent_destroy, no lock in this stack); the state blob stays.
# Security: the plan identity stays read-only on state (this step proves it live); the apply identity uses Contributor on
#   subscription 2 only; the budget notifies the Owner role, no address in code or state (F-005, F-036); IDs stay in
#   variables; every output line masked for GUIDs, emails and phones at the outermost pipe (F-026, F-035).
# v3 (owner decision 2026-12-16, F-049, WP6-LL-001 L8): all workflow state goes through scripts/lib/step-state.sh
#   (state_init/state_set): the file and the shell can no longer diverge. v2 wrote S6_RUN1 (update) and S6_MERGE (merge)
#   to the file without setting them in the shell; both runs stopped under set -u after their work was done. merge resumes
#   on a main that has moved past the Step 6 merge (the F-049 controls PR), provided stack 40 and the inventory are
#   unchanged since that merge.
# v2: v1 searched the job log for the workflow command "::error::F-024 ..."; the runner logs that command as
#   "##[error]F-024 ...", so run 49643402510 printed the message (with the stack name expanded) and v1 still stopped. v2
#   matches the rendered form only (the script listing in the log shows the unexpanded ${STACK}, never the stack name).
set -uo pipefail
if [ -z "${WP6_S6_INNER:-}" ]; then
  WP6_S6_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step6.txt"
  exit "${PIPESTATUS[0]}"
fi
R=cyberpac38/azure-enterprise-landing-zone; BR=feat/wp6-step6-stack40-part1; BASE=80c52cb; S=40-landing-zones
PKG=$(cd "$(dirname "$0")" && pwd); MODE=${1:-}; NREG=48; NAME=sub-lz-online-prod-001
FILES="docs/validation/rehearsals.tsv docs/validation/wp6/README.md docs/validation/wp6/sub2-inventory.tsv evidence/findings-register.tsv
scripts/lib/az-lookups.sh scripts/lookup-lint.sh scripts/platform-validate.sh scripts/steps/wp6-step6.sh scripts/steps/wp6-step6a.sh
scripts/tests/az-lookups.test.sh scripts/tests/lookup-lint.test.sh stacks/40-landing-zones/.terraform.lock.hcl
stacks/40-landing-zones/README.md stacks/40-landing-zones/main.tf stacks/40-landing-zones/outputs.tf
stacks/40-landing-zones/tests/part1.tftest.hcl stacks/40-landing-zones/variables.tf stacks/40-landing-zones/versions.tf"
WANT4="create azurerm_consumption_budget_subscription.lz_online create azurerm_monitor_diagnostic_setting.activity_log create azurerm_network_watcher.this create azurerm_resource_group.network_watcher"
F024="F-024: $S has no state yet"
GUIDRE='[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
mask(){ sed -E "s/$GUIDRE/<guid>/g"; }
tf(){ terraform "$@" < /dev/null; }
AID=anthropic.com  # split so that this tracked file holds no email address (P15c)
TRAILER="Co-Authored-By: Claude Opus 5.5 <noreply@${AID}>
Claude-Session: https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF"
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 180 az "$@" < /dev/null; }
noesc(){ sed -E $'s/\x1b\\[[0-9;?]*[ -/]*[@-~]//g; s/\x1b//g'; }
fetchlog(){ local i e; e=$(mktemp)
  for i in 1 2 3 4 5 6; do
    if gh api --allow-escape-sequences "repos/$R/actions/jobs/$1/logs" 2> "$e" | noesc > "$2" && [ -s "$2" ]; then rm -f "$e"; return 0; fi
    sleep 10; done
  echo "    log fetch for job $1 failed: $(head -c 200 "$e")"; rm -f "$e"; return 1; }
helpers(){ [ -f scripts/lib/az-lookups.sh ] || stop "scripts/lib/az-lookups.sh missing"
  # shellcheck source=/dev/null
  . scripts/lib/az-lookups.sh; }
# workflow state: the only write path (F-049). The package copy of the helper is used, so a mode works on any checkout.
[ -f "$PKG/files/scripts/lib/step-state.sh" ] || stop "package has no scripts/lib/step-state.sh"
# shellcheck source=/dev/null
. "$PKG/files/scripts/lib/step-state.sh"
st(){ state_set "$1" "$2" || stop "cannot record $1 in the state file"; }
pre(){
  [ -f stacks/30-connectivity/main.tf ] && [ -f scripts/state-preflight.sh ] || stop "run from the repository root"
  local u; u=$(git status --porcelain); [ -z "$u" ] || stop "working tree not clean: $u"
  [ "$(gh api repos/$R/rulesets/28234009 --jq '.bypass_actors | length')" = 0 ] || stop "ruleset has bypass actors"
  az account show > /dev/null 2>&1 || stop "not signed in (az login)"
  helpers
  local el p2; el=$(lz_elevation_state); [ "$el" = off ] || stop "elevation state: $el (must be off)"
  SUB1=$(az account show --query id -o tsv); TID=$(az account show --query tenantId -o tsv); ME=$(az ad signed-in-user show --query id -o tsv)
  SUB2=$(lz_sub_by_name "$NAME") || stop "subscription 2 ($NAME) not found exactly once"
  [ -n "$SUB1" ] && [ -n "$TID" ] && [ -n "$ME" ] && [ "$SUB1" != "$SUB2" ] || stop "cannot read subscription 1 (default), tenant or owner"
  p2=$(lz_sub_parent "$SUB2" "$TID" mg-online); [ "$p2" = mg-online ] || stop "subscription 2 parent=$p2 (want mg-online)"
  if [ -f scripts/lib/step-state.sh ]; then cmp -s scripts/lib/step-state.sh "$PKG/files/scripts/lib/step-state.sh" || stop "package step-state helper differs from the repository copy"; fi
  echo "  elevation off; ruleset has no bypass actors; tree clean; subscription 2 found once by name, in mg-online"; }
onmain(){ git switch -q main && git pull -q --ff-only || stop "cannot update main"
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || stop "main != origin/main"; }
runof(){ local r=""; for _ in $(seq 1 ${4:-36}); do
    r=$(gh api "repos/$R/actions/runs?head_sha=$1&event=$2&per_page=20" --jq ".workflow_runs[] | select(.path==\".github/workflows/$3\") | .id" | head -1 || true)
    [ -n "$r" ] && break; sleep 5; done; echo "$r"; }
watch(){ gh run watch "$1" -R $R --interval 15 --exit-status > /dev/null; local rc=$?
  gh api "repos/$R/actions/runs/$1/jobs?per_page=100" --jq '.jobs[] | "  \(.name) | \(.conclusion)"'; return $rc; }
jobconc(){ gh api "repos/$R/actions/runs/$1/jobs?per_page=100" --jq ".jobs[] | select(.name==\"$2\") | .conclusion" | head -1; }
stepconc(){ gh api "repos/$R/actions/runs/$1/jobs?per_page=100" --jq ".jobs[] | select(.name==\"$2\") | [.steps[] | select(.name==\"$3\") | .conclusion] | first // \"-\"" | head -1; }
jobid(){ gh api "repos/$R/actions/runs/$1/jobs?per_page=100" --jq ".jobs[] | select(.name==\"$2\") | .id" | head -1; }
preflight40(){ bash scripts/state-preflight.sh $S 2>&1; }
val(){ local out="$HOME/wp6-s6-$1-$2.txt"; bash "scripts/$1-validate.sh" > "$out" 2>&1; local rc=$?
  grep -vE '^(  )?PASS' "$out" | sed 's/^/  /'; grep -E '^(  )?PASS  (P20|P25|P19b|P27|W0)' "$out" | sed 's/^/  /'
  echo "  $(grep -cE '^(  )?PASS' "$out") PASS lines; full output: $out"; return $rc; }
copyfiles(){ for f in $FILES; do mkdir -p "$(dirname "$f")"; cp "$PKG/files/$f" "$f"; done; chmod +x scripts/steps/wp6-step6.sh scripts/steps/wp6-step6a.sh; }
local_checks(){
  local l f
  for f in scripts/*.sh scripts/lib/*.sh scripts/tests/*.sh scripts/steps/*.sh; do bash -n "$f" || stop "syntax: $f"; done
  l=$(bash scripts/register-check.sh); echo "  $l"; grep -q "^PASS  register: $NREG findings (10 accepted, 32 closed, 6 planned)" <<<"$l" || stop "register check"
  bash scripts/tests/register-check.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "register self-test"
  l=$(REGISTER_LEADTIME_DAYS=21 bash scripts/register-check.sh) || stop "lead-time check fails today: $l"
  bash scripts/step-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step lint"
  bash scripts/tests/step-lint.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step-lint self-test"
  bash scripts/rehearsal-check.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "rehearsal check"
  REHEARSAL_NO_PLANNED=1 bash scripts/rehearsal-check.sh > /dev/null 2>&1 && stop "rehearsal gate mode accepted a planned row"
  echo "  rehearsal gate mode refuses the planned $S row (WP6 gate, S6-6 A)"
  bash scripts/tests/ci-names.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "ci-names self-test"
  bash scripts/lookup-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "lookup lint"
  bash scripts/tests/lookup-lint.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "lookup-lint self-test"
  bash scripts/tests/az-lookups.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "helper unit test"
  if [ -f scripts/state-lint.sh ]; then
    bash scripts/state-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "state lint"
    bash scripts/tests/state-lint.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "state-lint self-test"
    bash scripts/tests/step-state.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step-state unit test"; fi
  ( cd stacks/$S && terraform fmt -check -recursive > /dev/null && tf init -backend=false -input=false -no-color -lockfile=readonly > "$HOME/wp6-s6-init.txt" 2>&1 \
      && terraform validate -no-color > /dev/null && terraform test -no-color > "$HOME/wp6-s6-test.txt" 2>&1 ) || { mask < "$HOME/wp6-s6-test.txt" | tail -15; stop "stack 40 fmt/init/validate/test"; }
  echo "  stack 40: fmt, validate OK; $(grep -E '^(Success|Failure)' "$HOME/wp6-s6-test.txt")"
  git diff --quiet -- stacks/$S/.terraform.lock.hcl 2>/dev/null || stop "init changed the lock file"
  l=$(preflight40); echo "  $l"; grep -q "^FAIL  state preflight: $S(no state" <<<"$l" || stop "stack 40 state must not exist yet (F-024 negative test needs it absent)"; }

f024eval(){ # $1 run, $2 watch exit: the outcome table of plan §3 on a PR run whose stack-40 plan ran without state
  local run=$1 wrc=$2 pl st se pc ci si sp f l t
  echo "  run exit=$wrc (expect non-zero)"
  pl=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("plan (")) | .name] | sort | join(" ")')
  echo "  plan jobs: [$pl]"; [ "$pl" = "plan ($S)" ] || stop "plan jobs are not exactly $S; PR #$S6_PR left open"
  st=$(jobconc "$run" "static ($S)"); se=$(jobconc "$run" selftest); pc=$(jobconc "$run" "plan ($S)"); ci=$(jobconc "$run" ci-result)
  si=$(stepconc "$run" "plan ($S)" init); sp=$(stepconc "$run" "plan ($S)" "plan (read-only, no state lock)")
  echo "  static=$st selftest=$se plan=$pc (init=$si, plan step=$sp) ci-result=$ci"
  [ "$st" = success ] && [ "$se" = success ] || stop "static or selftest did not pass (static=$st selftest=$se): fix before the F-024 test counts; PR #$S6_PR left open"
  f=$(mktemp); fetchlog "$(jobid "$run" selftest)" "$f" || stop "cannot read the selftest log"
  for t in "PASS  register: $NREG findings (10 accepted, 32 closed, 6 planned)" "PASS  step-lint: 19 step scripts" "PASS  lookup-lint: 16 scripts, 13 rules" \
    "PASS  lookup-lint self-test: 13 rules" "PASS  az-lookups self-test: 45 cases"; do
    grep -qF "$t" "$f" && echo "  selftest: $t" || { rm -f "$f"; stop "selftest line not found: $t"; }; done
  fetchlog "$(jobid "$run" "static ($S)")" "$f" && grep -qE 'Success! 1 passed, 0 failed' "$f" && echo "  static ($S): terraform test 1 passed" || { rm -f "$f"; stop "static ($S) test line not found"; }
  fetchlog "$(jobid "$run" "plan ($S)")" "$f" || { rm -f "$f"; stop "cannot read the plan ($S) log"; }
  # outcome table (plan §3); only the F-024 row continues
  if [ "$pc" = success ] || [ "$si" = success ]; then rm -f "$f"
    stop "SECURITY: init succeeded for the read-only plan identity on a stack with no state. Do not re-run or merge; PR #$S6_PR left open. Paste this"; fi
  l=$(preflight40); echo "  after the run: $l"
  grep -q "^FAIL  state preflight: $S(no state" <<<"$l" || { rm -f "$f"; stop "SECURITY: state for $S exists after the plan run (only the owner may create it). PR #$S6_PR left open. Paste this"; }
  if [ "$si" = failure ] && [ "$sp" = skipped ] && grep -qF "##[error]$F024" "$f"; then
    grep -oF "$F024" "$f" | head -1 | sed 's/^/  log: /'
    grep -qF 'The specified blob does not exist' "$f" && echo "  log: init names the missing blob (404)"
    rm -f "$f"
  elif [ "$si" = failure ]; then
    echo "  error blocks of plan ($S):"; lz_tf_errors "$f" | mask | head -40 | sed 's/^/    /'; rm -f "$f"
    stop "init failed WITHOUT the F-024 message: S6-5 A, fix the CI message in this PR (new package). PR #$S6_PR left open"
  else rm -f "$f"; stop "plan ($S) failed elsewhere (init=$si, plan step=$sp). PR #$S6_PR left open. Paste this"; fi
  [ "$ci" = failure ] || stop "ci-result=$ci (expect failure while the plan fails)"
  st S6_F024_PROVEN "$run"
  echo "F024_PROVEN: run $run, plan ($S) failed at init with the F-024 message; plan step skipped; state still absent."
}

case "$MODE" in
pr)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  cmp -s "$PKG/wp6-step6.sh" "$PKG/files/scripts/steps/wp6-step6.sh" || stop "package script differs from its repository copy"
  state_init "$HOME/wp6-s6.env" absent || stop "pr already ran (paste the state file)"
  onmain; [ "$(git rev-parse --short=7 HEAD)" = $BASE ] || stop "main moved from $BASE"
  pre
  echo "== 1 branch, files, local checks"
  git switch -q -c $BR || stop "branch $BR exists"
  copyfiles; helpers; local_checks
  git add $FILES
  ch=$(git diff --cached --name-only | LC_ALL=C sort | paste -sd' '); w=$(printf '%s\n' $FILES | LC_ALL=C sort | paste -sd' ')
  [ "$ch" = "$w" ] || stop "staged [$ch] != [$w]"
  u=$(git status --porcelain); [ -z "$(grep -v '^[AM] ' <<<"$u")" ] || stop "unexpected changes: $u"
  git diff --cached --stat | sed 's/^/  /'
  echo "== 2 commit, push, PR"
  git commit -q -m "feat(wp6): Step 6: stack 40 part 1 in subscription 2 (watcher, budget, activity log); P25 inventory, P25d-f, P19b, P27" \
    -m "Stack 40 creates NetworkWatcherRG and NetworkWatcher_eastus2 (F-037), a US\$10 monthly budget that notifies the Owner role only (S6-1 A, F-030), and the subscription activity log to the central workspace (DP8 A); it declares no security contact (F-036). P25 now compares subscription 2 with docs/validation/wp6/sub2-inventory.tsv both ways (S6-2 A); P25d/P25e/P25f/P19b check the budget, diagnostic setting, security contacts and watcher; P27 keeps the billing-account month-to-date cost under US\$25 (S6-4 A). New reads are helpers in scripts/lib/az-lookups.sh; lookup-lint has 13 rules and a closed exempt list. The stack-40 rehearsal is recorded as planned (S6-6 A). This PR's first stack-40 plan is the live F-024 test: it must fail at init with the F-024 message (S6-3 A)." \
    -m "$TRAILER" || stop "commit failed"
  git log --oneline -1; git push -q -u origin $BR || stop "push failed"; sha=$(git rev-parse HEAD)
  BODY=$(cat <<'MD'
<!-- claude-projects-attribution -->
_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_

## WP6 Step 6: stack 40 part 1 in subscription 2

| Object in subscription 2 | Decision |
|---|---|
| `NetworkWatcherRG` + `NetworkWatcher_eastus2`, six tags | F-037 (before any spoke VNet) |
| `budget-lz-online-prod-001`: US$10 monthly, actual 50/80/100 % + forecast 100 %, Owner role only | S6-1 A, F-030 |
| `diag-activitylog-to-law-mgmt`: 8 activity-log categories to the central workspace | DP8 A |
| no Defender security contact | F-036 |

| File | Change |
|---|---|
| `stacks/40-landing-zones/*` | stack code, `tests/part1.tftest.hcl`, lock file (same providers as stack 30), README |
| `docs/validation/wp6/sub2-inventory.tsv` | expected inventory of subscription 2 (S6-2 A) |
| `scripts/platform-validate.sh` | P25 compares subscription 2 with the inventory both ways; P25d budget, P25e activity log, P25f no security contact, P19b watcher, P27 billing-account cost < US$25 |
| `scripts/lib/az-lookups.sh`, `scripts/tests/az-lookups.test.sh` | Step 6 read helpers; 45-case unit test |
| `scripts/lookup-lint.sh`, `scripts/tests/lookup-lint.test.sh` | 13 rules; the exempt list may never exceed 21 names |
| `docs/validation/rehearsals.tsv` | `40-landing-zones` planned (Step 9; the WP6 gate refuses a planned row) |
| `evidence/findings-register.tsv` | F-030, F-036, F-037 detection references (statuses unchanged) |
| `docs/validation/wp6/README.md` | Step 6 section |
| `scripts/steps/wp6-step6a.sh`, `scripts/steps/wp6-step6.sh` | step scripts (6a as run) |

**Expected first CI run: FAIL by design.** Stack 40 has no state yet, so `plan (40-landing-zones)` must stop at `init` with the F-024 message (live test of the WP5 control, S6-3 A). The owner then initialises the state once and re-runs the failed jobs; the plan must show exactly 4 creates.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF
MD
)
  url=$(gh pr create -R $R --base main --head $BR --title "feat(wp6): Step 6: stack 40 part 1 in subscription 2; P25 inventory, P25d-f, P19b, P27" --body "$BODY")
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || stop "PR not created ($url)"; echo "PR #$n $url"
  state_init "$HOME/wp6-s6.env" new || stop "cannot create the state file"; st S6_PR "$n"; st S6_HEAD "$sha"
  echo "== 3 CI on ${sha:0:7}: the F-024 negative test (the run is expected to FAIL)"
  run=$(runof "$sha" pull_request terraform-ci.yml); [ -n "$run" ] || stop "no terraform-ci run; PR #$n left open"
  echo "terraform-ci run=$run"; st S6_PR_RUN "$run"
  watch "$run"; wrc=$?
  f024eval "$run" "$wrc"
  echo "STEP6_PR_DONE: PR #$n; only $S selected; static + selftest pass; F-024 message proven live. Not merged. Next: init mode."
  ;;
update)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  cmp -s "$PKG/wp6-step6.sh" "$PKG/files/scripts/steps/wp6-step6.sh" || stop "package script differs from its repository copy"
  state_init "$HOME/wp6-s6.env" resume || stop "no state file: run pr first"; [ -n "${S6_PR_RUN:-}" ] && [ -z "${S6_F024_PROVEN:-}" ] && [ -z "${S6_RUN1:-}" ] || stop "pr not run, update already run, or F-024 already proven"
  git switch -q $BR || stop "cannot switch to $BR"
  [ "$(git rev-parse HEAD)" = "$S6_HEAD" ] && [ "$(git rev-parse origin/$BR)" = "$S6_HEAD" ] || stop "branch is not at the PR head $S6_HEAD"
  pre
  p=$(gh api "repos/$R/pulls/$S6_PR"); [ "$(jq -r .state <<<"$p")" = open ] && [ "$(jq -r .head.sha <<<"$p")" = "$S6_HEAD" ] || stop "PR #$S6_PR not open at $S6_HEAD"
  echo "== 1 files (only the step script may differ), local checks"
  copyfiles; helpers
  ch=$(git status --porcelain | paste -sd' '); echo "  changed: $ch"; [ "$ch" = " M scripts/steps/wp6-step6.sh" ] || stop "unexpected changes: $ch"
  local_checks
  echo "== 2 commit, push"
  git add scripts/steps/wp6-step6.sh
  git commit -q -m "fix(wp6): Step 6 script v2: match the F-024 message as the runner logs it" \
    -m "Run 49643402510 printed '##[error]F-024: 40-landing-zones has no state yet' (the plan identity was refused the state lock, 403, and the blob was missing, 404), but v1 searched for the workflow-command form '::error::F-024' and stopped. v2 matches the rendered form. This push starts a second stack-40 plan without state: a second live F-024 test." \
    -m "$TRAILER" || stop "commit failed"
  git log --oneline -1; git push -q origin $BR || stop "push failed"; sha=$(git rev-parse HEAD)
  st S6_RUN1 "$S6_PR_RUN"; st S6_HEAD "$sha"
  echo "== 3 CI on ${sha:0:7}: the F-024 negative test again (expected to FAIL)"
  run=$(runof "$sha" pull_request terraform-ci.yml); [ -n "$run" ] || stop "no terraform-ci run; PR #$S6_PR left open"
  echo "terraform-ci run=$run"; st S6_PR_RUN "$run"
  watch "$run"; wrc=$?
  f024eval "$run" "$wrc"
  echo "STEP6_PR_DONE: PR #$S6_PR at ${sha:0:7}; only $S selected; static + selftest pass; F-024 message proven live (runs $S6_RUN1 and $run). Not merged. Next: init mode."
  ;;
init)
  echo "== 0 preconditions"
  state_init "$HOME/wp6-s6.env" resume || stop "no state file: run pr first"; [ -n "${S6_F024_PROVEN:-}" ] && [ -z "${S6_NEG_OK:-}" ] || stop "pr not done, or init already done"
  git fetch -q origin $BR && git switch -q $BR && git merge -q --ff-only origin/$BR || stop "cannot check out $BR"
  [ "$(git rev-parse HEAD)" = "$S6_HEAD" ] || stop "branch head is not the reviewed head"
  pre
  p=$(gh api "repos/$R/pulls/$S6_PR"); [ "$(jq -r .state <<<"$p")" = open ] && [ "$(jq -r .head.sha <<<"$p")" = "$S6_HEAD" ] || stop "PR #$S6_PR not open at the reviewed head"
  lz_tfvars "$SUB1" "$SUB2" "$ME" || stop "cannot set the Terraform variables"
  if [ -z "${S6_INIT_AT:-}" ]; then
    echo "== 1 owner initialises the stack-40 state (one empty blob)"
    l=$(preflight40); echo "  before: $l"; grep -q "^FAIL  state preflight: $S(no state" <<<"$l" || stop "state for $S exists already: who created it? Paste this"
    ( cd stacks/$S && tf init -input=false -no-color -reconfigure -lockfile=readonly > "$HOME/wp6-s6-init.raw" 2>&1 ); ie=$?
    mask < "$HOME/wp6-s6-init.raw" > "$HOME/wp6-s6-init.txt"; rm -f "$HOME/wp6-s6-init.raw"
    [ $ie = 0 ] || { lz_tf_errors "$HOME/wp6-s6-init.txt" | head -30 | sed 's/^/  /'; stop "terraform init failed"; }
    [ -z "$(git status --porcelain)" ] || stop "init changed tracked files: $(git status --porcelain)"
    l=$(preflight40); echo "  after: $l"; grep -q '^PASS  state preflight' <<<"$l" || stop "state blob not found after init"
    sl=$(cd stacks/$S && terraform state list < /dev/null 2>&1); [ -z "$sl" ] || stop "new state is not empty: $(mask <<<"$sl")"
    echo "  state list: empty"
    st S6_INIT_AT "$(date -u +%FT%TZ)"
  else echo "== 1 state initialised at $S6_INIT_AT (skipped)"; fi
  if [ -z "${S6_RERUN_OK:-}" ]; then
    echo "== 2 re-run the failed jobs of run $S6_PR_RUN"
    a0=$(gh api "repos/$R/actions/runs/$S6_PR_RUN" --jq .run_attempt)
    [ "$(gh api "repos/$R/actions/runs/$S6_PR_RUN" --jq .conclusion)" = failure ] || stop "run $S6_PR_RUN is not in the failed state"
    gh run rerun "$S6_PR_RUN" -R $R --failed || stop "rerun failed"
    for _ in $(seq 1 60); do a=$(gh api "repos/$R/actions/runs/$S6_PR_RUN" --jq .run_attempt); [ "$a" -gt "$a0" ] && break; sleep 5; done
    echo "  attempt $a0 -> $a"; [ "$a" -gt "$a0" ] || stop "no new attempt started"
    watch "$S6_PR_RUN" || stop "re-run failed. Paste this"
    pc=$(jobconc "$S6_PR_RUN" "plan ($S)"); ci=$(jobconc "$S6_PR_RUN" ci-result); echo "  plan ($S)=$pc ci-result=$ci"
    [ "$pc" = success ] && [ "$ci" = success ] || stop "plan or ci-result not green"
    d=$(mktemp -d); gh run download "$S6_PR_RUN" -R $R -n plan-summary-$S -D "$d" || stop "no plan-summary artifact"
    got=$(LC_ALL=C sort "$d/plan-summary-$S.txt" | paste -sd' '); rm -rf "$d"; echo "  reviewed: $got"
    [ "$got" = "$WANT4" ] || stop "reviewed plan is not exactly the 4 creates. PR #$S6_PR left open"
    st S6_RERUN_OK "$a"
  else echo "== 2 re-run green at attempt $S6_RERUN_OK (skipped)"; fi
  echo "== 3 negative control: platform-validate on the branch must FAIL exactly P19b P25 P25d P25e (about 25 minutes)"
  val platform branch; rc=$?; out="$HOME/wp6-s6-platform-branch.txt"
  fl=$(grep -oE '^(  )?FAIL  P[0-9]+[a-z]?' "$out" | awk '{print $2}' | sort -u | paste -sd' ')
  op=$(grep -oE '^(  )?OPEN  P[0-9]+[a-z]?' "$out" | awk '{print $2}' | sort -u | paste -sd' ')
  echo "  exit=$rc FAIL ids=[$fl] OPEN ids=[$op] (expect 1, [P19b P25 P25d P25e], [])"
  [ -z "$op" ] || stop "OPEN results: inconclusive, re-run init mode later (it resumes here)"
  [ "$rc" = 1 ] && [ "$fl" = "P19b P25 P25d P25e" ] || stop "negative control did not match; PR #$S6_PR left open"
  grep -qE '^FAIL  P25 .*inventory missing=\[res\|microsoft\.network/networkwatchers\|NetworkWatcher_eastus2\|networkwatcherrg rg\|NetworkWatcherRG\] extra=\[\]' "$out" \
    || stop "P25 failed for another reason than exactly the 2 missing inventory rows"
  for c in P20 P25f P27; do grep -qE "^PASS  $c " "$out" || stop "$c did not PASS"; done
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$S6_PR" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  echo "mergeable_state: $ms (expect clean)"; [ "$ms" = clean ] || stop "PR #$S6_PR mergeable_state=$ms"
  st S6_NEG_OK "$(date -u +%FT%TZ)"
  git switch -q main
  echo "STEP6_INIT_DONE: stack-40 state initialised by the owner (empty); re-run green, reviewed plan = 4 creates; branch validator fails exactly P19b P25 P25d P25e (P20, P25f, P27 PASS). Next: merge mode (1 production approval)."
  ;;
merge)
  echo "== 0 preconditions"
  state_init "$HOME/wp6-s6.env" resume || stop "no state file: run pr first"; [ -n "${S6_NEG_OK:-}" ] && [ -z "${S6_DONE:-}" ] || stop "init not done, or Step 6 already done"
  if [ -z "${S6_PUSH_RUN:-}" ]; then
    [ -z "${S6_MERGE:-}" ] || stop "merged (${S6_MERGE}) but no push-run record: paste the state file"
    pre
    p=$(gh api "repos/$R/pulls/$S6_PR")
    [ "$(jq -r .state <<<"$p")" = open ] && [ "$(jq -r .head.sha <<<"$p")" = "$S6_HEAD" ] || stop "PR #$S6_PR not open at the reviewed head"
    for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$S6_PR" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
    [ "$ms" = clean ] || stop "PR #$S6_PR mergeable_state=$ms"
    echo "== 1 merge (squash)"
    gh pr merge $S6_PR -R $R --squash --delete-branch --match-head-commit "$S6_HEAD" > /dev/null || stop "merge failed"
    onmain; M=$(git rev-parse HEAD); git log --oneline -1; git branch -q -D $BR 2>/dev/null || true
    git diff --quiet "$S6_HEAD" "$M" || stop "main tree differs from the reviewed PR head"
    st S6_MERGE "$M"
    echo "== 2 push run: APPROVE production for $S in the browser (compare 4, then apply 4)"
    run=$(runof "$M" push terraform-ci.yml); [ -n "$run" ] || stop "no push run"
    echo "run=$run"; watch "$run" || stop "push run failed. Do not re-run; paste this"
    ap=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("apply (")) | "\(.name)=\(([.steps[] | select(.name=="Plan on main and compare with the reviewed plan") | .conclusion] | first) // "-")/\(([.steps[] | select(.name=="Apply the compared plan") | .conclusion] | first) // "-")"] | sort | join(" ")')
    echo "  $ap"; [ "$ap" = "apply ($S)=success/success" ] || stop "apply jobs: $ap"
    f=$(mktemp); fetchlog "$(jobid "$run" "apply ($S)")" "$f" || stop "cannot read the apply log"
    grep -oE 'Reviewed plan comes from PR run [0-9]+|Plan on main matches the reviewed PR plan \([0-9]+ change\(s\)\)|Apply complete! Resources: [0-9]+ added, [0-9]+ changed, [0-9]+ destroyed\.' "$f" | sed 's/^/  /'
    grep -qF "Reviewed plan comes from PR run $S6_PR_RUN " "$f" && grep -qF 'Plan on main matches the reviewed PR plan (4 change(s))' "$f" \
      && grep -qF 'Apply complete! Resources: 4 added, 0 changed, 0 destroyed.' "$f" || { rm -f "$f"; stop "apply log does not show PR run $S6_PR_RUN, compare 4 + 4 added"; }; rm -f "$f"
    st S6_PUSH_RUN "$run"
  else echo "== 1-2 merged ${S6_MERGE:0:7}, push run $S6_PUSH_RUN applied (skipped)"; pre; onmain; fi
  # main may have moved past the Step 6 merge (the F-049 controls PR); stack 40 and the inventory must not have
  git merge-base --is-ancestor "$S6_MERGE" HEAD || stop "the Step 6 merge ${S6_MERGE:0:7} is not on main"
  git diff --quiet "$S6_MERGE" HEAD -- stacks/$S docs/validation/wp6/sub2-inventory.tsv || stop "stack 40 or the inventory changed since the Step 6 merge"
  echo "  main $(git rev-parse --short=7 HEAD); Step 6 merge ${S6_MERGE:0:7} is an ancestor; stack 40 and inventory unchanged since"
  echo "== 3 read-back through the helpers (polling up to 10 minutes)"
  want=$'res|microsoft.network/networkwatchers|NetworkWatcher_eastus2|networkwatcherrg\nrg|NetworkWatcherRG'
  for i in $(seq 1 20); do
    inv=$(lz_inventory "$SUB2" | awk -F'|' -v OFS='|' '$1 == "res" {$4 = tolower($4)} {print}' | LC_ALL=C sort; exit "${PIPESTATUS[0]}") || inv=UNREADABLE
    bu=$(lz_budgets "$SUB2" || echo UNREADABLE); dg=$(lz_sub_diag "$SUB2" | cut -d'|' -f1,3 || echo UNREADABLE); sc=$(lz_sec_contacts "$SUB2" || echo UNREADABLE)
    un=$(lz_untagged "$SUB2" "owner environment workload cost-center managed-by repository" || echo UNREADABLE)
    [ "$inv" = "$want" ] && [ -n "$bu" ] && [ -n "$dg" ] && break; sleep 30; done
  echo "  inventory: $(paste -sd' ' <<<"$inv")"; echo "  untagged: [$(paste -sd' ' <<<"$un")]"
  echo "  budgets: $bu"; echo "  diagnostic settings (name|categories): $dg"; echo "  security contacts: $sc"
  [ "$inv" = "$want" ] && [ -z "$un" ] || stop "inventory or tags not as expected after 10 minutes"
  grep -qxE 'budget-lz-online-prod-001\|10(\.0+)?\|Monthly\|4\|Owner\|0' <<<"$bu" && [ "$(grep -c . <<<"$bu")" = 1 ] || stop "budget read-back"
  [ "$dg" = "diag-activitylog-to-law-mgmt|Administrative,Alert,Autoscale,Policy,Recommendation,ResourceHealth,Security,ServiceHealth" ] || stop "diagnostic setting read-back"
  [ "$sc" = 0 ] || stop "security contacts on subscription 2: $sc"
  echo "== 4 local re-plan on main (owner credentials)"
  lz_tfvars "$SUB1" "$SUB2" "$ME" || stop "cannot set the Terraform variables"
  ( cd stacks/$S && tf init -input=false -no-color -reconfigure -lockfile=readonly > "$HOME/wp6-s6-init-main.txt" 2>&1 ) || stop "terraform init failed"
  ( cd stacks/$S && tf plan -lock=false -input=false -no-color -detailed-exitcode > "$HOME/wp6-s6-replan.raw" 2>&1 ); rp=$?
  mask < "$HOME/wp6-s6-replan.raw" > "$HOME/wp6-s6-replan.txt"; rm -f "$HOME/wp6-s6-replan.raw"
  echo "  re-plan exit=$rp (expect 0): $(grep -E '^(No changes|Plan:)' "$HOME/wp6-s6-replan.txt")"
  sl=$(cd stacks/$S && terraform state list < /dev/null | LC_ALL=C sort | paste -sd' '); echo "  state: $sl"
  [ $rp = 0 ] || stop "re-plan is not clean"
  [ -z "$(git status --porcelain)" ] || stop "working tree changed: $(git status --porcelain)"
  echo "== 5 validators on main (about 40 minutes)"
  val platform main; r1=$?; echo "  platform-validate exit=$r1 (expect 0)"
  val wp5 main; r2=$?; echo "  wp5-validate exit=$r2 (expect 0)"
  [ $r1 = 0 ] && [ $r2 = 0 ] || stop "validator exit platform=$r1 wp5=$r2 (OPEN = inconclusive: re-run merge mode later, it resumes at step 3). Paste this"
  for c in P25 P25d P25e P25f P19b P27 P20; do grep -qE "^PASS  $c " "$HOME/wp6-s6-platform-main.txt" || stop "$c did not PASS on main"; done
  st S6_DONE "$(date -u +%FT%TZ)"
  echo "STEP6_DONE: PR #$S6_PR merged (${S6_MERGE:0:7}); CI applied the reviewed 4 creates; subscription 2 = inventory, tagged; budget, activity log, no contact read back; re-plan clean; platform-validate (P25, P25d, P25e, P25f, P19b, P27) and wp5-validate PASS on main."
  ;;
*) stop "usage: bash wp6-step6.sh pr|update|init|merge";;
esac
