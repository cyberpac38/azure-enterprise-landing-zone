#!/usr/bin/env bash
# WP6 Step 5 fallback 1 (owner decision S5-3 A, 2026-12-14): the move of subscription 2 into mg-online was refused because
# the move's permission check does not count the CONDITIONED RBAC Administrator on subscription 2 (400 BadRequest, push run
# 49360257497; register F-046). This package drops the condition (subscription 2 only, same F-044 expiry), then re-runs
# the failed apply job of the reviewed Step 5b push run.
# Package: ~/wp6-step5f1-pkg/{wp6-step5f1.sh,files/,files.sha256}. Run from ~/src/azure-enterprise-landing-zone, elevation OFF.
#   pr     branch, files, local checks (00-bootstrap test; local plan = only the temporary grant changes, to no condition);
#          PR; CI plans only 00-bootstrap; negative control: platform-validate on the branch FAILS exactly P25 and P25c. Not merged.
#   merge  merge (CI never applies 00-bootstrap; no approval expected).
#   apply  AZURE CHANGE: local 00-bootstrap plan on main, checked, applied from the saved plan; re-plan clean; read-back of
#          the grant (no condition).
#   readback (v2) read-only: resumes the rerun read-back (polls the 14 assignments up to 60 min), re-plan of stack 20, validators.
#   rerun  AZURE CHANGE: re-runs the failed apply (20-alz-core) job of run 49360257497 (same reviewed commit and plan); YOU
#          approve production once; then read-back (mg-online, 14 assignments, empty), local re-plan of stack 20, both
#          validators on main.
# Files (PR, 7): created scripts/steps/wp6-step5f1.sh; modified stacks/00-bootstrap/{main.tf,README.md,tests/lz1-roles.tftest.hcl},
#   scripts/platform-validate.sh (P25c: temporary grant without condition), evidence/findings-register.tsv (F-044 re-scoped,
#   F-046 added: 46 rows), docs/validation/wp6/README.md (D-2 result). Deleted: none.
# Local: ~/wp6-s5f1.env, ~/wp6-s5f1-*.txt, ~/wp6-step5f1.txt. Azure: apply replaces 1 role assignment on subscription 2
#   (no cost); rerun moves subscription 2 into mg-online (no cost). GitHub: 1 branch, 1 PR, 1 merge, 1 job re-run.
# Rollback: before merge close the PR. After apply: revert PR + local apply restores the conditioned grant. After rerun:
#   revert of PR #36 (moves subscription 2 back to root while this grant exists).
# Security: the unconditioned grant lets the apply identity assign any role on subscription 2 until it is removed in Step
#   5d or the F-044 expiry; P25 fails on any extra principal or resource there. Every output line masked for GUIDs, emails
#   and phones at the outermost pipe (F-026, F-035); plan files in ~ only, deleted after use; IDs stay in variables.
set -uo pipefail
if [ -z "${WP6_S5F1_INNER:-}" ]; then
  WP6_S5F1_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step5f1.txt"
  exit "${PIPESTATUS[0]}"
fi
R=cyberpac38/azure-enterprise-landing-zone; BR=fix/wp6-step5-fallback1; BASE=bb78aae; RUN5=49360257497
PKG=$(cd "$(dirname "$0")" && pwd); MODE=${1:-}; NREG=46; NAME=sub-lz-online-prod-001; ENVF=$HOME/wp6-s5f1.env
FILES="docs/validation/wp6/README.md evidence/findings-register.tsv scripts/platform-validate.sh scripts/steps/wp6-step5f1.sh stacks/00-bootstrap/README.md stacks/00-bootstrap/main.tf stacks/00-bootstrap/tests/lz1-roles.tftest.hcl"
TA='azurerm_role_assignment.lz1["apply_lz1_rbac_admin_temporary"]'
WANT14="Audit-ResourceRGLocation Deny-Classic-Resources Deny-IP-forwarding Deny-MgmtPorts-Internet Deny-Storage-http Deny-Subnet-Without-Nsg Deny-UnmanagedDisk Enforce-Allowed-Locs Enforce-Required-Tags Enforce-TLS-SSL-Q225 SecurityCenterBuiltIn sys.blockwesteurope sys.mfa-delete sys.mfa-write"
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
errblock(){ # $1 log: only the Terraform error blocks (from "Error:" to the closing JSON brace), never the plan text
  awk '/Error: /{p=1} p{print} p && /^[0-9TZ:.-]+ +}$/{p=0}' "$1" | grep -E 'Error:|RESPONSE|"code"|"message"' | sed -E 's/^[0-9T:.Z-]+ //' | head -12; }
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
parent2(){ # same three reads as 5a A1, P25 and wp6-step5.sh v2; prints the value it found
  local pid
  if az account management-group subscription show -n "$TID" -s "$SUB2" > /dev/null 2>&1; then echo root; return; fi
  if az account management-group subscription show -n mg-online -s "$SUB2" > /dev/null 2>&1; then echo mg-online; return; fi
  pid=$(az rest --method post --url "/providers/Microsoft.Management/getEntities?api-version=2021-04-01" -o json 2>/dev/null | jq -r --arg s "$SUB2" '.value[]? | select(.name == $s) | .properties.parent.id // empty' 2>/dev/null)
  case "$pid" in "") echo unreadable;; */"$TID") echo root;; *) echo "${pid##*/}";; esac; }
atscope2(){ az rest --method get --url "/subscriptions/$SUB2/providers/Microsoft.Authorization/policyAssignments?api-version=2023-04-01&\$filter=atScope()" -o json 2>/dev/null | jq -r '[.value[].name] | sort | join(" ")'; }
grant2(){ # apply identity's own-scope roles on subscription 2 as "role|conditionVersion" lines
  az role assignment list --scope "/subscriptions/$SUB2" -o json 2>/dev/null | jq -r --arg p "$APPLY_P" --arg s "/subscriptions/$SUB2" \
    '[.[] | select(.principalId == $p and ((.scope|ascii_downcase) == ($s|ascii_downcase))) | "\(.roleDefinitionName)|\(.conditionVersion // "none")"] | sort | join(" ")'; }
runof(){ local r=""; for _ in $(seq 1 ${4:-36}); do
    r=$(gh api "repos/$R/actions/runs?head_sha=$1&event=$2&per_page=20" --jq ".workflow_runs[] | select(.path==\".github/workflows/$3\") | .id" | head -1 || true)
    [ -n "$r" ] && break; sleep 5; done; echo "$r"; }
watch(){ gh run watch "$1" -R $R --interval 15 --exit-status > /dev/null; local rc=$?
  gh api "repos/$R/actions/runs/$1/jobs?per_page=100" --jq '.jobs[] | "  \(.name) | \(.conclusion)"'; return $rc; }
val(){ local out="$HOME/wp6-s5f1-$1-$2.txt"; bash "scripts/$1-validate.sh" > "$out" 2>&1; local rc=$?
  grep -vE '^(  )?PASS' "$out" | sed 's/^/  /'; grep -E '^(  )?PASS  (P15b|P25|W0)' "$out" | sed 's/^/  /'
  echo "  $(grep -cE '^(  )?PASS' "$out") PASS lines; full output: $out"; return $rc; }
tfvars(){ export TF_VAR_subscription_id=$SUB1 TF_VAR_subscription_id_lz1=$SUB2 TF_VAR_state_owner_object_id=$ME TF_VAR_tag_owner=cyber38 TF_IN_AUTOMATION=1 TF_INPUT=0; }
planchk(){ # $1 plan file: 00-bootstrap plan whose only change is the temporary grant, to RBAC Administrator without condition
  local j ch af
  ( cd stacks/00-bootstrap && tf plan -lock=false -input=false -no-color -out="$1" > "$HOME/wp6-s5f1-plan.raw" 2>&1 ) || { mask < "$HOME/wp6-s5f1-plan.raw" | tail -15; rm -f "$HOME/wp6-s5f1-plan.raw"; return 1; }
  mask < "$HOME/wp6-s5f1-plan.raw" > "$HOME/wp6-s5f1-plan.txt"; rm -f "$HOME/wp6-s5f1-plan.raw"
  j=$(cd stacks/00-bootstrap && terraform show -json "$1") || return 1
  grep -E '^Plan:|^No changes' "$HOME/wp6-s5f1-plan.txt" | sed 's/^/  /'
  ch=$(jq -r '[.resource_changes[] | select(.change.actions != ["no-op"] and .change.actions != ["read"]) | "\(.change.actions | join(",")) \(.address)"] | sort | join(" ; ")' <<<"$j")
  echo "  changes: $ch"
  af=$(jq -r --arg a "$TA" --arg s "/subscriptions/$SUB2" '[.resource_changes[] | select(.address == $a) | .change.after | "\(.role_definition_name)|\(.condition // "none")|\(.scope == $s)"][0] // ""' <<<"$j")
  echo "  after: role|condition|scope=subscription 2 -> $af"
  [[ "$ch" =~ ^(delete,create|create,delete|update)\ azurerm_role_assignment\.lz1\[\"apply_lz1_rbac_admin_temporary\"\]$ ]] && [ "$af" = "Role Based Access Control Administrator|none|true" ]; }
copyfiles(){ for f in $FILES; do mkdir -p "$(dirname "$f")"; cp "$PKG/files/$f" "$f"; done; chmod +x scripts/steps/wp6-step5f1.sh; }
local_checks(){
  for f in scripts/*.sh scripts/tests/*.sh scripts/steps/*.sh; do bash -n "$f" || stop "syntax: $f"; done
  local l; l=$(bash scripts/register-check.sh); echo "  $l"; grep -q "^PASS  register: $NREG findings" <<<"$l" || stop "register check"
  bash scripts/tests/register-check.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "register self-test"
  l=$(REGISTER_LEADTIME_DAYS=21 bash scripts/register-check.sh) || stop "lead-time check fails today: $l"
  bash scripts/step-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step lint"
  bash scripts/rehearsal-check.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "rehearsal check"
  bash scripts/tests/ci-names.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "ci-names self-test"
  tfvars
  ( cd stacks/00-bootstrap && terraform fmt -check -recursive > /dev/null && tf init -input=false -no-color -reconfigure -lockfile=readonly > "$HOME/wp6-s5f1-init.txt" 2>&1 \
      && terraform validate -no-color > /dev/null && terraform test -no-color > "$HOME/wp6-s5f1-test.txt" 2>&1 ) || { mask < "$HOME/wp6-s5f1-test.txt" | tail -15; stop "00-bootstrap fmt/init/validate/test"; }
  echo "  00-bootstrap: fmt, validate OK; $(grep -E '^(Success|Failure)' "$HOME/wp6-s5f1-test.txt")"
  planchk "$HOME/wp6-s5f1-pr.tfplan" || { rm -f "$HOME/wp6-s5f1-pr.tfplan"; stop "local 00-bootstrap plan is not exactly the temporary grant losing its condition"; }; rm -f "$HOME/wp6-s5f1-pr.tfplan"; }

readback(){
  echo "== 2 read-back (polls up to 60 min: policy inheritance after a management-group move is not immediate)"
  echo "  mg-online itself: $(az rest --method get --url "$MGP/mg-online/providers/Microsoft.Authorization/policyAssignments?api-version=2023-04-01&\$filter=atScope()" -o json 2>/dev/null | jq -r '.value | length') effective assignments (expect 13)"
  for i in $(seq 1 21); do pa=$(atscope2); [ "$pa" = "$WANT14" ] && break
    echo "  $(date -u +%H:%MZ) effective policy assignments: $(wc -w <<<"$pa") (want 14); next read in 3 min"; sleep 180; done
  p2=$(parent2); nr=$(az resource list --subscription "$SUB2" --query "length(@)" -o tsv); ng=$(az group list --subscription "$SUB2" --query "length(@)" -o tsv)
  echo "  subscription 2 parent=$p2; resource groups=$ng resources=$nr; effective policy assignments ($(wc -w <<<"$pa"))"
  [ "$p2" = mg-online ] && [ "$pa" = "$WANT14" ] && [ "$nr" = 0 ] && [ "$ng" = 0 ] || stop "read-back differs: assignments [$pa]. Paste this"
  echo "== 3 local re-plan of 20-alz-core (owner, -lock=false; expect No changes)"
  rp=OPEN
  if ( cd stacks/20-alz-core && tf init -input=false -no-color -reconfigure -lockfile=readonly > "$HOME/wp6-s5f1-init20.txt" 2>&1 ); then
    ( cd stacks/20-alz-core && tf plan -lock=false -input=false -no-color -detailed-exitcode > "$HOME/wp6-s5f1-replan20.raw" 2>&1 ); rc=$?
    mask < "$HOME/wp6-s5f1-replan20.raw" > "$HOME/wp6-s5f1-replan20.txt"; rm -f "$HOME/wp6-s5f1-replan20.raw"
    echo "  re-plan exit=$rc: $(grep -E '^(No changes|Plan:|Error)' "$HOME/wp6-s5f1-replan20.txt" | head -3 | paste -sd' ')"
    case $rc in 0) rp=PASS;; 2) rp=FAIL;; esac
  else mask < "$HOME/wp6-s5f1-init20.txt" | tail -5 | sed 's/^/  /'; fi
  [ -z "$(git status --porcelain)" ] || stop "working tree changed"
  [ $rp != FAIL ] || stop "stack 20 has changes after the apply. Paste this"
  echo "== 4 validators on main (about 30 minutes)"
  val platform main; r1=$?; echo "  platform-validate exit=$r1 (expect 0)"
  val wp5 main; r2=$?; echo "  wp5-validate exit=$r2 (expect 0)"
  [ $r1 = 0 ] && [ $r2 = 0 ] || stop "validator exit platform=$r1 wp5=$r2. Paste this"
  grep -qE '^PASS  P25 F-041 subscription 2 in mg-online: effective policy set = the 14' "$HOME/wp6-s5f1-platform-main.txt" || stop "P25 not in the mg-online state"
  [ $rp = PASS ] || { echo "STEP5B_OPEN: placed and validated, but the local re-plan of stack 20 did not run (see above)."; exit 2; }
  echo "STEP5B_DONE: subscription 2 moved into mg-online by the re-run compared apply (unconditioned temporary grant); 14 assignments; empty; re-plan clean; platform-validate and wp5-validate PASS. Next: verify probes (wp6-step5.sh verify needs ~/wp6-s5.env S5_APPLIED)."
}

case "$MODE" in
pr)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  cmp -s "$PKG/wp6-step5f1.sh" "$PKG/files/scripts/steps/wp6-step5f1.sh" || stop "package script differs from its repository copy"
  [ ! -f "$ENVF" ] || stop "$ENVF exists: pr already ran (paste it)"
  pre; onmain; [ "$(git rev-parse --short=7 HEAD)" = $BASE ] || stop "main moved from $BASE"
  p=$(parent2); g=$(grant2); echo "  subscription 2 parent=$p; apply identity on subscription 2: $g"
  [ "$p" = root ] && [ "$g" = "Contributor|none Role Based Access Control Administrator|2.0" ] || stop "not the state after the refused move"
  echo "== 1 branch, files, local checks (00-bootstrap test; local plan = only the temporary grant, to no condition)"
  git switch -q -c $BR || stop "branch $BR exists"
  copyfiles; local_checks
  git add $FILES
  ch=$(git diff --cached --name-only | LC_ALL=C sort | paste -sd' '); w=$(printf '%s\n' $FILES | LC_ALL=C sort | paste -sd' ')
  [ "$ch" = "$w" ] || stop "staged [$ch] != [$w]"
  u=$(git status --porcelain); [ -z "$(grep -v '^[AM] ' <<<"$u")" ] || stop "unexpected changes: $u"
  git diff --cached --stat | sed 's/^/  /'
  echo "== 2 commit, push, PR"
  git commit -q -m "fix(wp6): Step 5 fallback 1: unconditioned temporary RBAC Administrator on subscription 2 (F-046)" \
    -m "The Step 5 move was refused (400 BadRequest: role-assignment write and delete required on the subscription) although the apply identity held the conditioned RBAC Administrator there: the move's permission check does not count a conditioned grant (F-046, D-2 disproven). Owner decision S5-3 A: the temporary grant on subscription 2 drops its condition, same F-044 expiry. tftest asserts no condition; P25c fails a conditioned grant. The failed apply job of the Step 5b push run is re-run afterwards." \
    -m "$TRAILER" || stop "commit failed"
  git log --oneline -1; git push -q -u origin $BR || stop "push failed"; sha=$(git rev-parse HEAD)
  BODY=$(cat <<'MD'
<!-- claude-projects-attribution -->
_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_

## WP6 Step 5 fallback 1: unconditioned temporary RBAC Administrator on subscription 2 (F-046)

The Step 5b apply (run 49360257497) was refused with 400 BadRequest: "Permission to write and delete on resources of type 'Microsoft.Authorization/roleAssignments' is required on the subscription or its ancestors", although the apply identity held the RBAC Administrator with the mg-alz condition on subscription 2. The move's permission check does not count a conditioned grant. Owner decision S5-3 A: fallback 1.

| File | Change |
|---|---|
| `stacks/00-bootstrap/main.tf` | `apply_lz1_rbac_admin_temporary` loses its condition (subscription 2 only; still temporary, F-044 expiry 2026-12-23) |
| `stacks/00-bootstrap/tests/lz1-roles.tftest.hcl` | asserts no subscription-2 role carries a condition and the grant is marked temporary |
| `scripts/platform-validate.sh` | P25c fails a conditioned temporary grant |
| `evidence/findings-register.tsv` | F-044 re-scoped (accepted / not accepted / boundary); F-046 added (closed) |
| `stacks/00-bootstrap/README.md`, `docs/validation/wp6/README.md` | D-2 result, fallback 1 |
| `scripts/steps/wp6-step5f1.sh` | step script |

CI plans only 00-bootstrap (owner applies locally). Until the owner apply and the re-run move, `platform-validate.sh` fails P25 and P25c by design.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF
MD
)
  url=$(gh pr create -R $R --base main --head $BR --title "fix(wp6): Step 5 fallback 1: unconditioned temporary RBAC Administrator on subscription 2 (F-046)" --body "$BODY")
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || stop "PR not created ($url)"; echo "PR #$n $url"
  printf 'F1_PR=%s\nF1_HEAD=%s\n' "$n" "$sha" > "$ENVF"
  echo "== 3 CI on ${sha:0:7} (only 00-bootstrap may plan)"
  run=$(runof "$sha" pull_request terraform-ci.yml); [ -n "$run" ] || stop "no terraform-ci run; PR #$n left open"
  echo "terraform-ci run=$run"; watch "$run" || stop "terraform-ci failed; PR #$n left open"
  pl=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("plan (")) | .name] | sort | join(" ")')
  echo "  plan jobs: [$pl]"; [ "$pl" = "plan (00-bootstrap)" ] || stop "plan jobs are not exactly 00-bootstrap; PR #$n left open"
  f=$(mktemp)
  j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="selftest") | .id'); fetchlog "$j" "$f" || stop "cannot read the selftest log"
  for t in "PASS  register: $NREG findings (10 accepted, 28 closed, 8 planned)" "PASS  step-lint: 15 step scripts"; do
    grep -qF "$t" "$f" && echo "  selftest: $t" || { rm -f "$f"; stop "selftest line not found: $t"; }; done
  j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="static (00-bootstrap)") | .id')
  fetchlog "$j" "$f" && grep -qE 'Success! 6 passed, 0 failed' "$f" && echo "  static (00-bootstrap): terraform test 6 passed" || { rm -f "$f"; stop "static (00-bootstrap) test line not found"; }
  rm -f "$f"
  d=$(mktemp -d); gh run download "$run" -R $R -n plan-summary-00-bootstrap -D "$d" || stop "no plan-summary artifact"
  got=$(LC_ALL=C sort "$d/plan-summary-00-bootstrap.txt" | paste -sd' '); rm -rf "$d"; echo "  reviewed: $got"
  [[ "$got" =~ ^(delete,create|create,delete|update)\ azurerm_role_assignment\.lz1\[\"apply_lz1_rbac_admin_temporary\"\]$ ]] || stop "reviewed plan is not exactly the temporary grant; PR #$n left open"
  printf 'F1_PR_RUN=%s\n' "$run" >> "$ENVF"
  echo "== 4 negative control: platform-validate on the branch must FAIL exactly P25 and P25c (about 15 minutes)"
  val platform branch; rc=$?
  fl=$(grep -oE '^(  )?FAIL  P[0-9]+[a-z]?' "$HOME/wp6-s5f1-platform-branch.txt" | awk '{print $2}' | sort -u | paste -sd' ')
  echo "  exit=$rc FAIL ids=[$fl] (expect 1 and [P25 P25c])"; [ "$rc" = 1 ] && [ "$fl" = "P25 P25c" ] || stop "negative control did not match; PR #$n left open"
  grep -qE '^FAIL  P25c .*carries a condition' "$HOME/wp6-s5f1-platform-branch.txt" || stop "P25c failed for another reason; PR #$n left open"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$n" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  echo "mergeable_state: $ms (expect clean)"
  echo "STEP5F1_PR_DONE: PR #$n; only 00-bootstrap planned, only the temporary grant changes; validator fails exactly P25 and P25c. Not merged."
  ;;
merge)
  echo "== 0 preconditions"
  [ -f "$ENVF" ] || stop "$ENVF missing"; . "$ENVF"; [ -n "${F1_PR_RUN:-}" ] && [ -z "${F1_MERGE:-}" ] || stop "pr not done, or already merged"
  pre
  p=$(gh api "repos/$R/pulls/$F1_PR")
  [ "$(jq -r .state <<<"$p")" = open ] && [ "$(jq -r .head.sha <<<"$p")" = "$F1_HEAD" ] || stop "PR #$F1_PR not open at the reviewed head"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$F1_PR" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  [ "$ms" = clean ] || stop "PR #$F1_PR mergeable_state=$ms"
  gh pr merge $F1_PR -R $R --squash --delete-branch --match-head-commit "$F1_HEAD" > /dev/null || stop "merge failed"
  onmain; M=$(git rev-parse HEAD); git log --oneline -1; git branch -q -D $BR 2>/dev/null || true
  git diff --quiet "$F1_HEAD" "$M" || stop "main tree differs from the reviewed PR head"
  run=$(runof "$M" push terraform-ci.yml); [ -n "$run" ] || stop "no push run"
  echo "push run=$run (no apply job expected: CI never applies 00-bootstrap)"; watch "$run" || stop "push run failed; paste this"
  ap=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("apply (")) | select(.conclusion != "skipped") | .name] | join(" ")')
  [ -z "$ap" ] || stop "an apply job ran: $ap"
  printf 'F1_MERGE=%s\n' "$M" >> "$ENVF"
  echo "STEP5F1_MERGE_DONE: PR #$F1_PR merged (${M:0:7}); no CI apply. Next: apply mode (owner local 00-bootstrap apply)."
  ;;
apply)
  echo "== 0 preconditions"
  [ -f "$ENVF" ] || stop "$ENVF missing"; . "$ENVF"; [ -n "${F1_MERGE:-}" ] && [ -z "${F1_APPLIED:-}" ] || stop "merge not done, or already applied"
  pre; onmain; [ "$(git rev-parse HEAD)" = "$F1_MERGE" ] || stop "main moved past the fallback merge"
  tfvars
  ( cd stacks/00-bootstrap && tf init -input=false -no-color -reconfigure -lockfile=readonly > "$HOME/wp6-s5f1-init.txt" 2>&1 ) || { mask < "$HOME/wp6-s5f1-init.txt" | tail -10; stop "terraform init failed"; }
  echo "== 1 plan on main (saved outside the repository) and its check"
  planchk "$HOME/wp6-s5f1.tfplan" || { rm -f "$HOME/wp6-s5f1.tfplan"; stop "plan is not exactly the temporary grant losing its condition; nothing applied"; }
  echo "== 2 apply the saved plan"
  ( cd stacks/00-bootstrap && tf apply -input=false -no-color "$HOME/wp6-s5f1.tfplan" > "$HOME/wp6-s5f1-apply.raw" 2>&1 ); ae=$?
  mask < "$HOME/wp6-s5f1-apply.raw" > "$HOME/wp6-s5f1-apply.txt"; rm -f "$HOME/wp6-s5f1-apply.raw" "$HOME/wp6-s5f1.tfplan"
  grep -E 'Destruction complete|Creation complete|Modifications complete|Apply complete|Error' "$HOME/wp6-s5f1-apply.txt" | sed 's/^/  /'
  [ $ae = 0 ] || stop "apply failed (exit $ae); masked output ~/wp6-s5f1-apply.txt. Paste this; do not re-run"
  printf 'F1_APPLIED=%s\n' "$(date -u +%FT%TZ)" >> "$ENVF"
  echo "== 3 re-plan and read-back"
  sleep 60  # role assignment reads and ARM permission caches lag the write
  ( cd stacks/00-bootstrap && tf plan -lock=false -input=false -no-color -detailed-exitcode > "$HOME/wp6-s5f1-replan.raw" 2>&1 ); rp=$?
  mask < "$HOME/wp6-s5f1-replan.raw" > "$HOME/wp6-s5f1-replan.txt"; rm -f "$HOME/wp6-s5f1-replan.raw"
  echo "  re-plan exit=$rp (expect 0): $(grep -E '^(No changes|Plan:)' "$HOME/wp6-s5f1-replan.txt")"
  g=$(grant2); echo "  apply identity on subscription 2: $g (expect Contributor|none Role Based Access Control Administrator|none)"
  [ -z "$(git status --porcelain)" ] || stop "working tree changed"
  [ $rp = 0 ] && [ "$g" = "Contributor|none Role Based Access Control Administrator|none" ] || stop "re-plan or grant read-back not as expected. Paste this"
  echo "STEP5F1_APPLY_DONE: temporary RBAC Administrator on subscription 2 now unconditioned; re-plan clean. Next: rerun mode (moves subscription 2)."
  ;;
rerun)
  echo "== 0 preconditions"
  [ -f "$ENVF" ] || stop "$ENVF missing"; . "$ENVF"; [ -n "${F1_APPLIED:-}" ] && [ -z "${F1_MOVED:-}" ] || stop "apply not done, or already moved"
  pre; onmain
  p=$(parent2); g=$(grant2); echo "  subscription 2 parent=$p; apply identity: $g"
  [ "$p" = root ] && [ "$g" = "Contributor|none Role Based Access Control Administrator|none" ] || stop "not the expected state before the re-run"
  echo "== 1 re-run the failed job of run $RUN5 (same reviewed commit; APPROVE production for 20-alz-core in the browser)"
  gh run rerun $RUN5 -R $R --failed || stop "re-run request refused"
  sleep 20; watch "$RUN5"; wr=$?
  f=$(mktemp); j=$(gh api "repos/$R/actions/runs/$RUN5/jobs?per_page=100" --jq '.jobs[] | select(.name=="apply (20-alz-core)") | .id')
  [ -n "$j" ] && fetchlog "$j" "$f" || { rm -f "$f"; stop "cannot read the apply log. Do not re-run; paste this"; }
  grep -oE 'Plan on main matches the reviewed PR plan \([0-9]+ change\(s\)\)|Apply complete! Resources: [0-9]+ added, [0-9]+ changed, [0-9]+ destroyed\.' "$f" | sed 's/^/  /'
  if [ $wr != 0 ]; then echo "  error block:"; errblock "$f" | sed 's/^/    /'; rm -f "$f"; echo "  subscription 2 parent: $(parent2)"; stop "re-run apply failed. Do not re-run; paste this"; fi
  grep -qF 'Plan on main matches the reviewed PR plan (1 change(s))' "$f" && grep -qF 'Apply complete! Resources: 1 added, 0 changed, 0 destroyed.' "$f" || { rm -f "$f"; stop "apply log does not show compare 1 + 1 added"; }; rm -f "$f"
  printf 'F1_MOVED=%s\n' "$(date -u +%FT%TZ)" >> "$ENVF"
  printf 'S5_APPLIED=%s\n' "$(date -u +%FT%TZ)" >> "$HOME/wp6-s5.env"  # lets wp6-step5.sh verify (5c) run
  readback
  ;;
readback)
  echo "== 0 preconditions (v2: resumes after a rerun whose read-back stopped)"
  [ -f "$ENVF" ] || stop "$ENVF missing"; . "$ENVF"; [ -n "${F1_MOVED:-}" ] || stop "rerun has not moved subscription 2"
  pre; onmain
  readback
  ;;
*) stop "usage: bash wp6-step5f1.sh pr|merge|apply|rerun|readback";;
esac
