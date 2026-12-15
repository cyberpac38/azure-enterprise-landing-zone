#!/usr/bin/env bash
# WP6 Step 5d (plan §3, owner acceptance of Step 5c 2026-12-15): remove the apply identity's temporary RBAC Administrator on
# subscription 2 (register F-044; unconditioned since fallback 1, F-046). Its only purpose, the move into mg-online, is done.
# Package: ~/wp6-step5d-pkg/{wp6-step5d.sh,files/,files.sha256}. Run from ~/src/azure-enterprise-landing-zone, elevation OFF.
#   pr     branch, files, local checks (00-bootstrap test; local plan = exactly 1 delete, the temporary grant); PR; CI plans
#          only 00-bootstrap; negative control: platform-validate on the branch FAILS exactly P25c (grant still in Azure) and
#          PASSES P7c (new deny probes). Not merged.
#   merge  merge (CI never applies 00-bootstrap; no approval expected).
#   apply  AZURE CHANGE: local 00-bootstrap plan on main, checked, applied from the saved plan (1 destroyed); re-plan clean;
#          read-back (apply identity on subscription 2: Contributor only); platform-validate and wp5-validate on main.
# Files (PR, 9): created scripts/lib/lz-probes.sh, scripts/steps/wp6-step5d.sh; modified stacks/00-bootstrap/{main.tf,
#   README.md,tests/lz1-roles.tftest.hcl}, scripts/platform-validate.sh (P25c Contributor only; P7c), evidence/findings-register.tsv
#   (F-031, F-041, F-044 closed; F-047, F-048 planned: 48 rows), docs/validation/wp6/README.md (Step 5 result, script defects,
#   WP7 carry-forward). Deleted: none.
# Local: ~/wp6-s5d.env, ~/wp6-s5d-*.txt, ~/wp6-step5d.txt. Azure: apply deletes 1 role assignment on subscription 2 (no
#   cost); P7c runs validate-only preflights (nothing created). GitHub: 1 branch, 1 PR, 1 merge.
# Rollback: before merge close the PR. After apply: revert the PR + local 00-bootstrap apply re-creates the grant (needs a new
#   register row with an expiry; a later move or a rollback of the placement needs it).
# Security: removes the last role-assignment write the apply identity holds outside the mg-alz allow-list condition. The
#   conditioned RBAC Administrator at mg-alz (ADR-0003 D7 allow-list) now also reaches subscription 2 by inheritance, as for
#   subscription 1; P25c checks own-scope roles only. Every output line masked for GUIDs, emails and phones at the outermost
#   pipe (F-026, F-035); plan files in ~ only, deleted after use; IDs stay in variables.
# v2: the plan check reads a stored empty condition ("") as none (v1 stopped before any commit: state holds "" not null).
set -uo pipefail
if [ -z "${WP6_S5D_INNER:-}" ]; then
  WP6_S5D_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step5d.txt"
  exit "${PIPESTATUS[0]}"
fi
R=cyberpac38/azure-enterprise-landing-zone; BR=feat/wp6-step5d-remove-temp-grant; BASE=669d04e
PKG=$(cd "$(dirname "$0")" && pwd); MODE=${1:-}; NREG=48; NAME=sub-lz-online-prod-001; ENVF=$HOME/wp6-s5d.env
FILES="docs/validation/wp6/README.md evidence/findings-register.tsv scripts/lib/lz-probes.sh scripts/platform-validate.sh scripts/steps/wp6-step5d.sh stacks/00-bootstrap/README.md stacks/00-bootstrap/main.tf stacks/00-bootstrap/tests/lz1-roles.tftest.hcl"
TA='azurerm_role_assignment.lz1["apply_lz1_rbac_admin_temporary"]'
GUIDRE='[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
MGP=/providers/Microsoft.Management/managementGroups; RG=rg-tfstate-prod-eus2-001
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
pre(){
  [ -f stacks/00-bootstrap/main.tf ] || stop "run from the repository root"
  local u; u=$(git status --porcelain); [ -z "$u" ] || stop "working tree not clean: $u"
  [ "$(gh api repos/$R/rulesets/28234009 --jq '.bypass_actors | length')" = 0 ] || stop "ruleset has bypass actors"
  az account show > /dev/null 2>&1 || stop "not signed in (az login)"
  perm=$(az rest --method get --url "$MGP/mg-alz/providers/Microsoft.Authorization/permissions?api-version=2022-04-01" -o json 2>/dev/null) || stop "cannot read permissions"
  jq -e '[.value[].actions[]] | any(. == "*" or . == "Microsoft.Authorization/*" or . == "Microsoft.Authorization/roleAssignments/write")' <<<"$perm" > /dev/null && stop "elevation is on; turn it off"
  SUB1=$(az account show --query id -o tsv); TID=$(az account show --query tenantId -o tsv); ME=$(az ad signed-in-user show --query id -o tsv)
  SUB2=$(az account list --all --refresh -o json | jq -r --arg n "$NAME" '[.[] | select(.name == $n)] | if length == 1 then .[0].id else empty end')
  APPLY_P=$(az identity show -g $RG -n id-github-apply-prod-eus2-001 --query principalId -o tsv)
  [ -n "$SUB1" ] && [ -n "$TID" ] && [ -n "$ME" ] && [ -n "$SUB2" ] && [ -n "$APPLY_P" ] && [ "$SUB1" != "$SUB2" ] || stop "cannot read subscription 1 (default), tenant, owner, apply identity or exactly one $NAME"
  echo "  elevation off; ruleset has no bypass actors; tree clean; subscription 2 found once by name"; }
onmain(){ git switch -q main && git pull -q --ff-only || stop "cannot update main"
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || stop "main != origin/main"; }
parent2(){ # same three reads as 5a A1, P25, wp6-step5.sh v2 and wp6-step5f1.sh (F-047: one shared helper later); prints the value
  local pid
  if az account management-group subscription show -n "$TID" -s "$SUB2" > /dev/null 2>&1; then echo root; return; fi
  if az account management-group subscription show -n mg-online -s "$SUB2" > /dev/null 2>&1; then echo mg-online; return; fi
  pid=$(az rest --method post --url "/providers/Microsoft.Management/getEntities?api-version=2021-04-01" -o json 2>/dev/null | jq -r --arg s "$SUB2" '.value[]? | select(.name == $s) | .properties.parent.id // empty' 2>/dev/null)
  case "$pid" in "") echo unreadable;; */"$TID") echo root;; *) echo "${pid##*/}";; esac; }
grant2(){ # apply identity's own-scope roles on subscription 2 as "role|conditionVersion" lines
  az role assignment list --scope "/subscriptions/$SUB2" -o json 2>/dev/null | jq -r --arg p "$APPLY_P" --arg s "/subscriptions/$SUB2" \
    '[.[] | select(.principalId == $p and ((.scope|ascii_downcase) == ($s|ascii_downcase))) | "\(.roleDefinitionName)|\(.conditionVersion // "none")"] | sort | join(" ")'; }
runof(){ local r=""; for _ in $(seq 1 ${4:-36}); do
    r=$(gh api "repos/$R/actions/runs?head_sha=$1&event=$2&per_page=20" --jq ".workflow_runs[] | select(.path==\".github/workflows/$3\") | .id" | head -1 || true)
    [ -n "$r" ] && break; sleep 5; done; echo "$r"; }
watch(){ gh run watch "$1" -R $R --interval 15 --exit-status > /dev/null; local rc=$?
  gh api "repos/$R/actions/runs/$1/jobs?per_page=100" --jq '.jobs[] | "  \(.name) | \(.conclusion)"'; return $rc; }
val(){ local out="$HOME/wp6-s5d-$1-$2.txt"; bash "scripts/$1-validate.sh" > "$out" 2>&1; local rc=$?
  grep -vE '^(  )?PASS' "$out" | sed 's/^/  /'; grep -E '^(  )?PASS  (P15b|P25|W0)' "$out" | sed 's/^/  /'
  echo "  $(grep -cE '^(  )?PASS' "$out") PASS lines; full output: $out"; return $rc; }
tfvars(){ export TF_VAR_subscription_id=$SUB1 TF_VAR_subscription_id_lz1=$SUB2 TF_VAR_state_owner_object_id=$ME TF_VAR_tag_owner=cyber38 TF_IN_AUTOMATION=1 TF_INPUT=0; }
planchk(){ # $1 plan file: 00-bootstrap plan whose only change is the delete of the temporary grant on subscription 2
  local j ch bf
  ( cd stacks/00-bootstrap && tf plan -lock=false -input=false -no-color -out="$1" > "$HOME/wp6-s5d-plan.raw" 2>&1 ) || { mask < "$HOME/wp6-s5d-plan.raw" | tail -15; rm -f "$HOME/wp6-s5d-plan.raw"; return 1; }
  mask < "$HOME/wp6-s5d-plan.raw" > "$HOME/wp6-s5d-plan.txt"; rm -f "$HOME/wp6-s5d-plan.raw"
  j=$(cd stacks/00-bootstrap && terraform show -json "$1") || return 1
  grep -E '^Plan:|^No changes' "$HOME/wp6-s5d-plan.txt" | sed 's/^/  /'
  ch=$(jq -r '[.resource_changes[] | select(.change.actions != ["no-op"] and .change.actions != ["read"]) | "\(.change.actions | join(",")) \(.address)"] | sort | join(" ; ")' <<<"$j")
  echo "  changes: $ch"
  bf=$(jq -r --arg a "$TA" --arg s "/subscriptions/$SUB2" '[.resource_changes[] | select(.address == $a) | .change.before | "\(.role_definition_name)|\(if (.condition // "") == "" then "none" else "set" end)|\(.scope == $s)"][0] // ""' <<<"$j")
  echo "  deleted: role|condition|scope=subscription 2 -> $bf"
  [ "$ch" = "delete $TA" ] && [ "$bf" = "Role Based Access Control Administrator|none|true" ] && grep -qE '^Plan: 0 to add, 0 to change, 1 to destroy\.' "$HOME/wp6-s5d-plan.txt"; }
copyfiles(){ for f in $FILES; do mkdir -p "$(dirname "$f")"; cp "$PKG/files/$f" "$f"; done; chmod +x scripts/steps/wp6-step5d.sh; }
local_checks(){
  for f in scripts/*.sh scripts/tests/*.sh scripts/steps/*.sh; do bash -n "$f" || stop "syntax: $f"; done
  local l; l=$(bash scripts/register-check.sh); echo "  $l"; grep -q "^PASS  register: $NREG findings" <<<"$l" || stop "register check"
  bash scripts/tests/register-check.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "register self-test"
  l=$(REGISTER_LEADTIME_DAYS=21 bash scripts/register-check.sh) || stop "lead-time check fails today: $l"
  bash scripts/step-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step lint"
  bash scripts/rehearsal-check.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "rehearsal check"
  bash scripts/tests/ci-names.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "ci-names self-test"
  tfvars
  ( cd stacks/00-bootstrap && terraform fmt -check -recursive > /dev/null && tf init -input=false -no-color -reconfigure -lockfile=readonly > "$HOME/wp6-s5d-init.txt" 2>&1 \
      && terraform validate -no-color > /dev/null && terraform test -no-color > "$HOME/wp6-s5d-test.txt" 2>&1 ) || { mask < "$HOME/wp6-s5d-test.txt" | tail -15; stop "00-bootstrap fmt/init/validate/test"; }
  echo "  00-bootstrap: fmt, validate OK; $(grep -E '^(Success|Failure)' "$HOME/wp6-s5d-test.txt")"
  planchk "$HOME/wp6-s5d-pr.tfplan" || { rm -f "$HOME/wp6-s5d-pr.tfplan"; stop "local 00-bootstrap plan is not exactly 1 delete of the temporary grant"; }; rm -f "$HOME/wp6-s5d-pr.tfplan"; }

case "$MODE" in
pr)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  cmp -s "$PKG/wp6-step5d.sh" "$PKG/files/scripts/steps/wp6-step5d.sh" || stop "package script differs from its repository copy"
  [ ! -f "$ENVF" ] || stop "$ENVF exists: pr already ran (paste it)"
  pre; onmain; [ "$(git rev-parse --short=7 HEAD)" = $BASE ] || stop "main moved from $BASE"
  p=$(parent2); g=$(grant2); echo "  subscription 2 parent=$p; apply identity on subscription 2: $g"
  [ "$p" = mg-online ] && [ "$g" = "Contributor|none Role Based Access Control Administrator|none" ] || stop "not the state after Step 5c"
  echo "== 1 branch, files, local checks (00-bootstrap test; local plan = exactly 1 delete, the temporary grant)"
  git switch -q -c $BR || stop "branch $BR exists"
  copyfiles; local_checks
  git add $FILES
  ch=$(git diff --cached --name-only | LC_ALL=C sort | paste -sd' '); w=$(printf '%s\n' $FILES | LC_ALL=C sort | paste -sd' ')
  [ "$ch" = "$w" ] || stop "staged [$ch] != [$w]"
  u=$(git status --porcelain); [ -z "$(grep -v '^[AM] ' <<<"$u")" ] || stop "unexpected changes: $u"
  git diff --cached --stat | sed 's/^/  /'
  echo "== 2 commit, push, PR"
  git commit -q -m "feat(wp6): Step 5d: remove the temporary RBAC Administrator on subscription 2; P7c deny probes (F-031, F-041, F-044)" \
    -m "Subscription 2 is in mg-online (Step 5b, re-run of run 49360257497) and the landing-zone denies refuse on it (Step 5c). The temporary RBAC Administrator on subscription 2 (F-044, unconditioned since fallback 1, F-046) has done its only job and is removed (00-bootstrap, owner local apply). P25c now accepts Contributor only; P7c repeats the Step 5c probes from one template copy (scripts/lib/lz-probes.sh). Register: F-031, F-041, F-044 closed; F-047 (duplicated script logic) and F-048 (WP7 Global Administrator review) planned." \
    -m "$TRAILER" || stop "commit failed"
  git log --oneline -1; git push -q -u origin $BR || stop "push failed"; sha=$(git rev-parse HEAD)
  BODY=$(cat <<'MD'
<!-- claude-projects-attribution -->
_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_

## WP6 Step 5d: remove the temporary RBAC Administrator on subscription 2; P7c deny probes

Subscription 2 is in mg-online (Step 5b) and the landing-zone denies refuse on it (Step 5c). The temporary RBAC Administrator on subscription 2 (F-044, unconditioned since fallback 1, F-046) is removed.

| File | Change |
|---|---|
| `stacks/00-bootstrap/main.tf` | `apply_lz1_rbac_admin_temporary` removed (owner local apply: 1 destroyed) |
| `stacks/00-bootstrap/tests/lz1-roles.tftest.hcl` | subscription 2 holds exactly plan Reader + apply Contributor; RBAC Administrator forbidden |
| `scripts/platform-validate.sh` | P25c: apply identity Contributor only; P7c: the Step 5c deny probes on every run |
| `scripts/lib/lz-probes.sh` | one copy of the probe templates (first F-047 helper) |
| `evidence/findings-register.tsv` | F-031, F-041, F-044 closed; F-047, F-048 planned (48 rows) |
| `stacks/00-bootstrap/README.md`, `docs/validation/wp6/README.md` | Step 5 result, script defects, WP7 carry-forward |
| `scripts/steps/wp6-step5d.sh` | step script |

CI plans only 00-bootstrap. Until the owner apply, `platform-validate.sh` fails P25c by design.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF
MD
)
  url=$(gh pr create -R $R --base main --head $BR --title "feat(wp6): Step 5d: remove the temporary RBAC Administrator on subscription 2; P7c deny probes" --body "$BODY")
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || stop "PR not created ($url)"; echo "PR #$n $url"
  printf 'D_PR=%s\nD_HEAD=%s\n' "$n" "$sha" > "$ENVF"
  echo "== 3 CI on ${sha:0:7} (only 00-bootstrap may plan)"
  run=$(runof "$sha" pull_request terraform-ci.yml); [ -n "$run" ] || stop "no terraform-ci run; PR #$n left open"
  echo "terraform-ci run=$run"; watch "$run" || stop "terraform-ci failed; PR #$n left open"
  pl=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("plan (")) | .name] | sort | join(" ")')
  echo "  plan jobs: [$pl]"; [ "$pl" = "plan (00-bootstrap)" ] || stop "plan jobs are not exactly 00-bootstrap; PR #$n left open"
  f=$(mktemp)
  j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="selftest") | .id'); fetchlog "$j" "$f" || stop "cannot read the selftest log"
  for t in "PASS  register: $NREG findings (10 accepted, 31 closed, 7 planned)" "PASS  step-lint: 16 step scripts"; do
    grep -qF "$t" "$f" && echo "  selftest: $t" || { rm -f "$f"; stop "selftest line not found: $t"; }; done
  j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="static (00-bootstrap)") | .id')
  fetchlog "$j" "$f" && grep -qE 'Success! 6 passed, 0 failed' "$f" && echo "  static (00-bootstrap): terraform test 6 passed" || { rm -f "$f"; stop "static (00-bootstrap) test line not found"; }
  rm -f "$f"
  d=$(mktemp -d); gh run download "$run" -R $R -n plan-summary-00-bootstrap -D "$d" || stop "no plan-summary artifact"
  got=$(LC_ALL=C sort "$d/plan-summary-00-bootstrap.txt" | paste -sd' '); rm -rf "$d"; echo "  reviewed: $got"
  [ "$got" = "delete $TA" ] || stop "reviewed plan is not exactly the delete of the temporary grant; PR #$n left open"
  printf 'D_PR_RUN=%s\n' "$run" >> "$ENVF"
  echo "== 4 negative control: platform-validate on the branch must FAIL exactly P25c and PASS P7c (about 20 minutes)"
  val platform branch; rc=$?
  fl=$(grep -oE '^(  )?FAIL  P[0-9]+[a-z]?' "$HOME/wp6-s5d-platform-branch.txt" | awk '{print $2}' | sort -u | paste -sd' ')
  echo "  exit=$rc FAIL ids=[$fl] (expect 1 and [P25c])"; [ "$rc" = 1 ] && [ "$fl" = "P25c" ] || stop "negative control did not match; PR #$n left open"
  grep -qE '^FAIL  P25c .*want Contributor only' "$HOME/wp6-s5d-platform-branch.txt" || stop "P25c failed for another reason; PR #$n left open"
  grep -E '^PASS  P7c ' "$HOME/wp6-s5d-platform-branch.txt" | sed 's/^/  /'
  grep -qE '^PASS  P7c F-041 subscription 2: 7 landing-zone denies refused' "$HOME/wp6-s5d-platform-branch.txt" || stop "P7c did not pass with 7 probes; PR #$n left open"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$n" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  echo "mergeable_state: $ms (expect clean)"
  echo "STEP5D_PR_DONE: PR #$n; only 00-bootstrap planned, exactly 1 delete (the temporary grant); validator fails exactly P25c; P7c PASS. Not merged."
  ;;
merge)
  echo "== 0 preconditions"
  [ -f "$ENVF" ] || stop "$ENVF missing"; . "$ENVF"; [ -n "${D_PR_RUN:-}" ] && [ -z "${D_MERGE:-}" ] || stop "pr not done, or already merged"
  pre
  p=$(gh api "repos/$R/pulls/$D_PR")
  [ "$(jq -r .state <<<"$p")" = open ] && [ "$(jq -r .head.sha <<<"$p")" = "$D_HEAD" ] || stop "PR #$D_PR not open at the reviewed head"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$D_PR" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  [ "$ms" = clean ] || stop "PR #$D_PR mergeable_state=$ms"
  gh pr merge $D_PR -R $R --squash --delete-branch --match-head-commit "$D_HEAD" > /dev/null || stop "merge failed"
  onmain; M=$(git rev-parse HEAD); git log --oneline -1; git branch -q -D $BR 2>/dev/null || true
  git diff --quiet "$D_HEAD" "$M" || stop "main tree differs from the reviewed PR head"
  run=$(runof "$M" push terraform-ci.yml); [ -n "$run" ] || stop "no push run"
  echo "push run=$run (no apply job expected: CI never applies 00-bootstrap)"; watch "$run" || stop "push run failed; paste this"
  ap=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("apply (")) | select(.conclusion != "skipped") | .name] | join(" ")')
  [ -z "$ap" ] || stop "an apply job ran: $ap"
  printf 'D_MERGE=%s\n' "$M" >> "$ENVF"
  echo "STEP5D_MERGE_DONE: PR #$D_PR merged (${M:0:7}); no CI apply. Next: apply mode (owner local 00-bootstrap apply, 1 destroyed)."
  ;;
apply)
  echo "== 0 preconditions"
  [ -f "$ENVF" ] || stop "$ENVF missing"; . "$ENVF"; [ -n "${D_MERGE:-}" ] && [ -z "${D_APPLIED:-}" ] || stop "merge not done, or already applied"
  pre; onmain; [ "$(git rev-parse HEAD)" = "$D_MERGE" ] || stop "main moved past the Step 5d merge"
  tfvars
  ( cd stacks/00-bootstrap && tf init -input=false -no-color -reconfigure -lockfile=readonly > "$HOME/wp6-s5d-init.txt" 2>&1 ) || { mask < "$HOME/wp6-s5d-init.txt" | tail -10; stop "terraform init failed"; }
  echo "== 1 plan on main (saved outside the repository) and its check"
  planchk "$HOME/wp6-s5d.tfplan" || { rm -f "$HOME/wp6-s5d.tfplan"; stop "plan is not exactly 1 delete of the temporary grant; nothing applied"; }
  echo "== 2 apply the saved plan"
  ( cd stacks/00-bootstrap && tf apply -input=false -no-color "$HOME/wp6-s5d.tfplan" > "$HOME/wp6-s5d-apply.raw" 2>&1 ); ae=$?
  mask < "$HOME/wp6-s5d-apply.raw" > "$HOME/wp6-s5d-apply.txt"; rm -f "$HOME/wp6-s5d-apply.raw" "$HOME/wp6-s5d.tfplan"
  grep -E 'Destruction complete|Creation complete|Modifications complete|Apply complete|Error' "$HOME/wp6-s5d-apply.txt" | sed 's/^/  /'
  [ $ae = 0 ] || stop "apply failed (exit $ae); masked output ~/wp6-s5d-apply.txt. Paste this; do not re-run"
  grep -qF 'Apply complete! Resources: 0 added, 0 changed, 1 destroyed.' "$HOME/wp6-s5d-apply.txt" || stop "apply summary is not 1 destroyed. Paste this"
  printf 'D_APPLIED=%s\n' "$(date -u +%FT%TZ)" >> "$ENVF"
  echo "== 3 re-plan and read-back"
  sleep 60  # role assignment reads lag the delete
  ( cd stacks/00-bootstrap && tf plan -lock=false -input=false -no-color -detailed-exitcode > "$HOME/wp6-s5d-replan.raw" 2>&1 ); rp=$?
  mask < "$HOME/wp6-s5d-replan.raw" > "$HOME/wp6-s5d-replan.txt"; rm -f "$HOME/wp6-s5d-replan.raw"
  echo "  re-plan exit=$rp (expect 0): $(grep -E '^(No changes|Plan:)' "$HOME/wp6-s5d-replan.txt")"
  g=$(grant2); echo "  apply identity on subscription 2 (own scope): $g (expect Contributor|none)"
  [ -z "$(git status --porcelain)" ] || stop "working tree changed"
  [ $rp = 0 ] && [ "$g" = "Contributor|none" ] || stop "re-plan or grant read-back not as expected. Paste this"
  echo "== 4 validators on main (about 35 minutes)"
  val platform main; r1=$?; echo "  platform-validate exit=$r1 (expect 0)"
  val wp5 main; r2=$?; echo "  wp5-validate exit=$r2 (expect 0)"
  [ $r1 = 0 ] && [ $r2 = 0 ] || stop "validator exit platform=$r1 wp5=$r2. Paste this"
  grep -E '^PASS  (P25c|P7c) ' "$HOME/wp6-s5d-platform-main.txt" | sed 's/^/  /'
  grep -qE '^PASS  P25c F-044 subscription 2: plan identity Reader, apply identity Contributor only' "$HOME/wp6-s5d-platform-main.txt" || stop "P25c not in the Contributor-only state"
  grep -qE '^PASS  P7c F-041 subscription 2: 7 landing-zone denies refused' "$HOME/wp6-s5d-platform-main.txt" || stop "P7c did not pass with 7 probes"
  echo "STEP5D_DONE: temporary RBAC Administrator on subscription 2 removed (1 destroyed, re-plan clean); apply identity Contributor only there; platform-validate (P25c, P7c) and wp5-validate PASS on main."
  ;;
*) stop "usage: bash wp6-step5d.sh pr|merge|apply";;
esac
