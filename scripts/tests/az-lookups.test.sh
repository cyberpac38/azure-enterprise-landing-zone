#!/usr/bin/env bash
# Unit test for scripts/lib/az-lookups.sh (WP6 Step 5, F-047) with a stubbed az: every function is shown to give the
# right answer, to retry a failed read, and to say "unreadable" (never a wrong value) when a read keeps failing.
# Each case replays a Step 5 defect where one applies. No Azure access; fixture IDs are not real identifiers.
set -uo pipefail
. scripts/lib/az-lookups.sh
# shellcheck disable=SC2034  # read by the sourced library under test (retry back-off)
LZ_RETRY_SLEEP=0
# shellcheck disable=SC2034  # read by the sourced library under test (cost back-off)
LZ_COST_SLEEP=0
bad=0; n=0
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
S=sub-0002; TID=tenant-0001
# Stub az: behaviour from files in $T. $T/fail-N = fail the next N calls of any read. $T/child-<mg> = subscription is a
# direct child of <mg>. $T/entities, $T/perm, $T/accounts, $T/mg-<name>, $T/mglist = JSON answers.
az(){ local k
  if [ -f "$T/fail" ] && [ "$(cat "$T/fail")" -gt 0 ]; then echo $(( $(cat "$T/fail") - 1 )) > "$T/fail"; echo "transient" >&2; return 1; fi
  echo "$*" >> "$T/calls"
  case "$*" in
    "account management-group subscription show -n "*) k=$6; [ -f "$T/child-$k" ];;
    "account management-group show -n "*) [ -f "$T/mg-$5" ] && cat "$T/mg-$5" || return 1;;
    "account management-group list"*) [ -f "$T/mglist" ] && cat "$T/mglist" || return 1;;
    "rest --method post --url /providers/Microsoft.Management/getEntities"*) [ -f "$T/entities" ] && cat "$T/entities" || return 1;;
    "rest --method get --url "*permissions*) [ -f "$T/perm" ] && cat "$T/perm" || return 1;;
    "account list --all --refresh -o json") [ -f "$T/accounts" ] && cat "$T/accounts" || return 1;;
    "group list --subscription "*) [ -f "$T/groups" ] && cat "$T/groups" || return 1;;
    "resource list --subscription "*) [ -f "$T/resources" ] && cat "$T/resources" || return 1;;
    "rest --method get --url "*Consumption/budgets*) [ -f "$T/budgets" ] && cat "$T/budgets" || return 1;;
    "rest --method post --url https://api.loganalytics.io/"*"summarize rows = count()"*) [ -f "$T/lawc" ] && cat "$T/lawc" || return 1;;
    "rest --method post --url https://api.loganalytics.io/"*) [ -f "$T/laww" ] && cat "$T/laww" || return 1;;
    "rest --method get --url "*diagnosticSettings*) [ -f "$T/diag" ] && cat "$T/diag" || return 1;;
    "rest --method get --url "*/flowLogs\?*) [ -f "$T/flowlogs" ] && cat "$T/flowlogs" || return 1;;
    "rest --method get --url "*/virtualNetworks/*) [ -f "$T/vnet" ] && cat "$T/vnet" || return 1;;
    "rest --method get --url "*/networkSecurityGroups/*) [ -f "$T/nsg" ] && cat "$T/nsg" || return 1;;
    "rest --method get --url "*/storageAccounts/*) [ -f "$T/sa" ] && cat "$T/sa" || return 1;;
    "rest --method get --url "*securityContacts*) [ -f "$T/contacts" ] && cat "$T/contacts" || return 1;;
    "rest --method get --url /providers/Microsoft.Billing/billingAccounts?"*) [ -f "$T/bacct" ] && cat "$T/bacct" || return 1;;
    "rest --method post --url /providers/Microsoft.Billing/billingAccounts/"*CostManagement/query*)
      if [ -f "$T/cost429" ] && [ "$(cat "$T/cost429")" -gt 0 ]; then echo $(( $(cat "$T/cost429") - 1 )) > "$T/cost429"; echo "ERROR: (429) Too Many Requests" >&2; return 1; fi
      [ -f "$T/costerr" ] && { cat "$T/costerr" >&2; return 1; }
      [ -f "$T/cost" ] && cat "$T/cost" || return 1;;
    *) echo "stub: unexpected az $*" >&2; return 1;;
  esac; }
reset(){ rm -f "$T"/*; }
eq(){ n=$((n+1)); [ "$2" = "$3" ] && echo "ok    $1" || { echo "FAIL  $1: got [$2] want [$3]"; bad=1; }; }
ent(){ printf '{"value":[{"name":"%s","properties":{"parent":{"id":"%s/%s"}}}]}' "$S" "$LZ_MGP" "$1" > "$T/entities"; }

# lz_sub_parent
reset; touch "$T/child-$TID";                eq "parent: direct child of Tenant Root -> root" "$(lz_sub_parent $S $TID mg-online)" root
reset; touch "$T/child-mg-online";           eq "parent: direct child of candidate -> mg-online" "$(lz_sub_parent $S $TID mg-online)" mg-online
reset; ent mg-corp;                          eq "parent: elsewhere, entities API -> mg-corp" "$(lz_sub_parent $S $TID mg-online)" mg-corp
reset; ent "$TID";                           eq "parent: direct reads fail, entities says Tenant Root -> root (Step 5b v1 defect)" "$(lz_sub_parent $S $TID mg-online)" root
reset; ent mg-online; echo 3 > "$T/fail";    eq "parent: transient failures, then entities read on retry -> mg-online" "$(lz_sub_parent $S $TID mg-online)" mg-online
reset;                                       eq "parent: nothing readable -> unreadable" "$(lz_sub_parent $S $TID mg-online)" unreadable
reset; echo '{"value":[]}' > "$T/entities";  eq "parent: entities without the subscription -> unreadable" "$(lz_sub_parent $S $TID mg-online)" unreadable

# lz_mg_parent (P1 defect, WP6 Step 5d: a failed read printed as parent=)
reset; echo '{"name":"mg-platform","details":{"parent":{"name":"mg-alz"}}}' > "$T/mg-mg-platform"
eq "mg parent: read -> mg-alz" "$(lz_mg_parent mg-platform)" mg-alz
echo 2 > "$T/fail"; eq "mg parent: 2 transient failures, third read -> mg-alz" "$(lz_mg_parent mg-platform)" mg-alz
echo 3 > "$T/fail"; eq "mg parent: every attempt fails -> unreadable, not empty" "$(lz_mg_parent mg-platform)" unreadable
reset; echo '{"name":"mg-x","details":{}}' > "$T/mg-mg-x"; eq "mg parent: readable, no parent -> none" "$(lz_mg_parent mg-x)" none
reset; echo '[{"name":"mg-b"},{"name":"'$TID'"},{"name":"mg-a"}]' > "$T/mglist"; eq "mg names: sorted, Tenant Root left out" "$(lz_mg_names $TID)" "mg-a mg-b"
reset; lz_mg_names $TID > /dev/null; eq "mg names: unreadable list returns non-zero" "$?" 1

# lz_elevation_state (old copies: unreadable permissions = off, fail-open)
reset; echo '{"value":[{"actions":["*/read"]}]}' > "$T/perm";                                eq "elevation: read-only -> off" "$(lz_elevation_state)" off
reset; echo '{"value":[{"actions":["Microsoft.Authorization/roleAssignments/write"]}]}' > "$T/perm"; eq "elevation: roleAssignments/write -> on" "$(lz_elevation_state)" on
reset; echo '{"value":[{"actions":["*"]}]}' > "$T/perm";                                     eq "elevation: * -> on" "$(lz_elevation_state)" on
reset;                                                                                        eq "elevation: unreadable -> unreadable, not off" "$(lz_elevation_state)" unreadable
reset; echo 'not json' > "$T/perm";                                                           eq "elevation: malformed answer -> unreadable" "$(lz_elevation_state)" unreadable

# lz_sub_by_name
reset; echo '[{"name":"a","id":"id-a"},{"name":"sub-lz","id":"id-2"}]' > "$T/accounts"; eq "sub by name: exactly one -> its id" "$(lz_sub_by_name sub-lz)" id-2
reset; echo '[{"name":"sub-lz","id":"x"},{"name":"sub-lz","id":"y"}]' > "$T/accounts"; eq "sub by name: two -> empty" "$(lz_sub_by_name sub-lz)" ""
reset; echo '[]' > "$T/accounts"; lz_sub_by_name sub-lz > /dev/null;                   eq "sub by name: none -> non-zero" "$?" 1

# lz_tfvars (Step 5 defect 3: re-plan without the subscription variables)
( unset TF_VAR_subscription_id TF_VAR_subscription_id_lz1 TF_VAR_state_owner_object_id TF_VAR_tag_owner
  lz_tfvars s1 s2 o1
  # shellcheck disable=SC2154  # exported by lz_tfvars, the function under test
  echo "$TF_VAR_subscription_id|$TF_VAR_subscription_id_lz1|$TF_VAR_state_owner_object_id|$TF_VAR_tag_owner|$TF_INPUT" ) > "$T/tv"
eq "tfvars: all four exported" "$(cat "$T/tv")" "s1|s2|o1|cyber38|0"
lz_tfvars s1 "" o1; eq "tfvars: an empty value returns non-zero" "$?" 1

# lz_tf_errors (Step 5 defect 2: whole-log search matched the module's retry list in plan text)
cat > "$T/log" <<'L'
2026-12-14T18:30:00.0000000Z   + retry = { error_message_regex = ["AuthorizationFailed"] }
2026-12-14T18:31:00.0000000Z │ Error: Failed to create/update resource
2026-12-14T18:31:00.0000000Z │ RESPONSE 400: 400 Bad Request
2026-12-14T18:31:00.0000000Z │   "code": "BadRequest",
2026-12-14T18:31:00.0000000Z ╵
2026-12-14T18:31:01.0000000Z Plan text after the block: AuthorizationFailed
L
eq "tf errors: error block kept" "$(lz_tf_errors "$T/log" | grep -c 'BadRequest')" 1
eq "tf errors: plan text with AuthorizationFailed left out" "$(lz_tf_errors "$T/log" | grep -c 'AuthorizationFailed')" 0
printf 'Plan: 1 to add\n' > "$T/log2"; eq "tf errors: a log without errors gives nothing" "$(lz_tf_errors "$T/log2")" ""

# ---- WP6 Step 6 helpers ----
# lz_inventory
reset; echo '[]' > "$T/groups"; echo '[]' > "$T/resources"; eq "inventory: empty subscription -> nothing, return 0" "$(lz_inventory $S; echo "rc=$?")" "rc=0"
reset; echo '[{"name":"NetworkWatcherRG"}]' > "$T/groups"; echo '[{"type":"Microsoft.Network/networkWatchers","name":"NetworkWatcher_eastus2","resourceGroup":"NetworkWatcherRG"}]' > "$T/resources"
eq "inventory: rg and resource lines, type lower case" "$(lz_inventory $S | paste -sd' ')" "res|microsoft.network/networkwatchers|NetworkWatcher_eastus2|NetworkWatcherRG rg|NetworkWatcherRG"
rm -f "$T/resources"; lz_inventory $S > /dev/null; eq "inventory: resource list unreadable -> non-zero (not an empty subscription)" "$?" 1
# lz_untagged
reset; echo '[{"name":"rg-a","tags":{"owner":"x","environment":"prod"}},{"name":"rg-b","tags":{"owner":"x"}}]' > "$T/groups"; echo '[{"name":"res-c"}]' > "$T/resources"
eq "untagged: a group missing a key and a resource with no tags" "$(lz_untagged $S "owner environment" | paste -sd' ')" "res-c rg-b"
# lz_budgets (S6-1: roles only, emails counted never printed)
reset; echo '{"value":[{"name":"budget-lz-online-prod-001","properties":{"amount":10,"timeGrain":"Monthly","notifications":{"a":{"contactRoles":["Owner"]},"b":{"contactRoles":["Owner"]},"c":{"contactRoles":["Owner"]},"d":{"contactRoles":["Owner"]}}}}]}' > "$T/budgets"
eq "budgets: name|amount|grain|4 notifications|Owner|0 emails" "$(lz_budgets $S)" "budget-lz-online-prod-001|10|Monthly|4|Owner|0"
AT=@  # the fixture address is assembled at run time: tracked files hold no email address (P15c)
reset; echo '{"value":[{"name":"b","properties":{"amount":25,"timeGrain":"Monthly","notifications":{"a":{"contactEmails":["x'"$AT"'y.example"]}}}}]}' > "$T/budgets"
eq "budgets: an email is counted, not printed" "$(lz_budgets $S)" "b|25|Monthly|1||1"
reset; echo '{"value":[]}' > "$T/budgets"; eq "budgets: none -> nothing, return 0" "$(lz_budgets $S; echo "rc=$?")" "rc=0"
reset; lz_budgets $S > /dev/null; eq "budgets: unreadable -> non-zero" "$?" 1
# lz_sub_diag
reset; echo '{"value":[{"name":"diag-x","properties":{"workspaceId":"/subscriptions/S1/RG/W","logs":[{"category":"Policy","enabled":true},{"category":"Administrative","enabled":true},{"category":"Alert","enabled":false}]}}]}' > "$T/diag"
eq "diag: name|workspace lower|enabled categories sorted" "$(lz_sub_diag $S)" "diag-x|/subscriptions/s1/rg/w|Administrative,Policy"
reset; lz_sub_diag $S > /dev/null; eq "diag: unreadable -> non-zero" "$?" 1
# lz_sec_contacts (F-036)
reset; echo '{"value":[]}' > "$T/contacts"; eq "contacts: 0" "$(lz_sec_contacts $S)" 0
reset; echo 'oops' > "$T/contacts"; lz_sec_contacts $S > /dev/null; eq "contacts: malformed -> non-zero" "$?" 1
# lz_billing_mtd (P27)
reset; echo '{"value":[{"name":"BA1","properties":{"agreementType":"MicrosoftCustomerAgreement"}}]}' > "$T/bacct"; echo '{"properties":{"rows":[[3.25,"USD"]]}}' > "$T/cost"
eq "billing MTD: amount currency" "$(lz_billing_mtd)" "3.25 USD"
echo '{"properties":{"rows":[]}}' > "$T/cost"; eq "billing MTD: no rows -> 0 USD" "$(lz_billing_mtd)" "0 USD"
rm -f "$T/cost"; lz_billing_mtd > /dev/null 2>&1; eq "billing MTD: query refused -> non-zero" "$?" 1
echo '{"properties":{"rows":[[1.5,"USD"]]}}' > "$T/cost"; echo 2 > "$T/cost429"; eq "billing MTD: two 429s, then read -> amount" "$(lz_billing_mtd 2>/dev/null)" "1.5 USD"
echo 3 > "$T/cost429"; eq "billing MTD: 429 on every attempt -> cause throttled on stderr" "$(lz_billing_mtd 2>&1 >/dev/null)" "lz_billing_mtd: throttled"
rm -f "$T/cost429"; echo 'ERROR: (AuthorizationFailed) The client does not have authorization for billingAccounts/BA1' > "$T/costerr"
eq "billing MTD: other refusal -> its code only, no ID, no retry" "$(lz_billing_mtd 2>&1 >/dev/null)" "lz_billing_mtd: AuthorizationFailed"
rm -f "$T/costerr"
reset; echo '{"value":[{"name":"A","properties":{"agreementType":"MicrosoftCustomerAgreement"}},{"name":"B","properties":{"agreementType":"MicrosoftCustomerAgreement"}}]}' > "$T/bacct"
eq "billing MTD: two MCA accounts -> cause no-mca-account" "$(lz_billing_mtd 2>&1 >/dev/null)" "lz_billing_mtd: no-mca-account"

# ---- WP6 Step 7a helpers (fixtures: scripts/tests/fixtures/wp6-step7a, Azure REST response shapes) ----
FX=scripts/tests/fixtures/wp6-step7a
# lz_num_eq (F-059: Azure returns the budget amount as 10.0; the Step 7a-0 preflight compared it as the text "10")
lz_num_eq 10 10.0; eq "num eq: 10 = 10.0" "$?" 0
lz_num_eq 10.00 10; eq "num eq: 10.00 = 10" "$?" 0
lz_num_eq 10.5 10; eq "num eq: 10.5 != 10 -> 1 (FAIL)" "$?" 1
lz_num_eq 10x 10; eq "num eq: malformed 10x -> 2 (OPEN, never equal)" "$?" 2
lz_num_eq "" 10; eq "num eq: missing -> 2 (OPEN, never a match)" "$?" 2
lz_num_eq "1e1" 10; eq "num eq: exponent form not accepted -> 2" "$?" 2
reset; echo '{"value":[{"name":"budget-lz-online-prod-001","properties":{"amount":10.0,"timeGrain":"Monthly","notifications":{"a":{"contactRoles":["Owner"]},"b":{"contactRoles":["Owner"]},"c":{"contactRoles":["Owner"]},"d":{"contactRoles":["Owner"]}}}}]}' > "$T/budgets"
b10=$(lz_budgets $S); eq "budgets: Azure's 10.0 is passed through as read" "$b10" "budget-lz-online-prod-001|10.0|Monthly|4|Owner|0"
lz_num_eq "$(cut -d'|' -f2 <<<"$b10")" 10; eq "budgets: Azure's 10.0 equals the US\$10 budget numerically (F-059 regression)" "$?" 0
# lz_spoke_state
SP="rg-network-online-prod-eus2-001 vnet-spoke-online-prod-eus2-001 nsg-workload-online-prod-eus2-001 stflowonlineeus2001"
reset; cp $FX/vnet.json "$T/vnet"; cp $FX/nsg.json "$T/nsg"; cp $FX/storage.json "$T/sa"
# shellcheck disable=SC2086  # SP is four words on purpose
eq "spoke: the reviewed spoke, names only" "$(lz_spoke_state $S $SP | paste -sd' ')" "vnet|10.101.0.0/24|peerings=0|subnets=1 subnet|snet-workload-online-prod-eus2-001|10.101.0.0/26|nsg=nsg-workload-online-prod-eus2-001|default-outbound=false nsg|nsg-workload-online-prod-eus2-001|custom-rules=0 account|StorageV2|Standard_LRS|shared-key=false|https-only=true|tls=TLS1_2|blob-public=false|cross-tenant=false|firewall=Deny|bypass=AzureServices|ip-rules=0|vnet-rules=0"
# shellcheck disable=SC2086
eq "spoke: no identifier printed" "$(lz_spoke_state $S $SP | grep -c '/subscriptions/\|00000000-')" 0
jq 'del(.properties.allowSharedKeyAccess)' $FX/storage.json > "$T/sa"
# shellcheck disable=SC2086
eq "spoke: allowSharedKeyAccess absent -> unset (= enabled), never false" "$(lz_spoke_state $S $SP | grep '^account' | cut -d'|' -f4)" "shared-key=unset"
jq '.properties.networkAcls.defaultAction = "Allow"' $FX/storage.json > "$T/sa"
# shellcheck disable=SC2086
eq "spoke: firewall default Allow is seen" "$(lz_spoke_state $S $SP | grep -o 'firewall=[A-Za-z]*')" "firewall=Allow"
jq '.properties.networkAcls.ipRules = [{"value":"203.0.113.10","action":"Allow"}] | .properties.networkAcls.virtualNetworkRules = [{"id":"x","action":"Allow"}]' $FX/storage.json > "$T/sa"
# shellcheck disable=SC2086
eq "spoke: IP and VNet firewall rules are counted" "$(lz_spoke_state $S $SP | grep -oE '(ip|vnet)-rules=[0-9]+' | paste -sd' ')" "ip-rules=1 vnet-rules=1"
jq 'del(.properties.networkAcls)' $FX/storage.json > "$T/sa"
# shellcheck disable=SC2086
eq "spoke: no networkAcls -> firewall=unset (never Deny)" "$(lz_spoke_state $S $SP | grep -o 'firewall=[A-Za-z]*')" "firewall=unset"
cp $FX/storage.json "$T/sa"; jq '.properties.securityRules = [{"name":"allow-x","properties":{"access":"Allow","direction":"Inbound","priority":100}}]' $FX/nsg.json > "$T/nsg"
# shellcheck disable=SC2086
eq "spoke: one custom rule counted; the 6 default rules never" "$(lz_spoke_state $S $SP | grep '^nsg')" "nsg|nsg-workload-online-prod-eus2-001|custom-rules=1"
cp $FX/nsg.json "$T/nsg"; jq '.properties.virtualNetworkPeerings = [{"name":"to-hub"}]' $FX/vnet.json > "$T/vnet"
# shellcheck disable=SC2086
eq "spoke: a peering is counted" "$(lz_spoke_state $S $SP | grep -o 'peerings=[0-9]*')" "peerings=1"
jq 'del(.properties.subnets[0].properties.networkSecurityGroup)' $FX/vnet.json > "$T/vnet"
# shellcheck disable=SC2086
eq "spoke: subnet without NSG -> nsg=none" "$(lz_spoke_state $S $SP | grep -o 'nsg=[^|]*' | head -1)" "nsg=none"
cp $FX/vnet.json "$T/vnet"; rm -f "$T/sa"
# shellcheck disable=SC2086
lz_spoke_state $S $SP > /dev/null; eq "spoke: storage unreadable -> non-zero (never a partial answer)" "$?" 1
# lz_flow_logs
FW="NetworkWatcherRG NetworkWatcher_eastus2"; S2=00000000-0000-0000-0000-000000000002
reset; cp $FX/flowlogs.json "$T/flowlogs"
# shellcheck disable=SC2086
eq "flow logs: the reviewed flow log (empty flowAnalyticsConfiguration = no traffic analytics)" "$(lz_flow_logs $S2 $FW)" "fl-vnet-spoke-online-prod-eus2-001|enabled=true|version=2|retention=true/7|traffic-analytics=false|target=virtualnetworks/vnet-spoke-online-prod-eus2-001|target-same-sub=true|storage=stflowonlineeus2001|storage-same-sub=true"
jq '.value[0].properties.flowAnalyticsConfiguration = {"networkWatcherFlowAnalyticsConfiguration":{"enabled":true,"trafficAnalyticsInterval":60}}' $FX/flowlogs.json > "$T/flowlogs"
# shellcheck disable=SC2086
eq "flow logs: traffic analytics on is seen" "$(lz_flow_logs $S2 $FW | grep -o 'traffic-analytics=[a-z]*')" "traffic-analytics=true"
jq '.value[0].properties.storageId |= sub("00000000-0000-0000-0000-000000000002";"00000000-0000-0000-0000-000000000009")' $FX/flowlogs.json > "$T/flowlogs"
# shellcheck disable=SC2086
eq "flow logs: storage in another subscription is seen" "$(lz_flow_logs $S2 $FW | grep -o 'storage-same-sub=[a-z]*')" "storage-same-sub=false"
echo '{"value":[]}' > "$T/flowlogs"
# shellcheck disable=SC2086
eq "flow logs: none -> nothing, return 0" "$(lz_flow_logs $S2 $FW; echo "rc=$?")" "rc=0"
rm -f "$T/flowlogs"
# shellcheck disable=SC2086
lz_flow_logs $S2 $FW > /dev/null; eq "flow logs: unreadable -> non-zero" "$?" 1

# lz_res_diag (WP6 Step 8: the blob-service diagnostic setting)
BS=/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg-network-online-prod-eus2-001/providers/Microsoft.Storage/storageAccounts/stflowonlineeus2001/blobServices/default
reset; echo '{"value":[{"name":"diag-flowlog-writes-to-law-mgmt","properties":{"workspaceId":"/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/RG-MGMT-PROD-EUS2-001/providers/Microsoft.OperationalInsights/workspaces/law-mgmt-prod-eus2-001","logs":[{"category":"StorageRead","enabled":false},{"category":"StorageWrite","enabled":true}],"metrics":[{"category":"Transaction","enabled":false}]}}]}' > "$T/diag"
eq "resource diag: StorageWrite only, workspace lower case, metrics off" "$(lz_res_diag $BS | cut -d'|' -f1,3,4)" "diag-flowlog-writes-to-law-mgmt|logs=StorageWrite|metrics="
eq "resource diag: workspace ID lower case for comparison" "$(lz_res_diag $BS | cut -d'|' -f2 | grep -c 'rg-mgmt-prod-eus2-001')" 1
rm -f "$T/diag"; lz_res_diag $BS > /dev/null; eq "resource diag: unreadable -> non-zero" "$?" 1
# lz_blob_writes (WP6 Step 8 proof; no blob name, URI, caller or subscription ID in the output)
MAC=002248AABBCC; CIDX=11111111-2222-3333-4444-555555555555
reset; echo '{"tables":[{"rows":[[42]]}]}' > "$T/lawc"
echo '{"tables":[{"rows":[["2026-12-30T14:00:00Z","PutBlockList","201","OAuth","insights-logs-flowlogflowevent","yes",3],["2026-12-30T14:00:00Z","PutBlock","201","OAuth","insights-logs-flowlogflowevent","yes",6]]}]}' > "$T/laww"
eq "blob writes: grouped rows and the positive control" "$(lz_blob_writes $CIDX stflowonlineeus2001 24 $MAC | paste -sd' ')" "2026-12-30T14:00:00Z|PutBlockList|201|OAuth|insights-logs-flowlogflowevent|mac=yes|3 2026-12-30T14:00:00Z|PutBlock|201|OAuth|insights-logs-flowlogflowevent|mac=yes|6 rows=42"
eq "blob writes: the query names the account, the window and the MAC" "$(grep "ago(24h)" "$T/calls" | grep -F "AccountName =~ 'stflowonlineeus2001'" | grep -cF "mac == '$MAC'")|$(grep -c "ago(24h)" "$T/calls")" "1|2"
echo '{"tables":[{"rows":[]}]}' > "$T/laww"; echo '{"tables":[{"rows":[[0]]}]}' > "$T/lawc"
eq "blob writes: nothing delivered -> rows=0 only (positive control fails, never a PASS)" "$(lz_blob_writes $CIDX stflowonlineeus2001 24 $MAC)" "rows=0"
rm -f "$T/laww"; lz_blob_writes $CIDX stflowonlineeus2001 24 $MAC > /dev/null; eq "blob writes: group query unreadable -> non-zero" "$?" 1
echo '{"tables":[{"rows":[]}]}' > "$T/laww"; rm -f "$T/lawc"; lz_blob_writes $CIDX stflowonlineeus2001 24 $MAC > /dev/null; eq "blob writes: count unreadable -> non-zero" "$?" 1
echo '{"tables":[{"rows":[[1]]}]}' > "$T/lawc"
lz_blob_writes $CIDX stflowonlineeus2001 24 00-22-48-AA-BB-CC > /dev/null; eq "blob writes: a MAC with separators is refused (no KQL built from it)" "$?" 1
lz_blob_writes $CIDX "x' or 1==1" 24 $MAC > /dev/null; eq "blob writes: an account name outside [a-z0-9] is refused" "$?" 1

[ $bad = 0 ] && echo "PASS  az-lookups self-test: $n cases (parent, management-group parent, elevation, subscription by name, Terraform variables, error blocks, inventory, tags, budgets, diagnostic settings, resource diagnostic settings, blob writes, security contacts, billing cost, numeric amount, spoke, flow logs), each unreadable path gives unreadable or non-zero" \
  || { echo "FAIL  az-lookups self-test"; exit 1; }
