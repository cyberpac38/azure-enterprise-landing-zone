#!/usr/bin/env bash
# Platform baseline controls P0-P22: the controls inherited from WP1-WP4 that must keep running in every later gate
# (WP5 DP2 A). Carried from scripts/wp4-validate.sh, which stays unchanged as the WP4 record; check numbers keep the
# WP4 numbers (V<n> -> P<n>) so the findings register can be traced. Dropped: WP4 V11 (historical WP4 run evidence)
# and the WP4 V13 resource-type baseline (each work package checks its own resource baseline; F-023). Added: P17 (F-005),
# P7b (F-020), P18 (F-022), P19 (F-013), P20 (F-024), P21 (F-025, ADR-0005),
# P22 (F-028). WP6 Step 1 added P16b (F-034, F-039: register-daily liveness) and P23 (F-040: wp5 W3 snapshot).
# WP6 Step 2 added P24 (F-029: a rehearsal record for every CI-applied stack). WP6 Step 3 added subscription 2 to the
# identifier set (P15a six secrets, P15c/P15d scan its ID), P25 (F-041: subscription 2 before placement) and P26 (F-042:
# billing standing). WP6 Step 4 added P25c (F-044: the pipeline grants on subscription 2, the temporary one dated) and
# moved P15b to the shared name parser scripts/lib/ci-names.sh with a count check and a positive control (F-045). WP6 Step 5
# tightened P25 to the mg-online state only (14 named policy assignments, roles, 0 resources); fallback 1 made P25c
# require the temporary RBAC Administrator without a condition (F-046). Step 5d: P25c Contributor only; P7c repeats the
# landing-zone deny probes on subscription 2 (scripts/lib/lz-probes.sh). Step 6: P25 checks subscription 2 against
# docs/validation/wp6/sub2-inventory.tsv; P25d/e/f, P19b, P27 (stack 40 part 1). Step 7a: P28 (the spoke and its VNet flow log); P25d compares
# the budget amount as a number through lz_num_eq (F-059); P25 leaves flow logs to P28. F-047: shared Azure lookups from
# scripts/lib/az-lookups.sh (retried reads; P1 and P2 report an unreadable value OPEN instead of FAIL).
# READ-ONLY: az (GET, the management-group getEntities read (POST), `account list --refresh` (local profile only), preflight `deployment sub validate`, Cost Management and Log Analytics queries), gh api (GET), git.
# Elevation must be OFF. Exit 0 PASS, 1 FAIL, 2 OPEN. Inputs: docs/validation/wp4/runs.env (FIX_AT, PURGE_DONE_AT).
# Carried lessons: no set -e, every check tests and prints every condition it used (WP3 D-7, D-10); az has stdin closed
# and a time limit; role assignments are read per scope, never with --assignee/--all (F-016); job logs are read with
# --allow-escape-sequences and stripped (F-014); a clean exposure scan counts only if the scanner first detects planted
# values (P15e, F-015); every run since the fix is scanned, all pages (F-021).
set -uo pipefail
f=0; o=0
pass(){ echo "PASS  $1"; }; fail(){ echo "FAIL  $1"; f=$((f+1)); }; open(){ echo "OPEN  $1"; o=$((o+1)); }
R=cyberpac38/azure-enterprise-landing-zone; RULESET=28234009; MGP=/providers/Microsoft.Management/managementGroups
STATE_RG=rg-tfstate-prod-eus2-001; SA=stlztfstateprodeus2001; RUNS=docs/validation/wp4/runs.env; REG=evidence/findings-register.tsv
S20=stacks/20-alz-core
# Built-in role definition IDs (public, identical in every tenant)
OWNER=8e3af657-a8ff-443c-a75c-2fe8c4bcb635; CONTRIB=b24988ac-6180-42a0-ab88-20f7382dd24c; UAA=18d7d88d-d35e-4fb5-a5c3-7773c20a72d9
READER=acdd72a7-3385-48ef-bd42-f606fba81ae7; MGC=5d58bcaf-24a5-4b20-bdb6-eed9f69fbe4c; RPC=36243c78-bf99-498c-9df9-86d9f8d28608
RBACADM=f58310d9-a9f6-439a-9e8d-f62e7b41a168
MGS="mg-alz mg-platform mg-landingzones mg-corp mg-online mg-sandbox mg-security mg-management mg-connectivity mg-identity mg-decommissioned"
SECRETS="AZURE_CLIENT_ID_APPLY AZURE_CLIENT_ID_PLAN AZURE_STATE_OWNER_OBJECT_ID AZURE_SUBSCRIPTION_ID AZURE_SUBSCRIPTION_ID_LZ1 AZURE_TENANT_ID"
LZ1_NAME=sub-lz-online-prod-001  # subscription 2 (WP6 S3-1 A); found by this public name, its ID is never committed
GUID='[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
EMAIL='[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
PHONE='\+[0-9][0-9 ().-]{8,18}[0-9]'
TODAY=$(date -u +%F)
az(){ timeout 120 az "$@" < /dev/null; }
# Shared Azure lookups (F-047): retried reads; "unreadable" is reported OPEN, never as a value. scripts/lookup-lint.sh
# fails a copy of these lookups anywhere else.
[ -f scripts/lib/az-lookups.sh ] || { echo "OPEN  scripts/lib/az-lookups.sh missing (run from the repository root)"; exit 2; }
# shellcheck source=lib/az-lookups.sh
. scripts/lib/az-lookups.sh
TMPE=$(mktemp); trap 'rm -f "$TMPE"' EXIT
ghj(){ local out i; for i in 1 2 3; do  # REST GET with retries; prints the gh error on failure (WP3 D-10)
    out=$(gh api "$1" 2>"$TMPE") && jq -e . <<<"$out" > /dev/null 2>&1 && { echo "$out"; return 0; }; sleep $((i*3)); done
  echo "GHERR $1: $(head -c 200 "$TMPE")" >&2; return 1; }
noesc(){ sed -E $'s/\x1b\\[[0-9;?]*[ -/]*[@-~]//g; s/\x1b//g'; }
joblog(){ local i out; for i in 1 2 3 4 5 6; do  # $1 job id -> stdout; non-zero if not readable
    out=$(gh api --allow-escape-sequences "repos/$R/actions/jobs/$1/logs" 2>"$TMPE") && [ -n "$out" ] && { noesc <<<"$out"; return 0; }; sleep 5; done; return 1; }
# exposure(): stdin text; $1 file with exact identifier values (lowercase, one per line). Prints "ids=N emails=N phones=N".
exposure(){ local t; t=$(cat)
  local i e p; i=$(tr 'A-F' 'a-f' <<<"$t" | grep -cFf "$1" || true)
  e=$(grep -oE "$EMAIL" <<<"$t" | wc -l)
  p=$(grep -oE "$PHONE" <<<"$t" | awk '{d=$0; gsub(/[^0-9]/,"",d); if (length(d)>=10) n++} END{print n+0}')
  echo "ids=$i emails=$e phones=$p"; }

[ -f "$S20/main.tf" ] || { echo "Run from the repository root"; exit 2; }
[ -f "$RUNS" ] || { echo "OPEN  $RUNS missing"; exit 2; }
# shellcheck disable=SC1090
. "$RUNS"
for v in FIX_AT PURGE_DONE_AT; do
  [ -n "${!v:-}" ] || { echo "OPEN  $RUNS has no $v"; exit 2; }; done
echo "Platform validator  $(date -u +%FT%TZ)  $(git rev-parse --short HEAD) $(git branch --show-current)"
SUB=$(az account show --query id -o tsv); TID=$(az account show --query tenantId -o tsv); ME=$(az ad signed-in-user show --query id -o tsv)
[ -n "$SUB" ] && [ -n "$TID" ] && [ -n "$ME" ] || { echo "OPEN  not signed in to Azure (or Graph unreachable)"; exit 2; }
case $(lz_elevation_state) in
  off) ;;
  on) echo "OPEN  elevation is on (roleAssignments/write at mg-alz): turn it off, az account clear && az login"; exit 2;;
  *) echo "OPEN  cannot read the signed-in user's permissions at mg-alz (elevation state unknown)"; exit 2;; esac
idj(){ az identity show -g $STATE_RG -n "$1" -o json 2>/dev/null; }
PLAN_J=$(idj id-github-plan-prod-eus2-001); APPLY_J=$(idj id-github-apply-prod-eus2-001)
PLAN_P=$(jq -r '.principalId // empty' <<<"$PLAN_J"); APPLY_P=$(jq -r '.principalId // empty' <<<"$APPLY_J")
[ -n "$PLAN_P" ] && [ -n "$APPLY_P" ] || { echo "OPEN  cannot read the plan/apply identities"; exit 2; }
# Subscription 2 (ADR-0004 Amendment 1): exactly one subscription with LZ1_NAME. --refresh: az resolves subscription URLs
# through the local profile, which does not know a subscription created after the last login (WP6 Step 3b).
SUB2=$(lz_sub_by_name "$LZ1_NAME")
[ -n "$SUB2" ] || { echo "OPEN  subscription 2 ($LZ1_NAME) not found exactly once"; exit 2; }
# Identifier values for the exposure scans (V15): tenant, both subscriptions, owner object, both identities' client and object IDs.
IDF=$(mktemp); trap 'rm -f "$TMPE" "$IDF"' EXIT
printf '%s\n' "$TID" "$SUB" "$SUB2" "$ME" "$PLAN_P" "$APPLY_P" "$(jq -r .clientId <<<"$PLAN_J")" "$(jq -r .clientId <<<"$APPLY_J")" | tr 'A-F' 'a-f' | grep -E "^$GUID$" | sort -u > "$IDF"
[ "$(wc -l < "$IDF")" = 8 ] || { echo "OPEN  identifier list has $(wc -l < "$IDF") distinct values (want 8)"; exit 2; }
# Role assignments at each mg- scope (exact scope) and at the subscription, read once: "scope \t principal \t roleId \t condition"
RA=$( { for m in $MGS; do az role assignment list --scope "$MGP/$m" -o json 2>/dev/null | jq -r --arg s "$MGP/$m" --arg m "$m" \
          '.[] | select((.scope|ascii_downcase)==($s|ascii_downcase)) | [$m, .principalId, (.roleDefinitionId|split("/")|last), (.condition // "")] | @tsv'; done
        az role assignment list --scope "/subscriptions/$SUB" -o json 2>/dev/null | jq -r --arg s "/subscriptions/$SUB" \
          '.[] | select((.scope|ascii_downcase)==($s|ascii_downcase)) | ["sub", .principalId, (.roleDefinitionId|split("/")|last), (.condition // "")] | @tsv'; } )
nmg=$(cut -f1 <<<"$RA" | grep -c '^mg-' || true)
[ "$nmg" -ge 5 ] || { echo "OPEN  could read only $nmg role assignments at mg- scopes (expect >= 5): missing Reader at mg-alz?"; exit 2; }
roles(){ awk -F'\t' -v p="$1" '$2==p {print $1" "$3}' <<<"$RA" | sort | paste -sd' '; }

# P0 built-in role ID constants above = Azure's built-in definitions by name (Step 7 defect: a mistyped
# Resource Policy Contributor ID made V8 fail; constants are now proven live before any check relies on them)
bad0=""; for kv in "Owner:$OWNER" "Contributor:$CONTRIB" "User Access Administrator:$UAA" "Reader:$READER" \
  "Management Group Contributor:$MGC" "Resource Policy Contributor:$RPC" "Role Based Access Control Administrator:$RBACADM"; do
  live=$(az role definition list --name "${kv%%:*}" --query "[?roleType=='BuiltInRole'].name | [0]" -o tsv 2>/dev/null)
  [ "$live" = "${kv##*:}" ] || bad0="$bad0 ${kv%%:*}(const=${kv##*:} live=${live:-none})"; done
[ -z "$bad0" ] && pass "P0 7 built-in role ID constants = live built-in definitions" || fail "P0 built-in role ID constants:$bad0"

# P1 management group hierarchy (exact IDs and parents; mg-alz directly under Tenant Root; nothing extra)
bad=""
unr=""  # groups whose parent could not be read after retries (F-047: OPEN, not a wrong parent)
for pr in mg-alz:$TID mg-platform:mg-alz mg-landingzones:mg-alz mg-sandbox:mg-alz mg-decommissioned:mg-alz mg-security:mg-platform \
          mg-management:mg-platform mg-connectivity:mg-platform mg-identity:mg-platform mg-corp:mg-landingzones mg-online:mg-landingzones; do
  m=${pr%%:*}; want=${pr#*:}; got=$(lz_mg_parent "$m")
  if [ "$got" = unreadable ]; then unr="$unr $m"
  elif [ "$got" != "$want" ]; then bad="$bad $m(parent=$([ "$got" = "$TID" ] && echo TenantRoot || echo "$got"))"; fi; done
all=$(lz_mg_names "$TID") || all=unreadable
want=$(tr ' ' '\n' <<<"$MGS" | sort | paste -sd' ')
if [ -n "$bad" ] || { [ "$all" != unreadable ] && [ "$all" != "$want" ]; }; then fail "P1 hierarchy: wrong parents [${bad# }]; groups [$all] want [$want]"
elif [ -n "$unr" ] || [ "$all" = unreadable ]; then open "P1 hierarchy not readable after $LZ_RETRIES attempts: parents of [${unr# }]; group list=[$all]"
else pass "P1 11 management groups, exact parents, mg-alz under Tenant Root, nothing extra"; fi

# P2 platform subscription placement
case $(lz_sub_parent "$SUB" "$TID" mg-management) in
  mg-management) pass "P2 platform subscription is in mg-management";;
  unreadable) open "P2 platform subscription's management group not readable";;
  *) fail "P2 platform subscription is not in mg-management";; esac

# P3 policy assignments per MG = lib/alz/expected-assignments.tsv; enforcement Default; README lists every TSV row
PA=$(for m in $MGS; do az policy assignment list --scope "$MGP/$m" -o json 2>/dev/null | jq -c --arg s "$MGP/$m" --arg m "$m" \
      '.[] | select((.scope|ascii_downcase)==($s|ascii_downcase)) | {m:$m, n:.name, pid:(.identity.principalId // null), em:(.enforcementMode // "Default"), p:(.parameters // {})}'; done)
got=$(jq -r '"\(.m)\t\(.n)"' <<<"$PA" | sort); exp=$(tail -n +2 lib/alz/expected-assignments.tsv | sort)
em=$(jq -r .em <<<"$PA" | sort -u | paste -sd,)
miss=$(cut -f2 <<<"$exp" | sort -u | while read -r n; do grep -qF "$n" lib/alz/README.md || echo "$n"; done | paste -sd,)
[ "$got" = "$exp" ] && [ "$em" = Default ] && [ -z "$miss" ] \
  && pass "P3 $(wc -l <<<"$got") assignments = expected-assignments.tsv, all enforcement Default, all in lib/alz/README.md" \
  || fail "P3 assignments: diff=[$(diff <(echo "$exp") <(echo "$got") | grep '^[<>]' | paste -sd'|')] enforcement=[$em] missing-from-README=[$miss]"

# P4 policy identities: roles = allow-list, never Owner/Contributor/UAA; the 5 ALZ custom roles assigned to nobody
pids=$(jq -r 'select(.pid) | .pid' <<<"$PA" | sort -u)
ids=$(jq -r 'select(.pid) | .n' <<<"$PA" | sort | paste -sd' ')
pr=$(for p in $pids; do awk -F'\t' -v p="$p" '$2==p {print $1"\t"$3}' <<<"$RA"; done | sort)
al=$(tail -n +2 lib/alz/policy-identity-allow-list.tsv | awk -F'\t' '{print $4"\t"$1}' | sort)
priv=$(for p in $pids; do awk -F'\t' -v p="$p" -v a="$OWNER" -v b="$CONTRIB" -v c="$UAA" '$2==p && ($3==a||$3==b||$3==c)' <<<"$RA"; done | wc -l)
[ "$ids" = "Enforce-ALZ-Decomm Enforce-TLS-SSL-Q225" ] && [ "$pr" = "$al" ] && [ "$priv" = 0 ] \
  && pass "P4 identities only on Decomm and TLS; their $(wc -l <<<"$pr") roles = allow-list; no Owner/Contributor/UAA" \
  || fail "P4 identities=[$ids] roles-vs-allow-list diff=[$(diff <(echo "$al") <(echo "$pr") | grep '^[<>]' | paste -sd'|')] privileged=$priv"
cr=$(az role definition list --custom-role-only true --scope "$MGP/mg-alz" -o json 2>/dev/null | jq -r '.[].name' | sort -u)
ncr=$(grep -c . <<<"$cr" || true); used=$(for r in $cr; do awk -F'\t' -v r="$r" '$3==r' <<<"$RA"; done | wc -l)
[ "$ncr" = 5 ] && [ "$used" = 0 ] && pass "P4b 5 ALZ custom role definitions, assigned to nobody at any mg- scope or the subscription" \
  || fail "P4b custom role definitions=$ncr (expect 5), assignments using them=$used (expect 0)"

# P5 E4 resolution: the assignments whose members needed Owner/Contributor are absent, or deployed only as the R4 copy
ex=$(jq -r '.n' <<<"$PA" | grep -E '^(Deploy-MDFC-Config|Deploy-AzActivity-Log|Deploy-MCSB2-Monitoring)' | paste -sd,)
grep -q '^| E4 ' docs/validation/phase-4/README.md && [ -z "$ex" ] \
  && pass "P5 E4 rows resolved: Deploy-MDFC-Config, Deploy-AzActivity-Log, Deploy-MCSB2-Monitoring not assigned; TLS only as the R4 copy (V6)" \
  || fail "P5 E4: phase-4 README row present=$(grep -c '^| E4 ' docs/validation/phase-4/README.md); excluded assignments present=[$ex]"

# P6 TLS: SSL effects Deny; our set copy has no MySQL/PostgreSQL deploy members or their parameters
tp=$(jq -r 'select(.n=="Enforce-TLS-SSL-Q225") | "\(.p.MySQLEnableSSLEffect.value // "-") \(.p.PostgreSQLEnableSSLEffect.value // "-")"' <<<"$PA")
ts=$(az rest --method get --url "$MGP/mg-alz/providers/Microsoft.Authorization/policySetDefinitions/Enforce-EncryptTransit_20241211?api-version=2025-03-01" -o json 2>/dev/null)
dp=$(jq -r '[(.properties.parameters // {} | keys[]), (.properties.policyDefinitions[]?.policyDefinitionReferenceId // "")] | map(select(test("(MySQL|PostgreSQL)EnableSSLDeploy|Deploy.*(MySQL|PostgreSQL).*SSL";"i"))) | join(",")' <<<"$ts" 2>/dev/null)
[ "$tp" = "Deny Deny" ] && [ -n "$ts" ] && [ -z "$dp" ] \
  && pass "P6 TLS: MySQL and PostgreSQL SSL effects Deny; set copy has no deploy members or parameters" \
  || fail "P6 TLS: effects=[$tp] set-readable=$([ -n "$ts" ] && echo yes || echo no) deploy-items=[$dp]"

# P7 DP5 preflight probes (validate only; nothing is created) with a positive control
T=$(mktemp -d)
mk(){ printf '{"$schema":"https://schema.management.azure.com/schemas/2018-05-01/subscriptionDeploymentTemplate.json#","contentVersion":"1.0.0.0","resources":[{"type":"Microsoft.Resources/resourceGroups","apiVersion":"2022-09-01","name":"rg-platform-probe-%s","location":"%s","tags":%s}]}' "$1" "$2" "$3" > "$T/$1.json"; }
TAGS='{"owner":"probe","environment":"prod","workload":"platform","cost-center":"lab","managed-by":"terraform","repository":"cyberpac38/azure-enterprise-landing-zone"}'
mk loc westeurope "$TAGS"; mk tags eastus2 '{}'; mk ctl eastus2 "$TAGS"
pv(){ az deployment sub validate -n "platform-p7-$1" -l eastus2 -f "$T/$1.json" -o json 2>&1; }
o1=$(pv loc); r1=$?; o2=$(pv tags); r2=$?; pv ctl > /dev/null; r3=$?; rm -rf "$T"
c1=$([ $r1 != 0 ] && grep -q RequestDisallowedByPolicy <<<"$o1" && grep -q Enforce-Allowed-Locs <<<"$o1" && echo refused || echo "rc=$r1")
c2=$([ $r2 != 0 ] && grep -q RequestDisallowedByPolicy <<<"$o2" && grep -q Enforce-Required-Tags <<<"$o2" && echo refused || echo "rc=$r2")
c3=$([ $r3 = 0 ] && echo accepted || echo "rc=$r3")
np=$(az group list --query "[?starts_with(name,'rg-platform-probe')] | length(@)" -o tsv)
[ "$c1 $c2 $c3 $np" = "refused refused accepted 0" ] \
  && pass "P7 DP5: westeurope RG refused (Enforce-Allowed-Locs), untagged RG refused (Enforce-Required-Tags), tagged eastus2 control accepted, nothing created" \
  || fail "P7 DP5: location=$c1 tags=$c2 control=$c3 probe-RGs=$np"

# P7b F-020 (WP5 DP1 A): a VNet whose subnet has no NSG is refused on subscription 1; the same VNet with an NSG is
# accepted (positive control). Resource-group preflight in rg-mgmt-prod-eus2-001; nothing is created.
T=$(mktemp -d); NTAGS='{"owner":"probe","environment":"prod","workload":"connectivity","cost-center":"lab","managed-by":"terraform","repository":"cyberpac38/azure-enterprise-landing-zone"}'
hd='{"$schema":"https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#","contentVersion":"1.0.0.0","parameters":{"tags":{"type":"object"}},"resources":['
vn(){ printf '{"type":"Microsoft.Network/virtualNetworks","apiVersion":"2024-05-01","name":"vnet-platform-probe","location":"eastus2","tags":"[parameters('"'"'tags'"'"')]",%s"properties":{"addressSpace":{"addressPrefixes":["10.250.0.0/24"]},"subnets":%s}}' "$1" "$2"; }
nsg='{"type":"Microsoft.Network/networkSecurityGroups","apiVersion":"2024-05-01","name":"nsg-platform-probe","location":"eastus2","tags":"[parameters('"'"'tags'"'"')]","properties":{}}'
printf '%s%s]}' "$hd" "$(vn '' '[{"name":"snet-probe","properties":{"addressPrefix":"10.250.0.0/26"}}]')" > "$T/nonsg.json"
printf '%s%s,%s]}' "$hd" "$nsg" "$(vn '"dependsOn":["[resourceId('"'"'Microsoft.Network/networkSecurityGroups'"'"','"'"'nsg-platform-probe'"'"')]"],' '[{"name":"snet-probe","properties":{"addressPrefix":"10.250.0.0/26","networkSecurityGroup":{"id":"[resourceId('"'"'Microsoft.Network/networkSecurityGroups'"'"','"'"'nsg-platform-probe'"'"')]"}}}]')" > "$T/nsg.json"
gv(){ az deployment group validate -g rg-mgmt-prod-eus2-001 -n "platform-p7b-$1" -f "$T/$1.json" -p "tags=$NTAGS" -o json 2>&1; }
jq -e . "$T/nonsg.json" "$T/nsg.json" > /dev/null 2>&1; tj=$?
o1=$(gv nonsg); r1=$?; o2=$(gv nsg); r2=$?; rm -rf "$T"
c1=$([ $r1 != 0 ] && grep -q RequestDisallowedByPolicy <<<"$o1" && grep -q Deny-Subnet-Without-Nsg <<<"$o1" && echo refused || echo "rc=$r1")
c2=$([ $r2 = 0 ] && echo accepted || echo "rc=$r2")
npv=$(az resource list -o json 2>/dev/null | jq '[.[] | select(.name | test("platform-probe"))] | length')
[ "$tj $c1 $c2 $npv" = "0 refused accepted 0" ] \
  && pass "P7b F-020: VNet with a subnet without NSG refused (Deny-Subnet-Without-Nsg); with an NSG accepted; nothing created" \
  || fail "P7b F-020: templates-json=$tj no-NSG=$c1 with-NSG=$c2 probe resources=$npv"

# P8 apply identity: mg-alz MG Contributor + Resource Policy Contributor + conditioned RBAC Admin; subscription Contributor only
ar=$(roles "$APPLY_P"); want=$(printf '%s\n' "mg-alz $MGC" "mg-alz $RPC" "mg-alz $RBACADM" "sub $CONTRIB" | sort | paste -sd' ')
cond=$(awk -F'\t' -v p="$APPLY_P" -v r="$RBACADM" '$2==p && $3==r {print $4}' <<<"$RA")
cids=$(grep -oE "$GUID" <<<"$cond" | tr 'A-F' 'a-f' | sort -u | paste -sd' '); alids=$(tail -n +2 lib/alz/policy-identity-allow-list.tsv | cut -f1 | sort -u | paste -sd' ')
cpt=$(grep -c "PrincipalType\] ForAnyOfAnyValues:StringEqualsIgnoreCase {'ServicePrincipal'}" <<<"$cond" || true)
[ "$ar" = "$want" ] && [ "$cids" = "$alids" ] && [ "$cpt" = 1 ] \
  && pass "P8 apply identity: exactly MG Contributor, Resource Policy Contributor, RBAC Admin (condition = the 5 allow-list IDs, ServicePrincipal only) at mg-alz; Contributor at the subscription" \
  || fail "P8 apply identity roles=[$ar] want=[$want]; condition IDs=[$cids] want=[$alids]; principalType clause=$cpt"

# P9 plan identity: Reader at mg-alz and the subscription; Storage Blob Data Reader on state only
pl=$(roles "$PLAN_P"); want=$(printf '%s\n' "mg-alz $READER" "sub $READER" | sort | paste -sd' ')
SA_ID=$(az storage account show -g $STATE_RG -n $SA --query id -o tsv 2>/dev/null)
sr=$(az role assignment list --scope "$SA_ID" -o json 2>/dev/null | jq -r --arg p "$PLAN_P" --arg s "$SA_ID" '[.[] | select(.principalId==$p and (.scope|ascii_downcase)==($s|ascii_downcase)) | .roleDefinitionName] | sort | join(",")')
[ "$pl" = "$want" ] && [ "$sr" = "Storage Blob Data Reader" ] \
  && pass "P9 plan identity: Reader at mg-alz and the subscription, Storage Blob Data Reader on the state account" \
  || fail "P9 plan identity roles=[$pl] want=[$want]; state account=[$sr]"

# P10 nothing at / or Tenant Root (all principals, read as assignments inherited by the subscription); owner least privilege
inh=$(az role assignment list --scope "/subscriptions/$SUB" --include-inherited -o json 2>/dev/null)
rc=$?; top=$(jq -r --arg t "$MGP/$TID" '[.[] | select(.scope=="/" or ((.scope|ascii_downcase)==($t|ascii_downcase)))] | length' <<<"$inh" 2>/dev/null)
nin=$(jq 'length' <<<"$inh" 2>/dev/null)
[ $rc = 0 ] && [ "${nin:-0}" -gt 0 ] && [ "$top" = 0 ] \
  && pass "P10 no role assignment at / or on the Tenant Root group (any principal; $nin assignments read)" \
  || fail "P10 at / or Tenant Root: $top (read rc=$rc, assignments read=${nin:-0})"
mo=$(awk -F'\t' -v p="$ME" -v o="$OWNER" '$2==p && $3==o && $1=="sub"' <<<"$RA" | wc -l)
mm=$(awk -F'\t' -v p="$ME" '$2==p && $1 ~ /^mg-/ {print $1" "$3}' <<<"$RA" | paste -sd' ')
[ "$mm" = "mg-alz $READER" ] && [ "$mo" = 1 ] \
  && pass "P10b owner: Reader only at mg-alz (no Owner on any mg- group); exactly 1 Owner on the subscription" \
  || fail "P10b owner at mg- scopes=[$mm] want [mg-alz Reader]; Owner rows on subscription=$mo (want 1)"

# P12 WP1-WP3 controls intact
n=$(az resource list -g $STATE_RG --query "length(@)" -o tsv); lk=$(az lock list -g $STATE_RG --query "[?level=='CanNotDelete'] | length(@)" -o tsv)
[ "$n" = 3 ] && [ "$lk" = 1 ] && pass "P12 $STATE_RG: 3 resources, CanNotDelete lock" || fail "P12 $STATE_RG: $n resources, $lk locks"
rs=$(ghj "repos/$R/rulesets/$RULESET")
[ "$(jq -r '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[].context] | index("ci-result") != null' <<<"$rs")" = true ] \
  && [ "$(jq '.bypass_actors | length' <<<"$rs")" = 0 ] && [ "$(jq -r .enforcement <<<"$rs")" = active ] \
  && pass "P12 protect-main: ci-result required, active, no bypass actors" || fail "P12 ruleset changed"
env=$(ghj "repos/$R/environments/production"); pol=$(ghj "repos/$R/environments/production/deployment-branch-policies" | jq -r '[.branch_policies[].name] | join(",")')
[ "$(jq '[.protection_rules[]? | select(.type=="required_reviewers")] | length' <<<"$env")" -ge 1 ] && [ "$pol" = main ] \
  && pass "P12 production: required reviewer, main only" || fail "P12 production environment (branch policies: $pol)"
b=$(az consumption budget list -o json 2>/dev/null | jq -r '[.[] | select(.name=="LandingZone-Lab") | ((.amount|tonumber)==25 and (.notifications|length)==4)] | if length==1 then .[0] else "missing" end')
[ "$b" = true ] && pass "P12 budget LandingZone-Lab US\$25 with 4 notifications" || fail "P12 budget: '$b'"
t=$(az resource list -g rg-mgmt-prod-eus2-001 --query "[].type" -o tsv | sort | paste -sd,)
[ "$t" = Microsoft.OperationalInsights/workspaces ] && pass "P12 rg-mgmt-prod-eus2-001 holds only the workspace" || fail "P12 rg-mgmt-prod-eus2-001: $t"
WF=.github/workflows/terraform-ci.yml  # was defined in the dropped WP4 V11 block (WP5 Step 1 defect)
sh=$(grep -cE '^\s+shell: bash$' $WF)
[ "$sh" = 3 ] && pass "P12d terraform-ci: static, plan and apply run under explicit bash (pipefail; WP4 fail-open fix)" || fail "P12d explicit 'shell: bash' count=$sh (want 3)"

# P13 cost (F-012): Defender plans = baseline (2 built-in Standard, rest Free); Defender cost 0 this month
ns=$(az rest --method get --url "/subscriptions/$SUB/providers/Microsoft.Security/pricings?api-version=2024-01-01" -o json 2>/dev/null | jq -r '[.value[] | select(.properties.pricingTier != "Free") | .name] | sort | join(",")')
[ "$ns" = "Discovery,FoundationalCspm" ] && pass "P13 Defender plans: only the built-in Discovery and FoundationalCspm are Standard" || fail "P13 Defender plans not Free: [$ns]"
# P13b F-012 boundary on subscription 2 (F-038, WP6 Step 8): the same Defender plan baseline as P13. The Defender cost
# line stays subscription 1 only (one Cost Management read, F-053); with only these 2 built-in plans above Free,
# subscription 2 has no billable Defender plan, and P27 still bounds the billing-account total.
ns2=$( { [ -n "$SUB2" ] && az rest --method get --url "/subscriptions/$SUB2/providers/Microsoft.Security/pricings?api-version=2024-01-01" -o json 2>/dev/null; } | jq -er '[.value[] | select(.properties.pricingTier != "Free") | .name] | sort | join(",")' 2>/dev/null) || ns2=UNREADABLE
if [ "$ns2" = UNREADABLE ]; then open "P13b subscription 2 Defender plans not readable"
elif [ "$ns2" = "Discovery,FoundationalCspm" ]; then pass "P13b F-038 subscription 2 Defender plans: only the built-in Discovery and FoundationalCspm are Standard"
else fail "P13b F-038 subscription 2 Defender plans not Free: [$ns2]"; fi
q='{"type":"ActualCost","timeframe":"MonthToDate","dataset":{"granularity":"None","aggregation":{"c":{"name":"Cost","function":"Sum"}},"grouping":[{"type":"Dimension","name":"ServiceName"}]}}'
cq=""; for i in 1 2 3; do cq=$(az rest --method post --url "/subscriptions/$SUB/providers/Microsoft.CostManagement/query?api-version=2023-03-01" --body "$q" -o json 2>/dev/null) && break; sleep $((i*10)); done
if [ -z "$cq" ]; then open "P13 Cost Management query failed (throttled or unavailable); Defender cost not verified"
else dc=$(jq -r '[.properties.rows[] | select((.[1]|tostring)|test("Defender|Security Center";"i")) | .[0]] | add // 0' <<<"$cq")
  awk -v c="$dc" 'BEGIN{exit !(c+0==0)}' && pass "P13 Defender cost month-to-date: 0" || fail "P13 Defender cost month-to-date: $dc"; fi

# P14 static pins, providers, evidence GUID hygiene
p1=$(grep -c 'avm-ptn-alz.git?ref=7a958bfded6e3cce6c0b09ede8b9a2575d629353"' $S20/main.tf); p2=$(grep -c 'version = "= 0.22.1"' $S20/versions.tf)
p3=$(grep -cE 'ref *= *"2026\.04\.2"' $S20/versions.tf); p4=$(grep -c 'hashicorp/azurerm' $S20/versions.tf)
[ "$p1 $p2 $p3 $p4" = "1 1 1 0" ] && pass "P14 pins: avm-ptn-alz commit of v0.23.0, Azure/alz = 0.22.1, library platform/alz@2026.04.2; no azurerm in 20-alz-core" \
  || fail "P14 pins: module=$p1 alz=$p2 library=$p3 azurerm=$p4 (want 1 1 1 0)"
mapfile -t alw < <(tail -n +2 lib/alz/policy-identity-allow-list.tsv | cut -f1)   # one GUID per element (Stage B: SC2046)
okg=$(printf '%s\n' $OWNER $CONTRIB $UAA $READER $MGC $RPC $RBACADM "${alw[@]}" | tr 'A-F' 'a-f')
g=$(grep -rhoE "$GUID" docs/validation/wp4/ docs/validation/wp5/ docs/validation/wp6/ evidence/ 2>/dev/null | tr 'A-F' 'a-f' | sort -u | grep -vxFf <(echo "$okg") | wc -l)
[ "$g" = 0 ] && pass "P14 no GUIDs other than built-in role IDs in docs/validation/wp4/, wp5/, wp6/ and evidence/" || fail "P14 $g non-built-in GUIDs in docs/validation/wp4/, wp5/, wp6/ or evidence/"

# P15 exposure controls (ADR-0004, WP4-LL-001)
sl=$(ghj "repos/$R/actions/secrets" | jq -r '[.secrets[].name] | sort | join(" ")'); es=$(ghj "repos/$R/environments/production/secrets" | jq -r '.total_count')
vl=$(ghj "repos/$R/actions/variables" | jq -r '[.variables[].name] | sort | join(" ")'); tv=$(ghj "repos/$R/actions/variables/TAG_OWNER" | jq -r '.value')
tvx=$(printf '%s' "$tv" | grep -cE "$EMAIL|$PHONE" || true)
[ "$sl" = "$SECRETS" ] && [ "$es" = 0 ] && [ "$vl" = TAG_OWNER ] && [ "$tvx" = 0 ] \
  && pass "P15a secrets = exactly the 6 identifiers (no credentials, none in production); variables = TAG_OWNER, not an email or phone" \
  || fail "P15a secrets=[$sl] env-secrets=$es variables=[$vl] TAG_OWNER email/phone=$tvx"
# P15b uses the one shared parser (F-045, WP6-LL-001): GitHub's name grammar, a count check (every secrets./vars.
# reference must be an exact allowed name) and a positive control that every allowed name round-trips through the parser.
. scripts/lib/ci-names.sh
WFS=(.github/workflows/*.yml)
wv=$(ci_refs vars "${WFS[@]}" | sort -u | paste -sd' '); ws=$(ci_refs secrets "${WFS[@]}" | sort -u | grep -vxF -f <(tr ' ' '\n' <<<"$SECRETS") | paste -sd' ')
st=$(ci_ref_total secrets "${WFS[@]}"); sx=$(ci_ref_exact secrets "$SECRETS" "${WFS[@]}"); vt=$(ci_ref_total vars "${WFS[@]}"); vx=$(ci_ref_exact vars TAG_OWNER "${WFS[@]}")
cs=$(grep -rlE 'client_secret|ARM_CLIENT_SECRET|ARM_CLIENT_CERTIFICATE|AccountKey=' .github/ 2>/dev/null | paste -sd' ')
if ! ci_roundtrip secrets "$SECRETS" || ! ci_roundtrip vars TAG_OWNER; then open "P15b positive control: the name parser does not return every allowed name exactly; P15b not evaluated"
elif [ "$wv" = TAG_OWNER ] && [ -z "$ws" ] && [ -z "$cs" ] && [ "$st" = "$sx" ] && [ "$vt" = "$vx" ] && [ "$st" -gt 0 ]; then
  pass "P15b workflows: identifiers only from the 6 secrets, only TAG_OWNER from variables, no credential inputs; references secrets $st = $sx exact, vars $vt = $vx exact; positive control: all 6 allowed secrets round-trip"
else fail "P15b workflows: variables used=[$wv] other secrets=[$ws] credential patterns in=[$cs]; references secrets $st vs $sx exact, vars $vt vs $vx exact"; fi
fs=$(git ls-files -z | xargs -0 cat 2>/dev/null | exposure "$IDF")
[ "$fs" = "ids=0 emails=0 phones=0" ] && pass "P15c tracked files ($(git ls-files | wc -l)): no identifier value, email or phone" || fail "P15c tracked files: $fs"
# P15e positive control first: the scanner must find planted values, including through ANSI escapes
PC=$(mktemp); printf '%s\n' "00000000-1111-2222-3333-44444444abcd" > "$PC"
smp=$(printf '\033[36mid 00000000-1111-2222-3333-44444444ABCD\033[0m mail %s%s%s phone %s%s\n' "probe.user" "@" "example.net" "+1-555-" "555-0100" | noesc)
pc=$(exposure "$PC" <<<"$smp"); rm -f "$PC"
[ "$pc" = "ids=1 emails=1 phones=1" ] && pass "P15e scanner positive control: planted identifier, email and phone all detected" || fail "P15e scanner positive control: $pc (want ids=1 emails=1 phones=1); V15c/V15d results are not trustworthy"
fe=$(date -u -d "$FIX_AT" +%s 2>/dev/null || echo 0); nr=0; nj=0; hits=""; unread=0; tot=-1; pg=1; RUNIDS=""
while :; do  # F-021: every completed run of every workflow created since the fix, all pages
  pj=$(ghj "repos/$R/actions/runs?per_page=100&page=$pg&status=completed&created=%3E%3D$FIX_AT") || { tot=-2; break; }
  [ "$tot" = -1 ] && tot=$(jq -r '.total_count' <<<"$pj")
  ids=$(jq -r --argjson e "$fe" '.workflow_runs[] | select((.created_at|fromdateiso8601) >= $e) | .id' <<<"$pj")
  [ -z "$ids" ] && break; RUNIDS="$RUNIDS $ids"; pg=$((pg+1)); done
for r in $RUNIDS; do
  nr=$((nr+1))
  for j in $(ghj "repos/$R/actions/runs/$r/jobs?per_page=100" | jq -r '.jobs[] | select(.conclusion != "skipped") | .id'); do
    nj=$((nj+1)); l=$(joblog "$j") || { unread=$((unread+1)); continue; }
    x=$(exposure "$IDF" <<<"$l"); [ "$x" = "ids=0 emails=0 phones=0" ] || hits="$hits run $r job $j: $x;"; done; done
if [ -n "$hits" ]; then fail "P15d job logs since the fix ($FIX_AT):$hits"
elif [ "$tot" -lt 0 ] || [ "$nr" != "$tot" ]; then open "P15d runs scanned $nr != total_count $tot since $FIX_AT (listing incomplete)"
elif [ "$unread" != 0 ] || [ "$nj" = 0 ]; then open "P15d $unread of $nj job logs unreadable (runs since fix: $nr)"
else pass "P15d $nj job logs in $nr runs (all workflows, = total_count) since the fix ($FIX_AT): no identifier, email or phone"; fi
pre=$(for wf in terraform-ci.yml oidc-smoke.yml; do gh api --paginate "repos/$R/actions/workflows/$wf/runs?per_page=100" --jq ".workflow_runs[] | select((.created_at|fromdateiso8601) < $fe) | .id" 2>/dev/null; done | sort -n)
smpl=$( (head -3 <<<"$pre"; tail -3 <<<"$pre") | grep . | sort -u ); kept=0; dirty=""
for r in $smpl; do gh api "repos/$R/actions/runs/$r/logs" > /dev/null 2>&1 || continue; kept=$((kept+1))  # logs kept: must scan clean
  for j in $(ghj "repos/$R/actions/runs/$r/jobs?per_page=100" | jq -r '.jobs[] | select(.conclusion != "skipped") | .id'); do
    l=$(joblog "$j") || { dirty="$dirty $r/$j:unreadable"; continue; }
    x=$(exposure "$IDF" <<<"$l"); [ "$x" = "ids=0 emails=0 phones=0" ] || dirty="$dirty $r/$j:$x"; done; done
if [ "$PURGE_DONE_AT" = pending ]; then open "P15f pre-fix logs not purged yet ($(grep -c . <<<"$pre") runs before $FIX_AT; WP4-LL-001 C6)"
elif [ -z "$dirty" ]; then pass "P15f pre-fix logs purged $PURGE_DONE_AT (sample of $(wc -w <<<"$smpl") oldest/newest pre-fix runs: $kept kept logs, all clean)"
else fail "P15f pre-fix runs whose remaining logs expose data:$dirty"; fi

# P16 findings register (Findings Must Become Controls): the same script CI runs on every PR/push and daily
if [ -f scripts/register-check.sh ]; then rcl=$(bash scripts/register-check.sh 2>&1); rcr=$?
  [ $rcr = 0 ] && pass "P16 ${rcl#PASS  }" || fail "P16 ${rcl#FAIL  }"
else fail "P16 scripts/register-check.sh missing"; fi
# P16b F-034, F-039 (WP6 N6, N11): the daily register check is alive, not only written down. register-daily must be
# active (GitHub disables schedules after 60 days without repository activity) and have a successful SCHEDULED run in
# the last 72 h (one interval + the ~17 h delay observed in WP6 Step 0 + one dropped run). A manual dispatch does not count.
wdj=$(ghj "repos/$R/actions/workflows/register-daily.yml" 2>/dev/null); wst=$(jq -r '.state // empty' <<<"$wdj" 2>/dev/null)
lsj=$(ghj "repos/$R/actions/workflows/register-daily.yml/runs?event=schedule&status=success&per_page=1" 2>/dev/null)
lsr=$(jq -r '.workflow_runs[0].created_at // empty' <<<"$lsj" 2>/dev/null)
if [ -z "$wst" ] || [ -z "$lsj" ]; then open "P16b register-daily state or scheduled runs not readable"
elif [ "$wst" != active ]; then fail "P16b register-daily state=$wst (want active): the daily register check is not running"
elif [ -z "$lsr" ]; then fail "P16b register-daily has no successful scheduled run"
else lsa=$(( ($(date -u +%s) - $(date -u -d "$lsr" +%s)) / 3600 ))
  [ "$lsa" -le 72 ] && pass "P16b register-daily active; last successful scheduled run $lsr (${lsa} h ago, limit 72 h)" \
    || fail "P16b register-daily last successful scheduled run $lsr is ${lsa} h old (limit 72 h)"; fi

# P17 F-005 (owner decision 2026-12-09): the contact-write rows stay inside their boundary until they age out
# P17a prevention: AzureActivity kept exactly 90 days, workspace 30 days, no data export rules
W="/subscriptions/$SUB/resourceGroups/rg-mgmt-prod-eus2-001/providers/Microsoft.OperationalInsights/workspaces/law-mgmt-prod-eus2-001"
wsj=$(az rest --method get --url "$W?api-version=2023-09-01" -o json 2>/dev/null); tbj=$(az rest --method get --url "$W/tables/AzureActivity?api-version=2022-10-01" -o json 2>/dev/null)
dxj=$(az rest --method get --url "$W/dataExports?api-version=2020-08-01" -o json 2>/dev/null)
wr=$(jq -r '.properties.retentionInDays // "?"' <<<"$wsj" 2>/dev/null); tr1=$(jq -r '.properties.retentionInDays // "?"' <<<"$tbj" 2>/dev/null)
tt=$(jq -r '.properties.totalRetentionInDays // "?"' <<<"$tbj" 2>/dev/null); dx=$(jq -r '.value | length' <<<"$dxj" 2>/dev/null)
[ "$wr $tr1 $tt $dx" = "30 90 90 0" ] && pass "P17a F-005 prevention: workspace retention 30, AzureActivity 90/90, 0 data export rules" \
  || fail "P17a F-005: workspace=$wr AzureActivity retention=$tr1 total=$tt exports=${dx:-?} (want 30 90 90 0)"
# P17b detection: at most the 4 accepted rows; none after the register's expiry date for F-005
F5X=$(awk -F'\t' '$1=="F-005" {print $12}' "$REG"); CID=$(jq -r '.properties.customerId // empty' <<<"$wsj" 2>/dev/null)
if [ -z "$CID" ] || [ -z "$F5X" ]; then open "P17b workspace or F-005 expiry not readable"
else TQ=$(mktemp)
  jq -n '{query:"AzureActivity | where TimeGenerated > ago(120d) | summarize all_rows=count(), contact_rows=countif(OperationNameValue =~ \"MICROSOFT.SECURITY/SECURITYCONTACTS/WRITE\")"}' > "$TQ"
  qj=$(az rest --method post --url "https://api.loganalytics.io/v1/workspaces/$CID/query" --resource https://api.loganalytics.io --body @"$TQ" -o json 2>/dev/null); rm -f "$TQ"
  ar=$(jq -r '.tables[0].rows[0][0] // empty' <<<"$qj" 2>/dev/null); cr5=$(jq -r '.tables[0].rows[0][1] // empty' <<<"$qj" 2>/dev/null)
  if [ -z "$ar" ] || [ "$ar" = 0 ]; then open "P17b AzureActivity query returned no rows (positive control failed): result not trustworthy"
  elif [ "$cr5" -gt 4 ]; then fail "P17b F-005 boundary exceeded: $cr5 securityContacts/write rows (accepted: up to 4)"
  elif [[ "$TODAY" > "$F5X" ]] && [ "$cr5" -gt 0 ]; then fail "P17b F-005 expired $F5X and $cr5 contact-write rows remain"
  else pass "P17b F-005 detection: $cr5 securityContacts/write rows (<= 4; $ar AzureActivity rows read); expiry $F5X"; fi; fi
# P17c boundary: only the owner, the plan identity and the apply identity hold any role on the workspace (incl. inherited)
WID=$(jq -r '.id // empty' <<<"$wsj" 2>/dev/null)
rd=$(az role assignment list --scope "$WID" --include-inherited -o json 2>/dev/null | jq -r '[.[].principalId] | unique | .[]')
nrd=$(grep -c . <<<"$rd" || true); other=$(grep -vxF -e "$ME" -e "$PLAN_P" -e "$APPLY_P" <<<"$rd" | grep -c . || true)
have=$(for p in "$ME" "$PLAN_P" "$APPLY_P"; do grep -qxF "$p" <<<"$rd" && echo y || echo n; done | tr -d '\n')  # paste -sd'' is parsed as -sd with no argument (WP5 Step 1 defect)
[ -n "$WID" ] && [ "$other" = 0 ] && [ "$have" = yyy ] && pass "P17c F-005 readers: exactly owner, plan identity, apply identity ($nrd principals with a role on the workspace)" \
  || fail "P17c F-005 readers: $nrd principals, $other outside the boundary, owner/plan/apply present=$have"

# P18 F-022: the Tenant Root group's policy assignments = the pin. They are Microsoft-managed (mandatory MFA for
# resource writes and deletes; West Europe block), not created by Terraform and not ours to remove. P10 covers roles only.
# Read through subscription 1's atScope() list (the owner holds no role at Tenant Root). Pin fields:
# name|effect parameter|enforcementMode|identity|notScopes|createdByType|definition built-in or custom
TRPIN='sys.blockwesteurope|-|Default|None|0|Application|builtin
sys.mfa-delete|DenyAction|Default|None|0|Application|builtin
sys.mfa-write|Deny|Default|None|0|Application|builtin'
paj=$(az rest --method get --url "/subscriptions/$SUB/providers/Microsoft.Authorization/policyAssignments?api-version=2023-04-01&\$filter=atScope()" -o json 2>/dev/null)
TRS="$MGP/$TID"; nall=$(jq '.value | length' <<<"$paj" 2>/dev/null)
nalz=$(jq --arg s "$MGP/mg-alz" '[.value[] | select(((.properties.scope // "") | ascii_downcase) == ($s | ascii_downcase))] | length' <<<"$paj" 2>/dev/null)
trp=$(jq -r --arg tr "$TRS" '.value[] | select(((.properties.scope // "") | ascii_downcase) == ($tr | ascii_downcase))
  | [.name, (.properties.parameters.effect.value // "-"), (.properties.enforcementMode // "Default"), (.identity.type // "None"),
     (.properties.notScopes // [] | length | tostring), (.systemData.createdByType // "?"),
     (if (.properties.policyDefinitionId | test("^/providers/Microsoft.Authorization/policy(Set)?Definitions/"; "i")) then "builtin" else "custom" end)] | join("|")' <<<"$paj" 2>/dev/null | LC_ALL=C sort)
TRPIN=$(LC_ALL=C sort <<<"$TRPIN")
if [ -z "$nall" ] || [ "${nalz:-0}" -lt 5 ]; then open "P18 atScope() read returned ${nall:-nothing} assignments, ${nalz:-0} from mg-alz (positive control: >= 5): result not trustworthy"
elif [ "$trp" = "$TRPIN" ]; then pass "P18 F-022: Tenant Root policy assignments = pin (3 Microsoft-managed, built-in, no identity, no notScopes; $nall assignments read, $nalz from mg-alz)"
else fail "P18 F-022: Tenant Root policy assignments differ from the pin: diff=[$(diff <(echo "$TRPIN") <(echo "$trp") | grep '^[<>]' | paste -sd'|')]"; fi

# P19 F-013 (WP5 DP4/DP5): NetworkWatcherRG and exactly one watcher, NetworkWatcher_eastus2, both eastus2 with the six
# ADR-0002 tags (managed-by terraform); no flow logs or connection monitors (the billable features; DP7)
TAGK='["cost-center","environment","managed-by","owner","repository","workload"]'
rgj=$(az group show -n NetworkWatcherRG -o json 2>/dev/null)
rgs=$(jq -r --argjson k "$TAGK" '"\(.location) tags=\(((.tags // {}) | keys) == $k) managed-by=\(.tags["managed-by"] // "-")"' <<<"$rgj" 2>/dev/null)
nwj=$(az resource list --resource-type Microsoft.Network/networkWatchers -o json 2>/dev/null)
nws=$(jq -r --argjson k "$TAGK" '[.[] | "\(.name)|\(.resourceGroup | ascii_downcase)|\(.location)|tags=\(((.tags // {}) | keys) == $k)|\(.tags["managed-by"] // "-")"] | sort | join(" ")' <<<"$nwj" 2>/dev/null)
NWU="/subscriptions/$SUB/resourceGroups/NetworkWatcherRG/providers/Microsoft.Network/networkWatchers/NetworkWatcher_eastus2"
nfl=$(az rest --method get --url "$NWU/flowLogs?api-version=2024-05-01" -o json 2>/dev/null | jq '.value | length' 2>/dev/null)
ncm=$(az rest --method get --url "$NWU/connectionMonitors?api-version=2024-05-01" -o json 2>/dev/null | jq '.value | length' 2>/dev/null)
[ "$rgs" = "eastus2 tags=true managed-by=terraform" ] && [ "$nws" = "NetworkWatcher_eastus2|networkwatcherrg|eastus2|tags=true|terraform" ] && [ "$nfl $ncm" = "0 0" ] \
  && pass "P19 F-013: NetworkWatcherRG and the only watcher NetworkWatcher_eastus2 in eastus2, six tags, managed by Terraform; 0 flow logs, 0 connection monitors" \
  || fail "P19 F-013: resource group=[${rgs:-missing}] watchers=[${nws:-none}] flow logs=${nfl:-?} connection monitors=${ncm:-?}"

# P20 F-024 detection: every stack with code has its state blob (the prevention is the same script, run before a new
# stack's first PR; CI names the cause if it is skipped)
if [ -f scripts/state-preflight.sh ]; then spl=$(bash scripts/state-preflight.sh 2>&1); spr=$?
  [ $spr = 0 ] && pass "P20 F-024: ${spl#PASS  }" || fail "P20 F-024: ${spl#FAIL  }"
else fail "P20 scripts/state-preflight.sh missing"; fi

# P21 ADR-0005 hub, and the F-025 boundary (no flow logs until WP6, so the hub stays empty): vnet-hub-prod-eus2-001 is
# 10.100.0.0/22 with exactly one subnet, snet-shared-prod-eus2-001 10.100.0.0/26, carrying nsg-shared-prod-eus2-001,
# no default outbound access, 0 IP configurations; 0 peerings; no DDoS plan; the NSG has 0 custom rules; no public IP
# address exists in the subscription
hj=$(az network vnet show -g rg-connectivity-prod-eus2-001 -n vnet-hub-prod-eus2-001 -o json 2>/dev/null)
hs=$(jq -r '"\(.addressSpace.addressPrefixes | join(",")) subnets=[\([.subnets[] | "\(.name):\(.addressPrefix // (.addressPrefixes // [] | join(","))):\(.networkSecurityGroup.id // "none" | split("/") | last):outbound=\(if .defaultOutboundAccess == null then "unset" else .defaultOutboundAccess end):ipconf=\(.ipConfigurations // [] | length)"] | join(" "))] peerings=\(.virtualNetworkPeerings // [] | length) ddos=\(.enableDdosProtection // false)"' <<<"$hj" 2>/dev/null)
nr=$(az network nsg show -g rg-connectivity-prod-eus2-001 -n nsg-shared-prod-eus2-001 -o json 2>/dev/null | jq '.securityRules | length' 2>/dev/null)
npip=$(az resource list --resource-type Microsoft.Network/publicIPAddresses --query "length(@)" -o tsv 2>/dev/null)
[ "$hs" = "10.100.0.0/22 subnets=[snet-shared-prod-eus2-001:10.100.0.0/26:nsg-shared-prod-eus2-001:outbound=false:ipconf=0] peerings=0 ddos=false" ] && [ "$nr $npip" = "0 0" ] \
  && pass "P21 hub = ADR-0005: 10.100.0.0/22, one subnet 10.100.0.0/26 with its NSG, no default outbound, 0 IP configurations, 0 peerings, no DDoS plan; 0 custom NSG rules; 0 public IPs (F-025 boundary)" \
  || fail "P21 hub: [${hs:-not readable}] custom NSG rules=${nr:-?} public IPs=${npip:-?}"

# P22 F-028: every work package before the newest validator has its gate recorded in docs/validation/gate-record.tsv
# (exit 0), and README.md states exactly that range as closed. The newest package is recorded by the post-gate record
# step of its close-out, so repository status text cannot silently lag the gates.
GR=docs/validation/gate-record.tsv
lw=$(ls scripts/wp*-validate.sh 2>/dev/null | sed -nE 's#^scripts/wp([0-9]+)-validate\.sh$#\1#p' | sort -n | tail -1)
if [ ! -f "$GR" ] || [ -z "$lw" ]; then fail "P22 F-028: $GR or scripts/wpN-validate.sh missing"
else rec=$(awk -F'\t' 'NR>1 && $3=="0" {sub(/^wp/,"",$1); print $1}' "$GR" | sort -n | paste -sd' ')
  mx=$(tr ' ' '\n' <<<"$rec" | tail -1); miss=""; for i in $(seq 1 $((lw-1))); do grep -qw "$i" <<<"$rec" || miss="$miss wp$i"; done
  rd=$(grep -c "WP0-WP${mx} closed" README.md)
  [ -z "$miss" ] && [ "$rd" -ge 1 ] && pass "P22 F-028: gates recorded for wp$(sed 's/ /, wp/g' <<<"$rec") (newest validator wp$lw); README.md states WP0-WP$mx closed" \
    || fail "P22 F-028: unrecorded gates [${miss# }] (newest validator wp$lw); README.md 'WP0-WP$mx closed' lines=$rd"; fi

# P23 F-040 (WP6 DP11 A): wp5 W3 reads job and step data of 3 runs that GitHub may stop returning. The snapshot in
# docs/validation/wp5/w3-snapshot.tsv is the record; when GitHub still returns the runs, live data must equal it.
SN=docs/validation/wp5/w3-snapshot.tsv
if [ ! -f "$SN" ] || [ ! -f scripts/w3-snapshot.sh ]; then fail "P23 F-040: $SN or scripts/w3-snapshot.sh missing"
else w3w=$( . docs/validation/wp5/runs.env; printf '%s\n' "$S2_PUSH_RUN" "$S3_PUSH_RUN" "$S4_PUSH_RUN" | sort -u | paste -sd' ')
  w3s=$(tail -n +2 "$SN" | cut -f1 | sort -u | paste -sd' '); w3n=$(tail -n +2 "$SN" | grep -c .)
  w3l=$(bash scripts/w3-snapshot.sh 2>/dev/null); w3r=$?
  if [ "$w3s" != "$w3w" ] || [ "$w3n" = 0 ]; then fail "P23 F-040: snapshot runs [$w3s] want [$w3w] ($w3n rows)"
  elif [ $w3r != 0 ]; then pass "P23 F-040: snapshot holds the 3 W3 runs ($w3n job steps); GitHub did not return live data, so the snapshot is the record"
  elif [ "$w3l" = "$(cat "$SN")" ]; then pass "P23 F-040: live job and step data of the 3 W3 runs = snapshot ($w3n job steps)"
  else fail "P23 F-040: live data differs from the snapshot ($(diff <(cat "$SN") <(echo "$w3l") | grep -c '^[<>]') lines)"; fi; fi

# P24 F-029 (WP6 Step 2, owner decision 2026-12-11): every stack CI applies has a destroy-and-rebuild rehearsal record
# (rehearsed, or an owner-decided substitute, or planned while its package is open) whose evidence resolves. The same
# script runs in CI selftest on every PR; work-package gates run it again with REHEARSAL_NO_PLANNED=1.
if [ -f scripts/rehearsal-check.sh ]; then rhl=$(bash scripts/rehearsal-check.sh 2>&1); rhr=$?
  [ $rhr = 0 ] && pass "P24 F-029 ${rhl#PASS  }" || fail "P24 F-029 ${rhl#FAIL  }"
else fail "P24 F-029 scripts/rehearsal-check.sh missing"; fi

# P25 F-041 (WP6 Step 3, plan R2; tightened in WP6 Step 5, S5-2 A): subscription 2 was created under the Tenant Root group,
# outside every ALZ policy; stack 20 places it in mg-online (Step 5). Only that state passes now, so a move back to root
# fails. In mg-online: the effective policy set at the subscription is exactly the 14 named assignments (Tenant Root 3
# sys.*, mg-alz 5, mg-landingzones 5, mg-online 0, plus Defender's SecurityCenterBuiltIn on the subscription); role
# assignments made on the subscription itself are the creator's Owner plus the pipeline grants that P25c judges, and no
# other principal; the 13 providers every stack needs are registered (resource_provider_registrations = "none"); the
# resource groups and resources are exactly the rg/res rows of docs/validation/wp6/sub2-inventory.tsv, both ways (missing
# or extra fails: an auto-created watcher, console drift, another pipeline), each with the six ADR-0002 tags (WP6 Step 6,
# S6-2 A; before Step 6 the check required 0 of each). Inherited role assignments are
# governed at their management-group scope (P4 policy identities, P8-P10 pipeline and owner) and only counted here. Before Step 5 the check also accepted the root
# group; that branch passed on a weaker mg-online test (providers only), the same class as F-045.
# P25c F-044 (WP6 Step 4, DP2 D; closed in WP6 Step 5d): on subscription 2 itself the plan identity holds exactly Reader
# and the apply identity exactly Contributor (ADR-0003 D7, as on subscription 1). The temporary RBAC Administrator that
# moved subscription 2 (unconditioned after F-046) was removed in Step 5d; any RBAC Administrator there now fails.
REGP="Microsoft.Network Microsoft.Compute Microsoft.Storage Microsoft.Insights Microsoft.Consumption Microsoft.CostManagement Microsoft.OperationalInsights Microsoft.Security Microsoft.PolicyInsights Microsoft.GuestConfiguration Microsoft.Management Microsoft.Authorization Microsoft.Resources Microsoft.DevTestLab"
# WP6 Step 8: Microsoft.DevTestLab (the VM auto-shutdown schedule) registered by the owner before the Step 8 PR (S8-5).
# parent: lz_sub_parent (direct reads under the Tenant Root group and mg-online, else the entities API, retried)
p2=$(lz_sub_parent "$SUB2" "$TID" mg-online)
p2pl=$(az provider list --subscription "$SUB2" -o json 2>/dev/null | jq -r '.[] | "\(.namespace)|\(.registrationState)"'); p2nr=""
for n in $REGP; do grep -qix "$n|Registered" <<<"$p2pl" || p2nr="$p2nr $n"; done
# role assignments made on subscription 2 itself (not inherited), by principal
p2ra=$(az role assignment list --scope "/subscriptions/$SUB2" --include-inherited -o json 2>/dev/null)
p2d=$(jq -c --arg s "/subscriptions/$SUB2" '[.[] | select((.scope|ascii_downcase) == ($s|ascii_downcase))]' <<<"${p2ra:-[]}" 2>/dev/null)
p2rl(){ jq -r --arg p "$1" '[.[] | select(.principalId == $p) | .roleDefinitionId | split("/") | last] | sort | join(" ")' <<<"$p2d"; }
p2own=$(p2rl "$ME"); p2pln=$(p2rl "$PLAN_P"); p2app=$(p2rl "$APPLY_P")
p2oth=$(jq --arg a "$ME" --arg b "$PLAN_P" --arg c "$APPLY_P" '[.[] | select(.principalId != $a and .principalId != $b and .principalId != $c)] | length' <<<"$p2d")
p2inh=$(( $(jq length <<<"${p2ra:-[]}") - $(jq length <<<"$p2d") ))
p25c=""  # empty = pass; else the reason
[ "$p2pln" = "$READER" ] || p25c="$p25c plan identity roles=[$p2pln] want Reader;"
[ "$p2app" = "$CONTRIB" ] || p25c="$p25c apply identity roles=[$p2app] want Contributor only (the temporary RBAC Administrator was removed in WP6 Step 5d; F-044 closed);"
if [ "$p2" = unreadable ] || [ -z "$p2pl" ] || [ -z "$p2ra" ]; then open "P25 F-041 subscription 2 parent, providers or role assignments not readable"; open "P25c F-044 not evaluated"
else
  # expected inventory (S6-2 A): rg rows -> "rg|<name>", res rows -> "res|<type, lower case>|<name>|<group, lower case>"
  # (ARM may return a resource's group name in another case than the group itself; names are case-insensitive)
  p2want=$(awk -F'\t' 'NR > 1 && $1 == "rg" {print "rg|" $3} NR > 1 && $1 == "res" {print "res|" tolower($2) "|" $3 "|" tolower($4)}' docs/validation/wp6/sub2-inventory.tsv 2>/dev/null | LC_ALL=C sort)
  # Flow logs (child resources of the watcher) are left to P28, which reads the watcher's flow-log list directly and
  # requires exactly the inventory's flowlog rows; whether ARM's resource list shows them is not relied on (WP6 Step 7a).
  p2inv=$(lz_inventory "$SUB2" | awk -F'|' -v OFS='|' '$1 == "res" {$4 = tolower($4)} !($1 == "res" && $2 == "microsoft.network/networkwatchers/flowlogs") {print}' | LC_ALL=C sort; exit "${PIPESTATUS[0]}") || p2inv=UNREADABLE
  p2un=$(lz_untagged "$SUB2" "owner environment workload cost-center managed-by repository") || p2un=UNREADABLE
  p2miss=$(comm -23 <(echo "$p2want") <(echo "$p2inv") | grep . | paste -sd' '); p2xtra=$(comm -13 <(echo "$p2want") <(echo "$p2inv") | grep . | paste -sd' ')
  p2nr2=$(grep -c '^r' <<<"$p2want")
  p2pa=$(az rest --method get --url "/subscriptions/$SUB2/providers/Microsoft.Authorization/policyAssignments?api-version=2023-04-01&\$filter=atScope()" -o json 2>/dev/null | jq -r '[.value[].name] | sort | join(" ")' 2>/dev/null)
  P25W=$(printf '%s\n' Audit-ResourceRGLocation Deny-Classic-Resources Deny-IP-forwarding Deny-MgmtPorts-Internet Deny-Storage-http Deny-Subnet-Without-Nsg Deny-UnmanagedDisk Enforce-Allowed-Locs Enforce-Required-Tags Enforce-TLS-SSL-Q225 SecurityCenterBuiltIn sys.blockwesteurope sys.mfa-delete sys.mfa-write | sort | paste -sd' ')
  if [ "$p2" != mg-online ]; then fail "P25 F-041 subscription 2 parent=$p2 (want mg-online: WP6 Step 5 placement)"
  elif [ "$p2inv" = UNREADABLE ] || [ "$p2un" = UNREADABLE ] || [ -z "$p2want" ]; then open "P25 F-041 subscription 2 inventory, tags or docs/validation/wp6/sub2-inventory.tsv not readable"
  elif [ "$p2own" = "$OWNER" ] && [ "$p2oth" = 0 ] && [ "$p2pa" = "$P25W" ] && [ -z "$p2nr" ] && [ -z "$p2miss$p2xtra" ] && [ -z "$p2un" ]; then
    pass "P25 F-041 subscription 2 in mg-online: effective policy set = the 14 named assignments; own roles = creator's Owner + pipeline grants (P25c); 13 providers registered; resource groups and resources = sub2-inventory.tsv ($p2nr2 rows, exact both ways, six tags); $p2inh inherited role assignments (governed at MG scope: P4, P8-P10)"
  else fail "P25 F-041 subscription 2 in mg-online: owner roles=[$p2own] other principals=$p2oth inventory missing=[$p2miss] extra=[$p2xtra] untagged=[$(paste -sd' ' <<<"$p2un")] unregistered=[${p2nr# }] effective policy set differs from the 14 by [$(diff <(tr ' ' '\n' <<<"$P25W") <(tr ' ' '\n' <<<"$p2pa") | grep '^[<>]' | paste -sd' ')]"; fi
  if [ -z "$p25c" ]; then pass "P25c F-044 subscription 2: plan identity Reader, apply identity Contributor only; no RBAC Administrator"
  else fail "P25c F-044 subscription 2:$p25c"; fi
fi
# P25b tenant subscription policy (WP6 Step 3a): subscriptions cannot be moved into or out of this directory
tsp=$(az rest --method get --url "/providers/Microsoft.Subscription/policies/default?api-version=2021-10-01" -o json 2>/dev/null | jq -r '"\(.properties.blockSubscriptionsLeavingTenant)/\(.properties.blockSubscriptionsIntoTenant)"' 2>/dev/null)
[ "$tsp" = true/true ] && pass "P25b tenant subscription policy blocks subscriptions leaving and entering the directory" || fail "P25b tenant subscription policy leaving/entering=[${tsp:-unreadable}] (want true/true)"

# WP6 Step 6 (S6-1..S6-6 A; registers F-030, F-036, F-037, F-038 part): subscription 2's non-resource objects and cost.
# P25d F-030: exactly one budget on subscription 2, the one sub2-inventory.tsv names: US$10, monthly, 4 alerts, recipients
#   the Owner role only, 0 email addresses (counted, never printed).
# P25e DP8: exactly one subscription diagnostic setting, the one the inventory names, sending all 8 activity-log categories
#   to law-mgmt-prod-eus2-001 (the workspace stack 10 sends subscription 1's to).
# P25f F-036: 0 Defender security contacts on subscription 2 (live), and stack 40 declares none (static).
# P19b F-037: on subscription 2, NetworkWatcherRG holds exactly one watcher, NetworkWatcher_eastus2, eastus2, six tags,
#   managed by Terraform, provisioned (P25 already fails any other watcher as "extra").
# P27 F-030: month-to-date actual cost of the whole billing account (every subscription) < US$25 (S6-4 A); OPEN with the
#   cause if Cost Management cannot be read.
if [ -z "$SUB2" ]; then open "P25d-f, P19b subscription 2 not available"; else
  p6bn=$(awk -F'\t' 'NR > 1 && $1 == "budget" {print $3}' docs/validation/wp6/sub2-inventory.tsv 2>/dev/null)
  p6dn=$(awk -F'\t' 'NR > 1 && $1 == "diag" {print $3}' docs/validation/wp6/sub2-inventory.tsv 2>/dev/null)
  if p6b=$(lz_budgets "$SUB2"); then
    IFS='|' read -r p6n1 p6a p6r <<<"$p6b"; lz_num_eq "$p6a" 10; p6q=$?   # F-059: amount compared as a number (Azure returns 10.0)
    if [ -n "$p6bn" ] && [ "$(grep -c . <<<"$p6b")" = 1 ] && [ "$p6n1" = "$p6bn" ] && [ "$p6q" = 0 ] && [ "$p6r" = "Monthly|4|Owner|0" ]; then
      pass "P25d F-030 subscription 2 budget $p6bn: US\$10 monthly, 4 alerts to the Owner role, no email address"
    elif [ "$(grep -c . <<<"$p6b")" = 1 ] && [ "$p6q" = 2 ]; then open "P25d F-030 subscription 2 budget amount not a number: [$p6a]"
    else fail "P25d F-030 subscription 2 budgets (name|amount|grain|alerts|roles|emails): [$(paste -sd' ' <<<"$p6b")] want exactly [$p6bn|10|Monthly|4|Owner|0]"; fi
  else open "P25d F-030 subscription 2 budgets not readable"; fi
  p6w=$(tr 'A-Z' 'a-z' <<<"/subscriptions/$SUB/resourceGroups/rg-mgmt-prod-eus2-001/providers/Microsoft.OperationalInsights/workspaces/law-mgmt-prod-eus2-001")
  p6c="Administrative,Alert,Autoscale,Policy,Recommendation,ResourceHealth,Security,ServiceHealth"
  if p6d=$(lz_sub_diag "$SUB2"); then
    if [ -n "$p6dn" ] && [ "$(grep -c . <<<"$p6d")" = 1 ] && [ "$p6d" = "$p6dn|$p6w|$p6c" ]; then
      pass "P25e DP8 subscription 2 activity log: $p6dn sends all 8 categories to law-mgmt-prod-eus2-001"
    else fail "P25e DP8 subscription 2 diagnostic settings: $(grep -c . <<<"$p6d") found; [$(awk -F'|' '{print $1 "|central=" ($2 == w) "|" $3}' w="$p6w" <<<"$p6d" | paste -sd' ')] want exactly [$p6dn|central=1|$p6c]"; fi
  else open "P25e DP8 subscription 2 diagnostic settings not readable"; fi
  p6s=$(grep -lE 'resource +"azurerm_security_center_contact"' stacks/40-landing-zones/*.tf 2>/dev/null | paste -sd' ')
  if p6k=$(lz_sec_contacts "$SUB2"); then
    [ "$p6k" = 0 ] && [ -z "$p6s" ] && pass "P25f F-036 subscription 2: 0 Defender security contacts; stack 40 declares none" \
      || fail "P25f F-036 subscription 2: $p6k security contact(s); declared in [$p6s] (the F-005 boundary allows none here)"
  else open "P25f F-036 subscription 2 security contacts not readable"; fi
  if p6n=$(lz_get "/subscriptions/$SUB2/resourceGroups/NetworkWatcherRG/providers/Microsoft.Network/networkWatchers/NetworkWatcher_eastus2?api-version=2024-05-01"); then
    p6ns=$(jq -r --argjson k "$TAGK" '"\(.location)|tags=\(((.tags // {}) | keys) == $k)|\(.tags["managed-by"] // "-")|\(.properties.provisioningState)"' <<<"$p6n" 2>/dev/null)
    p6nc=$(grep -c '^res|microsoft.network/networkwatchers|' <<<"${p2inv:-}")
    [ "$p6ns" = "eastus2|tags=true|terraform|Succeeded" ] && [ "$p6nc" = 1 ] \
      && pass "P19b F-037 subscription 2: NetworkWatcherRG holds the only watcher, NetworkWatcher_eastus2, eastus2, six tags, managed by Terraform" \
      || fail "P19b F-037 subscription 2 watcher: [$p6ns] watchers in inventory=$p6nc"
  else fail "P19b F-037 subscription 2: NetworkWatcher_eastus2 not found in NetworkWatcherRG (or not readable)"; fi
  # P28 (WP6 Step 7a, ADR-0005, S7a-1 A, S7a-2 A): the spoke exactly as reviewed, names only (no ID printed):
  #   VNet 10.101.0.0/24, 0 peerings (Step 7b), one subnet 10.101.0.0/26 with the NSG and no default outbound access;
  #   NSG with 0 custom rules; the flow-log account StorageV2 Standard_LRS with shared key DISABLED (unset = enabled =
  #   FAIL), HTTPS only, TLS 1.2, no anonymous blob access, no cross-tenant replication, firewall default Deny with only
  #   the trusted-services bypass and 0 IP / 0 VNet rules (owner decision 2026-12-29T14:23Z); and on NetworkWatcher_eastus2
  #   exactly the flowlog rows of sub2-inventory.tsv: enabled, version 2, retention 7 days, no traffic analytics, target
  #   the spoke VNet and storage the flow-log account, both in subscription 2. Configured and enabled only: VNet flow logs
  #   record VM/VMSS NIC traffic, so the write proof is Step 8's (S7a-1). Unreadable is OPEN.
  p8fl=$(awk -F'\t' 'NR > 1 && $1 == "flowlog" {print $3}' docs/validation/wp6/sub2-inventory.tsv 2>/dev/null | LC_ALL=C sort)
  P28S="vnet|10.101.0.0/24|peerings=0|subnets=1
subnet|snet-workload-online-prod-eus2-001|10.101.0.0/26|nsg=nsg-workload-online-prod-eus2-001|default-outbound=false
nsg|nsg-workload-online-prod-eus2-001|custom-rules=0
account|StorageV2|Standard_LRS|shared-key=false|https-only=true|tls=TLS1_2|blob-public=false|cross-tenant=false|firewall=Deny|bypass=AzureServices|ip-rules=0|vnet-rules=0"
  P28F=$(while read -r p8n; do [ -n "$p8n" ] && echo "$p8n|enabled=true|version=2|retention=true/7|traffic-analytics=false|target=virtualnetworks/vnet-spoke-online-prod-eus2-001|target-same-sub=true|storage=stflowonlineeus2001|storage-same-sub=true"; done <<<"$p8fl")
  p8m=""; for p8r in "rg|rg-network-online-prod-eus2-001" "res|microsoft.network/virtualnetworks|vnet-spoke-online-prod-eus2-001|" "res|microsoft.network/networksecuritygroups|nsg-workload-online-prod-eus2-001|" "res|microsoft.storage/storageaccounts|stflowonlineeus2001|"; do
    grep -qF -- "$p8r" <<<"${p2inv:-UNREADABLE}" || p8m="$p8m ${p8r#*|}"; done
  if [ -z "$p8fl" ]; then open "P28 spoke: no flowlog row in docs/validation/wp6/sub2-inventory.tsv (not readable or not yet listed)"
  elif [ "${p2inv:-UNREADABLE}" = UNREADABLE ]; then open "P28 spoke: subscription 2 inventory not readable"
  elif [ -n "$p8m" ]; then fail "P28 spoke: not deployed in subscription 2 (readable inventory lacks:${p8m})"
  elif ! p8s=$(lz_spoke_state "$SUB2" rg-network-online-prod-eus2-001 vnet-spoke-online-prod-eus2-001 nsg-workload-online-prod-eus2-001 stflowonlineeus2001); then
    open "P28 spoke: VNet, NSG or flow-log account listed but not readable"
  elif ! p8f=$(lz_flow_logs "$SUB2" NetworkWatcherRG NetworkWatcher_eastus2); then open "P28 spoke: flow logs of NetworkWatcher_eastus2 not readable"
  elif [ "$p8s" = "$P28S" ] && [ "$p8f" = "$P28F" ]; then
    pass "P28 spoke: vnet-spoke-online-prod-eus2-001 10.101.0.0/24, 0 peerings, one /26 subnet with its NSG (0 custom rules); stflowonlineeus2001 shared key disabled, HTTPS, TLS 1.2, no public blob, firewall Deny (trusted services only); $(grep -c . <<<"$p8f") VNet flow log enabled, v2, 7 days, no traffic analytics (configured; write proof is Step 8)"
  else fail "P28 spoke differs (got | want): $(diff <(echo "$p8s"; echo "$p8f") <(echo "$P28S"; echo "$P28F") | grep '^[<>]' | paste -sd' ')"; fi
fi
p27e=$(mktemp)
if p27=$(lz_billing_mtd 2> "$p27e"); then
  awk -v c="${p27%% *}" 'BEGIN{exit !(c+0 < 25)}' && pass "P27 F-030 billing account month-to-date $p27 < 25 (all subscriptions)" \
    || fail "P27 F-030 billing account month-to-date $p27 >= 25 (project ceiling)"
else open "P27 F-030 billing-account cost not readable ($(sed 's/^lz_billing_mtd: //' "$p27e"))"; fi
rm -f "$p27e"

# P7c F-041 (WP6 Step 5c, plan §3): the landing-zone denies apply on subscription 2. Seven validate-only probes must each be
# refused naming their assignment, the positive control (tagged eastus2 RG with a compliant NSG, VNet, NIC and storage
# account) must be accepted, and nothing may exist afterwards. One template copy: scripts/lib/lz-probes.sh.
if [ -z "$SUB2" ] || [ ! -f scripts/lib/lz-probes.sh ]; then open "P7c subscription 2 or scripts/lib/lz-probes.sh not available"
else . scripts/lib/lz-probes.sh; T=$(mktemp -d)
  if ! lz_probe_write "$T"; then rm -rf "$T"; fail "P7c probe templates are not valid JSON"
  else pv7(){ az deployment sub validate --subscription "$SUB2" -n "platform-p7c-$1" -l eastus2 -f "$T/$1.json" -o json 2>&1; }
    p7bad=""; p7n=0
    while IFS='|' read -r pn pa pl; do p7n=$((p7n+1)); o7=$(pv7 "$pn"); r7=$?
      [ $r7 != 0 ] && grep -q RequestDisallowedByPolicy <<<"$o7" && grep -q -- "$pa" <<<"$o7" || p7bad="$p7bad $pn(not refused by $pa, rc=$r7)"; done <<<"$LZ_PROBES"
    o7=$(pv7 ctl); r7=$?; [ $r7 = 0 ] || p7bad="$p7bad positive-control(rc=$r7: $(grep -oE '"policyAssignmentName": *"[^"]+"' <<<"$o7" | sort -u | paste -sd' '))"
    rm -rf "$T"
    p7x=$(az group exists -n "$LZ_PROBE_RG" --subscription "$SUB2" 2>/dev/null)
    [ "$p7x" = false ] || p7bad="$p7bad probe-group-exists=${p7x:-unreadable}"
    [ -z "$p7bad" ] && pass "P7c F-041 subscription 2: $p7n landing-zone denies refused, each naming its assignment; positive control accepted; nothing created" \
      || fail "P7c F-041 subscription 2:$p7bad"; fi; fi

# P26 F-042 (WP6 Step 3b): billing standing. An overdue invoice put subscription 1 in PastDue for 3 days; Azure refused
# subscription 2 (NoAzurePlanFound) and an unpaid subscription can be disabled. No invoice may be OverDue and every billing
# subscription must be Active. Counts only: billing account, profile and invoice-section IDs are never printed, and az
# errors are discarded because they would carry them.
bget(){ az rest --method get --url "/providers/Microsoft.Billing/billingAccounts$1" -o json 2>/dev/null; }
bba=$(bget "?api-version=2020-05-01" | jq -r '[.value[]? | select(.properties.agreementType == "MicrosoftCustomerAgreement")] | if length == 1 then .[0].name else empty end' 2>/dev/null)
bov=0; bsn=0; bsx=0; bok=1; bfrom=$(date -u -d "$TODAY - 400 days" +%F)
if [ -z "$bba" ]; then bok=0; else
  bps=$(bget "/$bba/billingProfiles?api-version=2020-05-01" | jq -r '.value[]?.name' 2>/dev/null); [ -n "$bps" ] || bok=0
  for bbp in $bps; do
    if bij=$(bget "/$bba/billingProfiles/$bbp/invoices?api-version=2020-05-01&periodStartDate=$bfrom&periodEndDate=$TODAY"); then
      bov=$((bov + $(jq '[.value[]? | select(.properties.status == "OverDue")] | length' <<<"$bij"))); else bok=0; fi
    biss=$(bget "/$bba/billingProfiles/$bbp/invoiceSections?api-version=2020-05-01" | jq -r '.value[]?.name' 2>/dev/null); [ -n "$biss" ] || bok=0
    for bis in $biss; do
      if bsj=$(bget "/$bba/billingProfiles/$bbp/invoiceSections/$bis/billingSubscriptions?api-version=2020-05-01"); then
        bsn=$((bsn + $(jq '[.value[]?] | length' <<<"$bsj")))
        bsx=$((bsx + $(jq '[.value[]? | select((.properties.subscriptionBillingStatus // .properties.status // "") != "Active")] | length' <<<"$bsj"))); else bok=0; fi
    done; done; fi
if [ $bok = 0 ] || [ $bsn = 0 ]; then open "P26 F-042 billing account, invoices or billing subscriptions not readable (billing subscriptions read=$bsn)"
elif [ $bov = 0 ] && [ $bsx = 0 ]; then pass "P26 F-042 billing: 0 overdue invoices since $bfrom; all $bsn billing subscriptions Active"
else fail "P26 F-042 billing: $bov overdue invoice(s); $bsx of $bsn billing subscriptions not Active (pay in the portal: Azure refuses new subscriptions and may disable unpaid ones)"; fi

echo "----"
[ $f -gt 0 ] && { echo "RESULT: FAIL ($f fail, $o open)"; exit 1; }
[ $o -gt 0 ] && { echo "RESULT: OPEN ($o open)"; exit 2; }
echo "RESULT: PASS"
