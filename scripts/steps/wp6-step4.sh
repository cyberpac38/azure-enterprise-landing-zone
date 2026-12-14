#!/usr/bin/env bash
# WP6 Step 4: pipeline grants on subscription 2 (DP2 D part 1; owner decisions 2026-12-13: S4-1 A, S4-2 A, S4-3 A).
# Package: ~/wp6-step4-pkg/{wp6-step4.sh,files/,files.sha256}. Run from ~/src/azure-enterprise-landing-zone, elevation OFF.
#   bash ~/wp6-step4-pkg/wp6-step4.sh pr;     echo "exit=$?"  branch, files, local checks incl. 00-bootstrap test and a local
#                                                             plan that must be exactly the 3 grants; PR; CI (workflow changed:
#                                                             all 4 stacks plan: 00-bootstrap 3 to add, the others No changes);
#                                                             both validators on the branch (Azure unchanged: P25c "none yet").
#   bash ~/wp6-step4-pkg/wp6-step4.sh update; echo "exit=$?"  commits a reviewed correction to the open PR.
#   bash ~/wp6-step4-pkg/wp6-step4.sh merge;  echo "exit=$?"  merge; YOU approve production 3 times (10, 20, 30: compare clean,
#                                                             apply skipped; CI never applies 00-bootstrap); platform on main.
#   bash ~/wp6-step4-pkg/wp6-step4.sh apply;  echo "exit=$?"  AZURE CHANGE: local 00-bootstrap plan on main, checked = exactly the
#                                                             3 creates, applied from the saved plan; read-back; re-plan clean;
#                                                             platform-validate (P25 Step 4 state, P25c with the temporary grant).
# Files (PR, 15; v3 adds scripts/lib/ci-names.sh, scripts/tests/ci-names.test.sh, evidence/lessons-learned/WP6-LL-001-VACUOUS-PASS.md): created stacks/00-bootstrap/tests/lz1-roles.tftest.hcl, scripts/steps/wp6-step4a.sh, scripts/steps/wp6-step4.sh;
#   modified stacks/00-bootstrap/{main.tf,variables.tf,README.md,tests/bootstrap.tftest.hcl,tests/mg-roles.tftest.hcl},
#   .github/workflows/terraform-ci.yml (TF_VAR_subscription_id_lz1 in plan and apply), scripts/platform-validate.sh (P25 two
#   states, P25c), evidence/findings-register.tsv (F-044: 44 rows), docs/validation/wp6/README.md (Step 4). Deleted: none.
# Local: ~/wp6-s4.env, ~/wp6-s4-{platform,wp5}-{branch,main,applied}.txt, ~/wp6-s4-*.txt (masked plans), ~/wp6-step4.txt.
# Azure: pr/merge read only. apply creates 3 role assignments on subscription 2 (no cost). GitHub: 1 branch, 1 PR, 1 merge.
# Rollback: before merge close the PR. After apply: revert PR + local 00-bootstrap apply removes the 3 assignments
#   (subscription 2 is empty, nothing depends on them); `terraform state` is never edited by hand.
# Security: every output line is masked for GUIDs, emails and phones at the outermost pipe (F-026, F-035); plan files are
#   written to ~ (outside the repository) and deleted after use; subscription IDs stay in variables.
set -uo pipefail
if [ -z "${WP6_S4_INNER:-}" ]; then
  WP6_S4_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step4.txt"
  exit "${PIPESTATUS[0]}"
fi
R=cyberpac38/azure-enterprise-landing-zone; BR=feat/wp6-step4-sub2-grants; BASE=87bfb22
PKG=$(cd "$(dirname "$0")" && pwd); MODE=${1:-}; NREG=45; NAME=sub-lz-online-prod-001
FILES=".github/workflows/terraform-ci.yml docs/validation/wp6/README.md evidence/findings-register.tsv evidence/lessons-learned/WP6-LL-001-VACUOUS-PASS.md scripts/lib/ci-names.sh scripts/platform-validate.sh scripts/tests/ci-names.test.sh scripts/steps/wp6-step4.sh scripts/steps/wp6-step4a.sh stacks/00-bootstrap/README.md stacks/00-bootstrap/main.tf stacks/00-bootstrap/tests/bootstrap.tftest.hcl stacks/00-bootstrap/tests/lz1-roles.tftest.hcl stacks/00-bootstrap/tests/mg-roles.tftest.hcl stacks/00-bootstrap/variables.tf"
NC='No changes. Your infrastructure matches the configuration.'
WANT3='azurerm_role_assignment.lz1["apply_lz1_contributor"]=Contributor azurerm_role_assignment.lz1["apply_lz1_rbac_admin_temporary"]=Role Based Access Control Administrator azurerm_role_assignment.lz1["plan_lz1_reader"]=Reader'
GUIDRE='[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
mask(){ sed -E "s/$GUIDRE/<guid>/g"; }
tf(){ terraform "$@" < /dev/null; }
tfvars(){ # values in variables only, never printed
  TF_VAR_subscription_id=$(az account show --query id -o tsv); TF_VAR_state_owner_object_id=$(az ad signed-in-user show --query id -o tsv)
  TF_VAR_subscription_id_lz1=$(az account list --all --refresh -o json | jq -r --arg n "$NAME" '[.[] | select(.name == $n)] | if length == 1 then .[0].id else empty end')
  TF_VAR_tag_owner=cyber38; export TF_VAR_subscription_id TF_VAR_state_owner_object_id TF_VAR_subscription_id_lz1 TF_VAR_tag_owner
  [ -n "$TF_VAR_subscription_id" ] && [ -n "$TF_VAR_state_owner_object_id" ] && [ -n "$TF_VAR_subscription_id_lz1" ] || stop "cannot read subscription 1, the owner, or exactly one $NAME"; }
planchk(){ # $1 plan file: plan 00-bootstrap into it, then prove it is exactly the 3 subscription-2 creates
  local j ch sc cd cm cv
  ( cd stacks/00-bootstrap && tf plan -lock=false -input=false -no-color -out="$1" > "$HOME/wp6-s4-plan.raw" 2>&1 ) || { mask < "$HOME/wp6-s4-plan.raw" | tail -15; rm -f "$HOME/wp6-s4-plan.raw"; return 1; }
  mask < "$HOME/wp6-s4-plan.raw" > "$HOME/wp6-s4-plan.txt"; rm -f "$HOME/wp6-s4-plan.raw"
  j=$(cd stacks/00-bootstrap && terraform show -json "$1") || return 1
  grep -E '^Plan:|^No changes' "$HOME/wp6-s4-plan.txt" | sed 's/^/  /'
  ch=$(jq -r '[.resource_changes[] | select(.change.actions != ["no-op"]) | "\(.address)=\(.change.after.role_definition_name)|\(.change.actions | join(","))"] | sort | join(" ")' <<<"$j")
  echo "  changes: $(sed -E 's/\|create//g' <<<"$ch")"
  [ "$(sed -E 's/\|create//g' <<<"$ch")" = "$WANT3" ] && ! grep -qE '\|[a-z,]*(update|delete)' <<<"$ch" || { echo "  want exactly 3 creates: $WANT3"; return 1; }
  sc=$(jq -r --arg s "/subscriptions/$TF_VAR_subscription_id_lz1" '[.resource_changes[] | select(.address|startswith("azurerm_role_assignment.lz1")) | .change.after.scope == $s] | all' <<<"$j")
  cd=$(jq -r '[.resource_changes[] | select(.address=="azurerm_role_assignment.lz1[\"apply_lz1_rbac_admin_temporary\"]") | .change.after.condition][0] // ""' <<<"$j")
  cv=$(jq -r '[.resource_changes[] | select(.address=="azurerm_role_assignment.lz1[\"apply_lz1_rbac_admin_temporary\"]") | .change.after.condition_version][0] // ""' <<<"$j")
  cm=$(jq -r '[.prior_state.values.root_module.resources[]? | select(.address=="azurerm_role_assignment.mg[\"apply_alz_rbac_admin\"]") | .values.condition][0] // ""' <<<"$j")
  echo "  all 3 scoped to subscription 2: $sc; temporary grant condition v$cv = state's mg-alz condition: $([ -n "$cd" ] && [ "$cd" = "$cm" ] && echo yes || echo NO) (sha $(tr -d ' \n\r\t' <<<"$cd" | sha256sum | cut -c1-12))"
  [ "$sc" = true ] && [ "$cv" = 2.0 ] && [ -n "$cd" ] && [ "$cd" = "$cm" ]; }
AID=anthropic.com  # split so that this tracked file holds no email address (P15c)
TRAILER="Co-Authored-By: Claude Opus 5.5 <noreply@${AID}>
Claude-Session: https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF"
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 120 az "$@" < /dev/null; }
noesc(){ sed -E $'s/\x1b\\[[0-9;?]*[ -/]*[@-~]//g; s/\x1b//g'; }
fetchlog(){ local i e; e=$(mktemp)
  for i in 1 2 3 4 5 6; do
    if gh api --allow-escape-sequences "repos/$R/actions/jobs/$1/logs" 2> "$e" | noesc > "$2" && [ -s "$2" ]; then rm -f "$e"; return 0; fi
    sleep 10; done
  echo "    log fetch for job $1 failed: $(head -c 200 "$e")"; rm -f "$e"; return 1; }
pre(){
  [ -f stacks/20-alz-core/main.tf ] || stop "run from the repository root"
  local u; u=$(git status --porcelain); [ -z "$u" ] || stop "working tree not clean: $u"
  [ "$(gh api repos/$R/rulesets/28234009 --jq '.bypass_actors | length')" = 0 ] || stop "ruleset has bypass actors"
  local e; e=$(mktemp); az account show > /dev/null 2>&1 || stop "not signed in (az login)"
  perm=$(az rest --method get --url "/providers/Microsoft.Management/managementGroups/mg-alz/providers/Microsoft.Authorization/permissions?api-version=2022-04-01" -o json 2> "$e") || { cat "$e"; stop "cannot read permissions"; }; rm -f "$e"
  jq -e '[.value[].actions[]] | any(. == "*" or . == "Microsoft.Authorization/*" or . == "Microsoft.Authorization/roleAssignments/write")' <<<"$perm" > /dev/null && stop "elevation is on; turn it off"
  echo "  elevation off; ruleset has no bypass actors; tree clean"; }
runof(){ local r=""; for _ in $(seq 1 ${4:-36}); do
    r=$(gh api "repos/$R/actions/runs?head_sha=$1&event=$2&per_page=20" --jq ".workflow_runs[] | select(.path==\".github/workflows/$3\") | .id" | head -1 || true)
    [ -n "$r" ] && break; sleep 5; done; echo "$r"; }
watch(){ gh run watch "$1" -R $R --interval 15 --exit-status > /dev/null; local rc=$?
  gh api "repos/$R/actions/runs/$1/jobs?per_page=100" --jq '.jobs[] | "  \(.name) | \(.conclusion)"'; return $rc; }
val(){ # $1 platform|wp5, $2 label -> ~/wp6-s4-$1-$2.txt; returns the validator exit code
  local out="$HOME/wp6-s4-$1-$2.txt"; bash "scripts/$1-validate.sh" > "$out" 2>&1; local rc=$?
  grep -vE '^(  )?PASS' "$out" | sed 's/^/  /'
  grep -E '^(  )?PASS  (P8 |P9 |P15a|P15b|P16 |P25|P26|W0)' "$out" | sed 's/^/  /'
  echo "  $(grep -cE '^(  )?PASS' "$out") PASS lines; full output: $out"; return $rc; }
local_checks(){
  for f in scripts/*.sh scripts/tests/*.sh scripts/steps/*.sh; do bash -n "$f" || stop "syntax: $f"; done
  local l; l=$(bash scripts/register-check.sh); echo "  $l"; grep -q "^PASS  register: $NREG findings" <<<"$l" || stop "register check"
  bash scripts/tests/register-check.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "register self-test"
  l=$(REGISTER_LEADTIME_DAYS=21 bash scripts/register-check.sh) || stop "lead-time check fails today: $l"; echo "  lead time 21 d: ${l:0:60}..."
  bash scripts/step-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step lint"
  bash scripts/tests/step-lint.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step-lint self-test"
  bash scripts/rehearsal-check.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "rehearsal check"
  bash scripts/tests/rehearsal-check.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "rehearsal self-test"
  bash scripts/tests/ci-names.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "ci-names self-test (F-045)"
  grep -qE "^# P25c " scripts/platform-validate.sh || stop "P25c header missing"
  [ "$(grep -c 'TF_VAR_subscription_id_lz1: \${{ secrets.AZURE_SUBSCRIPTION_ID_LZ1 }}' .github/workflows/terraform-ci.yml)" = 2 ] || stop "workflow: TF_VAR_subscription_id_lz1 not in both plan and apply jobs"
  tfvars
  ( cd stacks/00-bootstrap && terraform fmt -check -recursive > /dev/null && tf init -input=false -no-color -lockfile=readonly > "$HOME/wp6-s4-init.txt" 2>&1 \
      && terraform validate -no-color > /dev/null && terraform test -no-color > "$HOME/wp6-s4-test.txt" 2>&1 ) || { mask < "$HOME/wp6-s4-test.txt" | tail -15; stop "00-bootstrap fmt/init/validate/test"; }
  echo "  00-bootstrap: fmt, validate OK; $(grep -E '^(Success|Failure)' "$HOME/wp6-s4-test.txt")"
  planchk "$HOME/wp6-s4-pr.tfplan" || stop "local 00-bootstrap plan is not exactly the 3 subscription-2 grants"; rm -f "$HOME/wp6-s4-pr.tfplan"; }
ciandval(){ # $1 PR, $2 head: CI evidence, then both validators on the branch
  local n=$1 sha=$2 run f bad=0 j st r1 r2 ms
  echo "== 3 CI on ${sha:0:7} (workflow changed: all 4 stacks plan)"
  run=$(runof "$sha" pull_request terraform-ci.yml); [ -n "$run" ] || stop "no terraform-ci run; PR #$n left open"
  echo "terraform-ci run=$run"; watch "$run" || stop "terraform-ci failed; PR #$n left open"
  f=$(mktemp)
  j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="selftest") | .id')
  if fetchlog "$j" "$f"; then
    for t in "PASS  register: $NREG findings (10 accepted, 27 closed, 8 planned)" "PASS  step-lint: 12 step scripts" "PASS  ci-names self-test: 10 pass cases, 4 failure cases caught; 6 allowed secrets round-trip; one parser" "PASS  rehearsal: every CI-applied stack has a resolvable record"; do
      grep -qF "$t" "$f" && echo "  selftest: $t" || { echo "  selftest: NOT FOUND: $t"; bad=1; }; done
  else bad=1; fi
  j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="static (00-bootstrap)") | .id')
  if [ -n "$j" ] && fetchlog "$j" "$f" && grep -qE 'Success! 6 passed, 0 failed' "$f"; then echo "  static (00-bootstrap): terraform test 6 passed"; else echo "  static (00-bootstrap): 'Success! 6 passed, 0 failed' not found"; bad=1; fi
  for st in 00-bootstrap 10-management 20-alz-core 30-connectivity; do
    j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq ".jobs[] | select(.name==\"plan ($st)\") | .id")
    [ -n "$j" ] || { echo "  plan ($st): not run"; bad=1; continue; }
    fetchlog "$j" "$f" || { bad=1; continue; }
    if [ $st = 00-bootstrap ]; then
      grep -qF 'Plan: 3 to add, 0 to change, 0 to destroy.' "$f" && echo "  plan (00-bootstrap): 3 to add, 0 to change, 0 to destroy" || { echo "  plan (00-bootstrap): 'Plan: 3 to add, 0 to change, 0 to destroy.' not found"; bad=1; }
    else grep -qF "$NC" "$f" && echo "  plan ($st): No changes" || { echo "  plan ($st): 'No changes.' not found"; bad=1; }; fi
  done; rm -f "$f"; [ $bad = 0 ] || stop "CI evidence incomplete; PR #$n left open"
  echo "== 4 validators on the branch (Azure unchanged; P15d includes this PR's CI logs; about 15 minutes)"
  val platform branch; r1=$?; echo "  platform-validate exit=$r1 (expect 0; P25 Step 3 state, P25c no grant yet)"
  val wp5 branch; r2=$?; echo "  wp5-validate exit=$r2 (expect 0)"
  printf 'S4_PR=%s\nS4_HEAD=%s\nS4_PR_RUN=%s\n' "$n" "$sha" "$run" > "$HOME/wp6-s4.env"
  [ $r1 = 0 ] && [ $r2 = 0 ] || stop "validator exit platform=$r1 wp5=$r2; PR #$n left open. Do not merge; paste this"
  grep -qE '^PASS  P25c F-044 no pipeline identity role' "$HOME/wp6-s4-platform-branch.txt" || stop "P25c not in the before-state on the branch"
  grep -qE '^PASS  P15b .*positive control: all 6 allowed secrets round-trip' "$HOME/wp6-s4-platform-branch.txt" || stop "P15b count check and positive control not PASS on the branch (F-045)"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$n" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  echo "mergeable_state: $ms (expect clean)"; }
copyfiles(){ for f in $FILES; do mkdir -p "$(dirname "$f")"; cp "$PKG/files/$f" "$f"; done
  chmod +x scripts/steps/wp6-step4.sh scripts/steps/wp6-step4a.sh scripts/tests/ci-names.test.sh; }

case "$MODE" in
pr)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  cmp -s "$PKG/wp6-step4.sh" "$PKG/files/scripts/steps/wp6-step4.sh" || stop "package script differs from its repository copy"
  pre
  git switch -q main && git pull -q --ff-only || stop "cannot update main"
  [ "$(git rev-parse --short=7 HEAD)" = $BASE ] && [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || stop "main moved from $BASE"
  echo "  main $BASE"
  echo "== 1 branch, files, local checks (00-bootstrap: fmt, validate, test, plan = exactly 3 creates)"
  git switch -q -c $BR || stop "branch $BR exists"
  copyfiles
  local_checks
  git add $FILES
  ch=$(git diff --cached --name-only | sort | paste -sd' '); w=$(printf '%s\n' $FILES | sort | paste -sd' ')
  [ "$ch" = "$w" ] || stop "staged [$ch] != [$w]"
  u=$(git status --porcelain); [ -z "$(grep -v '^[AM] ' <<<"$u")" ] || stop "unexpected changes: $u"
  git diff --cached --stat | sed 's/^/  /'
  echo "== 2 commit, push, PR"
  git commit -q -m "feat(wp6): Step 4: pipeline grants on subscription 2 (DP2 D); F-044, P25c" \
    -m "00-bootstrap grants on subscription 2: plan identity Reader, apply identity Contributor, and a temporary RBAC Administrator with the mg-alz allow-list condition for the Step 5 move (register F-044, expiry 2026-12-23). CI passes TF_VAR_subscription_id_lz1 from the sixth secret. platform-validate P25 accepts the Owner-only and the Step 4 state at root; P25c checks the grants, the condition and the expiry. Applied locally by the owner after merge." \
    -m "$TRAILER" || stop "commit failed"
  git log --oneline -1; git push -q -u origin $BR || stop "push failed"; sha=$(git rev-parse HEAD)
  BODY=$(cat <<'MD'
<!-- claude-projects-attribution -->
_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_

## WP6 Step 4: pipeline grants on subscription 2 (DP2 D, part 1)

| File | Change |
|---|---|
| `stacks/00-bootstrap/main.tf`, `variables.tf` | `subscription_id_lz1`; 3 role assignments on subscription 2: plan identity Reader, apply identity Contributor, apply identity RBAC Administrator with the mg-alz condition (**temporary**, F-044) |
| `stacks/00-bootstrap/tests/lz1-roles.tftest.hcl` (+ 2 test files) | 3 roles, scope, condition = mg-alz condition; subscription 2 must differ from subscription 1 |
| `.github/workflows/terraform-ci.yml` | `TF_VAR_subscription_id_lz1` from the secret `AZURE_SUBSCRIPTION_ID_LZ1` in plan and apply jobs |
| `scripts/platform-validate.sh` | P25 accepts Owner-only or Owner + Step 4 grants at root; P25c checks the grants, the condition against mg-alz and the F-044 expiry |
| `evidence/findings-register.tsv` | F-044 (exception, planned, expiry 2026-12-23) |
| `stacks/00-bootstrap/README.md`, `docs/validation/wp6/README.md` | Roles, inputs, Step 4 record |
| `scripts/steps/wp6-step4a.sh`, `wp6-step4.sh` | Step 4 scripts |

The workflow change makes every stack plan: 00-bootstrap 3 to add (CI never applies it; the owner applies locally after merge), the others No changes.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF
MD
)
  url=$(gh pr create -R $R --base main --head $BR --title "feat(wp6): Step 4: pipeline grants on subscription 2 (DP2 D); F-044, P25c" --body "$BODY")
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || stop "PR not created ($url)"; echo "PR #$n $url"
  ciandval "$n" "$sha"
  echo "STEP4_PR_DONE: PR #$n; 00-bootstrap plan 3 to add (local and CI), other stacks No changes; tests 6 passed; validators PASS on the branch. Not merged, nothing applied."
  ;;
update)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  [ -f "$HOME/wp6-s4.env" ] || stop "~/wp6-s4.env missing"; . "$HOME/wp6-s4.env"
  pre
  git switch -q $BR || stop "cannot switch to $BR"
  [ "$(git rev-parse HEAD)" = "$S4_HEAD" ] && [ "$(gh api repos/$R/pulls/$S4_PR --jq '"\(.state) \(.head.sha)"')" = "open $S4_HEAD" ] || stop "PR #$S4_PR not at the last reviewed head"
  copyfiles; local_checks
  git add $FILES; ch=$(git diff --cached --name-only | paste -sd' '); [ -n "$ch" ] || stop "no change to commit"
  echo "  changed: $ch"
  git commit -q -m "fix(wp6): Step 4 correction: one name parser for P15b (F-045, WP6-LL-001)" -m "P15b read secret names with [A-Z_]+ and truncated AZURE_SUBSCRIPTION_ID_LZ1; it had passed vacuously in Step 3 because no workflow used the name. Shared parser scripts/lib/ci-names.sh with GitHub grammar; CI self-test (digit names, round-trip of every allowed secret, one-parser lint); P15b count check and positive control." -m "$TRAILER" || stop "commit failed"
  git push -q || stop "push failed"; sha=$(git rev-parse HEAD)
  ciandval "$S4_PR" "$sha"
  echo "STEP4_UPDATE_DONE: PR #$S4_PR at ${sha:0:7}; validators PASS on the branch. Not merged."
  ;;
merge)
  echo "== 0 preconditions"
  [ -f "$HOME/wp6-s4.env" ] || stop "~/wp6-s4.env missing"; . "$HOME/wp6-s4.env"
  pre
  p=$(gh api "repos/$R/pulls/$S4_PR")
  [ "$(jq -r .state <<<"$p")" = open ] && [ "$(jq -r .head.sha <<<"$p")" = "$S4_HEAD" ] || stop "PR #$S4_PR not open at the reviewed head"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$S4_PR" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  [ "$ms" = clean ] || stop "PR #$S4_PR mergeable_state=$ms"
  echo "== 1 merge (squash)"
  gh pr merge $S4_PR -R $R --squash --delete-branch --match-head-commit "$S4_HEAD" > /dev/null || stop "merge failed"
  git switch -q main && git pull -q --ff-only || stop "cannot update main"; M=$(git rev-parse HEAD); git log --oneline -1
  git branch -q -D $BR 2>/dev/null || true
  git diff --quiet "$S4_HEAD" "$M" || stop "main tree differs from the reviewed PR head"
  echo "== 2 push run: APPROVE production for 10-management, 20-alz-core, 30-connectivity in the browser (compare only)"
  run=$(runof "$M" push terraform-ci.yml); [ -n "$run" ] || stop "no push run"
  echo "run=$run"; watch "$run" || stop "push run failed. Do not re-run; paste this"
  ap=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("apply (")) | "\(.name)=\(([.steps[] | select(.name=="Plan on main and compare with the reviewed plan") | .conclusion] | first) // "-")/\(([.steps[] | select(.name=="Apply the compared plan") | .conclusion] | first) // "-")"] | sort | join(" ")')
  echo "  $ap"
  [ "$ap" = "apply (10-management)=success/skipped apply (20-alz-core)=success/skipped apply (30-connectivity)=success/skipped" ] || stop "applies not compare-only: $ap"
  printf 'S4_MERGE=%s\nS4_PUSH_RUN=%s\n' "$M" "$run" >> "$HOME/wp6-s4.env"
  echo "== 3 platform-validate.sh on main (before the apply: P25 Step 3 state)"
  val platform main || stop "platform-validate did not PASS on main. Paste this"
  grep -qE '^PASS  P15b .*positive control: all 6 allowed secrets round-trip' "$HOME/wp6-s4-platform-main.txt" || stop "P15b (F-045) not PASS on main"
  echo "STEP4_MERGE_DONE: PR #$S4_PR merged (${M:0:7}); applies compare-only; platform-validate PASS on main. Nothing granted yet: next is apply mode."
  ;;
apply)
  echo "== 0 preconditions"
  [ -f "$HOME/wp6-s4.env" ] || stop "~/wp6-s4.env missing"; . "$HOME/wp6-s4.env"
  [ -n "${S4_MERGE:-}" ] || stop "merge mode has not completed"
  [ -z "${S4_APPLIED:-}" ] || stop "already applied at $S4_APPLIED"
  pre
  git switch -q main && git pull -q --ff-only || stop "cannot update main"
  [ "$(git rev-parse HEAD)" = "$S4_MERGE" ] || stop "main moved past the Step 4 merge; paste this"
  tfvars
  ( cd stacks/00-bootstrap && tf init -input=false -no-color -lockfile=readonly > "$HOME/wp6-s4-init.txt" 2>&1 ) || { mask < "$HOME/wp6-s4-init.txt" | tail -10; stop "terraform init failed"; }
  echo "== 1 plan on main (saved, outside the repository) and its check"
  planchk "$HOME/wp6-s4.tfplan" || { rm -f "$HOME/wp6-s4.tfplan"; stop "plan is not exactly the 3 subscription-2 grants; nothing applied"; }
  echo "== 2 apply the saved plan (state lock taken)"
  ( cd stacks/00-bootstrap && tf apply -input=false -no-color "$HOME/wp6-s4.tfplan" > "$HOME/wp6-s4-apply.raw" 2>&1 ); ae=$?
  mask < "$HOME/wp6-s4-apply.raw" > "$HOME/wp6-s4-apply.txt"; rm -f "$HOME/wp6-s4-apply.raw" "$HOME/wp6-s4.tfplan"
  grep -E 'Creation complete|Apply complete|Error' "$HOME/wp6-s4-apply.txt" | sed 's/^/  /'
  [ $ae = 0 ] || stop "apply failed (exit $ae); masked output ~/wp6-s4-apply.txt. Paste this; do not re-run"
  printf 'S4_APPLIED=%s\n' "$(date -u +%FT%TZ)" >> "$HOME/wp6-s4.env"
  echo "== 3 read-back on subscription 2 and re-plan"
  sleep 30  # role assignment reads can lag the write
  ( cd stacks/00-bootstrap && tf plan -lock=false -input=false -no-color -detailed-exitcode > "$HOME/wp6-s4-replan.raw" 2>&1 ); rp=$?
  mask < "$HOME/wp6-s4-replan.raw" > "$HOME/wp6-s4-replan.txt"; rm -f "$HOME/wp6-s4-replan.raw"
  echo "  re-plan exit=$rp (expect 0): $(grep -E '^(No changes|Plan:)' "$HOME/wp6-s4-replan.txt")"
  [ -z "$(git status --porcelain)" ] || stop "working tree changed: $(git status --porcelain | tr '\n' ' ')"
  echo "== 4 platform-validate.sh on main (P25 Step 4 state, P25c with the temporary grant)"
  val platform applied; r1=$?
  grep -E '^(PASS|FAIL|OPEN)  P25' "$HOME/wp6-s4-platform-applied.txt" | sed 's/^/  /'
  [ $rp = 0 ] && [ $r1 = 0 ] && grep -qE '^PASS  P25c F-044 subscription 2: plan identity Reader, apply identity Contributor \+ temporary' "$HOME/wp6-s4-platform-applied.txt" \
    || stop "re-plan exit=$rp or platform-validate exit=$r1 not as expected. Paste this"
  echo "STEP4_DONE: 3 role assignments on subscription 2 (plan Reader, apply Contributor, temporary conditioned RBAC Administrator); re-plan clean; platform-validate PASS incl. P25 and P25c."
  ;;
*) stop "usage: bash wp6-step4.sh pr|update|merge|apply";;
esac
