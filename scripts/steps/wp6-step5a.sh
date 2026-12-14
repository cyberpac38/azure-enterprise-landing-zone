#!/usr/bin/env bash
# WP6 Step 5a: READ-ONLY preflight for placing subscription 2 in mg-online (owner decisions 2026-12-14: S5-1 A, S5-2 A,
# S5-3 A, S5-4 A). Measures before any Step 5 code is written:
#   A1 subscription 2 is still directly under the Tenant Root group (the move's current-parent write is waived there)
#   A2 own-scope roles on subscription 2 = the Step 4 state: owner Owner, plan Reader, apply Contributor + conditioned
#      RBAC Administrator (condition 2.0); no other principal; nothing inherited
#   A3 the apply identity holds Management Group Contributor at mg-alz (target-group write for the move, inherited)
#   A4 mg-online exists under mg-landingzones, has no subscription and no policy assignment of its own
#   A5 effective policy set at mg-online by name = 13 (3 Tenant Root sys.*, 5 mg-alz, 5 mg-landingzones); on subscription 2
#      after the move this becomes 14 with SecurityCenterBuiltIn
#   A6 CALIBRATION (S5-1): on subscription 1, a subscription-scope preflight of a template that creates a resource group and
#      deploys a NESTED VNet into it: subnet without NSG REFUSED by Deny-Subnet-Without-Nsg; same with an NSG ACCEPTED;
#      nothing created. PASS = nested preflight evaluates policy (method A usable on sub 2). Otherwise OPEN -> method B.
#   A7 Enforce-TLS-SSL-Q225 storage members and their resolved effects (decides whether a TLS probe is meaningful)
#   A8 subscription 2 holds 0 resources; platform-validate on main PASS (baseline)
# Ran 2026-12-14 17:50Z: STEP5A_DONE. Repository copy: A8b output labels corrected (FAIL/OPEN count, then P25 lines).
# Usage (from ~/src/azure-enterprise-landing-zone): bash ~/wp6-step5a.sh; echo "exit=$?"   Exit 0 all PASS, 2 OPEN, 1 STOP/FAIL.
# Files: creates ~/wp6-step5a.txt (this output, masked) and ~/wp6-s5a-validate.txt (platform-validate output, masked).
# Modifies/deletes nothing in the repository. Azure: GET reads, one read-only POST (management-group entities) and
# `az deployment sub validate` preflight on subscription 1 (validate only: nothing is created; checked after). GitHub: none.
# Rollback: none needed. Cost: none. Security: output masked at the outermost pipe for GUIDs, emails, phones (F-026, F-035);
# subscription 2's ID is looked up by name and never printed; roles print as names.
set -uo pipefail
if [ -z "${WP6_S5A_INNER:-}" ]; then
  WP6_S5A_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step5a.txt"
  exit "${PIPESTATUS[0]}"
fi
BASE=1aebdef; NAME=sub-lz-online-prod-001; RG=rg-tfstate-prod-eus2-001
MGP=/providers/Microsoft.Management/managementGroups
WANT13="Audit-ResourceRGLocation Deny-Classic-Resources Deny-IP-forwarding Deny-MgmtPorts-Internet Deny-Storage-http Deny-Subnet-Without-Nsg Deny-UnmanagedDisk Enforce-Allowed-Locs Enforce-Required-Tags Enforce-TLS-SSL-Q225 sys.blockwesteurope sys.mfa-delete sys.mfa-write"
o=0; f=0
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 180 az "$@" < /dev/null; }
res(){ echo "  $1: $2"; case "$2" in PASS) ;; FAIL) f=$((f+1));; *) o=$((o+1));; esac; }

echo "== 0 preconditions"
[ -f stacks/20-alz-core/main.tf ] && [ -x scripts/platform-validate.sh -o -f scripts/platform-validate.sh ] || stop "run from the repository root"
[ -z "$(git status --porcelain)" ] || stop "working tree not clean"
git fetch -q origin && [ "$(git rev-parse --short=7 origin/main)" = $BASE ] && [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || stop "local HEAD and origin/main must both be $BASE (git switch main && git pull)"
az account show > /dev/null 2>&1 || stop "not signed in (az login)"
perm=$(az rest --method get --url "$MGP/mg-alz/providers/Microsoft.Authorization/permissions?api-version=2022-04-01" -o json) || stop "cannot read permissions at mg-alz"
jq -e '[.value[].actions[]] | any(. == "*" or . == "Microsoft.Authorization/*" or . == "Microsoft.Authorization/roleAssignments/write")' <<<"$perm" > /dev/null && stop "elevation is on; turn it off"
SUB1=$(az account show --query id -o tsv); TID=$(az account show --query tenantId -o tsv); ME=$(az ad signed-in-user show --query id -o tsv)
SUB2=$(az account list --all --refresh -o json | jq -r --arg n "$NAME" '[.[] | select(.name == $n)] | if length == 1 then .[0].id else empty end')
[ -n "$SUB1" ] && [ -n "$TID" ] && [ -n "$ME" ] && [ -n "$SUB2" ] || stop "cannot read subscription 1, tenant, the signed-in user, or exactly one $NAME"
[ "$SUB1" != "$SUB2" ] || stop "default subscription is subscription 2; az account set to subscription 1"
PLAN_P=$(az identity show -g $RG -n id-github-plan-prod-eus2-001 --query principalId -o tsv)
APPLY_P=$(az identity show -g $RG -n id-github-apply-prod-eus2-001 --query principalId -o tsv)
[ -n "$PLAN_P" ] && [ -n "$APPLY_P" ] || stop "cannot read the plan/apply identities"
echo "  main $BASE; elevation off; tree clean; default subscription = subscription 1; subscription 2 found once by name; both identities read"

echo "== A1 subscription 2 parent"
if az account management-group subscription show -n "$TID" -s "$SUB2" > /dev/null 2>&1; then par=root
elif az account management-group subscription show -n mg-online -s "$SUB2" > /dev/null 2>&1; then par=mg-online
else pid=$(az rest --method post --url "/providers/Microsoft.Management/getEntities?api-version=2021-04-01" -o json 2>/dev/null | jq -r --arg s "$SUB2" '.value[]? | select(.name == $s) | .properties.parent.id // empty')
  case "$pid" in "") par=unreadable;; */"$TID") par=root;; *) par=${pid##*/};; esac; fi
echo "  parent=$par"
case "$par" in root) res "A1 subscription 2 is directly under the Tenant Root group" PASS;; unreadable) res "A1 parent not readable" OPEN;; *) res "A1 subscription 2 parent=$par (want root)" FAIL;; esac

echo "== A2 own-scope role assignments on subscription 2 (Step 4 state)"
ra=$(az role assignment list --scope "/subscriptions/$SUB2" --include-inherited -o json 2>/dev/null)
if [ -z "$ra" ]; then res "A2 role assignments not readable" OPEN
else
  own=$(jq -c --arg s "/subscriptions/$SUB2" '[.[] | select((.scope|ascii_downcase) == ($s|ascii_downcase))]' <<<"$ra")
  rl(){ jq -r --arg p "$1" '[.[] | select(.principalId == $p) | .roleDefinitionName] | sort | join(",")' <<<"$own"; }
  ro=$(rl "$ME"); rp=$(rl "$PLAN_P"); rapp=$(rl "$APPLY_P")
  oth=$(jq --arg a "$ME" --arg b "$PLAN_P" --arg c "$APPLY_P" '[.[] | select(.principalId != $a and .principalId != $b and .principalId != $c)] | length' <<<"$own")
  inh=$(( $(jq length <<<"$ra") - $(jq length <<<"$own") ))
  cv=$(jq -r --arg p "$APPLY_P" '[.[] | select(.principalId == $p and .roleDefinitionName == "Role Based Access Control Administrator")][0].conditionVersion // "none"' <<<"$own")
  echo "  owner=[$ro] plan=[$rp] apply=[$rapp] (RBAC Administrator condition version $cv) other principals=$oth inherited=$inh"
  [ "$ro" = Owner ] && [ "$rp" = Reader ] && [ "$rapp" = "Contributor,Role Based Access Control Administrator" ] && [ "$cv" = 2.0 ] && [ "$oth" = 0 ] && [ "$inh" = 0 ] \
    && res "A2 Step 4 state exact; the temporary grant is conditioned (D-2 is what the 5b apply tests)" PASS || res "A2 roles on subscription 2 differ from the Step 4 state" FAIL
fi

echo "== A3 apply identity at mg-alz"
rm_=$(az role assignment list --scope "$MGP/mg-alz" -o json 2>/dev/null | jq -r --arg p "$APPLY_P" '[.[] | select(.principalId == $p and (.scope|endswith("/mg-alz"))) | .roleDefinitionName] | sort | join(",")')
echo "  apply identity roles at mg-alz: [${rm_}]"
grep -q "Management Group Contributor" <<<"$rm_" && res "A3 Management Group Contributor at mg-alz (inherited at mg-online = target write)" PASS || res "A3 no Management Group Contributor at mg-alz" FAIL

echo "== A4 mg-online"
mg=$(az account management-group show -n mg-online -e -o json 2>/dev/null)
if [ -z "$mg" ]; then res "A4 mg-online not readable" OPEN
else
  mpar=$(jq -r '.details.parent.name // "none"' <<<"$mg"); mch=$(jq '[.children // [] | .[]] | length' <<<"$mg")
  mpa=$(az rest --method get --url "$MGP/mg-online/providers/Microsoft.Authorization/policyAssignments?api-version=2023-04-01&\$filter=atScope()" -o json 2>/dev/null)
  mown=$(jq -r '[.value[] | select(.properties.scope | ascii_downcase | endswith("/mg-online")) | .name] | length' <<<"${mpa:-{\"value\":[]\}}")
  echo "  parent=$mpar children=$mch own policy assignments=$mown"
  [ "$mpar" = mg-landingzones ] && [ "$mch" = 0 ] && [ "$mown" = 0 ] && [ -n "$mpa" ] && res "A4 mg-online under mg-landingzones, empty, no own assignment" PASS || res "A4 mg-online differs" FAIL
fi

echo "== A5 effective policy set at mg-online by name"
if [ -z "${mpa:-}" ]; then res "A5 not readable" OPEN
else
  got=$(jq -r '[.value[].name] | sort | join(" ")' <<<"$mpa")
  jq -r '.value[] | "  \(.name)  from \(.properties.scope | split("/") | last | if test("^[0-9a-fA-F-]{36}$") then "TenantRoot" else . end)"' <<<"$mpa" | sort
  [ "$got" = "$(tr ' ' '\n' <<<"$WANT13" | sort | paste -sd' ')" ] && res "A5 13 effective assignments by name (sub 2 after the move: these + SecurityCenterBuiltIn = 14)" PASS \
    || res "A5 effective set differs: got [$got]" FAIL
fi

echo "== A6 CALIBRATION on subscription 1: does a subscription-scope preflight evaluate policy on a NESTED deployment?"
T=$(mktemp -d); CRG=rg-platform-probe-s5a
TAGS='{"owner":"probe","environment":"prod","workload":"platform","cost-center":"lab","managed-by":"terraform","repository":"cyberpac38/azure-enterprise-landing-zone"}'
nested(){ # $1 = inner resources JSON
  printf '{"$schema":"https://schema.management.azure.com/schemas/2018-05-01/subscriptionDeploymentTemplate.json#","contentVersion":"1.0.0.0","resources":[{"type":"Microsoft.Resources/resourceGroups","apiVersion":"2022-09-01","name":"%s","location":"eastus2","tags":%s},{"type":"Microsoft.Resources/deployments","apiVersion":"2022-09-01","name":"probe-inner","resourceGroup":"%s","dependsOn":["[subscriptionResourceId('"'"'Microsoft.Resources/resourceGroups'"'"','"'"'%s'"'"')]"],"properties":{"mode":"Incremental","expressionEvaluationOptions":{"scope":"inner"},"template":{"$schema":"https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#","contentVersion":"1.0.0.0","resources":%s}}}]}' "$CRG" "$TAGS" "$CRG" "$CRG" "$1"; }
NSGR='{"type":"Microsoft.Network/networkSecurityGroups","apiVersion":"2024-05-01","name":"nsg-platform-probe","location":"eastus2","tags":'"$TAGS"',"properties":{}}'
VN(){ printf '{"type":"Microsoft.Network/virtualNetworks","apiVersion":"2024-05-01","name":"vnet-platform-probe","location":"eastus2","tags":%s,%s"properties":{"addressSpace":{"addressPrefixes":["10.250.0.0/24"]},"subnets":[{"name":"snet-probe","properties":%s}]}}' "$TAGS" "$1" "$2"; }
nested "[$(VN '' '{"addressPrefix":"10.250.0.0/26"}')]" > "$T/nonsg.json"
nested "[$NSGR,$(VN '"dependsOn":["[resourceId('"'"'Microsoft.Network/networkSecurityGroups'"'"','"'"'nsg-platform-probe'"'"')]"],' '{"addressPrefix":"10.250.0.0/26","networkSecurityGroup":{"id":"[resourceId('"'"'Microsoft.Network/networkSecurityGroups'"'"','"'"'nsg-platform-probe'"'"')]"}}')]" > "$T/nsg.json"
jq -e . "$T/nonsg.json" "$T/nsg.json" > /dev/null 2>&1 || { rm -rf "$T"; stop "probe templates are not valid JSON (script defect)"; }
sv(){ az deployment sub validate --subscription "$SUB1" -n "wp6-s5a-$1" -l eastus2 -f "$T/$1.json" -o json 2>&1; }
o1=$(sv nonsg); r1=$?; o2=$(sv nsg); r2=$?; rm -rf "$T"
c1=$([ $r1 != 0 ] && grep -q RequestDisallowedByPolicy <<<"$o1" && grep -q Deny-Subnet-Without-Nsg <<<"$o1" && echo refused || echo "rc=$r1")
c2=$([ $r2 = 0 ] && echo accepted || echo "rc=$r2")
ex=$(az group exists -n $CRG --subscription "$SUB1")
echo "  nested subnet without NSG: $c1"; [ "$c1" = refused ] || echo "    error codes: $(grep -oE '"code": *"[A-Za-z]+"' <<<"$o1" | sort -u | paste -sd' ')"
echo "  nested subnet with NSG (positive control): $c2"; [ "$c2" = accepted ] || echo "    error codes: $(grep -oE '"code": *"[A-Za-z]+"' <<<"$o2" | sort -u | paste -sd' ')"
echo "  probe resource group exists afterwards: $ex"
if [ "$c1 $c2 $ex" = "refused accepted false" ]; then res "A6 nested preflight evaluates policy: refused + accepted, nothing created (S5-1 method A usable)" PASS
elif [ "$ex" != false ]; then res "A6 probe resource group exists after a validate-only run" FAIL
else res "A6 nested preflight did not prove policy evaluation (S5-1 falls back to method B)" OPEN; fi

echo "== A7 Enforce-TLS-SSL-Q225 storage members (decides the TLS probe)"
asg=$(az rest --method get --url "$MGP/mg-landingzones/providers/Microsoft.Authorization/policyAssignments/Enforce-TLS-SSL-Q225?api-version=2023-04-01" -o json 2>/dev/null)
sid=$(jq -r '.properties.policyDefinitionId // empty' <<<"${asg:-{\}}")
set_=$([ -n "$sid" ] && az rest --method get --url "$sid?api-version=2023-04-01" -o json 2>/dev/null)
if [ -z "$set_" ]; then res "A7 assignment or set definition not readable" OPEN
else
  nst=0
  while IFS=$'\t' read -r ref did eff; do
    d=$(az rest --method get --url "$did?api-version=2023-04-01" -o json 2>/dev/null); dn=$(jq -r '.properties.displayName // "?"' <<<"${d:-{\}}")
    grep -qi storage <<<"$dn" || continue; nst=$((nst+1))
    if [[ "$eff" =~ ^\[parameters\(\'([^\']+)\'\)\]$ ]]; then pn=${BASH_REMATCH[1]}
      ev=$(jq -r --arg p "$pn" --argjson s "$set_" '.properties.parameters[$p].value // $s.properties.parameters[$p].defaultValue // "unresolved"' <<<"$asg")
    else ev=${eff:-"(definition default)"}; fi
    echo "  $ref | $dn | effect=$ev"
  done < <(jq -r '.properties.policyDefinitions[] | [.policyDefinitionReferenceId, .policyDefinitionId, (.parameters.effect.value // "")] | @tsv' <<<"$set_")
  echo "  storage members found: $nst"
  [ "$nst" -gt 0 ] && res "A7 storage members listed with resolved effects (owner reads: TLS probe only if an effect is Deny)" PASS || res "A7 no storage member found in the set" OPEN
fi

echo "== A8 subscription 2 resources; platform-validate baseline"
nr=$(az resource list --subscription "$SUB2" --query "length(@)" -o tsv 2>/dev/null)
nrg=$(az group list --subscription "$SUB2" --query "length(@)" -o tsv 2>/dev/null)
echo "  subscription 2: resources=${nr:-?} resource groups=${nrg:-?}"
[ "$nr" = 0 ] && [ "$nrg" = 0 ] && res "A8a subscription 2 holds 0 resources and 0 resource groups" PASS || res "A8a subscription 2 not empty or not readable" FAIL
bash scripts/platform-validate.sh > "$HOME/wp6-s5a-validate.raw" 2>&1; pv=$?
sed -E 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g' "$HOME/wp6-s5a-validate.raw" > "$HOME/wp6-s5a-validate.txt"; rm -f "$HOME/wp6-s5a-validate.raw"
echo "  platform-validate exit=$pv; $(grep -c '^PASS' "$HOME/wp6-s5a-validate.txt") PASS; FAIL/OPEN lines: $(grep -cE '^(FAIL|OPEN)' "$HOME/wp6-s5a-validate.txt")"; grep -E '^(FAIL|OPEN)' "$HOME/wp6-s5a-validate.txt" | sed 's/^/    /'
echo "  P25 lines:"; grep -E '^(PASS|FAIL|OPEN) +P25' "$HOME/wp6-s5a-validate.txt" | sed 's/^/    /'
[ $pv = 0 ] && res "A8b platform-validate PASS on main" PASS || res "A8b platform-validate exit $pv" FAIL
[ -z "$(git status --porcelain)" ] || res "A8c working tree changed during the run" FAIL

echo "== RESULT: FAIL=$f OPEN=$o"
[ $f -gt 0 ] && { echo "STEP5A_FAIL"; exit 1; }
[ $o -gt 0 ] && { echo "STEP5A_OPEN"; exit 2; }
echo "STEP5A_DONE"; exit 0
