#!/usr/bin/env bash
# WP6 Step 4a: READ-ONLY preflight for the subscription-2 grants (owner decisions 2026-12-13: S4-1 A plan Reader,
# S4-2 A exception row planned with expiry, S4-3 A secret -> TF_VAR). Measures before any code is written:
#   G1 the owner can write role assignments on subscription 2 without elevation (effective permissions)
#   G2 neither pipeline identity holds any role on subscription 2 today (per principal, inherited included)
#   G3 the apply identity's conditioned RBAC Administrator at mg-alz: condition present, version 2.0, its allow-list =
#      the 00-bootstrap variable default = lib/alz/policy-identity-allow-list.tsv (the sub-2 grant will reuse it)
#   G4 00-bootstrap re-plans "No changes" locally on main (baseline for the Step 4 plan diff)
# Usage (from ~/src/azure-enterprise-landing-zone): bash ~/wp6-step4a.sh; echo "exit=$?"   Exit 0 all PASS, 2 OPEN, 1 STOP.
# Files: creates ~/wp6-step4a.txt (this output, masked) and ~/wp6-s4a-plan.txt (masked plan). Modifies/deletes nothing in
# the repository (init uses -lockfile=readonly; the tree must be clean afterwards). Azure: GET only; terraform plan
# -lock=false reads state. GitHub: none. Rollback: none needed. Cost: none.
# Security: output masked at the outermost pipe for GUIDs, emails, phones (F-026, F-035); role IDs print as names.
set -uo pipefail
if [ -z "${WP6_S4A_INNER:-}" ]; then
  WP6_S4A_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step4a.txt"
  exit "${PIPESTATUS[0]}"
fi
BASE=87bfb22; NAME=sub-lz-online-prod-001; RG=rg-tfstate-prod-eus2-001
OWNER=8e3af657-a8ff-443c-a75c-2fe8c4bcb635; RBACADM=f58310d9-a9f6-439a-9e8d-f62e7b41a168
GUIDRE='[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
o=0
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 120 az "$@" < /dev/null; }
res(){ echo "  $1: $2"; [ "$2" = PASS ] || o=$((o+1)); }

echo "== 0 preconditions"
[ -f stacks/00-bootstrap/main.tf ] || stop "run from the repository root"
[ -z "$(git status --porcelain)" ] || stop "working tree not clean"
git fetch -q origin && [ "$(git rev-parse --short=7 origin/main)" = $BASE ] && [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || stop "local HEAD and origin/main must both be $BASE (git switch main && git pull)"
az account show > /dev/null 2>&1 || stop "not signed in (az login)"
perm=$(az rest --method get --url "/providers/Microsoft.Management/managementGroups/mg-alz/providers/Microsoft.Authorization/permissions?api-version=2022-04-01" -o json) || stop "cannot read permissions at mg-alz"
jq -e '[.value[].actions[]] | any(. == "*" or . == "Microsoft.Authorization/*" or . == "Microsoft.Authorization/roleAssignments/write")' <<<"$perm" > /dev/null && stop "elevation is on; turn it off"
SUB1=$(az account show --query id -o tsv); ME=$(az ad signed-in-user show --query id -o tsv)
SUB2=$(az account list --all --refresh -o json | jq -r --arg n "$NAME" '[.[] | select(.name == $n)] | if length == 1 then .[0].id else empty end')
[ -n "$SUB1" ] && [ -n "$ME" ] && [ -n "$SUB2" ] || stop "cannot read subscription 1, the signed-in user, or exactly one $NAME"
PLAN_P=$(az identity show -g $RG -n id-github-plan-prod-eus2-001 --query principalId -o tsv)
APPLY_P=$(az identity show -g $RG -n id-github-apply-prod-eus2-001 --query principalId -o tsv)
[ -n "$PLAN_P" ] && [ -n "$APPLY_P" ] || stop "cannot read the plan/apply identities"
echo "  main $BASE; elevation off; tree clean; subscription 2 found once by name; both identities read"

echo "== G1 owner permissions on subscription 2"
p2=$(az rest --method get --url "/subscriptions/$SUB2/providers/Microsoft.Authorization/permissions?api-version=2022-04-01" -o json 2>/dev/null)
if [ -z "$p2" ]; then res "G1 effective permissions on subscription 2" OPEN
else
  echo "  actions: $(jq -r '[.value[].actions[]] | unique | join(" ")' <<<"$p2"); notActions: $(jq -r '[.value[].notActions[]] | unique | join(" ") | if . == "" then "none" else . end' <<<"$p2")"
  jq -e '([.value[].actions[]] | any(. == "*" or . == "Microsoft.Authorization/*" or . == "Microsoft.Authorization/roleAssignments/write")) and ([.value[].notActions[]] | all(test("^Microsoft.Authorization") | not))' <<<"$p2" > /dev/null \
    && res "G1 owner can write role assignments on subscription 2 (no elevation)" PASS || res "G1 owner cannot write role assignments on subscription 2" FAIL
fi

echo "== G2 pipeline identities on subscription 2 today"
ra2=$(az role assignment list --scope "/subscriptions/$SUB2" --include-inherited -o json 2>/dev/null)
if [ -z "$ra2" ]; then res "G2 role assignments on subscription 2" OPEN
else
  np=$(jq --arg p "$PLAN_P" '[.[] | select(.principalId == $p)] | length' <<<"$ra2"); na=$(jq --arg p "$APPLY_P" '[.[] | select(.principalId == $p)] | length' <<<"$ra2")
  no=$(jq --arg me "$ME" --arg o "$OWNER" '[.[] | select(.principalId == $me and (.roleDefinitionId|endswith($o)))] | length' <<<"$ra2"); nt=$(jq length <<<"$ra2")
  echo "  total=$nt owner-Owner=$no plan identity=$np apply identity=$na"
  [ "$nt" = 1 ] && [ "$no" = 1 ] && [ "$np" = 0 ] && [ "$na" = 0 ] && res "G2 only the owner's Owner; no pipeline identity role (the 3 grants will be new)" PASS || res "G2 role assignments on subscription 2 differ from the Step 3 state" FAIL
fi

echo "== G3 apply identity's RBAC Administrator at mg-alz (the condition the sub-2 grant reuses)"
ram=$(az role assignment list --scope /providers/Microsoft.Management/managementGroups/mg-alz -o json 2>/dev/null \
  | jq --arg p "$APPLY_P" --arg r "$RBACADM" '[.[] | select(.principalId == $p and (.roleDefinitionId|endswith($r)) and (.scope|endswith("/mg-alz")))]')
if [ "$(jq length <<<"${ram:-[]}")" != 1 ]; then res "G3 exactly one RBAC Administrator for the apply identity at mg-alz ($(jq length <<<"${ram:-[]}"))" FAIL
else
  cond=$(jq -r '.[0].condition // ""' <<<"$ram"); cver=$(jq -r '.[0].conditionVersion // ""' <<<"$ram")
  live=$(grep -oE "$GUIDRE" <<<"$cond" | tr 'A-F' 'a-f' | sort -u)
  var=$(sed -n '/variable "rbac_admin_allowed_role_ids"/,/^}/p' stacks/00-bootstrap/variables.tf | sed -n '/default/,/\]/p' | grep -oE "$GUIDRE" | sort -u)
  tsv=$(grep -oE "$GUIDRE" lib/alz/policy-identity-allow-list.tsv | sort -u)
  names=$(for g in $live; do az role definition list --name "$g" --query "[0].roleName" -o tsv; done | paste -sd',')
  echo "  condition version=$cver; length=$(printf '%s' "$cond" | wc -c); sha256(normalised)=$(tr -d ' \n\r\t' <<<"$cond" | sha256sum | cut -c1-12)"
  echo "  allow-list in the live condition ($(wc -w <<<"$live")): $names"
  echo "  live = variable default: $([ "$live" = "$var" ] && echo yes || echo NO); live = lib/alz allow-list: $([ "$live" = "$tsv" ] && echo yes || echo NO)"
  grep -q "roleAssignments/write" <<<"$cond" && grep -q "roleAssignments/delete" <<<"$cond" && grep -q "ServicePrincipal" <<<"$cond" && ok=1 || ok=0
  [ "$cver" = 2.0 ] && [ $ok = 1 ] && [ -n "$live" ] && [ "$live" = "$var" ] && [ "$live" = "$tsv" ] \
    && res "G3 condition 2.0 limits write and delete to the allow-list and to service principals; allow-list = code = lib/alz" PASS \
    || res "G3 mg-alz condition differs from the code or the allow-list" FAIL
fi

echo "== G4 00-bootstrap baseline plan on main (local, -lock=false, read-only)"
export TF_VAR_subscription_id="$SUB1" TF_VAR_tag_owner=cyber38 TF_VAR_state_owner_object_id="$ME"
( cd stacks/00-bootstrap && terraform init -input=false -no-color -lockfile=readonly > "$HOME/wp6-s4a-init.txt" 2>&1 ) || { tail -5 "$HOME/wp6-s4a-init.txt" | sed 's/^/  /'; stop "terraform init failed"; }
( cd stacks/00-bootstrap && terraform plan -lock=false -input=false -no-color -detailed-exitcode > "$HOME/wp6-s4a-plan.raw" 2>&1 ); pe=$?
sed -E "s/$GUIDRE/<guid>/g" "$HOME/wp6-s4a-plan.raw" > "$HOME/wp6-s4a-plan.txt"; rm -f "$HOME/wp6-s4a-plan.raw" "$HOME/wp6-s4a-init.txt"
echo "  terraform $(terraform version -json | jq -r .terraform_version); azurerm $(grep -A1 'registry.terraform.io/hashicorp/azurerm' stacks/00-bootstrap/.terraform.lock.hcl | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1); state resources: $(cd stacks/00-bootstrap && terraform state list 2>/dev/null | wc -l)"
grep -E '^(No changes|Plan:)' "$HOME/wp6-s4a-plan.txt" | sed 's/^/  /'
[ $pe = 0 ] && res "G4 00-bootstrap No changes on main (exit 0)" PASS || res "G4 00-bootstrap plan exit=$pe (want 0; masked plan in ~/wp6-s4a-plan.txt)" FAIL
[ -z "$(git status --porcelain)" ] && echo "  tree still clean" || { echo "  tree changed: $(git status --porcelain | tr '\n' ' ')"; o=$((o+1)); }

echo "----"
[ $o = 0 ] && { echo "STEP4A_DONE: G1-G4 PASS (read-only; nothing changed)."; exit 0; }
echo "STEP4A_OPEN: $o item(s) not PASS. Paste this."; exit 2
