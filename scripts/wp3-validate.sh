#!/usr/bin/env bash
# WP3 acceptance checks V1-V12 (management stack). READ-ONLY (az, gh, git, terraform init/output/plan -lock=false).
# Exit 0 PASS, 1 FAIL, 2 OPEN. Run IDs and timestamps come from docs/validation/wp3/runs.env (no IDs of any tenant object).
# Lessons from WP3 defects: no set -e (D-7/D-8: every check tests its own result), every az call has stdin closed and a
# time limit (D-7b: no hidden prompts), Log Analytics is queried with az rest (no extension).
set -uo pipefail
f=0; o=0
pass(){ echo "PASS  $1"; }; fail(){ echo "FAIL  $1"; f=$((f+1)); }; open(){ echo "OPEN  $1"; o=$((o+1)); }
R=cyberpac38/azure-enterprise-landing-zone; RULESET=28234009
RG=rg-mgmt-prod-eus2-001; LAW=law-mgmt-prod-eus2-001; SA=stlztfstateprodeus2001; STATE_RG=rg-tfstate-prod-eus2-001
S10=stacks/10-management; S00=stacks/00-bootstrap; RUNS=docs/validation/wp3/runs.env
az(){ timeout 120 az "$@" < /dev/null; }
lst(){ jq 'if type=="object" then (.value // []) else . end'; }
copy(){ local W; W=$(mktemp -d); tar -C "$1" --exclude=.terraform -cf - . | tar -C "$W" -xf -; echo "$W"; }
[ -f "$S10/main.tf" ] || { echo "Run from the repository root"; exit 2; }
[ -f "$RUNS" ] || { echo "OPEN  $RUNS missing"; exit 2; }
# shellcheck disable=SC1090
. "$RUNS"
for v in APPLY_RUN REFRESH_RUN NOOP_APPLY_RUN HANDOVER_APPLY_RUN REBUILD_RUN DESTROYED_AT WS_CREATED_BEFORE RBAC_BASELINE DAILY_CAP; do
  [ -n "${!v:-}" ] || { echo "OPEN  $RUNS has no $v"; exit 2; }; done
echo "WP3 validator  $(date -u +%FT%TZ)"
SUB=$(az account show --query id -o tsv); [ -n "$SUB" ] || { echo "OPEN  not signed in to Azure"; exit 2; }

# V1 workspace properties
ws=$(az monitor log-analytics workspace show -g $RG -n $LAW -o json 2>/dev/null)
if [ -z "$ws" ]; then fail "V1 workspace $LAW not found"; else
  jq -e --argjson cap "$DAILY_CAP" '.sku.name=="PerGB2018" and .workspaceCapping.dailyQuotaGb==$cap and .retentionInDays==30
      and .features.disableLocalAuth==true and .location=="eastus2"
      and ([.tags|keys[]] | contains(["owner","environment","workload","cost-center","managed-by","repository"]))' <<<"$ws" > /dev/null \
    && pass "V1 workspace: PerGB2018, cap $DAILY_CAP GB/day, 30 days, local auth disabled, eastus2, required tags" \
    || fail "V1 workspace: $(jq -c '{sku:.sku.name,cap:.workspaceCapping.dailyQuotaGb,ret:.retentionInDays,localAuthDisabled:.features.disableLocalAuth,loc:.location}' <<<"$ws")"
fi

# V2 subscription activity-log diagnostic setting
sd=$(az monitor diagnostic-settings subscription list -o json 2>/dev/null | lst | jq --arg l "$LAW" '[.[] | select(.name=="diag-activitylog-to-law-mgmt")][0] // {}')
n=$(jq '[.logs[]? | select(.enabled)] | length' <<<"$sd"); dst=$(jq -r --arg l "$LAW" '(.workspaceId // "" | ascii_downcase | endswith("/workspaces/"+$l))' <<<"$sd")
[ "$n" = 8 ] && [ "$dst" = true ] && pass "V2 activity log: 8 categories to $LAW" || fail "V2 activity log setting: $n categories, destination ok=$dst"

# V3 activity rows (Log Analytics REST API)
cid=$(jq -r '.customerId // empty' <<<"$ws")
out=$(timeout 60 az rest --method post --resource https://api.loganalytics.io --url "https://api.loganalytics.io/v1/workspaces/$cid/query" \
      --body '{"query":"AzureActivity | where TimeGenerated > ago(7d) | count"}' < /dev/null 2>/dev/null); rc=$?
rows=$(jq -r '.tables[0].rows[0][0] // empty' <<<"$out" 2>/dev/null)
if [ $rc -ne 0 ] || [ -z "$rows" ]; then fail "V3 activity query failed (exit $rc)"
elif [ "$rows" -gt 0 ]; then pass "V3 AzureActivity rows in the last 7 days (rebuilt workspace): $rows"
else open "V3 no AzureActivity rows yet (workspace created $(jq -r .createdDate <<<"$ws"))"; fi

# V4 state-account blob logging, owned by 00-bootstrap (DP4 B)
SA_ID=$(az storage account show -g $STATE_RG -n $SA --query id -o tsv)
bd=$(az monitor diagnostic-settings list --resource "$SA_ID/blobServices/default" -o json 2>/dev/null | lst | jq '[.[] | select(.name=="diag-stateblob-to-law-mgmt")][0] // {}')
jq -e --arg l "$LAW" '([.logs[]? | select(.enabled) | .category] | index("StorageRead")) and (.workspaceId // "" | ascii_downcase | endswith("/workspaces/"+$l))' <<<"$bd" > /dev/null \
  && pass "V4 state blob read logging to $LAW" || fail "V4 state blob setting missing, read logging off, or wrong destination"
grep -q 'resource "azurerm_monitor_diagnostic_setting" "state_blob"' $S00/logging.tf 2>/dev/null && ! grep -q 'state_blob' $S10/main.tf \
  && grep -q 'azurerm_monitor_diagnostic_setting.state_blob, # inside the locked scope' $S00/main.tf \
  && pass "V4 setting owned by 00-bootstrap (deleted after the lock), absent from 10-management" || fail "V4 ownership in code"
grep -q '#checkov:skip=CKV2_AZURE_21:Blob read/write/delete logging is a diagnostic setting' $S00/main.tf \
  && pass "V4 CKV2_AZURE_21 skip states the real control" || fail "V4 CKV2_AZURE_21 skip reason"

# V5 state and outputs; 00-bootstrap plan clean after the import
W=$(copy $S10); keys=$( cd "$W" && terraform init -input=false -no-color > /dev/null 2>&1 && terraform output -json 2>/dev/null | jq -c 'keys' ); rm -rf "$W"
[ "$keys" = '["location","log_analytics_workspace_id","log_analytics_workspace_name","resource_group_name"]' ] \
  && pass "V5 10-management outputs readable from remote state: $keys" || fail "V5 outputs: [$keys]"
W=$(copy $S00)
brc=$( cd "$W" && terraform init -input=false -no-color > /dev/null 2>&1 || { echo init; exit 0; }
  TF_VAR_subscription_id=$SUB TF_VAR_tag_owner=cyber38 TF_VAR_state_owner_object_id=$(az ad signed-in-user show --query id -o tsv) \
    terraform plan -lock=false -input=false -no-color -detailed-exitcode > /dev/null 2>&1; echo $? ); rm -rf "$W"
[ "$brc" = 0 ] && pass "V5 00-bootstrap plan: no changes (blob setting imported cleanly)" || fail "V5 00-bootstrap plan exit=$brc"

# V6-V8 CI evidence. Each run's metadata and jobs are fetched ONCE through the REST API, with up to 3 tries, and any gh
# error is printed (gate run 2026-12-04: V6/V7 failed with every printed value correct while the same lookups passed
# when run by hand; the first version discarded gh errors and did not print the conditions that failed).
WF=.github/workflows/terraform-ci.yml
ghj(){ local out err i; for i in 1 2 3; do
    out=$(gh api "$1" 2>"$TMPE") && jq -e . <<<"$out" > /dev/null 2>&1 && { echo "$out"; return 0; }
    err=$(head -c 300 "$TMPE"); sleep $((i*3)); done
  echo "GHERR $1: ${err:-invalid JSON}" >&2; return 1; }
TMPE=$(mktemp)
declare -A M J
for k in REFRESH_RUN APPLY_RUN HANDOVER_APPLY_RUN REBUILD_RUN NOOP_APPLY_RUN; do id=${!k}
  M[$k]=$(ghj "repos/$R/actions/runs/$id" | jq -c '{event,conclusion,path,head_branch,created_at,run_attempt}')
  J[$k]=$(ghj "repos/$R/actions/runs/$id/attempts/$(jq -r '.run_attempt // 1' <<<"${M[$k]:-{\}}")/jobs?per_page=100" | jq -c '[.jobs[] | {name,conclusion,steps:[.steps[]? | {name,conclusion}]}]')
done
rm -f "$TMPE"
f_(){ jq -r "$2" <<<"${M[$1]:-{\}}" 2>/dev/null; }
jc(){ jq -r --arg j "$2" '[.[] | select(.name==$j) | .conclusion] | if length==1 then .[0] else "n=\(length)" end' <<<"${J[$1]:-[]}" 2>/dev/null; }
sc(){ jq -r --arg j "$2" --arg s "$3" '[.[] | select(.name==$j) | .steps[] | select(.name==$s) | .conclusion] | if length==1 then .[0] else "n=\(length)" end' <<<"${J[$1]:-[]}" 2>/dev/null; }
k=REFRESH_RUN; ev=$(f_ $k .event); co=$(f_ $k .conclusion); wf=$(f_ $k .path); pj=$(jc $k 'plan (10-management)')
d=$(mktemp -d); gh run download "$REFRESH_RUN" -R $R -n plan-summary-10-management -D "$d" > /dev/null 2>&1; sz=$(wc -c < "$d/plan-summary-10-management.txt" 2>/dev/null || echo missing); rm -rf "$d"
[ "$ev" = pull_request ] && [ "$co" = success ] && [ "$wf" = $WF ] && [ "$pj" = success ] && [ "$sz" = 0 ] \
  && pass "V6 Reader plan identity refreshed the live workspace, empty plan (run $REFRESH_RUN)" \
  || fail "V6 refresh run $REFRESH_RUN: event=$ev conclusion=$co path=$wf plan-job=$pj summary-bytes=$sz"
CMP='Plan on main and compare with the reviewed plan'; APL='Apply the compared plan'; AJ='apply (10-management)'
for pair in "APPLY_RUN:success" "HANDOVER_APPLY_RUN:success" "REBUILD_RUN:success" "NOOP_APPLY_RUN:skipped"; do
  k=${pair%%:*}; want=${pair#*:}; id=${!k}
  ev=$(f_ $k .event); co=$(f_ $k .conclusion); wf=$(f_ $k .path); br=$(f_ $k .head_branch)
  aj=$(jc $k "$AJ"); cs=$(sc $k "$AJ" "$CMP"); as=$(sc $k "$AJ" "$APL")
  [ "$ev" = push ] && [ "$br" = main ] && [ "$co" = success ] && [ "$wf" = $WF ] && [ "$aj" = success ] && [ "$cs" = success ] && [ "$as" = "$want" ] \
    && pass "V7 $k $id: push to main, approved, compared, apply step $want" \
    || fail "V7 $k $id: event=$ev branch=$br conclusion=$co path=$wf apply-job=$aj compare-step=$cs apply-step=$as (want $want)"
done
rb_at=$(f_ REBUILD_RUN .created_at); c=$(jq -r '.createdDate // empty' <<<"$ws")
ep(){ date -u -d "$1" +%s 2>/dev/null || echo x; }
e0=$(ep "$WS_CREATED_BEFORE"); e1=$(ep "$DESTROYED_AT"); e2=$(ep "$rb_at"); e3=$(ep "$c")
[[ "$e0$e1$e2$e3" =~ ^[0-9]+$ ]] && [ "$e0" -lt "$e1" ] && [ "$e1" -lt "$e2" ] && [ "$e1" -lt "$e3" ] \
  && pass "V8 rehearsal: workspace of $WS_CREATED_BEFORE destroyed $DESTROYED_AT, rebuilt by CI $rb_at (workspace created $c)" \
  || fail "V8 rehearsal order: before=$WS_CREATED_BEFORE destroyed=$DESTROYED_AT rebuild_run=$rb_at workspace=$c"

# V9 nothing extra
t=$(az resource list -g $RG --query "[].type" -o tsv | sort | paste -sd,)
[ "$t" = Microsoft.OperationalInsights/workspaces ] && pass "V9 $RG holds only the workspace (no solutions, automation, DCRs, identities)" || fail "V9 $RG resources: $t"
rb=$(az role assignment list --scope "/subscriptions/$SUB" -o json | jq --arg s "/subscriptions/$SUB" '[.[] | select(.scope==$s)] | length')
[ "$rb" = "$RBAC_BASELINE" ] && pass "V9 role assignments at subscription scope unchanged ($rb)" || fail "V9 role assignments $rb, baseline $RBAC_BASELINE"

# V10 WP1/WP2 controls untouched
n=$(az resource list -g $STATE_RG --query "length(@)" -o tsv); lk=$(az lock list -g $STATE_RG --query "[?level=='CanNotDelete'] | length(@)" -o tsv)
[ "$n" = 3 ] && [ "$lk" = 1 ] && pass "V10 $STATE_RG: 3 resources, CanNotDelete lock" || fail "V10 $STATE_RG: $n resources, $lk locks"
rs=$(gh api "repos/$R/rulesets/$RULESET" 2>/dev/null)
[ "$(jq -r '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[].context] | index("ci-result") != null' <<<"$rs")" = true ] \
  && [ "$(jq '.bypass_actors | length' <<<"$rs")" = 0 ] && [ "$(jq -r .enforcement <<<"$rs")" = active ] \
  && pass "V10 protect-main: ci-result required, active, no bypass actors" || fail "V10 ruleset changed"
env=$(gh api "repos/$R/environments/production" 2>/dev/null); pol=$(gh api "repos/$R/environments/production/deployment-branch-policies" --jq '[.branch_policies[].name] | join(",")' 2>/dev/null)
[ "$(jq '[.protection_rules[]? | select(.type=="required_reviewers")] | length' <<<"$env")" -ge 1 ] && [ "$pol" = main ] \
  && pass "V10 production: required reviewer, main only" || fail "V10 production environment changed (policies: $pol)"
b=$(az consumption budget list -o json 2>/dev/null | jq -r '[.[] | select(.name=="LandingZone-Lab") | ((.amount|tonumber)==25 and (.notifications|length)==4)] | if length==1 then .[0] else "missing" end')
[ "$b" = true ] && pass "V10 budget LandingZone-Lab US\$25 with 4 notifications" || fail "V10 budget: '$b'"

# V11 static guards
[ "$(grep -c 'prevent_destroy = true' $S10/main.tf)" = 2 ] && ! grep -qE 'tflint-ignore|checkov:skip|^removed' $S10/*.tf \
  && pass "V11 10-management: prevent_destroy on RG and workspace; no ignores, skips or removed blocks" || fail "V11 10-management static guards"
grep -q 'var.daily_quota_gb <= 0.05' $S10/variables.tf && ! grep -rq 'avm-ptn-alz-management\|azurerm_automation_account\|azurerm_log_analytics_solution\|azurerm_monitor_data_collection_rule\|azurerm_user_assigned_identity' $S10/*.tf \
  && pass "V11 cap ceiling enforced by validation; no module, automation, solutions, DCRs or identities (DP1, DP3)" || fail "V11 design guards"

# V12 evidence hygiene
g=$(grep -rEl '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}' docs/validation/wp3/ 2>/dev/null)
[ -z "$g" ] && pass "V12 no GUIDs in docs/validation/wp3/" || fail "V12 GUIDs in: $g"

echo "----"
[ $f -gt 0 ] && { echo "RESULT: FAIL ($f fail, $o open)"; exit 1; }
[ $o -gt 0 ] && { echo "RESULT: OPEN ($o open)"; exit 2; }
echo "RESULT: PASS"
