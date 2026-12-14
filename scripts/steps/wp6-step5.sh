#!/usr/bin/env bash
# WP6 Step 5b/5c: place subscription 2 in mg-online through stack 20 (DP2 D part 2; owner decisions 2026-12-14: S5-1 A,
# S5-2 A, S5-3 A, S5-4 A), then prove the landing-zone denies on it. Step 5d (remove the temporary grant, close F-031,
# F-041, F-044) is a separate package.
# Package: ~/wp6-step5-pkg/{wp6-step5.sh,files/,files.sha256}. Run from ~/src/azure-enterprise-landing-zone, elevation OFF.
#   bash ~/wp6-step5-pkg/wp6-step5.sh pr;     echo "exit=$?"  branch, files, local checks; PR; CI must plan ONLY 20-alz-core,
#                                                             exactly 1 create (the placement: D-3, plan identity); negative
#                                                             control: platform-validate on the branch FAILS exactly P25. Not merged.
#   bash ~/wp6-step5-pkg/wp6-step5.sh merge;  echo "exit=$?"  AZURE CHANGE: merge; YOU approve production once (20-alz-core);
#                                                             the compared apply moves subscription 2 (D-2: first proof). Then
#                                                             read-back, local re-plan of stack 20, both validators on main.
#   bash ~/wp6-step5-pkg/wp6-step5.sh verify; echo "exit=$?"  5c: read-back and 8 validate-only probes on subscription 2 (7 must
#                                                             be refused naming their assignment, 1 positive control accepted);
#                                                             nothing created (checked).
# Files (PR, 7): created scripts/steps/wp6-step5.sh, scripts/steps/wp6-step5a.sh; modified stacks/20-alz-core/{main.tf,
#   variables.tf,README.md}, scripts/platform-validate.sh (P25 mg-online state only), docs/validation/wp6/README.md
#   (Step 4 result, Step 5). Deleted: none. Register unchanged (45 rows); closures are in Step 5d (S5-4 A).
# Local: ~/wp6-s5.env, ~/wp6-s5-{platform,wp5}-*.txt, ~/wp6-s5-replan.txt, ~/wp6-step5.txt.
# Azure: pr read only. merge: subscription 2 moves from the Tenant Root group to mg-online (no cost). verify: validate-only
#   preflight (nothing created). GitHub: 1 branch, 1 PR, 1 merge.
# Rollback: before merge, close the PR. After the apply: revert PR (removes `online`); the compared CI apply deletes the
#   placement and subscription 2 returns to the Tenant Root group, expected to need the same rights (unproven), so only
#   while the temporary grant exists. If the apply is refused (D-2 fails): nothing moved; do NOT re-run; fallback 1
#   (S5-3 A) is a 00-bootstrap change to an unconditioned RBAC Administrator on subscription 2, same expiry.
# Security: every output line masked for GUIDs, emails and phones at the outermost pipe (F-026, F-035); subscription IDs
#   stay in variables; plan files are never written; probe templates live in a temp dir and are deleted.
set -uo pipefail
if [ -z "${WP6_S5_INNER:-}" ]; then
  WP6_S5_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step5.txt"
  exit "${PIPESTATUS[0]}"
fi
R=cyberpac38/azure-enterprise-landing-zone; BR=feat/wp6-step5-placement; BASE=1aebdef
PKG=$(cd "$(dirname "$0")" && pwd); MODE=${1:-}; NREG=45; NAME=sub-lz-online-prod-001; ENVF=$HOME/wp6-s5.env
FILES="docs/validation/wp6/README.md scripts/platform-validate.sh scripts/steps/wp6-step5.sh scripts/steps/wp6-step5a.sh stacks/20-alz-core/README.md stacks/20-alz-core/main.tf stacks/20-alz-core/variables.tf"
WANTPLAN='create module.alz.azapi_resource.subscription_placement["online"]'
WANT14="Audit-ResourceRGLocation Deny-Classic-Resources Deny-IP-forwarding Deny-MgmtPorts-Internet Deny-Storage-http Deny-Subnet-Without-Nsg Deny-UnmanagedDisk Enforce-Allowed-Locs Enforce-Required-Tags Enforce-TLS-SSL-Q225 SecurityCenterBuiltIn sys.blockwesteurope sys.mfa-delete sys.mfa-write"
GUIDRE='[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
MGP=/providers/Microsoft.Management/managementGroups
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
  [ -f stacks/20-alz-core/main.tf ] || stop "run from the repository root"
  local u; u=$(git status --porcelain); [ -z "$u" ] || stop "working tree not clean: $u"
  [ "$(gh api repos/$R/rulesets/28234009 --jq '.bypass_actors | length')" = 0 ] || stop "ruleset has bypass actors"
  local e; e=$(mktemp); az account show > /dev/null 2>&1 || stop "not signed in (az login)"
  perm=$(az rest --method get --url "$MGP/mg-alz/providers/Microsoft.Authorization/permissions?api-version=2022-04-01" -o json 2> "$e") || { cat "$e"; stop "cannot read permissions"; }; rm -f "$e"
  jq -e '[.value[].actions[]] | any(. == "*" or . == "Microsoft.Authorization/*" or . == "Microsoft.Authorization/roleAssignments/write")' <<<"$perm" > /dev/null && stop "elevation is on; turn it off"
  SUB1=$(az account show --query id -o tsv)
  SUB2=$(az account list --all --refresh -o json | jq -r --arg n "$NAME" '[.[] | select(.name == $n)] | if length == 1 then .[0].id else empty end')
  [ -n "$SUB1" ] && [ -n "$SUB2" ] && [ "$SUB1" != "$SUB2" ] || stop "cannot read subscription 1 (default) and exactly one $NAME"
  echo "  elevation off; ruleset has no bypass actors; tree clean; subscription 2 found once by name"; }
onmain(){ git switch -q main && git pull -q --ff-only || stop "cannot update main"
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || stop "main != origin/main"; }
runof(){ local r=""; for _ in $(seq 1 ${4:-36}); do
    r=$(gh api "repos/$R/actions/runs?head_sha=$1&event=$2&per_page=20" --jq ".workflow_runs[] | select(.path==\".github/workflows/$3\") | .id" | head -1 || true)
    [ -n "$r" ] && break; sleep 5; done; echo "$r"; }
watch(){ gh run watch "$1" -R $R --interval 15 --exit-status > /dev/null; local rc=$?
  gh api "repos/$R/actions/runs/$1/jobs?per_page=100" --jq '.jobs[] | "  \(.name) | \(.conclusion)"'; return $rc; }
val(){ # $1 platform|wp5, $2 label -> ~/wp6-s5-$1-$2.txt; returns the validator exit code
  local out="$HOME/wp6-s5-$1-$2.txt"; bash "scripts/$1-validate.sh" > "$out" 2>&1; local rc=$?
  grep -vE '^(  )?PASS' "$out" | sed 's/^/  /'
  grep -E '^(  )?PASS  (P15a|P15b|P25|W0)' "$out" | sed 's/^/  /'
  echo "  $(grep -cE '^(  )?PASS' "$out") PASS lines; full output: $out"; return $rc; }
parent2(){ # parent of subscription 2: mg-online | root | <group> | unreadable. Same three reads as 5a A1 and P25 (v2: v1
  # tried two reads, printed nothing on a miss and had no entities fallback; it stopped pr mode with no evidence)
  local tid pid; tid=$(az account show --query tenantId -o tsv)
  if [ -n "$tid" ] && az account management-group subscription show -n "$tid" -s "$SUB2" > /dev/null 2>&1; then echo root; return; fi
  if az account management-group subscription show -n mg-online -s "$SUB2" > /dev/null 2>&1; then echo mg-online; return; fi
  pid=$(az rest --method post --url "/providers/Microsoft.Management/getEntities?api-version=2021-04-01" -o json 2>/dev/null | jq -r --arg s "$SUB2" '.value[]? | select(.name == $s) | .properties.parent.id // empty' 2>/dev/null)
  case "$pid" in "") echo unreadable;; */"$tid") echo root;; *) echo "${pid##*/}";; esac; }
atscope2(){ az rest --method get --url "/subscriptions/$SUB2/providers/Microsoft.Authorization/policyAssignments?api-version=2023-04-01&\$filter=atScope()" -o json 2>/dev/null | jq -r '[.value[].name] | sort | join(" ")'; }
local_checks(){
  for f in scripts/*.sh scripts/tests/*.sh scripts/steps/*.sh; do bash -n "$f" || stop "syntax: $f"; done
  local l; l=$(bash scripts/register-check.sh); echo "  $l"; grep -q "^PASS  register: $NREG findings" <<<"$l" || stop "register check"
  bash scripts/step-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step lint"
  bash scripts/rehearsal-check.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "rehearsal check"
  bash scripts/tests/ci-names.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "ci-names self-test (F-045)"
  grep -qF 'subscription_placement_destroy_behavior = "default"' stacks/20-alz-core/main.tf || stop "destroy behavior changed"
  [ "$(grep -c 'management_group_name = "mg-online"' stacks/20-alz-core/main.tf)" = 1 ] || stop "mg-online placement not exactly once"
  ( cd stacks/20-alz-core && terraform fmt -check -recursive > /dev/null && tf init -backend=false -input=false -no-color -lockfile=readonly > "$HOME/wp6-s5-init.txt" 2>&1 \
      && terraform validate -no-color > "$HOME/wp6-s5-validate-tf.txt" 2>&1 ) || { mask < "$HOME/wp6-s5-validate-tf.txt" 2>/dev/null | tail -15; mask < "$HOME/wp6-s5-init.txt" | tail -10; stop "20-alz-core fmt/init/validate"; }
  echo "  20-alz-core: fmt, init (no backend, lock file read-only), validate OK"; }
copyfiles(){ for f in $FILES; do mkdir -p "$(dirname "$f")"; cp "$PKG/files/$f" "$f"; done
  chmod +x scripts/steps/wp6-step5.sh scripts/steps/wp6-step5a.sh; }

case "$MODE" in
pr)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  cmp -s "$PKG/wp6-step5.sh" "$PKG/files/scripts/steps/wp6-step5.sh" || stop "package script differs from its repository copy"
  [ ! -f "$ENVF" ] || stop "$ENVF exists: pr already ran (paste it)"
  pre; onmain; [ "$(git rev-parse --short=7 HEAD)" = $BASE ] || stop "main moved from $BASE"
  P2NOW=$(parent2); [ "$P2NOW" = root ] || stop "subscription 2 parent=$P2NOW (want root)"
  echo "  main $BASE; subscription 2 under the Tenant Root group"
  echo "== 1 branch, files, local checks"
  git switch -q -c $BR || stop "branch $BR exists"
  copyfiles; local_checks
  git add $FILES
  ch=$(git diff --cached --name-only | LC_ALL=C sort | paste -sd' '); w=$(printf '%s\n' $FILES | LC_ALL=C sort | paste -sd' ')
  [ "$ch" = "$w" ] || stop "staged [$ch] != [$w]"
  u=$(git status --porcelain); [ -z "$(grep -v '^[AM] ' <<<"$u")" ] || stop "unexpected changes: $u"
  git diff --cached --stat | sed 's/^/  /'
  echo "== 2 commit, push, PR"
  git commit -q -m "feat(wp6): Step 5: place subscription 2 in mg-online (DP2 D); P25 mg-online state" \
    -m "Stack 20 places subscription 2 in mg-online through CI (subscription_placement[\"online\"], input subscription_id_lz1 from the sixth secret) and corrects the comment that said a move needs Tenant Root rights. platform-validate P25 accepts only the mg-online state: the 14 named policy assignments, the creator's Owner plus the P25c grants, 13 providers, 0 resource groups and 0 resources. Its earlier mg-online branch checked providers only. Step 5a preflight result recorded." \
    -m "$TRAILER" || stop "commit failed"
  git log --oneline -1; git push -q -u origin $BR || stop "push failed"; sha=$(git rev-parse HEAD)
  BODY=$(cat <<'MD'
<!-- claude-projects-attribution -->
_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_

## WP6 Step 5: place subscription 2 in mg-online (DP2 D, part 2)

| File | Change |
|---|---|
| `stacks/20-alz-core/main.tf`, `variables.tf` | `subscription_id_lz1`; `subscription_placement["online"]` puts subscription 2 in `mg-online`; corrected comment (a move from the Tenant Root group needs no Tenant Root rights) |
| `stacks/20-alz-core/README.md` | Placement, rights, rollback and its limit |
| `scripts/platform-validate.sh` | P25 accepts only the `mg-online` state: 14 named policy assignments, creator's Owner + P25c grants, 13 providers, 0 resource groups, 0 resources |
| `docs/validation/wp6/README.md` | Step 4 result; Step 5 decisions and 5a preflight |
| `scripts/steps/wp6-step5a.sh`, `wp6-step5.sh` | Step 5 scripts |

Expected: only `20-alz-core` plans, exactly 1 create (`module.alz.azapi_resource.subscription_placement["online"]`). Until the apply, `platform-validate.sh` P25 fails by design (subscription 2 is still under the Tenant Root group). The apply is the first proof that the conditioned RBAC Administrator satisfies the move (D-2).

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF
MD
)
  url=$(gh pr create -R $R --base main --head $BR --title "feat(wp6): Step 5: place subscription 2 in mg-online (DP2 D); P25 mg-online state" --body "$BODY")
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || stop "PR not created ($url)"; echo "PR #$n $url"
  printf 'S5_PR=%s\nS5_HEAD=%s\n' "$n" "$sha" > "$ENVF"
  echo "== 3 CI on ${sha:0:7} (only 20-alz-core may plan; exactly the placement create)"
  run=$(runof "$sha" pull_request terraform-ci.yml); [ -n "$run" ] || stop "no terraform-ci run; PR #$n left open"
  echo "terraform-ci run=$run"; watch "$run" || stop "terraform-ci failed (if plan (20-alz-core) failed, D-3 is the suspect); PR #$n left open. Paste this"
  pl=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("plan (")) | .name] | sort | join(" ")')
  echo "  plan jobs: [$pl]"; [ "$pl" = "plan (20-alz-core)" ] || stop "plan jobs are not exactly 20-alz-core; PR #$n left open"
  f=$(mktemp); j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="plan (20-alz-core)") | .id')
  fetchlog "$j" "$f" || stop "cannot read the plan log"
  grep -oE 'Plan: [0-9]+ to add, [0-9]+ to change, [0-9]+ to destroy\.' "$f" | head -1 | sed 's/^/  /'
  grep -qF 'Plan: 1 to add, 0 to change, 0 to destroy.' "$f" || { rm -f "$f"; stop "plan is not 1 to add; PR #$n left open"; }
  j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="selftest") | .id')
  fetchlog "$j" "$f" || stop "cannot read the selftest log"
  for t in "PASS  register: $NREG findings (10 accepted, 27 closed, 8 planned)" "PASS  step-lint: 14 step scripts" "PASS  rehearsal: every CI-applied stack has a resolvable record"; do
    grep -qF "$t" "$f" && echo "  selftest: $t" || { rm -f "$f"; stop "selftest line not found: $t"; }; done; rm -f "$f"
  d=$(mktemp -d); gh run download "$run" -R $R -n plan-summary-20-alz-core -D "$d" || stop "no plan-summary artifact"
  got=$(LC_ALL=C sort "$d/plan-summary-20-alz-core.txt"); rm -rf "$d"; sed 's/^/  reviewed: /' <<<"$got"
  [ "$got" = "$WANTPLAN" ] || stop "reviewed plan is not exactly the placement create; PR #$n left open"
  printf 'S5_PR_RUN=%s\n' "$run" >> "$ENVF"
  echo "== 4 negative control: platform-validate on the branch must FAIL exactly P25 (about 15 minutes)"
  val platform branch; rc=$?
  fl=$(grep -oE '^(  )?FAIL  P[0-9]+[a-z]?' "$HOME/wp6-s5-platform-branch.txt" | awk '{print $2}' | sort -u | paste -sd' ')
  echo "  exit=$rc FAIL ids=[$fl] (expect 1 and [P25])"; [ "$rc" = 1 ] && [ "$fl" = P25 ] || stop "negative control did not match; PR #$n left open"
  grep -qE '^FAIL  P25 F-041 subscription 2 parent=root ' "$HOME/wp6-s5-platform-branch.txt" || stop "P25 failed for a reason other than the root parent; PR #$n left open"
  grep -qE '^PASS  P25c F-044 subscription 2: plan identity Reader, apply identity Contributor \+ temporary' "$HOME/wp6-s5-platform-branch.txt" || stop "P25c not in the Step 4 state; PR #$n left open"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$n" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  echo "mergeable_state: $ms (expect clean)"
  echo "STEP5_PR_DONE: PR #$n; only 20-alz-core planned, exactly the placement create (D-3 proven with the plan identity); platform-validate fails exactly P25 while subscription 2 is at root. Not merged, nothing moved."
  ;;
merge)
  echo "== 0 preconditions"
  [ -f "$ENVF" ] || stop "$ENVF missing"; . "$ENVF"; [ -n "${S5_PR_RUN:-}" ] && [ -z "${S5_MERGE:-}" ] || stop "pr not done, or already merged"
  pre
  P2NOW=$(parent2); [ "$P2NOW" = root ] || stop "subscription 2 parent=$P2NOW (want root)"
  p=$(gh api "repos/$R/pulls/$S5_PR")
  [ "$(jq -r .state <<<"$p")" = open ] && [ "$(jq -r .head.sha <<<"$p")" = "$S5_HEAD" ] || stop "PR #$S5_PR not open at the reviewed head"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$S5_PR" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  [ "$ms" = clean ] || stop "PR #$S5_PR mergeable_state=$ms"
  echo "== 1 merge (squash)"
  gh pr merge $S5_PR -R $R --squash --delete-branch --match-head-commit "$S5_HEAD" > /dev/null || stop "merge failed"
  onmain; M=$(git rev-parse HEAD); git log --oneline -1; git branch -q -D $BR 2>/dev/null || true
  git diff --quiet "$S5_HEAD" "$M" || stop "main tree differs from the reviewed PR head"
  printf 'S5_MERGE=%s\n' "$M" >> "$ENVF"
  echo "== 2 push run: APPROVE production for 20-alz-core in the browser (compare, then apply 1). D-2 is tested here."
  echo "   A refused move is retried by the module (AuthorizationFailed) until the azapi timeout: a long apply means D-2 is failing."
  run=$(runof "$M" push terraform-ci.yml); [ -n "$run" ] || stop "no push run"
  echo "run=$run"; printf 'S5_PUSH_RUN=%s\n' "$run" >> "$ENVF"
  watch "$run"; wr=$?
  f=$(mktemp); j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="apply (20-alz-core)") | .id')
  [ -n "$j" ] && fetchlog "$j" "$f" || { rm -f "$f"; stop "cannot read the apply (20-alz-core) log. Do not re-run; paste this"; }
  grep -oE 'Plan on main matches the reviewed PR plan \([0-9]+ change\(s\)\)|Apply complete! Resources: [0-9]+ added, [0-9]+ changed, [0-9]+ destroyed\.' "$f" | sed 's/^/  /'
  if [ $wr != 0 ]; then
    grep -oE 'AuthorizationFailed|LinkedAuthorizationFailed|does not have authorization to perform action '"'"'[^'"'"']+'"'"'' "$f" | sort | uniq -c | sed 's/^/  /'
    grep -qE 'AuthorizationFailed' "$f" && { rm -f "$f"; echo "D2_FAILED: the conditioned RBAC Administrator did not satisfy the move. Nothing moved (checked next)."
      echo "  subscription 2 parent: $(parent2)"; stop "D-2 refused. Do NOT re-run. Fallback 1 (S5-3 A) needs a 00-bootstrap package; paste this"; }
    rm -f "$f"; stop "push run failed for another reason. Do not re-run; paste this"; fi
  ap=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("apply (")) | "\(.name)=\(([.steps[] | select(.name=="Plan on main and compare with the reviewed plan") | .conclusion] | first) // "-")/\(([.steps[] | select(.name=="Apply the compared plan") | .conclusion] | first) // "-")"] | sort | join(" ")')
  echo "  $ap"; [ "$ap" = "apply (20-alz-core)=success/success" ] || { rm -f "$f"; stop "apply jobs: $ap"; }
  grep -qF 'Plan on main matches the reviewed PR plan (1 change(s))' "$f" && grep -qF 'Apply complete! Resources: 1 added, 0 changed, 0 destroyed.' "$f" || { rm -f "$f"; stop "apply log does not show compare 1 + 1 added"; }; rm -f "$f"
  printf 'S5_APPLIED=%s\n' "$(date -u +%FT%TZ)" >> "$ENVF"
  echo "== 3 read-back"
  sleep 30
  p2=$(parent2); pa=$(atscope2); nr=$(az resource list --subscription "$SUB2" --query "length(@)" -o tsv); ng=$(az group list --subscription "$SUB2" --query "length(@)" -o tsv)
  echo "  subscription 2 parent=$p2; resource groups=$ng resources=$nr"
  echo "  effective policy assignments ($(wc -w <<<"$pa")): $pa"
  [ "$p2" = mg-online ] && [ "$pa" = "$WANT14" ] && [ "$nr" = 0 ] && [ "$ng" = 0 ] || stop "read-back differs (parent, the 14 assignments, or not empty). Paste this"
  echo "== 4 local re-plan of 20-alz-core (owner credentials, -lock=false; expect No changes)"
  export TF_VAR_subscription_id=$SUB1 TF_VAR_subscription_id_lz1=$SUB2 TF_IN_AUTOMATION=1 TF_INPUT=0
  rp=OPEN
  if ( cd stacks/20-alz-core && tf init -input=false -no-color -reconfigure -lockfile=readonly > "$HOME/wp6-s5-init.txt" 2>&1 ); then
    ( cd stacks/20-alz-core && tf plan -lock=false -input=false -no-color -detailed-exitcode > "$HOME/wp6-s5-replan.raw" 2>&1 ); rc=$?
    mask < "$HOME/wp6-s5-replan.raw" > "$HOME/wp6-s5-replan.txt"; rm -f "$HOME/wp6-s5-replan.raw"
    echo "  re-plan exit=$rc: $(grep -E '^(No changes|Plan:|Error)' "$HOME/wp6-s5-replan.txt" | head -3 | paste -sd' ')"
    case $rc in 0) rp=PASS;; 2) rp=FAIL;; *) rp=OPEN;; esac
  else mask < "$HOME/wp6-s5-init.txt" | tail -5 | sed 's/^/  /'; fi
  echo "  re-plan: $rp"
  [ -z "$(git status --porcelain)" ] || stop "working tree changed: $(git status --porcelain | tr '\n' ' ')"
  [ $rp != FAIL ] || stop "stack 20 has changes after the apply. Paste this"
  echo "== 5 validators on main (about 30 minutes)"
  val platform main; r1=$?; echo "  platform-validate exit=$r1 (expect 0; P25 mg-online state)"
  val wp5 main; r2=$?; echo "  wp5-validate exit=$r2 (expect 0)"
  [ $r1 = 0 ] && [ $r2 = 0 ] || stop "validator exit platform=$r1 wp5=$r2. Paste this"
  grep -qE '^PASS  P25 F-041 subscription 2 in mg-online: effective policy set = the 14' "$HOME/wp6-s5-platform-main.txt" || stop "P25 not in the mg-online state"
  [ $rp = PASS ] || { echo "STEP5_MERGE_OPEN: placed and validated, but the local re-plan did not run (see above)."; exit 2; }
  echo "STEP5_MERGE_DONE: PR #$S5_PR merged (${M:0:7}); compared apply moved subscription 2 into mg-online (D-2 proven: the conditioned RBAC Administrator satisfied the move); 14 assignments; re-plan clean; platform-validate and wp5-validate PASS. Next: verify (5c probes)."
  ;;
verify)
  echo "== 0 preconditions"
  [ -f "$ENVF" ] || stop "$ENVF missing"; . "$ENVF"; [ -n "${S5_APPLIED:-}" ] || stop "merge mode has not applied the placement"
  pre
  p2=$(parent2); pa=$(atscope2)
  echo "  subscription 2 parent=$p2; effective assignments=$(wc -w <<<"$pa")"
  [ "$p2" = mg-online ] && [ "$pa" = "$WANT14" ] || stop "subscription 2 is not in mg-online with the 14 assignments"
  g0=$(az group list --subscription "$SUB2" --query "length(@)" -o tsv); r0=$(az resource list --subscription "$SUB2" --query "length(@)" -o tsv)
  echo "  before probes: resource groups=$g0 resources=$r0"; [ "$g0" = 0 ] && [ "$r0" = 0 ] || stop "subscription 2 not empty"
  echo "== 1 validate-only probes on subscription 2 (S5-1 A: nested preflight, calibrated in 5a)"
  T=$(mktemp -d); PRG=rg-platform-probe-s5c; SA="stprobe$(tr -dc 'a-z0-9' < /dev/urandom | head -c 10)"
  TAGS='{"owner":"probe","environment":"prod","workload":"landingzone","cost-center":"lab","managed-by":"terraform","repository":"cyberpac38/azure-enterprise-landing-zone"}'
  q="'"
  rgonly(){ printf '{"$schema":"https://schema.management.azure.com/schemas/2018-05-01/subscriptionDeploymentTemplate.json#","contentVersion":"1.0.0.0","resources":[{"type":"Microsoft.Resources/resourceGroups","apiVersion":"2022-09-01","name":"%s","location":"%s","tags":%s}]}' "$PRG" "$1" "$2"; }
  nested(){ printf '{"$schema":"https://schema.management.azure.com/schemas/2018-05-01/subscriptionDeploymentTemplate.json#","contentVersion":"1.0.0.0","resources":[{"type":"Microsoft.Resources/resourceGroups","apiVersion":"2022-09-01","name":"%s","location":"eastus2","tags":%s},{"type":"Microsoft.Resources/deployments","apiVersion":"2022-09-01","name":"probe-inner","resourceGroup":"%s","dependsOn":["[subscriptionResourceId(%sMicrosoft.Resources/resourceGroups%s,%s%s%s)]"],"properties":{"mode":"Incremental","expressionEvaluationOptions":{"scope":"inner"},"template":{"$schema":"https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#","contentVersion":"1.0.0.0","resources":%s}}}]}' "$PRG" "$TAGS" "$PRG" "$q" "$q" "$q" "$PRG" "$q" "$1"; }
  rid(){ printf '[resourceId(%s%s%s,%s%s%s)]' "$q" "$1" "$q" "$q" "$2" "$q"; }
  snid="[resourceId(${q}Microsoft.Network/virtualNetworks/subnets${q},${q}vnet-platform-probe${q},${q}snet-probe${q})]"
  NSG(){ printf '{"type":"Microsoft.Network/networkSecurityGroups","apiVersion":"2024-05-01","name":"nsg-platform-probe","location":"eastus2","tags":%s,"properties":{"securityRules":%s}}' "$TAGS" "$1"; }
  VNET(){ # $1 subnet properties
    printf '{"type":"Microsoft.Network/virtualNetworks","apiVersion":"2024-05-01","name":"vnet-platform-probe","location":"eastus2","tags":%s,"dependsOn":["%s"],"properties":{"addressSpace":{"addressPrefixes":["10.250.0.0/24"]},"subnets":[{"name":"snet-probe","properties":%s}]}}' "$TAGS" "$(rid Microsoft.Network/networkSecurityGroups nsg-platform-probe)" "$1"; }
  SNWITH="{\"addressPrefix\":\"10.250.0.0/26\",\"networkSecurityGroup\":{\"id\":\"$(rid Microsoft.Network/networkSecurityGroups nsg-platform-probe)\"}}"
  NIC(){ printf '{"type":"Microsoft.Network/networkInterfaces","apiVersion":"2024-05-01","name":"nic-platform-probe","location":"eastus2","tags":%s,"dependsOn":["%s"],"properties":{"enableIPForwarding":%s,"ipConfigurations":[{"name":"ipconfig1","properties":{"privateIPAllocationMethod":"Dynamic","subnet":{"id":"%s"}}}]}}' "$TAGS" "$(rid Microsoft.Network/virtualNetworks vnet-platform-probe)" "$1" "$snid"; }
  ST(){ printf '{"type":"Microsoft.Storage/storageAccounts","apiVersion":"2023-05-01","name":"%s","location":"eastus2","tags":%s,"sku":{"name":"Standard_LRS"},"kind":"StorageV2","properties":{"supportsHttpsTrafficOnly":%s,"minimumTlsVersion":"%s","allowBlobPublicAccess":false}}' "$SA" "$TAGS" "$1" "$2"; }
  RDP='[{"name":"allow-rdp-internet","properties":{"priority":100,"direction":"Inbound","access":"Allow","protocol":"Tcp","sourcePortRange":"*","destinationPortRange":"3389","sourceAddressPrefix":"Internet","destinationAddressPrefix":"*"}}]'
  rgonly westeurope "$TAGS" > "$T/loc.json"
  rgonly eastus2 '{}' > "$T/tags.json"
  nested "[$(ST false TLS1_2)]" > "$T/http.json"
  nested "[$(ST true TLS1_0)]" > "$T/tls.json"
  nested "[$(NSG "$RDP")]" > "$T/mgmt.json"
  nested "[$(NSG '[]'),$(VNET "$SNWITH"),$(NIC true)]" > "$T/ipfwd.json"
  nested "[$(NSG '[]'),$(VNET '{"addressPrefix":"10.250.0.0/26"}')]" > "$T/nonsg.json"
  nested "[$(NSG '[]'),$(VNET "$SNWITH"),$(NIC false),$(ST true TLS1_2)]" > "$T/ctl.json"
  jq -e . "$T"/*.json > /dev/null 2>&1 || { rm -rf "$T"; stop "probe templates are not valid JSON (script defect)"; }
  pv(){ az deployment sub validate --subscription "$SUB2" -n "wp6-s5c-$1" -l eastus2 -f "$T/$1.json" -o json 2>&1; }
  bad=0
  probe(){ # $1 template, $2 expected assignment, $3 label
    local out rc res; out=$(pv "$1"); rc=$?
    if [ $rc != 0 ] && grep -q RequestDisallowedByPolicy <<<"$out" && grep -q -- "$2" <<<"$out"; then res="refused by $2"
    else res="NOT refused by $2 (rc=$rc; codes: $(grep -oE '"code": *"[A-Za-z]+"' <<<"$out" | sort -u | paste -sd' '))"; bad=1; fi
    echo "  $3: $res"; }
  probe loc Enforce-Allowed-Locs "RG in westeurope"
  probe tags Enforce-Required-Tags "RG without the 6 tags"
  probe http Deny-Storage-http "storage account, HTTPS-only off"
  probe tls Enforce-TLS-SSL-Q225 "storage account, minimum TLS 1.0 (member Deny-Storage-Tls)"
  probe mgmt Deny-MgmtPorts-Internet "NSG rule 3389 from Internet"
  probe ipfwd Deny-IP-forwarding "NIC with IP forwarding"
  probe nonsg Deny-Subnet-Without-Nsg "VNet with a subnet without NSG"
  out=$(pv ctl); rc=$?
  if [ $rc = 0 ]; then echo "  positive control (tagged eastus2 RG; NSG, VNet+subnet with NSG, NIC, HTTPS TLS 1.2 storage): accepted"
  else echo "  positive control: NOT accepted (rc=$rc; codes: $(grep -oE '"code": *"[A-Za-z]+"' <<<"$out" | sort -u | paste -sd' '); assignments: $(grep -oE '"policyAssignmentName": *"[^"]+"' <<<"$out" | sort -u | paste -sd' '))"; bad=1; fi
  rm -rf "$T"
  echo "== 2 nothing created"
  ex=$(az group exists -n $PRG --subscription "$SUB2"); g1=$(az group list --subscription "$SUB2" --query "length(@)" -o tsv); r1=$(az resource list --subscription "$SUB2" --query "length(@)" -o tsv)
  echo "  probe group exists=$ex; resource groups=$g1 resources=$r1"
  [ "$ex" = false ] && [ "$g1" = 0 ] && [ "$r1" = 0 ] || stop "something exists after validate-only probes. Paste this"
  [ $bad = 0 ] || stop "a probe did not behave as expected. Paste this"
  printf 'S5_VERIFIED=%s\n' "$(date -u +%FT%TZ)" >> "$ENVF"
  echo "STEP5C_DONE: subscription 2 in mg-online with the 14 assignments; 7 landing-zone denies refused naming their assignment; positive control accepted; nothing created."
  ;;
*) stop "usage: bash wp6-step5.sh pr|merge|verify";;
esac
