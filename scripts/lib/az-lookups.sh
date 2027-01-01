# shellcheck shell=bash
# The only implementations of the Azure lookups that platform-validate.sh and the WP6 step scripts share (WP6 Step 5,
# register F-047). Step 5 found the same lookups copied into several scripts, and the copies drifted: a weaker parent
# lookup, a log search that matched plan text, a re-plan without its variables, a read error reported as a wrong value.
# scripts/lookup-lint.sh fails any copy outside this file; scripts/tests/az-lookups.test.sh tests these functions with a
# stubbed az. Rules for every function here:
#   - every Azure read is retried (LZ_RETRIES attempts, LZ_RETRY_SLEEP seconds apart);
#   - a value that cannot be read is the word "unreadable" (or a non-zero return), never an empty or default value that a
#     caller could compare as a real answer; callers report OPEN, not FAIL or PASS, for it;
#   - nothing here prints an identifier; callers keep IDs in variables and mask output at the outermost pipe (F-026).
# Callers provide `az` (normally a wrapper with a time limit and stdin closed) and jq.
LZ_RETRIES=${LZ_RETRIES:-3}
LZ_RETRY_SLEEP=${LZ_RETRY_SLEEP:-5}
LZ_MGP=/providers/Microsoft.Management/managementGroups
LZ_TAG_OWNER=cyber38  # public handle (register F-017)

# lz_read CMD...: stdout of the first attempt that exits 0 with non-empty output; returns 1 if no attempt does.
lz_read(){ local i out
  for ((i = 1; i <= LZ_RETRIES; i++)); do
    out=$("$@" 2>/dev/null) && [ -n "$out" ] && { printf '%s\n' "$out"; return 0; }
    [ "$i" -lt "$LZ_RETRIES" ] && sleep "$LZ_RETRY_SLEEP"; done
  return 1; }

# lz_elevation_state: on | off | unreadable. "on" = the signed-in user can write role assignments at mg-alz (Global
# Administrator elevation, or any role that grants it). An unreadable permission list is not "off" (the old copies
# treated it as off: fail-open).
lz_elevation_state(){ local perm
  perm=$(lz_read az rest --method get --url "$LZ_MGP/mg-alz/providers/Microsoft.Authorization/permissions?api-version=2022-04-01" -o json) \
    && jq -e '.value | type == "array"' <<<"$perm" > /dev/null 2>&1 || { echo unreadable; return; }
  if jq -e '[.value[].actions[]] | any(. == "*" or . == "Microsoft.Authorization/*" or . == "Microsoft.Authorization/roleAssignments/write")' <<<"$perm" > /dev/null 2>&1
  then echo on; else echo off; fi; }

# lz_sub_by_name NAME: the subscription ID if exactly one subscription has that display name; else empty, return 1.
# --refresh: az resolves /subscriptions/<id> through the local profile, which does not know a subscription created
# after the last login (WP6 Step 3b).
lz_sub_by_name(){ local j id
  j=$(lz_read az account list --all --refresh -o json) || return 1
  id=$(jq -r --arg n "$1" '[.[] | select(.name == $n)] | if length == 1 then .[0].id else empty end' <<<"$j" 2>/dev/null)
  [ -n "$id" ] || return 1; echo "$id"; }

# lz_sub_parent SUB TENANT CANDIDATE_MG: root | <management group name> | unreadable.
# Three reads, in the order 5a A1, P25 and the Step 5 scripts used: direct child of the Tenant Root group, direct child
# of the candidate group, else the management-group entities API (a read-only POST), retried. A failed direct read is
# not evidence of absence, so only the entities API can answer "somewhere else".
lz_sub_parent(){ local sub=$1 tid=$2 cand=$3 ej pid
  if az account management-group subscription show -n "$tid" -s "$sub" > /dev/null 2>&1; then echo root; return; fi
  if az account management-group subscription show -n "$cand" -s "$sub" > /dev/null 2>&1; then echo "$cand"; return; fi
  ej=$(lz_read az rest --method post --url "/providers/Microsoft.Management/getEntities?api-version=2021-04-01" -o json) || { echo unreadable; return; }
  pid=$(jq -r --arg s "$sub" '.value[]? | select(.name == $s) | .properties.parent.id // empty' <<<"$ej" 2>/dev/null | head -1)
  case "$pid" in "") echo unreadable;; */"$tid") echo root;; *) echo "${pid##*/}";; esac; }

# lz_mg_parent MG: the parent group's name (the tenant ID for the Tenant Root group) | none | unreadable.
lz_mg_parent(){ local j
  j=$(lz_read az account management-group show -n "$1" -o json) && jq -e .name <<<"$j" > /dev/null 2>&1 || { echo unreadable; return; }
  jq -r '.details.parent.name // "none"' <<<"$j"; }

# lz_mg_names TENANT: the names of all management groups except the Tenant Root group, sorted, space-separated; return 1
# if the list cannot be read.
lz_mg_names(){ local j
  j=$(lz_read az account management-group list -o json) || return 1
  jq -r --arg t "$1" '[.[] | select(.name != $t) | .name] | sort | join(" ")' <<<"$j"; }

# lz_tfvars SUB1 SUB2 OWNER_OBJECT_ID: exports every variable any stack declares (a stack ignores the ones it does not
# declare), so a plan never stops on "No value for required variable" (WP6 Step 5 defect 3). Returns 1 if any is empty.
lz_tfvars(){
  [ -n "${1:-}" ] && [ -n "${2:-}" ] && [ -n "${3:-}" ] || return 1
  export TF_VAR_subscription_id="$1" TF_VAR_subscription_id_lz1="$2" TF_VAR_state_owner_object_id="$3" \
    TF_VAR_tag_owner="$LZ_TAG_OWNER" TF_IN_AUTOMATION=1 TF_INPUT=0; }

# lz_tf_errors LOG: only Terraform's error blocks ("Error:" up to the block's end), never plan text. A search for an
# error word must read this output: plan text can contain the same words (WP6 Step 5 defect 2: the module's retry list
# named AuthorizationFailed and a whole-log search reported a refusal that had a different cause).
lz_tf_errors(){
  awk '/Error: /{p=1; n=0} p{print; n++} p && (/╵/ || /^[0-9TZ:.-]+ *}$/ || n >= 60){p=0}' "$1" | sed -E 's/^[0-9]{4}-[0-9T:.Z-]+ //'; }

# ---- WP6 Step 6 (subscription 2 inventory and objects; drafted for the Step 6a preflight, used by P25/P25d-f/P19b/P27) ----
LZ_COST_SLEEP=${LZ_COST_SLEEP:-60}  # Cost Management throttles (429) for about a minute

# lz_get URL: GET through az rest, retried; JSON on stdout; return 1 if unreadable.
lz_get(){ lz_read az rest --method get --url "$1" -o json; }

# lz_inventory SUB: one line per resource group ("rg|<name>") and per resource ("res|<type, lower case>|<name>|<group>"),
# sorted; return 1 if either list is unreadable. An empty subscription prints nothing and returns 0.
lz_inventory(){ local g r
  g=$(lz_read az group list --subscription "$1" -o json) && jq -e 'type == "array"' <<<"$g" > /dev/null 2>&1 || return 1
  r=$(lz_read az resource list --subscription "$1" -o json) && jq -e 'type == "array"' <<<"$r" > /dev/null 2>&1 || return 1
  { jq -r '.[] | "rg|\(.name)"' <<<"$g"; jq -r '.[] | "res|\(.type | ascii_downcase)|\(.name)|\(.resourceGroup)"' <<<"$r"; } | LC_ALL=C sort; }

# lz_untagged SUB "KEY..." : names of resource groups and resources that lack any of the tag keys; return 1 if unreadable.
lz_untagged(){ local g r k
  k=$(jq -Rc 'split(" ") | map(select(length > 0))' <<<"$2")
  g=$(lz_read az group list --subscription "$1" -o json) || return 1
  r=$(lz_read az resource list --subscription "$1" -o json) || return 1
  jq -r --argjson k "$k" '.[] | select((.tags // {}) as $t | [$k[] as $x | $t | has($x)] | all | not) | .name' <<<"$g"$'\n'"$r" | LC_ALL=C sort; }

# lz_budgets SUB: one line per budget on the subscription: "name|amount|timeGrain|notifications|roles|emails", where
# notifications = count, roles = the union of contact roles (sorted, comma), emails = how many addresses (never the
# addresses); return 1 if unreadable.
lz_budgets(){ local j
  j=$(lz_get "/subscriptions/$1/providers/Microsoft.Consumption/budgets?api-version=2023-05-01") && jq -e '.value | type == "array"' <<<"$j" > /dev/null 2>&1 || return 1
  jq -r '.value[] | .properties as $p | ($p.notifications // {} | [.[]]) as $n
    | "\(.name)|\($p.amount)|\($p.timeGrain)|\($n | length)|\([$n[].contactRoles[]?] | unique | join(","))|\([$n[].contactEmails[]?] | unique | length)"' <<<"$j" | LC_ALL=C sort; }

# lz_sub_diag SUB: one line per subscription diagnostic setting: "name|<workspace ID, lower case>|<enabled categories, sorted,
# comma>"; return 1 if unreadable. Callers compare the workspace ID, never print it.
lz_sub_diag(){ local j
  j=$(lz_get "/subscriptions/$1/providers/Microsoft.Insights/diagnosticSettings?api-version=2021-05-01-preview") && jq -e '.value | type == "array"' <<<"$j" > /dev/null 2>&1 || return 1
  jq -r '.value[] | "\(.name)|\(.properties.workspaceId // "" | ascii_downcase)|\([.properties.logs[]? | select(.enabled) | .category] | sort | join(","))"' <<<"$j" | LC_ALL=C sort; }

# lz_res_diag RESOURCE-ID: one line per diagnostic setting on a resource (WP6 Step 8: the flow-log account's blob
# service): "name|<workspace ID, lower case>|logs=<enabled categories, sorted, comma>|metrics=<enabled categories>";
# return 1 if unreadable. Callers compare the workspace ID, never print it.
lz_res_diag(){ local j
  j=$(lz_get "$1/providers/Microsoft.Insights/diagnosticSettings?api-version=2021-05-01-preview") && jq -e '.value | type == "array"' <<<"$j" > /dev/null 2>&1 || return 1
  jq -r '.value[] | "\(.name)|\(.properties.workspaceId // "" | ascii_downcase)|logs=\([.properties.logs[]? | select(.enabled) | (.category // .categoryGroup)] | sort | join(","))|metrics=\([.properties.metrics[]? | select(.enabled) | .category] | sort | join(","))"' <<<"$j" | LC_ALL=C sort; }

# lz_blob_writes WORKSPACE-CUSTOMER-ID ACCOUNT HOURS MAC: the account's StorageWrite rows in StorageBlobLogs of the last
# HOURS hours (WP6 Step 8 proof), one line per group, sorted:
#   "<hour, UTC>|<operation>|<status code>|<authentication type>|<container>|mac=<yes|no|none>|<count>"
# mac=yes: the blob name's macAddress segment equals MAC (12 hex digits, upper case, no separators); none: the name has
# no such segment. Then one line "rows=<total rows of the account in the window, all categories>" (the positive control:
# 0 rows means the diagnostic setting delivered nothing, not "no writes"). Never prints the blob name, the URI, the
# caller's object ID or any subscription ID. Bad arguments or an unreadable query return 1.
lz_blob_writes(){ local w c j k
  [[ "$2" =~ ^[a-z0-9]{3,24}$ ]] && [[ "$3" =~ ^[0-9]{1,3}$ ]] && [[ "$4" =~ ^[0-9A-F]{12}$ ]] || return 1
  w="StorageBlobLogs | where TimeGenerated > ago($3h) | where AccountName =~ '$2'"
  c=$(_lz_kql "$1" "$w | summarize rows = count()") && jq -e '.tables[0].rows[0][0] | type == "number"' <<<"$c" > /dev/null 2>&1 || return 1
  k="$w | where Category == 'StorageWrite' | extend container = tostring(split(ObjectKey, '/')[2]), mac = toupper(extract('macAddress=([0-9A-Fa-f]{12})', 1, ObjectKey)) | extend m = iff(isempty(mac), 'none', iff(mac == '$4', 'yes', 'no')) | summarize n = count() by hour = tostring(bin(TimeGenerated, 1h)), OperationName, StatusCode = tostring(StatusCode), AuthenticationType, container, m"
  j=$(_lz_kql "$1" "$k") && jq -e '.tables[0].rows | type == "array"' <<<"$j" > /dev/null 2>&1 || return 1
  jq -r '.tables[0].rows[] | "\(.[0])|\(.[1])|\(.[2])|\(.[3])|\(.[4])|mac=\(.[5])|\(.[6])"' <<<"$j" | LC_ALL=C sort
  jq -r '"rows=\(.tables[0].rows[0][0])"' <<<"$c"; }
_lz_kql(){ lz_read az rest --method post --url "https://api.loganalytics.io/v1/workspaces/$1/query" --resource https://api.loganalytics.io --body "$(jq -nc --arg q "$2" '{query: $q}')" -o json; }

# lz_sec_contacts SUB: number of Defender security contacts on the subscription; return 1 if unreadable.
lz_sec_contacts(){ local j
  j=$(lz_get "/subscriptions/$1/providers/Microsoft.Security/securityContacts?api-version=2023-12-01-preview") && jq -e '.value | type == "array"' <<<"$j" > /dev/null 2>&1 || return 1
  jq '.value | length' <<<"$j"; }

# lz_billing_mtd: month-to-date actual cost of the whole billing account (every subscription): "<amount> <currency>";
# return 1 if unreadable, with the cause class on stderr ("lz_billing_mtd: throttled|<ErrorCode>|no-mca-account|unreadable";
# never an ID). Throttling (429) is retried with growing waits (LZ_COST_SLEEP, 2x, 3x: Cost Management throttles per
# scope for minutes, WP6 Step 0b and 6a); any other refusal stops at once. Billing IDs stay inside this function.
lz_billing_mtd(){ local ba body i out e cause=unreadable
  ba=$(lz_get "/providers/Microsoft.Billing/billingAccounts?api-version=2020-05-01" | jq -r '[.value[]? | select(.properties.agreementType == "MicrosoftCustomerAgreement")] | if length == 1 then .[0].name else empty end' 2>/dev/null)
  [ -n "$ba" ] || { echo "lz_billing_mtd: no-mca-account" >&2; return 1; }
  body='{"type":"ActualCost","timeframe":"MonthToDate","dataset":{"granularity":"None","aggregation":{"c":{"name":"Cost","function":"Sum"}}}}'
  e=$(mktemp)
  for ((i = 1; i <= LZ_RETRIES; i++)); do
    if out=$(az rest --method post --url "/providers/Microsoft.Billing/billingAccounts/$ba/providers/Microsoft.CostManagement/query?api-version=2023-11-01" --body "$body" -o json 2> "$e") \
      && jq -e '.properties.rows | type == "array"' <<<"$out" > /dev/null 2>&1; then
      rm -f "$e"; jq -r '(.properties.rows[0] // [0, "USD"]) | "\(.[0]) \(.[1])"' <<<"$out"; return 0; fi
    if grep -qiE '429|too ?many ?requests' "$e"; then cause=throttled
    else cause=$(grep -oE '\(([A-Za-z]+)\)' "$e" | head -1 | tr -d '()'); cause=${cause:-unreadable}; break; fi
    [ "$i" -lt "$LZ_RETRIES" ] && sleep $((LZ_COST_SLEEP * i)); done
  rm -f "$e"; echo "lz_billing_mtd: $cause" >&2; return 1; }

# ---- WP6 Step 7a (the spoke and its VNet flow log; used by P28 and the Step 7a step script) ----
# lz_num_eq A B: 0 if A and B are numbers with the same value (10 = 10.0 = 10.00), 1 if both are numbers and differ,
# 2 if either is missing or not a plain decimal number (malformed is never equal and never unequal: callers say OPEN).
# Register F-059: the Step 7a-0 preflight compared Azure's 10.0 with the text "10" and reported a false FAIL.
lz_num_eq(){ local re='^-?[0-9]+(\.[0-9]+)?$'
  [[ "${1:-}" =~ $re ]] && [[ "${2:-}" =~ $re ]] || return 2
  awk -v a="$1" -v b="$2" 'BEGIN{exit !(a + 0 == b + 0)}'; }

# lz_spoke_state SUB RG VNET NSG ACCOUNT: the spoke as four kinds of line, names only (no ID is printed; an ID is reduced
# to "<type>/<name>" and "same-sub=true|false"); return 1 if any read is unreadable.
#   vnet|<address prefixes, sorted, comma>|peerings=<n>|subnets=<n>
#   subnet|<name>|<prefix>|nsg=<NSG name or none>|default-outbound=<true|false|unset>
#   nsg|<name>|custom-rules=<n>
#   account|<kind>|<sku>|shared-key=<allowSharedKeyAccess|unset>|https-only=<..>|tls=<..>|blob-public=<..>|cross-tenant=<..>
#     |firewall=<networkAcls.defaultAction|unset>|bypass=<networkAcls.bypass|unset>|ip-rules=<n>|vnet-rules=<n>
# allowSharedKeyAccess is unset (null) on an account that never set it, and unset means ENABLED: it is printed as "unset",
# never as false.
lz_spoke_state(){ local b="/subscriptions/$1/resourceGroups/$2/providers" v n a
  v=$(lz_get "$b/Microsoft.Network/virtualNetworks/$3?api-version=2024-05-01") && jq -e '.properties | type == "object"' <<<"$v" > /dev/null 2>&1 || return 1
  n=$(lz_get "$b/Microsoft.Network/networkSecurityGroups/$4?api-version=2024-05-01") && jq -e '.properties | type == "object"' <<<"$n" > /dev/null 2>&1 || return 1
  a=$(lz_get "$b/Microsoft.Storage/storageAccounts/$5?api-version=2023-05-01") && jq -e '.properties | type == "object"' <<<"$a" > /dev/null 2>&1 || return 1
  jq -r '"vnet|\([.properties.addressSpace.addressPrefixes[]?] | sort | join(","))|peerings=\([.properties.virtualNetworkPeerings[]?] | length)|subnets=\([.properties.subnets[]?] | length)",
    (.properties.subnets[]? | "subnet|\(.name)|\(.properties.addressPrefix // ([.properties.addressPrefixes[]?] | join(",")))|nsg=\(.properties.networkSecurityGroup.id // "none" | split("/") | last)|default-outbound=\(.properties.defaultOutboundAccess | if . == null then "unset" else tostring end)")' <<<"$v" || return 1
  jq -r '"nsg|\(.name)|custom-rules=\([.properties.securityRules[]?] | length)"' <<<"$n" || return 1
  jq -r 'def s: if . == null then "unset" else tostring end; "account|\(.kind)|\(.sku.name)|shared-key=\(.properties.allowSharedKeyAccess | s)|https-only=\(.properties.supportsHttpsTrafficOnly | s)|tls=\(.properties.minimumTlsVersion | s)|blob-public=\(.properties.allowBlobPublicAccess | s)|cross-tenant=\(.properties.allowCrossTenantReplication | s)|firewall=\(.properties.networkAcls.defaultAction | s)|bypass=\(.properties.networkAcls.bypass | s)|ip-rules=\((.properties.networkAcls.ipRules // []) | length)|vnet-rules=\((.properties.networkAcls.virtualNetworkRules // []) | length)"' <<<"$a" || return 1; }

# lz_flow_logs SUB WATCHER_RG WATCHER: one line per flow log on the watcher, sorted:
#   "<name>|enabled=<..>|version=<..>|retention=<enabled>/<days>|traffic-analytics=<true|false>|target=<type>/<name>|
#    target-same-sub=<..>|storage=<name>|storage-same-sub=<..>"
# An absent flowAnalyticsConfiguration (Azure returns {} when traffic analytics was never set) is traffic-analytics=false.
# Return 1 if unreadable.
lz_flow_logs(){ local j
  j=$(lz_get "/subscriptions/$1/resourceGroups/$2/providers/Microsoft.Network/networkWatchers/$3/flowLogs?api-version=2024-05-01") && jq -e '.value | type == "array"' <<<"$j" > /dev/null 2>&1 || return 1
  jq -r --arg s "/subscriptions/$1/" 'def tn: (split("/") | "\(.[-2] | ascii_downcase)/\(.[-1])"); def ss: ascii_downcase | startswith($s | ascii_downcase);
    .value[] | .properties as $p
    | "\(.name)|enabled=\($p.enabled)|version=\($p.format.version // "unset")|retention=\($p.retentionPolicy.enabled // "unset")/\($p.retentionPolicy.days // "unset")|traffic-analytics=\($p.flowAnalyticsConfiguration.networkWatcherFlowAnalyticsConfiguration.enabled // false)|target=\($p.targetResourceId // "" | tn)|target-same-sub=\($p.targetResourceId // "" | ss)|storage=\($p.storageId // "" | split("/") | last)|storage-same-sub=\($p.storageId // "" | ss)"' <<<"$j" | LC_ALL=C sort; }
