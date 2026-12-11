#!/usr/bin/env bash
# WP6 Step 0: READ-ONLY evidence for the WP6 decisions (owner decisions 2026-12-10: review accepted, DP1-DP12 = A,
# DP13 = A if pricing fits the budget, else B). Nothing is created, changed or deleted, in Azure, GitHub or the repo.
#
#   cd ~/src/azure-enterprise-landing-zone && bash ~/wp6-step0.sh; echo "exit=$?"
#
# Checks (each prints the values it compared; "none found" answers carry a positive control):
#   S0.1  baseline: main == origin/main == 2f257d3, review hashes, elevation off, platform-validate.sh RESULT
#   S0.2  cost headroom: subscription 1 actual cost month-to-date and last month; budget current and forecast spend
#   S0.3  retail prices (public prices API, no login): VM candidates, disk, flow logs, peering, blob storage;
#         VM SKU availability and B-family vCPU quota in eastus2 for subscription 1
#   S0.4  subscription placement permissions: owner effective actions at mg-online and subscription 1; the role
#         definitions held by the apply identity; mg-online children; hierarchy settings readability
#   S0.5  billing-budget capability: agreement type, budget read at billing-account and mg-alz scope, Cost
#         Management query at mg-alz scope (does management-group cost data exist for this account?)
#   S0.6  run-data retention: steps/conclusions still returned for the 3 wp5 W3 runs, for purged-log runs, and for
#         the oldest run in the repository; repository log-retention setting
#   S0.7  register-daily health: workflow state, last runs, last commit on main, date GitHub would disable it
#   S0.8  policy inheritance at mg-online: REST atScope() effective set vs TSV chain + Tenant Root pin; exemptions;
#         Defender notification-by-role defaults on subscription 1 (DP8; no contact values printed)
#   S0.9  azurerm 5.15.0 schema flags (optional/computed/write_only) for the WP6 resource types (temp dir, no backend)
#   S0.10 does `az resource list` return VNet child resources? (subnet = positive control for peerings)
#   S0.11 stack 40 state: container exists, blob absent; does the F-024 CI pattern match WP5's real first failure?
#
# Files: reads the repository; writes only ~/wp6-step0.txt (this output) and a temp dir under /tmp (removed at exit).
# Azure: GET requests, one Cost Management query POST per scope (read-only API), `az vm list-skus/list-usage` (read).
# GitHub: GET only. git: fetch only. Expected git status: unchanged (clean). Rollback: none needed (nothing changes).
# Security: every output line passes through a GUID, email and phone mask at the outermost pipe (F-026, WP5-LL-001 L5);
#   billing account display names are never printed. Cost: US$0 (read APIs; Cost Management queries are free).
set -uo pipefail
if [ -z "${WP6_S0_INNER:-}" ]; then
  WP6_S0_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step0.txt"
  exit "${PIPESTATUS[0]}"
fi

R=cyberpac38/azure-enterprise-landing-zone; MG=/providers/Microsoft.Management/managementGroups
BASE=2f257d3; SA=stlztfstateprodeus2001; RG_STATE=rg-tfstate-prod-eus2-001
o=0; okc=0
ok(){ echo "PASS  $1"; okc=$((okc+1)); }; open(){ echo "OPEN  $1"; o=$((o+1)); }; info(){ echo "  $1"; }
az(){ timeout 180 az "$@" < /dev/null; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
rest(){ az rest --method get --url "$1" -o json 2> "$TMP/err"; }   # GET; on failure the caller prints $TMP/err (masked)
errl(){ head -c 220 "$TMP/err" | tr '\n' ' '; }
cq(){ # $1 scope, $2 timeframe -> total actual cost and currency ("cost currency"), retries on throttling
  local b="$TMP/cq.json" i out
  jq -n --arg t "$2" '{type:"ActualCost",timeframe:$t,dataset:{granularity:"None",aggregation:{c:{name:"Cost",function:"Sum"}}}}' > "$b"
  for i in 1 2 3; do
    out=$(az rest --method post --url "$1/providers/Microsoft.CostManagement/query?api-version=2023-11-01" --body @"$b" -o json 2> "$TMP/err") \
      && { jq -r '(.properties.rows[0] // [0,"?"]) | "\(.[0]) \(.[1])"' <<<"$out"; return 0; }
    sleep $((i*20)); done; return 1; }

echo "WP6 Step 0 (read-only)  $(date -u +%FT%TZ)"
[ -f stacks/30-connectivity/main.tf ] || { echo "STOP: run from the repository root"; exit 2; }

echo "== S0.1 baseline"
git fetch -q origin 2>/dev/null
h=$(git rev-parse --short HEAD); om=$(git rev-parse --short origin/main); st=$(git status --porcelain | wc -l); br=$(git branch --show-current)
info "branch=$br HEAD=$h origin/main=$om uncommitted=$st"
declare -A WANT=([evidence/findings-register.tsv]=069b33f3291e05a84e79b5cb5915dab1c061280ba10a76ad0c79171b4244b535
  [scripts/platform-validate.sh]=ca4a2c9ca0723a0b7470cfc73c7615333d0ba46295f1511d1f5d9779ec748464
  [scripts/wp5-validate.sh]=6d8a82de2908583399276565491a3cae7e3b45fb0fc0816bba38b183071392e0
  [docs/validation/gate-record.tsv]=e0dd8fc087f8fcff795a45ebd14674677f5f2f0a93721874e806a209fe1b19dc)
hb=""; for f in "${!WANT[@]}"; do [ "$(sha256sum "$f" 2>/dev/null | cut -d' ' -f1)" = "${WANT[$f]}" ] || hb="$hb $f"; done
[ "$br" = main ] && [ "$h" = "$BASE" ] && [ "$om" = "$BASE" ] && [ "$st" = 0 ] && [ -z "$hb" ] \
  && ok "S0.1a main = origin/main = $BASE, clean, 4 review hashes match" || open "S0.1a baseline differs: branch=$br HEAD=$h origin/main=$om uncommitted=$st hash-mismatch=[${hb# }] (review may be stale)"
az account show > /dev/null 2>&1 || { echo "STOP: not signed in (az login)"; exit 2; }
SUB=$(az account show --query id -o tsv); TID=$(az account show --query tenantId -o tsv); ME=$(az ad signed-in-user show --query id -o tsv 2>/dev/null)
perm=$(rest "$MG/mg-alz/providers/Microsoft.Authorization/permissions?api-version=2022-04-01")
jq -e '[.value[].actions[]] | any(. == "*" or . == "Microsoft.Authorization/*" or . == "Microsoft.Authorization/roleAssignments/write")' <<<"$perm" > /dev/null 2>&1 \
  && { echo "STOP: elevation is on (roleAssignments/write at mg-alz). Turn it off, az account clear && az login"; exit 2; }
info "elevation off at mg-alz"
bash scripts/platform-validate.sh > "$TMP/pv.txt" 2>&1; pvr=$?
pvl=$(grep -E '^RESULT' "$TMP/pv.txt"); info "platform-validate: exit=$pvr $pvl ($(grep -c '^PASS' "$TMP/pv.txt") PASS)"
grep -E '^(FAIL|OPEN)  ' "$TMP/pv.txt" | sed 's/^/    /'
[ "$pvr" = 0 ] && ok "S0.1b platform-validate.sh PASS on $h" || open "S0.1b platform-validate.sh exit $pvr"

echo "== S0.2 cost headroom (subscription 1; budget LandingZone-Lab is subscription-scoped)"
m=$(cq "/subscriptions/$SUB" MonthToDate) || m="? ($(errl))"; l=$(cq "/subscriptions/$SUB" TheLastMonth) || l="? ($(errl))"
info "actual cost month-to-date: $m"; info "actual cost last month:    $l"
bj=$(rest "/subscriptions/$SUB/providers/Microsoft.Consumption/budgets/LandingZone-Lab?api-version=2023-05-01")
bud=$(jq -r '.properties | "amount=\(.amount) grain=\(.timeGrain) current=\(.currentSpend.amount // "?") \(.currentSpend.unit // "") forecast=\(.forecastSpend.amount // "?") notifications=\(.notifications | length)"' <<<"$bj" 2>/dev/null)
info "budget: ${bud:-unreadable $(errl)}"
mv=${m%% *}; lv=${l%% *}; fv=$(jq -r '.properties.forecastSpend.amount // empty' <<<"$bj" 2>/dev/null)
if [[ "$mv" =~ ^[0-9.]+$ ]] && [[ "$lv" =~ ^[0-9.]+$ ]]; then
  HEAD=$(awk -v a="$lv" -v b="${fv:-0}" -v c="$mv" 'BEGIN{x=a; if (b>x) x=b; if (c>x) x=c; printf "%.2f", 25-x}')
  ok "S0.2 cost read: headroom = 25 - max(last month, forecast, month-to-date) = US\$$HEAD"
else HEAD=""; open "S0.2 cost not readable (Cost Management throttled or no access): headroom unknown"; fi

echo "== S0.3 retail prices, eastus2, USD, pay-as-you-go (public API)"
price(){ curl -sfG https://prices.azure.com/api/retail/prices --data-urlencode "\$filter=$1" 2> "$TMP/err"; }
vmp=$(price "armRegionName eq 'eastus2' and serviceName eq 'Virtual Machines' and priceType eq 'Consumption' and (armSkuName eq 'Standard_B1ls' or armSkuName eq 'Standard_B1s' or armSkuName eq 'Standard_B2ts_v2' or armSkuName eq 'Standard_B2ats_v2' or armSkuName eq 'Standard_B2pts_v2')")
vml=$(jq -r '.Items[] | select((.productName|test("Windows"))|not) | select((.skuName|test("Spot|Low Priority"))|not) | "\(.armSkuName)\t\(.retailPrice)\t\(.unitOfMeasure)\t\(.productName)"' <<<"$vmp" 2>/dev/null | sort -t$'\t' -k2 -g)
if [ -n "$vml" ]; then while IFS=$'\t' read -r s p u pn; do info "VM $s  $p/$u  ~US\$$(awk -v p="$p" 'BEGIN{printf "%.2f", p*730}')/month 24x7  ($pn)"; done <<<"$vml"
else open "S0.3a VM prices unreadable ($(errl))"; fi
dk=$(price "armRegionName eq 'eastus2' and productName eq 'Standard HDD Managed Disks' and skuName eq 'S4 LRS'" | jq -r '.Items[] | "disk S4 LRS (32 GiB): \(.meterName) \(.retailPrice)/\(.unitOfMeasure)"' 2>/dev/null)
info "${dk:-disk price unreadable}"
fl=$(price "armRegionName eq 'eastus2' and serviceName eq 'Network Watcher' and priceType eq 'Consumption'" | jq -r '.Items[] | select(.meterName|test("Flow|Traffic";"i")) | "\(.meterName) \(.retailPrice)/\(.unitOfMeasure) from \(.tierMinimumUnits)"' 2>/dev/null | sort -u)
info "network watcher: $(paste -sd';' <<<"${fl:-unreadable}")"
pe=$(price "armRegionName eq 'eastus2' and serviceName eq 'Virtual Network' and priceType eq 'Consumption'" | jq -r '.Items[] | select(.meterName|test("Intra-Region";"i")) | "\(.meterName) \(.retailPrice)/\(.unitOfMeasure)"' 2>/dev/null | sort -u)
info "peering: $(paste -sd';' <<<"${pe:-unreadable}")"
bl=$(price "armRegionName eq 'eastus2' and serviceName eq 'Storage' and skuName eq 'Hot LRS' and meterName eq 'Hot LRS Data Stored'" | jq -r '[.Items[] | select(.productName|test("General Block Blob v2"))][0] | "blob Hot LRS \(.retailPrice)/\(.unitOfMeasure)"' 2>/dev/null)
info "${bl:-blob price unreadable}"
sk=$(az vm list-skus -l eastus2 --resource-type virtualMachines --query "[?starts_with(name,'Standard_B')].{n:name,r:length(restrictions)}" -o json 2>/dev/null \
  | jq -r '[.[] | select(.n|test("^Standard_(B1ls|B1s|B2ts_v2|B2ats_v2|B2pts_v2)$")) | "\(.n):\(if .r==0 then "available" else "restricted" end)"] | sort | join(" ")')
info "SKU availability (subscription 1): ${sk:-unreadable}"
qu=$(az vm list-usage -l eastus2 -o json 2>/dev/null | jq -r '[.[] | select(.name.value|test("standardBSFamily|standardBasv2Family|standardBsv2Family|standardBpsv2Family|cores";"i")) | "\(.name.value)=\(.currentValue)/\(.limit)"] | join(" ")')
info "vCPU quota (subscription 1): ${qu:-unreadable}  (subscription 2 gets its own quota; re-checked when it exists)"
[ -n "$vml" ] && [ -n "$dk" ] && ok "S0.3 prices read (DP13 input; decision rule applied in the review, not here)" || open "S0.3 prices incomplete"

echo "== S0.4 subscription placement permissions (DP2)"
og=$(rest "$MG/mg-online?api-version=2021-04-01&\$expand=children")
info "mg-online: parent=$(jq -r '.properties.details.parent.name // "?"' <<<"$og" 2>/dev/null) children=$(jq -r '[.properties.children // [] | .[] | .type | split("/") | last] | group_by(.) | map("\(.[0])=\(length)") | join(",") | if .=="" then "0" else . end' <<<"$og" 2>/dev/null)"
acts(){ rest "$1/providers/Microsoft.Authorization/permissions?api-version=2022-04-01" | jq -r '[.value[] | .actions[]] | unique | join(" ")' 2>/dev/null; }
has(){ # $1 action list, $2 action -> yes/no (wildcards in the list honoured)
  local a; local -a L; read -ra L <<<"$1"; for a in "${L[@]}"; do [[ "${2,,}" == ${a,,} ]] && { echo yes; return; }; done; echo no; }
oo=$(acts "$MG/mg-online"); os=$(acts "/subscriptions/$SUB")
info "owner at mg-online: managementGroups/write=$(has "$oo" Microsoft.Management/managementGroups/write)  (actions: ${oo:-none readable})"
info "owner at subscription 1 (stands in for the creator's Owner on subscription 2): roleAssignments/write=$(has "$os" Microsoft.Authorization/roleAssignments/write) managementGroups/write=$(has "$os" Microsoft.Management/managementGroups/write)"
for rn in Contributor "Management Group Contributor" "Role Based Access Control Administrator"; do
  rd=$(az role definition list --name "$rn" -o json 2>/dev/null | jq -r '.[0].permissions[0] | "actions=[\(.actions|join(","))] notActions=[\(.notActions|join(","))]"')
  info "role '$rn': $rd"; done
APPLY_P=$(az identity show -g $RG_STATE -n id-github-apply-prod-eus2-001 --query principalId -o tsv 2>/dev/null)
ar=$(for sc in "$MG/mg-alz" "/subscriptions/$SUB"; do az role assignment list --assignee "$APPLY_P" --scope "$sc" -o json 2>/dev/null \
  | jq -r --arg s "$sc" '.[] | select((.scope|ascii_downcase)==($s|ascii_downcase)) | "\(.roleDefinitionName)@\(.scope | split("/") | last)\(if .condition then "(conditioned)" else "" end)"'; done | sort | paste -sd' ')
info "apply identity roles: $ar"
hs=$(rest "$MG/$TID/settings/default?api-version=2021-04-01"); [ -n "$hs" ] && info "hierarchy settings: defaultManagementGroup=$(jq -r '.properties.defaultManagementGroup // "unset (Tenant Root)"' <<<"$hs") requireAuthorizationForGroupCreation=$(jq -r '.properties.requireAuthorizationForGroupCreation // "unset"' <<<"$hs")" \
  || info "hierarchy settings not readable by the owner ($(errl))"
if [ -n "$oo" ] && [ -n "$os" ] && [ -n "$ar" ]; then ok "S0.4 placement permissions read (owner and apply identity)"; else open "S0.4 placement permissions incomplete"; fi

echo "== S0.5 billing-budget capability (DP6)"
ba=$(rest "/providers/Microsoft.Billing/billingAccounts?api-version=2024-04-01")
if [ -n "$ba" ]; then
  info "billing accounts: $(jq -r '[.value[] | "agreementType=\(.properties.agreementType // "?") accountType=\(.properties.accountType // "?")"] | join("; ")' <<<"$ba")"
  BAN=$(jq -r '.value[0].name // empty' <<<"$ba")
  bb=$(rest "/providers/Microsoft.Billing/billingAccounts/$BAN/providers/Microsoft.Consumption/budgets?api-version=2023-05-01") \
    && info "budgets at billing-account scope: readable, $(jq '.value | length' <<<"$bb") present" || info "budgets at billing-account scope: refused ($(errl))"
else info "billing accounts not readable ($(errl))"; fi
mb=$(rest "$MG/mg-alz/providers/Microsoft.Consumption/budgets?api-version=2023-05-01") \
  && info "budgets at mg-alz: readable, $(jq '.value | length' <<<"$mb") present" || info "budgets at mg-alz: refused ($(errl))"
mc=$(cq "$MG/mg-alz" MonthToDate) && info "Cost Management query at mg-alz month-to-date: $mc (management-group cost data exists)" \
  || info "Cost Management query at mg-alz: refused ($(errl))"
ok "S0.5 billing scope answers recorded (interpreted in the review)"

echo "== S0.6 run-data retention (DP11)"
. docs/validation/wp5/runs.env
steps(){ # $1 run -> "created=... jobs=N steps=N conclusions-present=N logs=<http>"
  local r j lg; r=$(gh api "repos/$R/actions/runs/$1" 2>/dev/null) || { echo "run not returned"; return; }
  j=$(gh api "repos/$R/actions/runs/$1/jobs?per_page=100&filter=all" 2>/dev/null)
  lg=$(gh api -i "repos/$R/actions/runs/$1/logs" 2>/dev/null | head -1 | awk '{print $2}')
  echo "created=$(jq -r .created_at <<<"$r") jobs=$(jq '.jobs|length' <<<"$j") steps=$(jq '[.jobs[].steps[]?]|length' <<<"$j") steps-with-conclusion=$(jq '[.jobs[].steps[]? | select(.conclusion != null)]|length' <<<"$j") run-logs-http=${lg:-error}"; }
for k in S2_PUSH_RUN S3_PUSH_RUN S4_PUSH_RUN; do info "W3 $k ${!k}: $(steps "${!k}")"; done
if [ -f "$HOME/wp4-purge-list.txt" ]; then
  pl=$(grep -oE '[0-9]{9,}' "$HOME/wp4-purge-list.txt" | sort -n | sed -n '1p;$p')
  for p in $pl; do info "purged run $p: $(steps "$p")"; done
else info "~/wp4-purge-list.txt not found: purged-run check skipped"; fi
tot=$(gh api "repos/$R/actions/runs?per_page=1" --jq .total_count 2>/dev/null)
old=$(gh api "repos/$R/actions/runs?per_page=1&page=${tot:-1}" --jq '.workflow_runs[0].id' 2>/dev/null)
info "runs in repository: ${tot:-?}; oldest run $old: $(steps "$old")"
rt=$(gh api "repos/$R/actions/permissions/artifact-and-log-retention" 2>/dev/null) && info "artifact and log retention: $(jq -c . <<<"$rt")" || info "artifact and log retention setting not readable via API"
ok "S0.6 run-data answers recorded"

echo "== S0.7 register-daily health (DP10, N6)"
wf=$(gh api "repos/$R/actions/workflows/register-daily.yml" 2>/dev/null)
info "workflow state: $(jq -r .state <<<"$wf" 2>/dev/null)"
gh api "repos/$R/actions/workflows/register-daily.yml/runs?per_page=5" --jq '.workflow_runs[] | "    \(.created_at) \(.event) \(.conclusion)"' 2>/dev/null
lc=$(gh api "repos/$R/commits/main" --jq .commit.committer.date 2>/dev/null)
info "last commit on main: $lc; GitHub's 60-day inactivity limit would fall on $(date -u -d "${lc:-now} + 60 days" +%F)"
ls=$(gh api "repos/$R/actions/workflows/register-daily.yml/runs?per_page=1&status=success" --jq '.workflow_runs[0].created_at' 2>/dev/null)
[ "$(jq -r .state <<<"$wf" 2>/dev/null)" = active ] && [ -n "$ls" ] && ok "S0.7 register-daily active; last success $ls" || open "S0.7 register-daily not active or no successful run"

echo "== S0.8 policy inheritance at mg-online (DP3)"
pa=$(rest "$MG/mg-online/providers/Microsoft.Authorization/policyAssignments?api-version=2023-04-01&\$filter=atScope()")
eff=$(jq -r --arg tr "$MG/$TID" '.value[] | ((.properties.scope // "") as $s | (if ($s|ascii_downcase)==($tr|ascii_downcase) then "tenantroot" else ($s|split("/")|last) end)) + "\t" + .name + "\t" + (.properties.enforcementMode // "Default")' <<<"$pa" 2>/dev/null | LC_ALL=C sort)
want=$( { awk -F'\t' 'NR>1 && ($1=="mg-alz" || $1=="mg-landingzones" || $1=="mg-online") {print $1"\t"$2"\tDefault"}' lib/alz/expected-assignments.tsv
          printf 'tenantroot\tsys.blockwesteurope\tDefault\ntenantroot\tsys.mfa-delete\tDefault\ntenantroot\tsys.mfa-write\tDefault\n'; } | LC_ALL=C sort)
nalz=$(grep -c $'^mg-alz\t' <<<"$eff" || true)
sed 's/^/    /; s/\t/ | /g' <<<"$eff"
if [ "${nalz:-0}" -lt 5 ]; then open "S0.8a atScope() at mg-online returned $nalz mg-alz assignments (positive control >= 5): not trustworthy"
elif [ "$eff" = "$want" ]; then ok "S0.8a mg-online effective set = TSV chain (mg-alz 5 + mg-landingzones 5 + mg-online 0) + Tenant Root pin 3 = $(grep -c . <<<"$eff")"
else open "S0.8a mg-online effective set differs: $(diff <(echo "$want") <(echo "$eff") | grep '^[<>]' | tr '\t' ' ' | paste -sd'|')"; fi
ex=$(rest "$MG/mg-online/providers/Microsoft.Authorization/policyExemptions?api-version=2022-07-01-preview&\$filter=atScope()")
nex=$(jq '.value | length' <<<"$ex" 2>/dev/null); [ "$nex" = 0 ] && ok "S0.8b 0 policy exemptions at or above mg-online" || open "S0.8b exemptions at/above mg-online: ${nex:-unreadable $(errl)}"
sc=$(rest "/subscriptions/$SUB/providers/Microsoft.Security/securityContacts?api-version=2023-12-01-preview")
info "Defender notifications on subscription 1 (values not printed): $(jq -r '[.value[] | "\(.name): notificationsByRole state=\(.properties.notificationsByRole.state // "?") roles=\(.properties.notificationsByRole.roles // [] | join(","))"] | join("; ")' <<<"$sc" 2>/dev/null)"

echo "== S0.9 azurerm 5.15.0 schema flags (temp dir, -backend=false, nothing written to the repo)"
mkdir -p "$TMP/schema" && cat > "$TMP/schema/v.tf" <<'EOF'
terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "= 5.15.0" }
  }
}
EOF
if (cd "$TMP/schema" && terraform init -backend=false -input=false -no-color > init.log 2>&1 && terraform providers schema -json > s.json 2>/dev/null); then
  S="$TMP/schema/s.json"
  sch(){ # $1 resource, $2 jq attribute filter (regex)
    jq -r --arg r "$1" --arg f "$2" '.provider_schemas[] | .resource_schemas[$r].block as $b | if $b == null then "  \($r): NOT IN SCHEMA" else
      ([$b.attributes // {} | to_entries[] | select(.key|test($f)) | "\(.key)[\(if .value.required then "req" elif .value.optional and .value.computed then "opt+comp" elif .value.optional then "opt" else "comp" end)\(if .value.write_only then ",WO" else "" end)\(if .value.deprecated then ",DEPR" else "" end)]"] | join(" ")) as $a
      | ([$b.block_types // {} | to_entries[] | select(.key|test($f)) | "\(.key){\(.value.nesting_mode) \(.value.min_items // 0)-\(.value.max_items // "n")}"] | join(" ")) as $k
      | "  \($r): \($a) \($k)" end' "$S"; }
  sch azurerm_virtual_network_peering '.'
  sch azurerm_network_watcher_flow_log '.'
  sch azurerm_network_watcher '.'
  sch azurerm_virtual_network '^(subnet|address_space|private_endpoint_vnet_policies)$'
  jq -r '.provider_schemas[] | .resource_schemas.azurerm_virtual_network.block.block_types.subnet.block.attributes // {} | to_entries | map("\(.key)[\(if .value.required then "req" elif .value.optional and .value.computed then "opt+comp" elif .value.optional then "opt" else "comp" end)\(if .value.write_only then ",WO" else "" end)]") | "    vnet.subnet{}: " + join(" ")' "$S"
  sch azurerm_linux_virtual_machine '^(size|admin_username|disable_password_authentication|network_interface_ids|patch_mode|encryption_at_host_enabled|secure_boot_enabled|vtpm_enabled|os_disk|admin_ssh_key|boot_diagnostics|identity|provision_vm_agent)$'
  sch azurerm_network_interface '^(ip_forwarding_enabled|accelerated_networking_enabled|ip_configuration)$'
  sch azurerm_dev_test_global_vm_shutdown_schedule '.'
  sch azurerm_consumption_budget_subscription '^(subscription_id|amount|time_grain|time_period|notification|filter)$'
  sch azurerm_consumption_budget_management_group '^(management_group_id|amount|time_grain|notification)$'
  sch azurerm_monitor_diagnostic_setting '^(target_resource_id|log_analytics_workspace_id|enabled_log|enabled_metric|metric)$'
  sch azurerm_management_group_subscription_association '.'
  sch azurerm_storage_account '^(https_traffic_only_enabled|min_tls_version|shared_access_key_enabled|public_network_access_enabled|allow_nested_items_to_be_public)$'
  sch azurerm_storage_management_policy '.'
  ok "S0.9 schema read from azurerm 5.15.0"
else open "S0.9 terraform init/schema failed: $(tail -3 "$TMP/schema/init.log" | tr '\n' ' ')"; fi

echo "== S0.10 does az resource list return VNet child resources?"
sn=$(az network vnet subnet list -g rg-connectivity-prod-eus2-001 --vnet-name vnet-hub-prod-eus2-001 --query "length(@)" -o tsv 2>/dev/null)
rl=$(az resource list -o json 2>/dev/null | jq -r '[.[].type] | map(select(test("/.+/"))) | unique | join(",")')
info "hub subnets via vnet API: ${sn:-?} (positive control: the child exists); child types (type with 2+ segments) in az resource list: [${rl}]"
[ "${sn:-0}" -ge 1 ] && { [ -z "$rl" ] && ok "S0.10 az resource list omits VNet children (subnet exists, not listed): peerings expected to be omitted too, so they do not change wp5 W1 (inference by type class; re-checked live in the peering step)" \
  || open "S0.10 az resource list returns child types [$rl]: peerings may change wp5 W1"; } || open "S0.10 positive control failed: no subnet readable"

echo "== S0.11 stack 40 state (DP7) and the F-024 CI detection pattern"
ce=$(az storage container exists --account-name $SA -n tfstate-40-landing-zones --auth-mode login --query exists -o tsv 2>/dev/null)
c30=$(az storage blob exists --account-name $SA -c tfstate-30-connectivity -n 30-connectivity.tfstate --auth-mode login --query exists -o tsv 2>/dev/null)
b40=$(az storage blob list --account-name $SA -c tfstate-40-landing-zones --auth-mode login --query "length(@)" -o tsv 2>/dev/null)
info "container tfstate-40-landing-zones exists=${ce:-?}; blobs in it=${b40:-?}; positive control 30-connectivity.tfstate exists=${c30:-?}; stacks/40 has *.tf: $(compgen -G 'stacks/40-landing-zones/*.tf' > /dev/null && echo yes || echo no)"
[ "$ce $b40 $c30" = "true 0 true" ] && ok "S0.11a stack 40: container present, no state blob (the DP7 negative test will hit F-024)" || open "S0.11a stack 40 state not as expected: container=$ce blobs=$b40 control=$c30"
# WP5 Step 3 first failure: run 48366276382 attempt 1, plan (30-connectivity). Does the CI grep string occur in that log?
PAT='The specified blob does not exist'
jid=$(gh api "repos/$R/actions/runs/48366276382/attempts/1/jobs?per_page=100" --jq '.jobs[] | select(.name|test("^plan.*30-connectivity")) | .id' 2>/dev/null | head -1)
if [ -n "$jid" ] && gh api --allow-escape-sequences "repos/$R/actions/jobs/$jid/logs" > "$TMP/j.log" 2>/dev/null && [ -s "$TMP/j.log" ]; then
  np=$(grep -c "$PAT" "$TMP/j.log"); n4=$(grep -cE '40[34]' "$TMP/j.log"); nl=$(grep -c . "$TMP/j.log")
  info "attempt-1 plan job log: $nl lines; '$PAT' lines=$np; lines with 403/404=$n4"
  grep -m3 -oE "(Error[^:]{0,40}: [^\"]{0,120})" "$TMP/j.log" | sed 's/^/    /'
  [ "$np" -ge 1 ] && ok "S0.11b CI F-024 pattern occurs in WP5's real first-run failure" || open "S0.11b CI F-024 pattern NOT in WP5's real failure log: the ::error:: branch would not fire"
else open "S0.11b WP5 attempt-1 plan log not readable (job id '${jid:-none}'): pattern unverified until the DP7 negative test"; fi

echo "----"
echo "Step 0: $okc PASS, $o OPEN. Output saved to ~/wp6-step0.txt (masked). Paste it back for review."
[ $o -gt 0 ] && exit 2; exit 0
