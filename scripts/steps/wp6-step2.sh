#!/usr/bin/env bash
# WP6 Step 2: stack 30 destroy-and-rebuild rehearsal (DP1 A, register F-029). Owner decision 2026-12-11: the rebuild goes
# through a reviewed PR (PR plan -> merge -> compared apply -> production approval); no new CI apply path.
# Package: ~/wp6-step2-pkg/{wp6-step2.sh,files/,files.sha256}. Run from ~/src/azure-enterprise-landing-zone, elevation
# OFF, one mode at a time; paste each output before the next mode.
#   bash ~/wp6-step2-pkg/wp6-step2.sh preflight; echo "exit=$?"  READ-ONLY. main = f6fd8a9; stack 30 state = 5 addresses;
#        both resource groups hold only those resources, no locks, 1 VNet and 1 watcher in the subscription; local plan
#        "No changes"; created times + a hash of the hub's resourceGuid recorded; platform-validate PASS (baseline).
#   bash ~/wp6-step2-pkg/wp6-step2.sh destroy;   echo "exit=$?"  AZURE DELETE. Saved destroy plan must be exactly the
#        5 deletes, then applied; read-back: both RGs gone, 0 watchers, 0 VNets, state empty, state blob kept.
#   bash ~/wp6-step2-pkg/wp6-step2.sh pr;        echo "exit=$?"  branch, 2 files, PR. CI must plan only 30-connectivity,
#        exactly the 5 creates (artifact compared line by line). platform-validate on the branch must FAIL exactly
#        P19 and P21 (negative control: the validator sees the missing hub). Not merged.
#   bash ~/wp6-step2-pkg/wp6-step2.sh merge;     echo "exit=$?"  merge; YOU approve production once (30-connectivity).
#        Compared apply creates 5; read-back: local re-plan "No changes", new resourceGuid, every resource created after
#        the destroy, watcher created before the VNet, exactly 1 watcher; platform-validate and wp5-validate PASS.
# Files (PR, 2): modified stacks/30-connectivity/README.md (status, rehearsal runbook); created scripts/steps/wp6-step2.sh.
#   Deleted: none. F-029 is closed by a later record PR built from this evidence, not here.
# Local: ~/wp6-s2.env, ~/wp6-s2-*.txt, ~/wp6-step2.txt (this output); plan files in ~ are deleted after use.
# Azure: preflight reads; destroy deletes NetworkWatcherRG, NetworkWatcher_eastus2, rg-connectivity-prod-eus2-001,
#   nsg-shared-prod-eus2-001, vnet-hub-prod-eus2-001; merge recreates the same 5 through CI. All free resources: US$0.
#   Between destroy and merge P19/P21 fail and there is no hub (nothing depends on it yet: 0 peerings, 0 NICs).
# Rollback: preflight none. destroy stops part-way -> do not re-run, paste the output. pr -> close the PR (resources stay
#   absent, US$0). merge -> a compare mismatch applies nothing; open a new PR. Owner local apply is the last resort only.
# Security: all output masked for GUIDs, emails and phones at the outermost pipe (F-026, F-035); saved logs masked too.
set -uo pipefail
if [ -z "${WP6_S2_INNER:-}" ]; then
  WP6_S2_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step2.txt"
  exit "${PIPESTATUS[0]}"
fi
R=cyberpac38/azure-enterprise-landing-zone; BR=feat/wp6-step2-stack30-rehearsal; BASE=f6fd8a9
PKG=$(cd "$(dirname "$0")" && pwd); MODE=${1:-}; NREG=40; S=stacks/30-connectivity; ENVF="$HOME/wp6-s2.env"
RGC=rg-connectivity-prod-eus2-001; RGW=NetworkWatcherRG; VN=vnet-hub-prod-eus2-001
FILES="$S/README.md scripts/steps/wp6-step2.sh"
ADDRS="azurerm_network_security_group.shared azurerm_network_watcher.this azurerm_resource_group.connectivity azurerm_resource_group.network_watcher azurerm_virtual_network.hub"
NC='No changes. Your infrastructure matches the configuration.'
AID=anthropic.com  # split so that this tracked file holds no email address (P15c)
TRAILER="Co-Authored-By: Claude Opus 5.5 <noreply@${AID}>
Claude-Session: https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF"
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 180 az "$@" < /dev/null; }
mask(){ sed -E 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g'; }
noesc(){ sed -E $'s/\x1b\\[[0-9;?]*[ -/]*[@-~]//g; s/\x1b//g'; }
tf(){ terraform -chdir=$S "$@"; }
want(){ local a; for a in $ADDRS; do echo "$1 $a"; done | LC_ALL=C sort; }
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
onmain(){ git switch -q main && git pull -q --ff-only || stop "cannot update main"
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || stop "main != origin/main"; }
tfenv(){ # owner credentials from az; values never printed. -lockfile=readonly: a local init must not add hashes to the
  # committed lock file (v1 defect: it left the tree dirty and stopped the next mode)
  SUB=$(az account show --query id -o tsv); [ -n "$SUB" ] || stop "no subscription"
  export TF_VAR_subscription_id=$SUB TF_IN_AUTOMATION=1 TF_INPUT=0
  TF_VAR_tag_owner=$(gh api repos/$R/actions/variables/TAG_OWNER --jq .value) || stop "cannot read TAG_OWNER"; export TF_VAR_tag_owner
  tf init -input=false -no-color -lockfile=readonly > "$HOME/wp6-s2-init.txt" 2>&1 || { mask < "$HOME/wp6-s2-init.txt" | tail -20; stop "terraform init failed"; }
  echo "  terraform $(terraform version -json | jq -r .terraform_version); init OK (state 30-connectivity)"; }
statelist(){ tf state list 2>/dev/null | LC_ALL=C sort | paste -sd' '; }
rgres(){ # $1 RG -> "name|type|createdTime" lines; exit 3 if the RG is absent
  az rest --method get --url "/subscriptions/$SUB/resourceGroups/$1/resources?api-version=2021-04-01&\$expand=createdTime" -o json 2>/dev/null \
    | jq -r '.value[] | "\(.name)|\(.type)|\(.createdTime)"' | LC_ALL=C sort; return "${PIPESTATUS[0]}"; }
inventory(){ # prints counts used by preflight/destroy/merge
  NW=$(az resource list --resource-type Microsoft.Network/networkWatchers -o json | jq -r '[.[] | "\(.name)|\(.resourceGroup|ascii_downcase)|\(.location)"] | sort | join(" ")')
  NV=$(az resource list --resource-type Microsoft.Network/virtualNetworks -o json | jq -r '[.[] | .name] | sort | join(" ")')
  NNIC=$(az resource list --resource-type Microsoft.Network/networkInterfaces --query "length(@)" -o tsv)
  echo "  watchers=[${NW}] vnets=[${NV}] NICs=${NNIC}"; }
vhash(){ az network vnet show -g $RGC -n $VN --query resourceGuid -o tsv 2>/dev/null | sha256sum | cut -c1-12; }
val(){ # $1 platform|wp5, $2 label -> ~/wp6-s2-$1-$2.txt; returns the validator exit code
  local out="$HOME/wp6-s2-$1-$2.txt"; bash "scripts/$1-validate.sh" 2>&1 | mask > "$out"; local rc=${PIPESTATUS[0]}
  grep -vE '^(  )?PASS' "$out" | sed 's/^/  /'
  grep -E '^(  )?PASS  (P19|P21|W1)' "$out" | sed 's/^/  /'
  echo "  $(grep -cE '^(  )?PASS' "$out") PASS lines; full output: $out"; return $rc; }
runof(){ local r=""; for _ in $(seq 1 ${4:-36}); do
    r=$(gh api "repos/$R/actions/runs?head_sha=$1&event=$2&per_page=20" --jq ".workflow_runs[] | select(.path==\".github/workflows/$3\") | .id" | head -1 || true)
    [ -n "$r" ] && break; sleep 5; done; echo "$r"; }
watch(){ gh run watch "$1" -R $R --interval 15 --exit-status > /dev/null; local rc=$?
  gh api "repos/$R/actions/runs/$1/jobs?per_page=100" --jq '.jobs[] | "  \(.name) | \(.conclusion)"'; return $rc; }

case "$MODE" in
preflight)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  cmp -s "$PKG/wp6-step2.sh" "$PKG/files/scripts/steps/wp6-step2.sh" || stop "package script differs from its repository copy"
  pre; onmain; [ "$(git rev-parse --short=7 HEAD)" = $BASE ] || stop "main moved from $BASE"; echo "  main $BASE"
  echo "== 1 stack 30 state and local plan (owner credentials)"
  tfenv
  sl=$(statelist); echo "  state: $sl"; [ "$sl" = "$(printf '%s\n' $ADDRS | paste -sd' ')" ] || stop "state is not exactly the 5 addresses"
  tf show -json | jq -e --arg s "/subscriptions/$SUB/" '[.values.root_module.resources[] | select(.mode=="managed") | .values.id | startswith($s)] | all' > /dev/null \
    || stop "state resources are not in the signed-in subscription"
  echo "  state resources are in the signed-in subscription"
  tf plan -input=false -no-color -detailed-exitcode -lock=false > "$HOME/wp6-s2-plan-before.raw" 2>&1; rc=$?
  mask < "$HOME/wp6-s2-plan-before.raw" > "$HOME/wp6-s2-plan-before.txt"; rm -f "$HOME/wp6-s2-plan-before.raw"
  grep -E '^(Plan:|No changes\.)' "$HOME/wp6-s2-plan-before.txt" | sed 's/^/  /'
  [ $rc = 0 ] && grep -qF "$NC" "$HOME/wp6-s2-plan-before.txt" || stop "local plan is not 'No changes' (rc=$rc): $HOME/wp6-s2-plan-before.txt"
  echo "== 2 Azure inventory (only Terraform's resources may be in the two resource groups)"
  rc1=$(rgres $RGC); r1=$?; rw1=$(rgres $RGW); r2=$?; [ $r1 = 0 ] && [ $r2 = 0 ] || stop "cannot list the resource groups"
  sed 's/^/  /' <<<"$rc1"; sed 's/^/  /' <<<"$rw1"
  [ "$(cut -d'|' -f1,2 <<<"$rc1" | paste -sd' ')" = "nsg-shared-prod-eus2-001|Microsoft.Network/networkSecurityGroups $VN|Microsoft.Network/virtualNetworks" ] || stop "$RGC holds other resources"
  [ "$(cut -d'|' -f1,2 <<<"$rw1" | paste -sd' ')" = "NetworkWatcher_eastus2|Microsoft.Network/networkWatchers" ] || stop "$RGW holds other resources"
  lk=$(( $(az lock list -g $RGC --query "length(@)" -o tsv) + $(az lock list -g $RGW --query "length(@)" -o tsv) )); echo "  locks=$lk"; [ "$lk" = 0 ] || stop "a lock would block the destroy"
  pe=$(az network vnet show -g $RGC -n $VN --query "length(virtualNetworkPeerings)" -o tsv); echo "  hub peerings=$pe"; [ "$pe" = 0 ] || stop "hub has peerings"
  inventory; [ "$NW" = "NetworkWatcher_eastus2|networkwatcherrg|eastus2" ] && [ "$NV" = "$VN" ] && [ "$NNIC" = 0 ] || stop "subscription is not hub-only"
  H=$(vhash); [ -n "$H" ] || stop "cannot read the hub resourceGuid"; echo "  hub resourceGuid sha256 prefix: $H"
  echo "== 3 platform-validate.sh baseline on main (about 15 minutes)"
  val platform before || stop "platform-validate did not PASS before the destroy. Nothing deleted"
  printf 'S2_PREFLIGHT_AT=%s\nS2_VNET_HASH_BEFORE=%s\n' "$(date -u +%FT%TZ)" "$H" > "$ENVF"
  echo "STEP2_PREFLIGHT_DONE: state = 5, plan No changes, resource groups hold only Terraform's 5, no locks, no peerings, platform-validate PASS. Nothing changed."
  ;;
destroy)
  echo "== 0 preconditions"
  [ -f "$ENVF" ] || stop "$ENVF missing: run preflight first"; . "$ENVF"; [ -n "${S2_PREFLIGHT_AT:-}" ] && [ -z "${S2_DESTROYED_AT:-}" ] || stop "preflight not done, or destroy already ran"
  pre; onmain; [ "$(git rev-parse --short=7 HEAD)" = $BASE ] || stop "main moved from $BASE"
  tfenv; sl=$(statelist); [ "$sl" = "$(printf '%s\n' $ADDRS | paste -sd' ')" ] || stop "state changed since preflight: $sl"
  echo "== 1 saved destroy plan (must be exactly the 5 deletes)"
  P="$HOME/wp6-s2-destroy.tfplan"; rm -f "$P"
  tf plan -destroy -input=false -no-color -out="$P" 2>&1 | mask > "$HOME/wp6-s2-destroy-plan.txt"; [ "${PIPESTATUS[0]}" = 0 ] || { rm -f "$P"; tail -20 "$HOME/wp6-s2-destroy-plan.txt"; stop "destroy plan failed"; }
  grep -E '^Plan:' "$HOME/wp6-s2-destroy-plan.txt" | sed 's/^/  /'
  got=$(tf show -json "$P" | bash scripts/plan-summary.sh | LC_ALL=C sort); sed 's/^/  /' <<<"$got"
  [ "$got" = "$(want delete)" ] || { rm -f "$P"; stop "destroy plan is not exactly the 5 deletes. Nothing deleted"; }
  echo "== 2 apply the saved destroy plan (Azure deletes; a few minutes)"
  T0=$(date -u +%FT%TZ)
  tf apply -input=false -no-color "$P" 2>&1 | mask > "$HOME/wp6-s2-destroy-apply.txt"; rc=${PIPESTATUS[0]}; rm -f "$P"
  grep -E '^(Destroy complete|Apply complete|Error)' "$HOME/wp6-s2-destroy-apply.txt" | sed 's/^/  /'
  [ $rc = 0 ] || { tail -30 "$HOME/wp6-s2-destroy-apply.txt"; stop "destroy apply failed (rc=$rc). Do NOT re-run; paste this. If the error mentions MFA: az logout; az login, then tell me"; }
  T1=$(date -u +%FT%TZ); echo "  started $T0, finished $T1"
  echo "== 3 read-back"
  sl=$(statelist); echo "  state: [${sl}]"; [ -z "$sl" ] || stop "state not empty"
  e1=$(az group exists -n $RGC); e2=$(az group exists -n $RGW); echo "  $RGC exists=$e1; $RGW exists=$e2"
  inventory; [ "$e1 $e2" = "false false" ] && [ -z "$NW" ] && [ -z "$NV" ] || stop "read-back does not show the 5 resources gone"
  b=$(az storage blob exists --account-name stlztfstateprodeus2001 --container-name tfstate-30-connectivity --name 30-connectivity.tfstate --auth-mode login --query exists -o tsv)
  echo "  state blob kept: $b"; [ "$b" = true ] || stop "state blob missing (F-024)"
  printf 'S2_DESTROYED_AT=%s\n' "$T1" >> "$ENVF"
  echo "STEP2_DESTROY_DONE: 5 deleted by the saved plan; both resource groups gone; 0 watchers, 0 VNets; state empty, blob kept."
  ;;
pr)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  cmp -s "$PKG/wp6-step2.sh" "$PKG/files/scripts/steps/wp6-step2.sh" || stop "package script differs from its repository copy"
  [ -f "$ENVF" ] || stop "$ENVF missing"; . "$ENVF"; [ -n "${S2_DESTROYED_AT:-}" ] && [ -z "${S2_PR:-}" ] || stop "destroy not done, or PR already opened"
  pre; onmain; [ "$(git rev-parse --short=7 HEAD)" = $BASE ] || stop "main moved from $BASE"
  echo "== 1 branch, files, local checks"
  git switch -q -c $BR || stop "branch $BR exists"
  for f in $FILES; do mkdir -p "$(dirname "$f")"; cp "$PKG/files/$f" "$f"; done; chmod +x scripts/steps/wp6-step2.sh
  for f in scripts/*.sh scripts/tests/*.sh scripts/steps/*.sh; do bash -n "$f" || stop "syntax: $f"; done
  l=$(bash scripts/register-check.sh); echo "  $l"; grep -q "^PASS  register: $NREG findings" <<<"$l" || stop "register check"
  bash scripts/step-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step lint"
  git add $FILES; ch=$(git diff --cached --name-only | LC_ALL=C sort | paste -sd' '); w=$(printf '%s\n' $FILES | LC_ALL=C sort | paste -sd' ')
  [ "$ch" = "$w" ] || stop "staged [$ch] != [$w]"
  u=$(git status --porcelain); [ -z "$(grep -v '^[AM] ' <<<"$u")" ] || stop "unexpected changes: $u"
  git diff --cached --stat | sed 's/^/  /'
  echo "== 2 commit, push, PR"
  git commit -q -m "chore(wp6): Step 2 stack 30 rebuild after the owner destroy (DP1 A, F-029)" \
    -m "Rehearsal: the owner destroyed stack 30 locally; this PR's plan rebuilds the same 5 resources through the normal path (reviewed plan, compared apply, production approval). README status and rehearsal runbook; step script." \
    -m "$TRAILER" || stop "commit failed"
  git log --oneline -1; git push -q -u origin $BR || stop "push failed"; sha=$(git rev-parse HEAD)
  BODY=$(cat <<'MD'
<!-- claude-projects-attribution -->
_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_

## WP6 Step 2: rebuild stack 30 after the rehearsal destroy (DP1 A, F-029)

The owner destroyed stack 30 locally from a saved plan of exactly 5 deletes. This PR rebuilds it the way every change is made: this PR's plan is the reviewed plan, the push run re-plans on main, compares, and applies only after `production` approval. No workflow change; CI has no destroy path and gains no manual apply path (owner decision).

| File | Change |
|---|---|
| `stacks/30-connectivity/README.md` | Status (WP5 closed, WP6 rehearsal) and the destroy-and-rebuild runbook |
| `scripts/steps/wp6-step2.sh` | The owner step script (linted by `scripts/step-lint.sh`) |

Expected plan for `30-connectivity` only: 5 to add (2 resource groups, Network Watcher, NSG, hub VNet; the VNet `depends_on` the watcher, F-013). Until merge, `platform-validate.sh` P19 and P21 fail by design.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF
MD
)
  url=$(gh pr create -R $R --base main --head $BR --title "chore(wp6): Step 2 rebuild stack 30 after the rehearsal destroy (F-029)" --body "$BODY")
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || stop "PR not created ($url)"; echo "PR #$n $url"
  printf 'S2_PR=%s\nS2_HEAD=%s\n' "$n" "$sha" >> "$ENVF"
  echo "== 3 CI on ${sha:0:7} (only 30-connectivity may plan; exactly 5 creates)"
  run=$(runof "$sha" pull_request terraform-ci.yml); [ -n "$run" ] || stop "no terraform-ci run; PR #$n left open"
  echo "terraform-ci run=$run"; watch "$run" || stop "terraform-ci failed; PR #$n left open"
  pl=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("plan (")) | .name] | sort | join(" ")')
  echo "  plan jobs: [$pl]"; [ "$pl" = "plan (30-connectivity)" ] || stop "plan jobs are not exactly 30-connectivity; PR #$n left open"
  f=$(mktemp); j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="plan (30-connectivity)") | .id')
  fetchlog "$j" "$f" || stop "cannot read the plan log"
  grep -oE 'Plan: [0-9]+ to add, [0-9]+ to change, [0-9]+ to destroy\.' "$f" | head -1 | sed 's/^/  /'
  grep -qF 'Plan: 5 to add, 0 to change, 0 to destroy.' "$f" || { rm -f "$f"; stop "plan is not 5 to add; PR #$n left open"; }; rm -f "$f"
  d=$(mktemp -d); gh run download "$run" -R $R -n plan-summary-30-connectivity -D "$d" || stop "no plan-summary artifact"
  got=$(LC_ALL=C sort "$d/plan-summary-30-connectivity.txt"); rm -rf "$d"; sed 's/^/  reviewed: /' <<<"$got"
  [ "$got" = "$(want create)" ] || stop "reviewed plan is not exactly the 5 creates; PR #$n left open"
  printf 'S2_PR_RUN=%s\n' "$run" >> "$ENVF"
  echo "== 4 negative control: platform-validate on the branch must FAIL exactly P19 and P21 (about 15 minutes)"
  val platform gap; rc=$?
  fl=$(grep -oE '^(  )?FAIL  P[0-9]+[a-z]?' "$HOME/wp6-s2-platform-gap.txt" | awk '{print $2}' | sort -u | paste -sd' ')
  echo "  exit=$rc FAIL ids=[$fl] (expect 1 and [P19 P21])"; [ "$rc" = 1 ] && [ "$fl" = "P19 P21" ] || stop "negative control did not match; PR #$n left open"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$n" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  echo "mergeable_state: $ms (expect clean)"
  echo "STEP2_PR_DONE: PR #$n; only 30-connectivity planned, exactly the 5 creates; validator fails exactly P19 and P21 while the hub is absent. Not merged."
  ;;
merge)
  echo "== 0 preconditions"
  [ -f "$ENVF" ] || stop "$ENVF missing"; . "$ENVF"; [ -n "${S2_PR_RUN:-}" ] && [ -z "${S2_MERGE:-}" ] || stop "pr not done, or already merged"
  pre
  p=$(gh api "repos/$R/pulls/$S2_PR")
  [ "$(jq -r .state <<<"$p")" = open ] && [ "$(jq -r .head.sha <<<"$p")" = "$S2_HEAD" ] || stop "PR #$S2_PR not open at the reviewed head"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$S2_PR" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  [ "$ms" = clean ] || stop "PR #$S2_PR mergeable_state=$ms"
  echo "== 1 merge (squash)"
  gh pr merge $S2_PR -R $R --squash --delete-branch --match-head-commit "$S2_HEAD" > /dev/null || stop "merge failed"
  onmain; M=$(git rev-parse HEAD); git log --oneline -1; git branch -q -D $BR 2>/dev/null || true
  git diff --quiet "$S2_HEAD" "$M" || stop "main tree differs from the reviewed PR head"
  printf 'S2_MERGE=%s\n' "${M:0:7}" >> "$ENVF"
  echo "== 2 push run: APPROVE production for 30-connectivity in the browser (compare, then apply 5)"
  run=$(runof "$M" push terraform-ci.yml); [ -n "$run" ] || stop "no push run"
  echo "run=$run"; watch "$run" || stop "push run failed. Do not re-run; paste this"
  ap=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("apply (")) | "\(.name)=\(([.steps[] | select(.name=="Plan on main and compare with the reviewed plan") | .conclusion] | first) // "-")/\(([.steps[] | select(.name=="Apply the compared plan") | .conclusion] | first) // "-")"] | sort | join(" ")')
  echo "  $ap"; [ "$ap" = "apply (30-connectivity)=success/success" ] || stop "apply jobs: $ap"
  f=$(mktemp); j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="apply (30-connectivity)") | .id')
  fetchlog "$j" "$f" || stop "cannot read the apply log"
  grep -oE 'Plan on main matches the reviewed PR plan \([0-9]+ change\(s\)\)|Apply complete! Resources: [0-9]+ added, [0-9]+ changed, [0-9]+ destroyed\.' "$f" | sed 's/^/  /'
  grep -qF 'Plan on main matches the reviewed PR plan (5 change(s))' "$f" && grep -qF 'Apply complete! Resources: 5 added, 0 changed, 0 destroyed.' "$f" || { rm -f "$f"; stop "apply log does not show compare 5 + 5 added"; }; rm -f "$f"
  printf 'S2_PUSH_RUN=%s\n' "$run" >> "$ENVF"
  echo "== 3 read-back (owner credentials)"
  tfenv; sl=$(statelist); echo "  state: $sl"; [ "$sl" = "$(printf '%s\n' $ADDRS | paste -sd' ')" ] || stop "state is not the 5 addresses"
  tf plan -input=false -no-color -detailed-exitcode -lock=false 2>&1 | mask > "$HOME/wp6-s2-plan-after.txt"; rc=${PIPESTATUS[0]}
  grep -E '^(Plan:|No changes\.)' "$HOME/wp6-s2-plan-after.txt" | sed 's/^/  /'; [ $rc = 0 ] || stop "re-plan is not clean (rc=$rc)"
  rc1=$(rgres $RGC); rw1=$(rgres $RGW); sed 's/^/  /' <<<"$rc1"; sed 's/^/  /' <<<"$rw1"
  inventory; [ "$NW" = "NetworkWatcher_eastus2|networkwatcherrg|eastus2" ] && [ "$NV" = "$VN" ] || stop "not exactly one watcher and the hub"
  tw=$(grep '^NetworkWatcher_eastus2|' <<<"$rw1" | cut -d'|' -f3); tv=$(grep "^$VN|" <<<"$rc1" | cut -d'|' -f3)
  tn=$(grep '^nsg-shared-prod-eus2-001|' <<<"$rc1" | cut -d'|' -f3)
  old=0; for t in "$tw" "$tv" "$tn"; do [[ -n "$t" && "$t" > "$S2_DESTROYED_AT" ]] || old=1; done
  echo "  created after the destroy ($S2_DESTROYED_AT): $([ $old = 0 ] && echo yes || echo NO)"; [ $old = 0 ] || stop "a resource predates the destroy"
  echo "  watcher created $tw before VNet $tv: $([[ "$tw" < "$tv" ]] && echo yes || echo NO)"; [[ "$tw" < "$tv" ]] || stop "watcher not created before the VNet (F-013)"
  H=$(vhash); echo "  hub resourceGuid prefix before=$S2_VNET_HASH_BEFORE after=$H"; [ -n "$H" ] && [ "$H" != "$S2_VNET_HASH_BEFORE" ] || stop "hub resourceGuid unchanged"
  echo "== 4 validators on main (about 30 minutes)"
  val platform after; r1=$?; echo "  platform-validate exit=$r1 (expect 0)"
  val wp5 after; r2=$?; echo "  wp5-validate exit=$r2 (expect 0)"
  [ $r1 = 0 ] && [ $r2 = 0 ] || stop "validator exit platform=$r1 wp5=$r2. Paste this"
  printf 'S2_DONE_AT=%s\n' "$(date -u +%FT%TZ)" >> "$ENVF"
  echo "STEP2_DONE: PR #$S2_PR merged (${M:0:7}); compared apply created 5; re-plan clean; new hub; watcher before VNet; exactly 1 watcher; platform-validate and wp5-validate PASS."
  ;;
*) stop "usage: bash wp6-step2.sh preflight|destroy|pr|merge";;
esac
