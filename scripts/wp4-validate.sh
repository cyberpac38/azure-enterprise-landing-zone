#!/usr/bin/env bash
# WP4 acceptance checks V1-V16 (ALZ core, ADR-0004 exposure controls, findings register). READ-ONLY:
# az (GET, preflight `deployment sub validate`, Cost Management query), gh api (GET), git, grep. Elevation must be OFF.
# Exit 0 PASS, 1 FAIL, 2 OPEN. Run IDs and timestamps come from docs/validation/wp4/runs.env; no tenant object IDs are
# stored anywhere: the identifier values the exposure scans look for are read live from Azure.
# Carried lessons: no set -e, every check tests and prints every condition it used (WP3 D-7, D-10); az has stdin closed
# and a time limit; role assignments are read per scope, never with --assignee/--all (WP4 Step 2d); job logs are read
# with --allow-escape-sequences and stripped (WP4 Step 5); a clean exposure scan counts only if the scanner first
# detects planted values (V15e).
set -uo pipefail
f=0; o=0
pass(){ echo "PASS  $1"; }; fail(){ echo "FAIL  $1"; f=$((f+1)); }; open(){ echo "OPEN  $1"; o=$((o+1)); }
R=cyberpac38/azure-enterprise-landing-zone; RULESET=28234009; MGP=/providers/Microsoft.Management/managementGroups
STATE_RG=rg-tfstate-prod-eus2-001; SA=stlztfstateprodeus2001; RUNS=docs/validation/wp4/runs.env; REG=evidence/findings-register.tsv
S20=stacks/20-alz-core; S00=stacks/00-bootstrap
# Built-in role definition IDs (public, identical in every tenant)
OWNER=8e3af657-a8ff-443c-a75c-2fe8c4bcb635; CONTRIB=b24988ac-6180-42a0-ab88-20f7382dd24c; UAA=18d7d88d-d35e-4fb5-a5c3-7773c20a72d9
READER=acdd72a7-3385-48ef-bd42-f606fba81ae7; MGC=5d58bcaf-24a5-4b20-bdb6-eed9f69fbe4c; RPC=36243c78-bf99-498c-9df9-86d9f8d28608
RBACADM=f58310d9-a9f6-439a-9e8d-f62e7b41a168
MGS="mg-alz mg-platform mg-landingzones mg-corp mg-online mg-sandbox mg-security mg-management mg-connectivity mg-identity mg-decommissioned"
SECRETS="AZURE_CLIENT_ID_APPLY AZURE_CLIENT_ID_PLAN AZURE_STATE_OWNER_OBJECT_ID AZURE_SUBSCRIPTION_ID AZURE_TENANT_ID"
GUID='[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
EMAIL='[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
PHONE='\+[0-9][0-9 ().-]{8,18}[0-9]'
TODAY=$(date -u +%F)
az(){ timeout 120 az "$@" < /dev/null; }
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
for v in S1_PR_RUN CI_APPLY_RUN S5_PR_RUN S5_PUSH_RUN S6D_PR_RUN S6D_SMOKE_RUN S6D_PUSH_RUN FIX_AT RESOURCE_TYPES PURGE_DONE_AT; do
  [ -n "${!v:-}" ] || { echo "OPEN  $RUNS has no $v"; exit 2; }; done
echo "WP4 validator  $(date -u +%FT%TZ)"
SUB=$(az account show --query id -o tsv); TID=$(az account show --query tenantId -o tsv); ME=$(az ad signed-in-user show --query id -o tsv)
[ -n "$SUB" ] && [ -n "$TID" ] && [ -n "$ME" ] || { echo "OPEN  not signed in to Azure (or Graph unreachable)"; exit 2; }
perm=$(az rest --method get --url "$MGP/mg-alz/providers/Microsoft.Authorization/permissions?api-version=2022-04-01" -o json 2>/dev/null)
if jq -e '[.value[].actions[]] | any(. == "*" or . == "Microsoft.Authorization/*" or . == "Microsoft.Authorization/roleAssignments/write")' <<<"$perm" > /dev/null 2>&1; then
  echo "OPEN  elevation is on (roleAssignments/write at mg-alz): turn it off, az account clear && az login"; exit 2; fi
idj(){ az identity show -g $STATE_RG -n "$1" -o json 2>/dev/null; }
PLAN_J=$(idj id-github-plan-prod-eus2-001); APPLY_J=$(idj id-github-apply-prod-eus2-001)
PLAN_P=$(jq -r '.principalId // empty' <<<"$PLAN_J"); APPLY_P=$(jq -r '.principalId // empty' <<<"$APPLY_J")
[ -n "$PLAN_P" ] && [ -n "$APPLY_P" ] || { echo "OPEN  cannot read the plan/apply identities"; exit 2; }
# Identifier values for the exposure scans (V15): tenant, subscription, owner object, both identities' client and object IDs.
IDF=$(mktemp); trap 'rm -f "$TMPE" "$IDF"' EXIT
printf '%s\n' "$TID" "$SUB" "$ME" "$PLAN_P" "$APPLY_P" "$(jq -r .clientId <<<"$PLAN_J")" "$(jq -r .clientId <<<"$APPLY_J")" | tr 'A-F' 'a-f' | grep -E "^$GUID$" | sort -u > "$IDF"
# Role assignments at each mg- scope (exact scope) and at the subscription, read once: "scope \t principal \t roleId \t condition"
RA=$( { for m in $MGS; do az role assignment list --scope "$MGP/$m" -o json 2>/dev/null | jq -r --arg s "$MGP/$m" --arg m "$m" \
          '.[] | select((.scope|ascii_downcase)==($s|ascii_downcase)) | [$m, .principalId, (.roleDefinitionId|split("/")|last), (.condition // "")] | @tsv'; done
        az role assignment list --scope "/subscriptions/$SUB" -o json 2>/dev/null | jq -r --arg s "/subscriptions/$SUB" \
          '.[] | select((.scope|ascii_downcase)==($s|ascii_downcase)) | ["sub", .principalId, (.roleDefinitionId|split("/")|last), (.condition // "")] | @tsv'; } )
nmg=$(cut -f1 <<<"$RA" | grep -c '^mg-' || true)
[ "$nmg" -ge 5 ] || { echo "OPEN  could read only $nmg role assignments at mg- scopes (expect >= 5): missing Reader at mg-alz?"; exit 2; }
roles(){ awk -F'\t' -v p="$1" '$2==p {print $1" "$3}' <<<"$RA" | sort | paste -sd' '; }

# V0 built-in role ID constants above = Azure's built-in definitions by name (Step 7 defect: a mistyped
# Resource Policy Contributor ID made V8 fail; constants are now proven live before any check relies on them)
bad0=""; for kv in "Owner:$OWNER" "Contributor:$CONTRIB" "User Access Administrator:$UAA" "Reader:$READER" \
  "Management Group Contributor:$MGC" "Resource Policy Contributor:$RPC" "Role Based Access Control Administrator:$RBACADM"; do
  live=$(az role definition list --name "${kv%%:*}" --query "[?roleType=='BuiltInRole'].name | [0]" -o tsv 2>/dev/null)
  [ "$live" = "${kv##*:}" ] || bad0="$bad0 ${kv%%:*}(const=${kv##*:} live=${live:-none})"; done
[ -z "$bad0" ] && pass "V0 7 built-in role ID constants = live built-in definitions" || fail "V0 built-in role ID constants:$bad0"

# V1 management group hierarchy (exact IDs and parents; mg-alz directly under Tenant Root; nothing extra)
bad=""
for pr in mg-alz:$TID mg-platform:mg-alz mg-landingzones:mg-alz mg-sandbox:mg-alz mg-decommissioned:mg-alz mg-security:mg-platform \
          mg-management:mg-platform mg-connectivity:mg-platform mg-identity:mg-platform mg-corp:mg-landingzones mg-online:mg-landingzones; do
  m=${pr%%:*}; want=${pr#*:}; got=$(az account management-group show -n "$m" -o json 2>/dev/null | jq -r '.details.parent.name // "missing"')
  [ "$got" = "$want" ] || bad="$bad $m(parent=$([ "$got" = "$TID" ] && echo TenantRoot || echo "$got"))"; done
all=$(az account management-group list -o json 2>/dev/null | jq -r --arg t "$TID" '[.[] | select(.name != $t) | .name] | sort | join(" ")')
want=$(tr ' ' '\n' <<<"$MGS" | sort | paste -sd' ')
[ -z "$bad" ] && [ "$all" = "$want" ] && pass "V1 11 management groups, exact parents, mg-alz under Tenant Root, nothing extra" \
  || fail "V1 hierarchy: wrong parents [${bad# }]; groups [$all] want [$want]"

# V2 platform subscription placement
az account management-group subscription show -n mg-management -s "$SUB" > /dev/null 2>&1 \
  && pass "V2 platform subscription is in mg-management" || fail "V2 platform subscription is not in mg-management"

# V3 policy assignments per MG = lib/alz/expected-assignments.tsv; enforcement Default; README lists every TSV row
PA=$(for m in $MGS; do az policy assignment list --scope "$MGP/$m" -o json 2>/dev/null | jq -c --arg s "$MGP/$m" --arg m "$m" \
      '.[] | select((.scope|ascii_downcase)==($s|ascii_downcase)) | {m:$m, n:.name, pid:(.identity.principalId // null), em:(.enforcementMode // "Default"), p:(.parameters // {})}'; done)
got=$(jq -r '"\(.m)\t\(.n)"' <<<"$PA" | sort); exp=$(tail -n +2 lib/alz/expected-assignments.tsv | sort)
em=$(jq -r .em <<<"$PA" | sort -u | paste -sd,)
miss=$(cut -f2 <<<"$exp" | sort -u | while read -r n; do grep -qF "$n" lib/alz/README.md || echo "$n"; done | paste -sd,)
[ "$got" = "$exp" ] && [ "$em" = Default ] && [ -z "$miss" ] \
  && pass "V3 $(wc -l <<<"$got") assignments = expected-assignments.tsv, all enforcement Default, all in lib/alz/README.md" \
  || fail "V3 assignments: diff=[$(diff <(echo "$exp") <(echo "$got") | grep '^[<>]' | paste -sd'|')] enforcement=[$em] missing-from-README=[$miss]"

# V4 policy identities: roles = allow-list, never Owner/Contributor/UAA; the 5 ALZ custom roles assigned to nobody
pids=$(jq -r 'select(.pid) | .pid' <<<"$PA" | sort -u)
ids=$(jq -r 'select(.pid) | .n' <<<"$PA" | sort | paste -sd' ')
pr=$(for p in $pids; do awk -F'\t' -v p="$p" '$2==p {print $1"\t"$3}' <<<"$RA"; done | sort)
al=$(tail -n +2 lib/alz/policy-identity-allow-list.tsv | awk -F'\t' '{print $4"\t"$1}' | sort)
priv=$(for p in $pids; do awk -F'\t' -v p="$p" -v a="$OWNER" -v b="$CONTRIB" -v c="$UAA" '$2==p && ($3==a||$3==b||$3==c)' <<<"$RA"; done | wc -l)
[ "$ids" = "Enforce-ALZ-Decomm Enforce-TLS-SSL-Q225" ] && [ "$pr" = "$al" ] && [ "$priv" = 0 ] \
  && pass "V4 identities only on Decomm and TLS; their $(wc -l <<<"$pr") roles = allow-list; no Owner/Contributor/UAA" \
  || fail "V4 identities=[$ids] roles-vs-allow-list diff=[$(diff <(echo "$al") <(echo "$pr") | grep '^[<>]' | paste -sd'|')] privileged=$priv"
cr=$(az role definition list --custom-role-only true --scope "$MGP/mg-alz" -o json 2>/dev/null | jq -r '.[].name' | sort -u)
ncr=$(grep -c . <<<"$cr" || true); used=$(for r in $cr; do awk -F'\t' -v r="$r" '$3==r' <<<"$RA"; done | wc -l)
[ "$ncr" = 5 ] && [ "$used" = 0 ] && pass "V4b 5 ALZ custom role definitions, assigned to nobody at any mg- scope or the subscription" \
  || fail "V4b custom role definitions=$ncr (expect 5), assignments using them=$used (expect 0)"

# V5 E4 resolution: the assignments whose members needed Owner/Contributor are absent, or deployed only as the R4 copy
ex=$(jq -r '.n' <<<"$PA" | grep -E '^(Deploy-MDFC-Config|Deploy-AzActivity-Log|Deploy-MCSB2-Monitoring)' | paste -sd,)
grep -q '^| E4 ' docs/validation/phase-4/README.md && [ -z "$ex" ] \
  && pass "V5 E4 rows resolved: Deploy-MDFC-Config, Deploy-AzActivity-Log, Deploy-MCSB2-Monitoring not assigned; TLS only as the R4 copy (V6)" \
  || fail "V5 E4: phase-4 README row present=$(grep -c '^| E4 ' docs/validation/phase-4/README.md); excluded assignments present=[$ex]"

# V6 TLS: SSL effects Deny; our set copy has no MySQL/PostgreSQL deploy members or their parameters
tp=$(jq -r 'select(.n=="Enforce-TLS-SSL-Q225") | "\(.p.MySQLEnableSSLEffect.value // "-") \(.p.PostgreSQLEnableSSLEffect.value // "-")"' <<<"$PA")
ts=$(az rest --method get --url "$MGP/mg-alz/providers/Microsoft.Authorization/policySetDefinitions/Enforce-EncryptTransit_20241211?api-version=2025-03-01" -o json 2>/dev/null)
dp=$(jq -r '[(.properties.parameters // {} | keys[]), (.properties.policyDefinitions[]?.policyDefinitionReferenceId // "")] | map(select(test("(MySQL|PostgreSQL)EnableSSLDeploy|Deploy.*(MySQL|PostgreSQL).*SSL";"i"))) | join(",")' <<<"$ts" 2>/dev/null)
[ "$tp" = "Deny Deny" ] && [ -n "$ts" ] && [ -z "$dp" ] \
  && pass "V6 TLS: MySQL and PostgreSQL SSL effects Deny; set copy has no deploy members or parameters" \
  || fail "V6 TLS: effects=[$tp] set-readable=$([ -n "$ts" ] && echo yes || echo no) deploy-items=[$dp]"

# V7 DP5 preflight probes (validate only; nothing is created) with a positive control
T=$(mktemp -d)
mk(){ printf '{"$schema":"https://schema.management.azure.com/schemas/2018-05-01/subscriptionDeploymentTemplate.json#","contentVersion":"1.0.0.0","resources":[{"type":"Microsoft.Resources/resourceGroups","apiVersion":"2022-09-01","name":"rg-wp4-probe-%s","location":"%s","tags":%s}]}' "$1" "$2" "$3" > "$T/$1.json"; }
TAGS='{"owner":"probe","environment":"prod","workload":"platform","cost-center":"lab","managed-by":"terraform","repository":"cyberpac38/azure-enterprise-landing-zone"}'
mk loc westeurope "$TAGS"; mk tags eastus2 '{}'; mk ctl eastus2 "$TAGS"
pv(){ az deployment sub validate -n "wp4-v7-$1" -l eastus2 -f "$T/$1.json" -o json 2>&1; }
o1=$(pv loc); r1=$?; o2=$(pv tags); r2=$?; o3=$(pv ctl); r3=$?; rm -rf "$T"
c1=$([ $r1 != 0 ] && grep -q RequestDisallowedByPolicy <<<"$o1" && grep -q Enforce-Allowed-Locs <<<"$o1" && echo refused || echo "rc=$r1")
c2=$([ $r2 != 0 ] && grep -q RequestDisallowedByPolicy <<<"$o2" && grep -q Enforce-Required-Tags <<<"$o2" && echo refused || echo "rc=$r2")
c3=$([ $r3 = 0 ] && echo accepted || echo "rc=$r3")
np=$(az group list --query "[?starts_with(name,'rg-wp4-probe')] | length(@)" -o tsv)
[ "$c1 $c2 $c3 $np" = "refused refused accepted 0" ] \
  && pass "V7 DP5: westeurope RG refused (Enforce-Allowed-Locs), untagged RG refused (Enforce-Required-Tags), tagged eastus2 control accepted, nothing created" \
  || fail "V7 DP5: location=$c1 tags=$c2 control=$c3 probe-RGs=$np"

# V8 apply identity: mg-alz MG Contributor + Resource Policy Contributor + conditioned RBAC Admin; subscription Contributor only
ar=$(roles "$APPLY_P"); want=$(printf '%s\n' "mg-alz $MGC" "mg-alz $RPC" "mg-alz $RBACADM" "sub $CONTRIB" | sort | paste -sd' ')
cond=$(awk -F'\t' -v p="$APPLY_P" -v r="$RBACADM" '$2==p && $3==r {print $4}' <<<"$RA")
cids=$(grep -oE "$GUID" <<<"$cond" | tr 'A-F' 'a-f' | sort -u | paste -sd' '); alids=$(tail -n +2 lib/alz/policy-identity-allow-list.tsv | cut -f1 | sort -u | paste -sd' ')
cpt=$(grep -c "PrincipalType\] ForAnyOfAnyValues:StringEqualsIgnoreCase {'ServicePrincipal'}" <<<"$cond" || true)
[ "$ar" = "$want" ] && [ "$cids" = "$alids" ] && [ "$cpt" = 1 ] \
  && pass "V8 apply identity: exactly MG Contributor, Resource Policy Contributor, RBAC Admin (condition = the 5 allow-list IDs, ServicePrincipal only) at mg-alz; Contributor at the subscription" \
  || fail "V8 apply identity roles=[$ar] want=[$want]; condition IDs=[$cids] want=[$alids]; principalType clause=$cpt"

# V9 plan identity: Reader at mg-alz and the subscription; Storage Blob Data Reader on state only
pl=$(roles "$PLAN_P"); want=$(printf '%s\n' "mg-alz $READER" "sub $READER" | sort | paste -sd' ')
SA_ID=$(az storage account show -g $STATE_RG -n $SA --query id -o tsv 2>/dev/null)
sr=$(az role assignment list --scope "$SA_ID" -o json 2>/dev/null | jq -r --arg p "$PLAN_P" --arg s "$SA_ID" '[.[] | select(.principalId==$p and (.scope|ascii_downcase)==($s|ascii_downcase)) | .roleDefinitionName] | sort | join(",")')
[ "$pl" = "$want" ] && [ "$sr" = "Storage Blob Data Reader" ] \
  && pass "V9 plan identity: Reader at mg-alz and the subscription, Storage Blob Data Reader on the state account" \
  || fail "V9 plan identity roles=[$pl] want=[$want]; state account=[$sr]"

# V10 nothing at / or Tenant Root (all principals, read as assignments inherited by the subscription); owner least privilege
inh=$(az role assignment list --scope "/subscriptions/$SUB" --include-inherited -o json 2>/dev/null)
rc=$?; top=$(jq -r --arg t "$MGP/$TID" '[.[] | select(.scope=="/" or ((.scope|ascii_downcase)==($t|ascii_downcase)))] | length' <<<"$inh" 2>/dev/null)
nin=$(jq 'length' <<<"$inh" 2>/dev/null)
[ $rc = 0 ] && [ "${nin:-0}" -gt 0 ] && [ "$top" = 0 ] \
  && pass "V10 no role assignment at / or on the Tenant Root group (any principal; $nin assignments read)" \
  || fail "V10 at / or Tenant Root: $top (read rc=$rc, assignments read=${nin:-0})"
me=$(roles "$ME"); mo=$(awk -F'\t' -v p="$ME" -v o="$OWNER" '$2==p && $3==o && $1=="sub"' <<<"$RA" | wc -l)
mm=$(awk -F'\t' -v p="$ME" '$2==p && $1 ~ /^mg-/ {print $1" "$3}' <<<"$RA" | paste -sd' ')
[ "$mm" = "mg-alz $READER" ] && [ "$mo" = 1 ] \
  && pass "V10b owner: Reader only at mg-alz (no Owner on any mg- group); exactly 1 Owner on the subscription" \
  || fail "V10b owner at mg- scopes=[$mm] want [mg-alz Reader]; Owner rows on subscription=$mo (want 1)"

# V11 CI evidence (run, job and step conclusions survive log deletion)
declare -A M J
for k in S1_PR_RUN CI_APPLY_RUN S5_PR_RUN S5_PUSH_RUN S6D_PR_RUN S6D_SMOKE_RUN S6D_PUSH_RUN; do id=${!k}
  M[$k]=$(ghj "repos/$R/actions/runs/$id" | jq -c '{event,conclusion,path,head_branch,created_at,run_attempt}')
  J[$k]=$(ghj "repos/$R/actions/runs/$id/attempts/$(jq -r '.run_attempt // 1' <<<"${M[$k]:-{\}}")/jobs?per_page=100" | jq -c '[.jobs[] | {name,conclusion,steps:[.steps[]? | {name,conclusion}]}]'); done
fm(){ jq -r "$2" <<<"${M[$1]:-{\}}" 2>/dev/null; }
jc(){ jq -r --arg j "$2" '[.[] | select(.name==$j) | .conclusion] | if length==1 then .[0] else "n=\(length)" end' <<<"${J[$1]:-[]}" 2>/dev/null; }
sc(){ jq -r --arg j "$2" --arg s "$3" '[.[] | select(.name==$j) | .steps[] | select(.name==$s) | .conclusion] | if length==1 then .[0] else "n=\(length)" end' <<<"${J[$1]:-[]}" 2>/dev/null; }
CMP='Plan on main and compare with the reviewed plan'; APL='Apply the compared plan'; WF=.github/workflows/terraform-ci.yml
x="$(fm S1_PR_RUN .event) $(fm S1_PR_RUN .conclusion) $(jc S1_PR_RUN 'plan (20-alz-core)')"
[ "$x" = "pull_request success success" ] && pass "V11 PR #17 plan run $S1_PR_RUN: plan (20-alz-core) success" || fail "V11 PR #17 run $S1_PR_RUN: event/conclusion/plan-job = $x"
x="$(fm CI_APPLY_RUN .event) $(fm CI_APPLY_RUN .head_branch) $(fm CI_APPLY_RUN .conclusion) $(sc CI_APPLY_RUN 'apply (20-alz-core)' "$CMP") $(sc CI_APPLY_RUN 'apply (20-alz-core)' "$APL")"
[ "$x" = "push main success success success" ] && pass "V11 CI apply run $CI_APPLY_RUN: 20-alz-core compared and applied by the pipeline (Step 2d)" || fail "V11 CI apply run $CI_APPLY_RUN: $x"
x="$(fm S5_PR_RUN .event) $(fm S5_PR_RUN .conclusion) $(jc S5_PR_RUN 'plan (00-bootstrap)') $(jc S5_PR_RUN 'plan (10-management)') $(jc S5_PR_RUN 'plan (20-alz-core)')"
[ "$x" = "pull_request success success success success" ] && pass "V11 takeover PR run $S5_PR_RUN: all 3 plans by the plan identity" || fail "V11 takeover PR run $S5_PR_RUN: $x"
for k in S5_PUSH_RUN S6D_PUSH_RUN; do
  x="$(fm $k .event) $(fm $k .head_branch) $(fm $k .conclusion) $(fm $k .path)"
  for s in 10-management 20-alz-core; do x="$x $(sc $k "apply ($s)" "$CMP")/$(sc $k "apply ($s)" "$APL")"; done
  [ "$x" = "push main success $WF success/skipped success/skipped" ] && pass "V11 $k ${!k}: approved applies compared, apply step skipped (no-op)" || fail "V11 $k ${!k}: $x"; done
x="$(fm S6D_SMOKE_RUN .conclusion) $(jc S6D_SMOKE_RUN 'V6 plan identity login + V5a cannot write state') $(jc S6D_SMOKE_RUN 'V7 apply identity must be refused on a PR')"
[ "$x" = "success success success" ] && pass "V11 oidc-smoke $S6D_SMOKE_RUN with secrets: V5a/V6 and V7 pass" || fail "V11 oidc-smoke $S6D_SMOKE_RUN: $x"

# V12 WP1-WP3 controls intact
n=$(az resource list -g $STATE_RG --query "length(@)" -o tsv); lk=$(az lock list -g $STATE_RG --query "[?level=='CanNotDelete'] | length(@)" -o tsv)
[ "$n" = 3 ] && [ "$lk" = 1 ] && pass "V12 $STATE_RG: 3 resources, CanNotDelete lock" || fail "V12 $STATE_RG: $n resources, $lk locks"
rs=$(ghj "repos/$R/rulesets/$RULESET")
[ "$(jq -r '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[].context] | index("ci-result") != null' <<<"$rs")" = true ] \
  && [ "$(jq '.bypass_actors | length' <<<"$rs")" = 0 ] && [ "$(jq -r .enforcement <<<"$rs")" = active ] \
  && pass "V12 protect-main: ci-result required, active, no bypass actors" || fail "V12 ruleset changed"
env=$(ghj "repos/$R/environments/production"); pol=$(ghj "repos/$R/environments/production/deployment-branch-policies" | jq -r '[.branch_policies[].name] | join(",")')
[ "$(jq '[.protection_rules[]? | select(.type=="required_reviewers")] | length' <<<"$env")" -ge 1 ] && [ "$pol" = main ] \
  && pass "V12 production: required reviewer, main only" || fail "V12 production environment (branch policies: $pol)"
b=$(az consumption budget list -o json 2>/dev/null | jq -r '[.[] | select(.name=="LandingZone-Lab") | ((.amount|tonumber)==25 and (.notifications|length)==4)] | if length==1 then .[0] else "missing" end')
[ "$b" = true ] && pass "V12 budget LandingZone-Lab US\$25 with 4 notifications" || fail "V12 budget: '$b'"
t=$(az resource list -g rg-mgmt-prod-eus2-001 --query "[].type" -o tsv | sort | paste -sd,)
[ "$t" = Microsoft.OperationalInsights/workspaces ] && pass "V12 rg-mgmt-prod-eus2-001 holds only the workspace" || fail "V12 rg-mgmt-prod-eus2-001: $t"
sh=$(grep -cE '^\s+shell: bash$' $WF)
[ "$sh" = 3 ] && pass "V12d terraform-ci: static, plan and apply run under explicit bash (pipefail; WP4 fail-open fix)" || fail "V12d explicit 'shell: bash' count=$sh (want 3)"

# V13 cost: resources = baseline; Defender plans = baseline (2 built-in Standard, rest Free); Defender cost 0 this month
rt=$(az resource list -o json 2>/dev/null | jq -r '[.[].type] | sort | join(",")')
[ "$rt" = "$RESOURCE_TYPES" ] && pass "V13 subscription resource types = baseline ($(tr ',' '\n' <<<"$rt" | grep -c .))" || fail "V13 resource types changed: [$rt] baseline [$RESOURCE_TYPES]"
ns=$(az rest --method get --url "/subscriptions/$SUB/providers/Microsoft.Security/pricings?api-version=2024-01-01" -o json 2>/dev/null | jq -r '[.value[] | select(.properties.pricingTier != "Free") | .name] | sort | join(",")')
[ "$ns" = "Discovery,FoundationalCspm" ] && pass "V13 Defender plans: only the built-in Discovery and FoundationalCspm are Standard" || fail "V13 Defender plans not Free: [$ns]"
q='{"type":"ActualCost","timeframe":"MonthToDate","dataset":{"granularity":"None","aggregation":{"c":{"name":"Cost","function":"Sum"}},"grouping":[{"type":"Dimension","name":"ServiceName"}]}}'
cq=""; for i in 1 2 3; do cq=$(az rest --method post --url "/subscriptions/$SUB/providers/Microsoft.CostManagement/query?api-version=2023-03-01" --body "$q" -o json 2>/dev/null) && break; sleep $((i*10)); done
if [ -z "$cq" ]; then open "V13 Cost Management query failed (throttled or unavailable); Defender cost not verified"
else dc=$(jq -r '[.properties.rows[] | select((.[1]|tostring)|test("Defender|Security Center";"i")) | .[0]] | add // 0' <<<"$cq")
  awk -v c="$dc" 'BEGIN{exit !(c+0==0)}' && pass "V13 Defender cost month-to-date: 0" || fail "V13 Defender cost month-to-date: $dc"; fi

# V14 static pins, providers, evidence GUID hygiene
p1=$(grep -c 'avm-ptn-alz.git?ref=7a958bfded6e3cce6c0b09ede8b9a2575d629353"' $S20/main.tf); p2=$(grep -c 'version = "= 0.22.1"' $S20/versions.tf)
p3=$(grep -cE 'ref *= *"2026\.04\.2"' $S20/versions.tf); p4=$(grep -c 'hashicorp/azurerm' $S20/versions.tf)
[ "$p1 $p2 $p3 $p4" = "1 1 1 0" ] && pass "V14 pins: avm-ptn-alz commit of v0.23.0, Azure/alz = 0.22.1, library platform/alz@2026.04.2; no azurerm in 20-alz-core" \
  || fail "V14 pins: module=$p1 alz=$p2 library=$p3 azurerm=$p4 (want 1 1 1 0)"
okg=$(printf '%s\n' $OWNER $CONTRIB $UAA $READER $MGC $RPC $RBACADM $(tail -n +2 lib/alz/policy-identity-allow-list.tsv | cut -f1) | tr 'A-F' 'a-f')
g=$(grep -rhoE "$GUID" docs/validation/wp4/ evidence/ 2>/dev/null | tr 'A-F' 'a-f' | sort -u | grep -vxFf <(echo "$okg") | wc -l)
[ "$g" = 0 ] && pass "V14 no GUIDs other than built-in role IDs in docs/validation/wp4/ and evidence/" || fail "V14 $g non-built-in GUIDs in docs/validation/wp4/ or evidence/"

# V15 exposure controls (ADR-0004, WP4-LL-001)
sl=$(ghj "repos/$R/actions/secrets" | jq -r '[.secrets[].name] | sort | join(" ")'); es=$(ghj "repos/$R/environments/production/secrets" | jq -r '.total_count')
vl=$(ghj "repos/$R/actions/variables" | jq -r '[.variables[].name] | sort | join(" ")'); tv=$(ghj "repos/$R/actions/variables/TAG_OWNER" | jq -r '.value')
tvx=$(printf '%s' "$tv" | grep -cE "$EMAIL|$PHONE" || true)
[ "$sl" = "$SECRETS" ] && [ "$es" = 0 ] && [ "$vl" = TAG_OWNER ] && [ "$tvx" = 0 ] \
  && pass "V15a secrets = exactly the 5 identifiers (no credentials, none in production); variables = TAG_OWNER, not an email or phone" \
  || fail "V15a secrets=[$sl] env-secrets=$es variables=[$vl] TAG_OWNER email/phone=$tvx"
wv=$(grep -hoE 'vars\.[A-Z_]+' .github/workflows/*.yml | sort -u | paste -sd' '); ws=$(grep -hoE 'secrets\.[A-Z_]+' .github/workflows/*.yml | sed 's/secrets\.//' | sort -u | grep -vxF -f <(tr ' ' '\n' <<<"$SECRETS") | paste -sd' ')
cs=$(grep -rlE 'client_secret|ARM_CLIENT_SECRET|ARM_CLIENT_CERTIFICATE|AccountKey=' .github/ 2>/dev/null | paste -sd' ')
[ "$wv" = vars.TAG_OWNER ] && [ -z "$ws" ] && [ -z "$cs" ] \
  && pass "V15b workflows: identifiers only from the 5 secrets, only TAG_OWNER from variables, no credential inputs" \
  || fail "V15b workflows: variables used=[$wv] other secrets=[$ws] credential patterns in=[$cs]"
fs=$(git ls-files -z | xargs -0 cat 2>/dev/null | exposure "$IDF")
[ "$fs" = "ids=0 emails=0 phones=0" ] && pass "V15c tracked files ($(git ls-files | wc -l)): no identifier value, email or phone" || fail "V15c tracked files: $fs"
# V15e positive control first: the scanner must find planted values, including through ANSI escapes
PC=$(mktemp); printf '%s\n' "00000000-1111-2222-3333-44444444abcd" > "$PC"
smp=$(printf '\033[36mid 00000000-1111-2222-3333-44444444ABCD\033[0m mail %s%s%s phone %s%s\n' "probe.user" "@" "example.net" "+1-555-" "555-0100" | noesc)
pc=$(exposure "$PC" <<<"$smp"); rm -f "$PC"
[ "$pc" = "ids=1 emails=1 phones=1" ] && pass "V15e scanner positive control: planted identifier, email and phone all detected" || fail "V15e scanner positive control: $pc (want ids=1 emails=1 phones=1); V15c/V15d results are not trustworthy"
fe=$(date -u -d "$FIX_AT" +%s 2>/dev/null || echo 0); nr=0; nj=0; hits=""; unread=0
for wf in terraform-ci.yml oidc-smoke.yml; do
  for r in $(ghj "repos/$R/actions/workflows/$wf/runs?per_page=100&status=completed" | jq -r --argjson e "$fe" '.workflow_runs[] | select((.created_at|fromdateiso8601) >= $e) | .id'); do
    nr=$((nr+1))
    for j in $(ghj "repos/$R/actions/runs/$r/jobs?per_page=100" | jq -r '.jobs[] | select(.conclusion != "skipped") | .id'); do
      nj=$((nj+1)); l=$(joblog "$j") || { unread=$((unread+1)); continue; }
      x=$(exposure "$IDF" <<<"$l"); [ "$x" = "ids=0 emails=0 phones=0" ] || hits="$hits run $r job $j: $x;"; done; done; done
if [ -n "$hits" ]; then fail "V15d job logs since the fix ($FIX_AT):$hits"
elif [ "$unread" != 0 ] || [ "$nj" = 0 ]; then open "V15d $unread of $nj job logs unreadable (runs since fix: $nr)"
else pass "V15d $nj job logs in $nr runs since the fix ($FIX_AT): no identifier, email or phone"; fi
pre=$(for wf in terraform-ci.yml oidc-smoke.yml; do gh api --paginate "repos/$R/actions/workflows/$wf/runs?per_page=100" --jq ".workflow_runs[] | select((.created_at|fromdateiso8601) < $fe) | .id" 2>/dev/null; done | sort -n)
smpl=$( (head -3 <<<"$pre"; tail -3 <<<"$pre") | grep . | sort -u ); kept=0; dirty=""
for r in $smpl; do gh api "repos/$R/actions/runs/$r/logs" > /dev/null 2>&1 || continue; kept=$((kept+1))  # logs kept: must scan clean
  for j in $(ghj "repos/$R/actions/runs/$r/jobs?per_page=100" | jq -r '.jobs[] | select(.conclusion != "skipped") | .id'); do
    l=$(joblog "$j") || { dirty="$dirty $r/$j:unreadable"; continue; }
    x=$(exposure "$IDF" <<<"$l"); [ "$x" = "ids=0 emails=0 phones=0" ] || dirty="$dirty $r/$j:$x"; done; done
if [ "$PURGE_DONE_AT" = pending ]; then open "V15f pre-fix logs not purged yet ($(grep -c . <<<"$pre") runs before $FIX_AT; WP4-LL-001 C6)"
elif [ -z "$dirty" ]; then pass "V15f pre-fix logs purged $PURGE_DONE_AT (sample of $(wc -w <<<"$smpl") oldest/newest pre-fix runs: $kept kept logs, all clean)"
else fail "V15f pre-fix runs whose remaining logs expose data:$dirty"; fi

# V16 findings register (Findings Must Become Controls)
resolve(){ local ref k v ok=0; IFS=';' read -ra refs <<<"$1"; [ ${#refs[@]} -gt 0 ] || return 1
  for ref in "${refs[@]}"; do ref=$(sed 's/^ *//; s/ *$//' <<<"$ref"); k=${ref%%:*}; v=${ref#*:}
    case "$k" in
      validator) grep -qE "^# ${v##*:} |\"${v##*:} " "scripts/${v%%:*}-validate.sh" 2>/dev/null || return 1;;
      adr) compgen -G "docs/adr/${v}-*.md" > /dev/null || return 1;;
      test) [ -f "$v" ] || return 1;;
      file) [ -f "${v%%#*}" ] && grep -qF -- "${v#*#}" "${v%%#*}" || return 1;;
      *) return 1;; esac; ok=1; done; [ $ok = 1 ]; }
if [ ! -f "$REG" ]; then fail "V16 $REG missing"; else
  H=$(head -1 "$REG"); WANTH=$'id\ttitle\tsource\ttype\tstatus\tcontrol_type\tcontrol_ref\tprevention_control\tdetection_method\towner\treview_date\texpiry_date\tclosure_criteria\taccepted\tnot_accepted\tboundary\texpansion_control'
  if [ "$H" != "$WANTH" ]; then fail "V16 register header differs from the required columns"; else
    nrow=0; probs=""
    while IFS=$'\037' read -r id title src typ st ct cref prev det own rev exp clo acc nacc bnd expc; do
      nrow=$((nrow+1)); p=""
      for fld in id title src typ st ct prev det own clo; do [ -n "${!fld}" ] || p="$p missing:$fld"; done
      [[ "$st" =~ ^(closed|accepted|planned)$ ]] || p="$p status=$st"
      [[ "$ct" =~ ^[1-9](,[1-9])*$ ]] || p="$p control_type=$ct"
      resolve "$prev" || p="$p prevention_control-unresolved"
      [ -z "$cref" ] || resolve "$cref" || p="$p control_ref-unresolved"
      [ "$prev" != "$det" ] || p="$p prevention=detection"
      if [ "$st" != closed ]; then [[ "$rev" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && [[ ! "$rev" < "$TODAY" ]] || p="$p review_date=$rev(lapsed-or-missing)"; fi
      [ -z "$exp" ] || [[ ! "$exp" < "$TODAY" ]] || p="$p expired=$exp"
      if [ "$st" = accepted ]; then for fld in acc nacc bnd expc; do [ -n "${!fld}" ] || p="$p missing:$fld"; done
        resolve "$expc" || p="$p expansion_control-unresolved"; fi
      [ -z "$p" ] || probs="$probs $id:$p;"
    done < <(tail -n +2 "$REG" | tr '\t' '\037')  # \037: a non-whitespace separator, so empty fields do not collapse
    [ -z "$probs" ] && [ "$nrow" -gt 0 ] && pass "V16 findings register: $nrow findings, every one with a resolvable prevention control; accepted risks bounded; no lapsed review or expiry" \
      || fail "V16 findings register ($nrow rows):$probs"
  fi
fi

echo "----"
[ $f -gt 0 ] && { echo "RESULT: FAIL ($f fail, $o open)"; exit 1; }
[ $o -gt 0 ] && { echo "RESULT: OPEN ($o open)"; exit 2; }
echo "RESULT: PASS"
