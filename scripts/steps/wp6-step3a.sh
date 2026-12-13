#!/usr/bin/env bash
# WP6 Step 3a: READ-ONLY preflight for subscription 2 (owner decisions 2026-12-11: S3-1 A sub-lz-online-prod-001,
# S3-2 A scripted alias, S3-3 A owner registers providers). Measures what Step 0 left open before anything is created:
#   G1 can the owner create a subscription (billing roles and actions at account, profile, invoice-section scope)
#   G2 where a new subscription lands (Tenant Root hierarchy settings: defaultManagementGroup)
#   G3 provider registration baseline on subscription 1 for the WP6 provider list (S3-3)
#   G4 the display name is unused; exactly 1 enabled subscription today; tenant subscription policy; existing aliases
# Usage (from ~/src/azure-enterprise-landing-zone): bash ~/wp6-step3a.sh; echo "exit=$?"   Exit 0 all PASS, 2 OPEN, 1 STOP.
# Files: creates ~/wp6-step3a.txt (this output, masked). Modifies/deletes nothing. Azure and GitHub: GET only.
# Rollback: none needed. Cost: none.
# Security: output masked at the outermost pipe for GUIDs, emails, phones (F-026, F-035). Billing account, profile and
# invoice-section IDs are NOT GUID-shaped: they stay in variables and are replaced by <ba>/<bp>/<is> in any error text.
set -uo pipefail
if [ -z "${WP6_S3A_INNER:-}" ]; then
  WP6_S3A_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step3a.txt"
  exit "${PIPESTATUS[0]}"
fi
BASE=ec876f2; NAME=sub-lz-online-prod-001
PROVS="Microsoft.Network Microsoft.Compute Microsoft.Storage Microsoft.Insights Microsoft.Consumption Microsoft.CostManagement Microsoft.OperationalInsights Microsoft.Security Microsoft.PolicyInsights Microsoft.GuestConfiguration Microsoft.Management Microsoft.Authorization Microsoft.Resources"
CREATOR_ROLES="Billing account owner|Billing account contributor|Billing profile owner|Billing profile contributor|Invoice section owner|Invoice section contributor|Azure subscription creator"
o=0; BA=""; BPS=""; ISS=""
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 120 az "$@" < /dev/null; }
scrub(){ local m=$1 x; for x in $BA $BPS $ISS; do [ -n "$x" ] && m=${m//$x/<billing-id>}; done; printf '%s' "${m:0:300}"; }
get(){ # $1 URL -> JSON on stdout; on failure prints a scrubbed error and returns 1
  local out e; e=$(mktemp); out=$(az rest --method get --url "$1" -o json 2> "$e") && { rm -f "$e"; echo "$out"; return 0; }
  echo "    GET failed: $(scrub "$(tr '\n' ' ' < "$e")")" >&2; rm -f "$e"; return 1; }
res(){ echo "  $1: $2"; [ "$2" = PASS ] || o=$((o+1)); }

echo "== 0 preconditions"
[ -f stacks/20-alz-core/main.tf ] || stop "run from the repository root"
[ -z "$(git status --porcelain)" ] || stop "working tree not clean"
git fetch -q origin && [ "$(git rev-parse --short=7 origin/main)" = $BASE ] || stop "origin/main is not $BASE"
az account show > /dev/null 2>&1 || stop "not signed in (az login)"
perm=$(get "/providers/Microsoft.Management/managementGroups/mg-alz/providers/Microsoft.Authorization/permissions?api-version=2022-04-01") || stop "cannot read permissions"
jq -e '[.value[].actions[]] | any(. == "*" or . == "Microsoft.Authorization/*" or . == "Microsoft.Authorization/roleAssignments/write")' <<<"$perm" > /dev/null && stop "elevation is on; turn it off"
TID=$(az account show --query tenantId -o tsv); ME=$(az ad signed-in-user show --query id -o tsv)
[ -n "$TID" ] && [ -n "$ME" ] || stop "cannot read tenant or signed-in user"
echo "  elevation off; tree clean; origin/main $BASE"

echo "== G1 billing: can the owner create a subscription?"
baj=$(get "/providers/Microsoft.Billing/billingAccounts?api-version=2020-05-01") || baj='{"value":[]}'
echo "  billing accounts: $(jq '.value | length' <<<"$baj"); types: $(jq -r '[.value[] | "\(.properties.agreementType)/\(.properties.accountType // "-")/\(.properties.accountStatus // "-")"] | join(" ")' <<<"$baj")"
BA=$(jq -r '[.value[] | select(.properties.agreementType=="MicrosoftCustomerAgreement")][0].name // empty' <<<"$baj")
roles=""; perms=""
if [ -z "$BA" ]; then echo "  no MCA billing account readable"
else
  BPS=$(get "/providers/Microsoft.Billing/billingAccounts/$BA/billingProfiles?api-version=2020-05-01" | jq -r '.value[].name' 2>/dev/null | paste -sd' ')
  echo "  billing profiles: $(wc -w <<<"$BPS")"
  scopes="/providers/Microsoft.Billing/billingAccounts/$BA|account"; i=0
  for bp in $BPS; do i=$((i+1))
    s=$(get "/providers/Microsoft.Billing/billingAccounts/$BA/billingProfiles/$bp/invoiceSections?api-version=2020-05-01" | jq -r '.value[] | "\(.name)|\(.properties.state // "-")"' 2>/dev/null)
    echo "  profile $i: invoice sections $(grep -c . <<<"$s") (states: $(cut -d'|' -f2 <<<"$s" | grep . | sort | uniq -c | awk '{printf "%s%s=%s", (NR>1?", ":""), $2, $1}'))"
    scopes="$scopes /providers/Microsoft.Billing/billingAccounts/$BA/billingProfiles/$bp|profile"
    for is in $(cut -d'|' -f1 <<<"$s"); do ISS="$ISS $is"; scopes="$scopes /providers/Microsoft.Billing/billingAccounts/$BA/billingProfiles/$bp/invoiceSections/$is|invoice-section"; done
  done
  # Role assignments of the signed-in user at each billing scope; role names only (scope paths hold billing IDs)
  for sc in $scopes; do p=${sc%|*}; lvl=${sc#*|}
    raj=$(get "$p/billingRoleAssignments?api-version=2020-05-01") || { echo "  $lvl: role assignments not readable"; raj='{"value":[]}'; }
    mine=$(jq -r --arg me "$ME" '.value[] | select(.properties.principalId == $me) | .properties.roleDefinitionId' <<<"$raj")
    for rd in $mine; do rn=$(get "$rd?api-version=2020-05-01" | jq -r '.properties.roleName // empty' 2>/dev/null); echo "  $lvl: role '${rn:-unreadable}'"; roles="$roles|$rn"; done
    if [ -z "$mine" ]; then  # an MSA sign-up may hold billing roles under a principal that is not its Entra object ID
      all=$(for rd in $(jq -r '.value[].properties.roleDefinitionId' <<<"$raj" | sort -u); do get "$rd?api-version=2020-05-01" | jq -r '.properties.roleName // "unreadable"' 2>/dev/null; done | sort | uniq -c | awk '{c=$1; $1=""; printf "%s%s x%s", (NR>1?",":""), $0, c}')
      echo "  $lvl: no role under the signed-in object ID; all assignments here ($(jq '.value | length' <<<"$raj")):${all:- none}"; fi
    # billingPermissions = the CALLER's own permissions at this scope (the direct test, whatever the principal form)
    pj=$(get "$p/billingPermissions?api-version=2020-05-01") || continue
    sa=$(jq -r '[.value[].actions[] | select(test("ubscription"; "i"))] | unique | join(" ")' <<<"$pj")
    echo "  $lvl: caller has $(jq '[.value[].actions[]] | unique | length' <<<"$pj") actions; subscription-related: ${sa:-none}"
    grep -qiE 'subscriptions?/(write|create)|createSubscription' <<<"$sa" && perms="$perms $lvl"
  done
fi
echo "  signed-in roles:${roles:-none}; subscription-create action held at:${perms:- none}"
if grep -qE "\|($CREATOR_ROLES)(\||$)" <<<"$roles|" || [ -n "$perms" ]; then res "G1 owner holds a creator role Microsoft Learn lists, or the create action" PASS
else res "G1 neither a listed creator role nor a subscription-create action found; S3-2 B (portal) or a billing change needs an owner decision" OPEN; fi

echo "== G2 where a new subscription lands"
hs=$(get "/providers/Microsoft.Management/managementGroups/$TID/settings/default?api-version=2021-04-01" 2>/dev/null)
if [ -z "$hs" ]; then dm=not-set; rq=not-set
else dm=$(jq -r '.properties.defaultManagementGroup // "not-set"' <<<"$hs"); rq=$(jq -r '.properties.requireAuthorizationForGroupCreation // "not-set"' <<<"$hs"); fi
case "$dm" in not-set) where="root (no default set)";; */"$TID"|"$TID") where="root (default = Tenant Root)";; *) where="NOT root: ${dm##*/}";; esac
echo "  defaultManagementGroup: $where; requireAuthorizationForGroupCreation: $rq"
[[ "$where" == root* ]] && res "G2 a new subscription lands in the Tenant Root group" PASS || res "G2 new subscriptions land in ${dm##*/}" OPEN
sp=$(get "/providers/Microsoft.Subscription/policies/default?api-version=2021-10-01" 2>/dev/null) \
  && echo "  tenant subscription policy: $(jq -c '{blockLeaving: .properties.blockSubscriptionsLeavingTenant, blockEntering: .properties.blockSubscriptionsIntoTenant}' <<<"$sp")" \
  || echo "  tenant subscription policy: not readable (informational)"

echo "== G3 provider baseline on subscription 1 (S3-3 list)"
pl=$(az provider list -o json | jq -r '.[] | "\(.namespace)|\(.registrationState)"')
for n in $PROVS; do printf '  %-32s %s\n' "$n" "$(grep -i "^$n|" <<<"$pl" | cut -d'|' -f2 | head -1)"; done
res "G3 baseline printed (S3-3 list is final after this review)" PASS

echo "== G4 display name, subscriptions, aliases"
sj=$(az account list --all -o json)
echo "  subscriptions visible: $(jq 'length' <<<"$sj"); states: $(jq -r '[.[] | .state] | group_by(.) | map("\(.[0])=\(length)") | join(" ")' <<<"$sj"); names: $(jq -r '[.[] | .name] | join(", ")' <<<"$sj")"
nn=$(jq --arg n "$NAME" '[.[] | select(.name == $n)] | length' <<<"$sj"); ne=$(jq '[.[] | select(.state == "Enabled")] | length' <<<"$sj")
al=$(get "/providers/Microsoft.Subscription/aliases?api-version=2021-10-01" 2>/dev/null | jq '.value | length' 2>/dev/null)
echo "  subscriptions named $NAME: $nn; enabled: $ne; existing aliases: ${al:-not readable}"
[ "$nn" = 0 ] && [ "$ne" = 1 ] && res "G4 name unused; exactly 1 enabled subscription" PASS || res "G4 name count=$nn enabled=$ne" OPEN

echo "----"
[ $o = 0 ] && { echo "STEP3A_DONE: G1-G4 PASS. Nothing changed."; exit 0; }
echo "STEP3A_OPEN: $o item(s) open. Nothing changed. Paste this."; exit 2
