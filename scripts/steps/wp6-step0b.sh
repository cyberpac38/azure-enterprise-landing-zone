#!/usr/bin/env bash
# WP6 Step 0b: READ-ONLY re-checks of the Step 0 items whose evidence was inconclusive or whose check was defective.
#
#   cd ~/src/azure-enterprise-landing-zone && bash ~/wp6-step0b.sh; echo "exit=$?"
#
#   B1 cost headroom: last month with a Custom timeframe (Step 0 defect: TheLastMonth is not supported); Cost
#      Management at billing-account scope (MCA Individual) and at mg-alz, with 60/120/180 s backoff on 429
#   B2 VM SKUs: restriction TYPE and reasonCode (Step 0 defect: any Zone restriction counted as "restricted"); quota
#      family for each candidate
#   B3 register-daily: SCHEDULED runs only (Step 0 defect: a manual dispatch counted as proof the schedule fires)
#   B4 azurerm 5.15.0 azurerm_virtual_network.subnet nested attribute flags (Step 0 defect: read as a block)
#   B5 billing-account permissions: can the owner write budgets there (DP6), and create subscriptions (Step 1 input)
#
# Files: writes only ~/wp6-step0b.txt and a temp dir (removed at exit). Azure: GET, plus read-only Cost Management
# query POSTs. GitHub: GET. git: unchanged. Rollback: none needed. Security: GUID/email/phone mask at the outermost
# pipe; billing account, profile and invoice-section display names are never printed. Cost: US$0.
set -uo pipefail
if [ -z "${WP6_S0B_INNER:-}" ]; then
  WP6_S0B_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g; s#billingAccounts/[^/ "]+#billingAccounts/<ba>#g; s#(billingProfiles|invoiceSections)/[^/ "]+#\1/<id>#g' \
    | tee "$HOME/wp6-step0b.txt"
  exit "${PIPESTATUS[0]}"
fi
R=cyberpac38/azure-enterprise-landing-zone; MG=/providers/Microsoft.Management/managementGroups
o=0; okc=0
ok(){ echo "PASS  $1"; okc=$((okc+1)); }; open(){ echo "OPEN  $1"; o=$((o+1)); }; info(){ echo "  $1"; }
az(){ timeout 180 az "$@" < /dev/null; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
rest(){ az rest --method get --url "$1" -o json 2> "$TMP/err"; }
errl(){ head -c 220 "$TMP/err" | tr '\n' ' '; }
cq(){ # $1 scope, $2 timeframe, [$3 from $4 to] -> "cost currency"
  local b="$TMP/cq.json" i out
  if [ "$2" = Custom ]; then jq -n --arg f "$3" --arg t "$4" '{type:"ActualCost",timeframe:"Custom",timePeriod:{from:$f,to:$t},dataset:{granularity:"None",aggregation:{c:{name:"Cost",function:"Sum"}}}}' > "$b"
  else jq -n --arg t "$2" '{type:"ActualCost",timeframe:$t,dataset:{granularity:"None",aggregation:{c:{name:"Cost",function:"Sum"}}}}' > "$b"; fi
  for i in 1 2 3 4; do
    out=$(az rest --method post --url "$1/providers/Microsoft.CostManagement/query?api-version=2023-11-01" --body @"$b" -o json 2> "$TMP/err") \
      && { jq -r '(.properties.rows[0] // [0,"(no rows)"]) | "\(.[0]) \(.[1])"' <<<"$out"; return 0; }
    grep -q '429' "$TMP/err" || return 1; sleep $((i*60)); done; return 1; }

echo "WP6 Step 0b (read-only)  $(date -u +%FT%TZ)"
[ -f stacks/30-connectivity/main.tf ] || { echo "STOP: run from the repository root"; exit 2; }
az account show > /dev/null 2>&1 || { echo "STOP: not signed in"; exit 2; }
SUB=$(az account show --query id -o tsv)
perm=$(rest "$MG/mg-alz/providers/Microsoft.Authorization/permissions?api-version=2022-04-01")
jq -e '[.value[].actions[]] | any(. == "*" or . == "Microsoft.Authorization/*" or . == "Microsoft.Authorization/roleAssignments/write")' <<<"$perm" > /dev/null 2>&1 \
  && { echo "STOP: elevation is on"; exit 2; }

echo "== B1 cost headroom"
LF=$(date -u -d "$(date -u +%Y-%m-01) -1 month" +%Y-%m-01); LT=$(date -u -d "$(date -u +%Y-%m-01) -1 day" +%F)
m=$(cq "/subscriptions/$SUB" MonthToDate) || m=""; info "subscription 1 month-to-date: ${m:-? $(errl)}"
l=$(cq "/subscriptions/$SUB" Custom "${LF}T00:00:00Z" "${LT}T23:59:59Z") || l=""; info "subscription 1 last month ($LF..$LT): ${l:-? $(errl)}"
bj=$(rest "/subscriptions/$SUB/providers/Microsoft.Consumption/budgets/LandingZone-Lab?api-version=2023-05-01")
fv=$(jq -r '.properties.forecastSpend.amount // empty' <<<"$bj" 2>/dev/null); info "budget forecast this month: ${fv:-?}"
ba=$(rest "/providers/Microsoft.Billing/billingAccounts?api-version=2024-04-01"); BAN=$(jq -r '.value[0].name // empty' <<<"$ba" 2>/dev/null)
if [ -n "$BAN" ]; then bm=$(cq "/providers/Microsoft.Billing/billingAccounts/$BAN" MonthToDate) || bm=""; info "billing account month-to-date (all subscriptions): ${bm:-? $(errl)}"
else info "billing account not readable"; fi
mc=$(cq "$MG/mg-alz" MonthToDate) || mc=""; info "mg-alz month-to-date: ${mc:-? $(errl)}"
mv=${m%% *}; lv=${l%% *}
if [[ "$mv" =~ ^[0-9.]+$ ]] && [[ "$lv" =~ ^[0-9.]+$ ]]; then
  H=$(awk -v a="$lv" -v b="${fv:-0}" -v c="$mv" 'BEGIN{x=a; if (b>x) x=b; if (c>x) x=c; printf "%.2f", 25-x}')
  ok "B1 headroom = 25 - max(last month $lv, forecast ${fv:-0}, month-to-date $mv) = US\$$H"
else open "B1 subscription 1 cost still not readable"; fi

echo "== B2 VM SKU restrictions in eastus2 (subscription 1)"
az vm list-skus -l eastus2 --resource-type virtualMachines --all -o json 2>/dev/null > "$TMP/sku.json"
jq -r '.[] | select(.name|test("^Standard_(B1ls|B1s|B1ms|B2s|B2ts_v2|B2ats_v2|B2pts_v2|B2als_v2|B2ls_v2)$"))
  | "\(.name)\tfamily=\(.family)\t\(if (.restrictions|length)==0 then "no restrictions" else ([.restrictions[] | "\(.type):\(.reasonCode // "-"):\(if .type=="Zone" then "zones=" + ((.restrictionInfo.zones // [])|join(",")) else "locations=" + ((.restrictionInfo.locations // [])|join(",")) end)"] | join(" ")) end)\tzones-offered=\([.locationInfo[]?.zones[]?] | sort | join(","))"' "$TMP/sku.json" | sort | sed 's/^/    /; s/\t/  /g'
reg=$(jq -r '[.[] | select(.name|test("^Standard_(B1ls|B1s|B1ms|B2s|B2ts_v2|B2ats_v2|B2pts_v2|B2als_v2|B2ls_v2)$")) | select(([.restrictions[]? | select(.type=="Location")]|length)==0) | .name] | sort | join(" ")' "$TMP/sku.json")
az vm list-usage -l eastus2 -o json 2>/dev/null | jq -r '[.[] | select(.name.value|test("standardBSFamily|standardBasv2Family|standardBsv2Family|standardBpsv2Family|^cores$")) | "\(.name.value)=\(.currentValue)/\(.limit)"] | join(" ")' | sed 's/^/  quota: /'
[ -s "$TMP/sku.json" ] && ok "B2 SKUs read; regionally deployable (no Location restriction): [${reg:-none}] (zone-only restrictions do not block a non-zonal VM)" || open "B2 SKU list unreadable"

echo "== B3 register-daily scheduled runs"
wf=$(gh api "repos/$R/actions/workflows/register-daily.yml" 2>/dev/null)
info "workflow: state=$(jq -r .state <<<"$wf") created=$(jq -r .created_at <<<"$wf") updated=$(jq -r .updated_at <<<"$wf")"
sj=$(gh api "repos/$R/actions/workflows/register-daily.yml/runs?event=schedule&per_page=10" 2>/dev/null)
ns=$(jq '.total_count' <<<"$sj" 2>/dev/null)
jq -r '.workflow_runs[] | "    \(.created_at) schedule \(.status) \(.conclusion)"' <<<"$sj" 2>/dev/null
gh api "repos/$R/actions/workflows/register-daily.yml/runs?per_page=10" --jq '.workflow_runs[] | "    all: \(.created_at) \(.event) \(.conclusion)"' 2>/dev/null
info "now $(date -u +%FT%TZ); cron 17 11 * * * (11:17 UTC); scheduled runs ever: ${ns:-?}"
[ "${ns:-0}" -ge 1 ] && ok "B3 register-daily has $ns scheduled run(s)" || open "B3 register-daily has NO scheduled run: the F-019 daily control has not fired"

echo "== B4 azurerm 5.15.0 azurerm_virtual_network.subnet (nested attribute) flags"
mkdir -p "$TMP/s" && printf 'terraform {\n  required_providers {\n    azurerm = { source = "hashicorp/azurerm", version = "= 5.15.0" }\n  }\n}\n' > "$TMP/s/v.tf"
if (cd "$TMP/s" && terraform init -backend=false -input=false -no-color > i.log 2>&1 && terraform providers schema -json > s.json 2>/dev/null); then
  jq -r '.provider_schemas[] | .resource_schemas.azurerm_virtual_network.block.attributes.subnet as $s
    | "  subnet: nesting=\($s.nested_type.nesting_mode // "?") \(if $s.optional then "opt" else "" end)\(if $s.computed then "+comp" else "" end)",
      ($s.nested_type.attributes // {} | to_entries[] | "    \(.key)[\(if .value.required then "req" elif .value.optional and .value.computed then "opt+comp" elif .value.optional then "opt" else "comp" end)\(if .value.write_only then ",WO" else "" end)\(if .value.deprecated then ",DEPR" else "" end)]")' "$TMP/s/s.json"
  for r in azurerm_consumption_budget_billing_account azurerm_billing_account_cost_management_export; do
    echo "  resource $r in azurerm 5.15.0: $(jq -r --arg r "$r" '[.provider_schemas[] | .resource_schemas | has($r)] | any' "$TMP/s/s.json")"; done
  ok "B4 schema read"
else open "B4 terraform init failed"; fi

echo "== B5 billing-account permissions of the signed-in owner (names masked)"
if [ -n "$BAN" ]; then
  bp=$(rest "/providers/Microsoft.Billing/billingAccounts/$BAN/billingPermissions?api-version=2024-04-01")
  acts=$(jq -r '[.value[]?.actions[]?] | unique | .[]' <<<"$bp" 2>/dev/null)
  info "billing permission actions: $(grep -c . <<<"$acts") ; budgets/write=$(grep -ciE 'Consumption/budgets/write|^\*$|Microsoft.Consumption/\*' <<<"$acts") ; subscription create=$(grep -ciE 'createSubscription|subscriptions/write|aliases/write|^\*$' <<<"$acts")"
  grep -iE 'budget|subscription|^\*$' <<<"$acts" | head -12 | sed 's/^/    /'
  isx=$(rest "/providers/Microsoft.Billing/billingAccounts/$BAN/invoiceSections?api-version=2024-04-01" | jq '.value | length' 2>/dev/null)
  bpf=$(rest "/providers/Microsoft.Billing/billingAccounts/$BAN/billingProfiles?api-version=2024-04-01" | jq '.value | length' 2>/dev/null)
  info "billing profiles=${bpf:-?} invoice sections=${isx:-?}"
  [ -n "$acts" ] && ok "B5 billing permissions read" || open "B5 billing permissions not readable ($(errl))"
else open "B5 no billing account"; fi

echo "----"
echo "Step 0b: $okc PASS, $o OPEN. Output saved to ~/wp6-step0b.txt (masked)."
[ $o -gt 0 ] && exit 2; exit 0
