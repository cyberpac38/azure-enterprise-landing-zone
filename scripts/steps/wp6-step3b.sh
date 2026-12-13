#!/usr/bin/env bash
# WP6 Step 3b: CREATE subscription 2 (owner, outside Terraform; explicit owner go required). Owner decisions 2026-12-11:
# S3-1 A display name sub-lz-online-prod-001, S3-2 A scripted alias, S3-3 A owner registers the provider list.
#   WP6_S3_GO=sub-lz-online-prod-001 bash ~/wp6-step3b.sh create; echo "exit=$?"
#        once: alias PUT (billing scope = the single invoice section, workload Production), wait for Succeeded and
#        Enabled; secret AZURE_SUBSCRIPTION_ID_LZ1 set from a variable on stdin; providers registered; then verify.
#   bash ~/wp6-step3b.sh resume; echo "exit=$?"   v2 (v3 refreshes the local az profile): after create stopped past a Succeeded alias: waits up to 15 min
#        for the subscription to be visible and Enabled, then secret, providers, read-back (each idempotent).
#   bash ~/wp6-step3b.sh verify; echo "exit=$?"   READ-ONLY read-back, re-runnable (Azure propagation can lag).
# Run from ~/src/azure-enterprise-landing-zone, elevation OFF.
# Files: ~/wp6-s3.env (alias name and times, no IDs), ~/wp6-step3b.txt (this output, masked). Repository: none.
# Azure: +1 subscription (MCA Individual, Tenant Root group), 13 provider registrations on it. GitHub: +1 secret.
# Cost: US$0 (empty subscription; Defender plans Free, checked). Rollback (before the 3c merge): gh secret delete
#   AZURE_SUBSCRIPTION_ID_LZ1; POST /subscriptions/<id>/providers/Microsoft.Subscription/cancel (empty subscription).
# Security: output masked at the outermost pipe (F-026, F-035). The subscription ID lives only in a variable and reaches
#   gh on stdin. Billing account/profile/invoice-section IDs are not GUID-shaped: never printed, scrubbed from errors.
set -uo pipefail
if [ -z "${WP6_S3B_INNER:-}" ]; then
  WP6_S3B_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step3b.txt"
  exit "${PIPESTATUS[0]}"
fi
R=cyberpac38/azure-enterprise-landing-zone; BASE=ec876f2; NAME=sub-lz-online-prod-001; MODE=${1:-}; ENVF="$HOME/wp6-s3.env"
# v4: all 13 are registered explicitly. v1-v3 assumed the 3 "core" providers are registered on a new subscription;
# Microsoft.Management was not (moving a subscription into a group needs it, Step 5).
REG="Microsoft.Network Microsoft.Compute Microsoft.Storage Microsoft.Insights Microsoft.Consumption Microsoft.CostManagement Microsoft.OperationalInsights Microsoft.Security Microsoft.PolicyInsights Microsoft.GuestConfiguration Microsoft.Management Microsoft.Authorization Microsoft.Resources"
CORE=""
SECRETS5="AZURE_CLIENT_ID_APPLY AZURE_CLIENT_ID_PLAN AZURE_STATE_OWNER_OBJECT_ID AZURE_SUBSCRIPTION_ID AZURE_TENANT_ID"
SECRETS6="AZURE_CLIENT_ID_APPLY AZURE_CLIENT_ID_PLAN AZURE_STATE_OWNER_OBJECT_ID AZURE_SUBSCRIPTION_ID AZURE_SUBSCRIPTION_ID_LZ1 AZURE_TENANT_ID"
OWNER=8e3af657-a8ff-443c-a75c-2fe8c4bcb635
BA=""; BP=""; IS=""; o=0
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 180 az "$@" < /dev/null; }
scrub(){ local m=$1 x; for x in $BA $BP $IS; do [ -n "$x" ] && m=${m//$x/<billing-id>}; done; printf '%s' "${m:0:300}"; }
rest(){ # $1 method, $2 URL, [$3 body file] -> JSON; scrubbed error on failure
  local out e; e=$(mktemp)
  out=$(az rest --method "$1" --url "$2" ${3:+--body "@$3"} -o json 2> "$e") && { rm -f "$e"; [ -n "$out" ] && echo "$out" || echo "{}"; return 0; }
  echo "    $1 failed: $(scrub "$(tr '\n' ' ' < "$e")")" >&2; rm -f "$e"; return 1; }
res(){ echo "  $1: $2"; [ "$2" = PASS ] || o=$((o+1)); }
pre(){
  [ -f stacks/20-alz-core/main.tf ] || stop "run from the repository root"
  [ -z "$(git status --porcelain)" ] || stop "working tree not clean"
  az account show > /dev/null 2>&1 || stop "not signed in (az login)"
  perm=$(rest get "/providers/Microsoft.Management/managementGroups/mg-alz/providers/Microsoft.Authorization/permissions?api-version=2022-04-01") || stop "cannot read permissions"
  jq -e '[.value[].actions[]] | any(. == "*" or . == "Microsoft.Authorization/*" or . == "Microsoft.Authorization/roleAssignments/write")' <<<"$perm" > /dev/null && stop "elevation is on; turn it off"
  TID=$(az account show --query tenantId -o tsv); ME=$(az ad signed-in-user show --query id -o tsv)
  [ -n "$TID" ] && [ -n "$ME" ] || stop "cannot read tenant or signed-in user"
  echo "  elevation off; tree clean"; }
findsub(){ # sets SUB2 from the alias (preferred) or the unique display name; never printed
  SUB2=$(rest get "/providers/Microsoft.Subscription/aliases/$NAME?api-version=2021-10-01" 2>/dev/null | jq -r '.properties.subscriptionId // empty')
  [ -n "$SUB2" ] || SUB2=$(az account list --all --refresh -o json 2>/dev/null | jq -r --arg n "$NAME" '[.[] | select(.name == $n)] | if length == 1 then .[0].id else empty end'); }
secretnames(){ gh api "repos/$R/actions/secrets" --jq '[.secrets[].name] | sort | join(" ")'; }

verify(){
  echo "== read-back of subscription 2 (read-only)"
  findsub; [ -n "$SUB2" ] || stop "subscription 2 not found by alias or unique display name"
  sj=$(rest get "/subscriptions/$SUB2?api-version=2022-12-01") || stop "cannot read subscription 2"
  echo "  display name: $(jq -r .displayName <<<"$sj"); state: $(jq -r .state <<<"$sj"); quota id: $(jq -r '.subscriptionPolicies.quotaId // "-"' <<<"$sj"); spending limit: $(jq -r '.subscriptionPolicies.spendingLimit // "-"' <<<"$sj")"
  [ "$(jq -r .displayName <<<"$sj")" = "$NAME" ] && [ "$(jq -r .state <<<"$sj")" = Enabled ] && res "V1 name and state" PASS || res "V1 name or state" OPEN
  nn=$(az account list --all --refresh -o json | jq --arg n "$NAME" '[.[] | select(.name == $n)] | length'); res "V2 exactly one subscription named $NAME ($nn)" "$([ "$nn" = 1 ] && echo PASS || echo FAIL)"
  # parent group: direct read under Tenant Root, else the entities API
  par=""; az account management-group subscription show -n "$TID" -s "$SUB2" > /dev/null 2>&1 && par=root
  if [ -z "$par" ]; then ej=$(rest post "/providers/Microsoft.Management/getEntities?api-version=2021-04-01" 2>/dev/null)
    pid=$(jq -r --arg s "$SUB2" '.value[]? | select(.name == $s) | .properties.parent.id // empty' <<<"$ej" 2>/dev/null)
    case "$pid" in "") par=unreadable;; */"$TID") par=root;; *) par="${pid##*/}";; esac; fi
  echo "  parent group: $par"; res "V3 parent = Tenant Root group" "$([ "$par" = root ] && echo PASS || { [ "$par" = unreadable ] && echo OPEN || echo FAIL; })"
  ra=$(az role assignment list --scope "/subscriptions/$SUB2" --include-inherited -o json 2>/dev/null)
  echo "  role assignments (incl. inherited): $(jq 'length' <<<"$ra"); $(jq -r --arg me "$ME" '[.[] | "\(if .principalId == $me then "owner-user" else .principalType end):\(.roleDefinitionName):\(if .scope == "/" then "root" elif (.scope|test("managementGroups")) then "mg" else "sub" end)"] | join(" ")' <<<"$ra")"
  ok=$(jq -r --arg me "$ME" --arg o "$OWNER" '[.[] | select(.principalId == $me and (.roleDefinitionId|endswith($o)) and (.scope|test("^/subscriptions/[^/]+$")))] | length' <<<"$ra")
  res "V4 exactly 1 role assignment: the creator's Owner on the subscription (DP2 D-1)" "$([ "$(jq length <<<"$ra")" = 1 ] && [ "$ok" = 1 ] && echo PASS || echo FAIL)"
  nr=$(az resource list --subscription "$SUB2" --query "length(@)" -o tsv 2>/dev/null); res "V5 resources = 0 (${nr:-unreadable})" "$([ "$nr" = 0 ] && echo PASS || { [ -z "$nr" ] && echo OPEN || echo FAIL; })"
  pl=$(az provider list --subscription "$SUB2" -o json 2>/dev/null | jq -r '.[] | "\(.namespace)|\(.registrationState)"'); bad=""
  for n in $REG $CORE; do s=$(grep -i "^$n|" <<<"$pl" | cut -d'|' -f2 | head -1); [ "$s" = Registered ] || bad="$bad $n=${s:-missing}"; done
  res "V6 the 13 providers Registered (as on subscription 1)${bad:+:$bad}" "$([ -z "$bad" ] && echo PASS || echo OPEN)"
  pj=$(rest get "/subscriptions/$SUB2/providers/Microsoft.Security/pricings?api-version=2024-01-01" 2>/dev/null)
  tiers=$(jq -r '[.value[] | .properties.pricingTier] | group_by(.) | map("\(.[0])=\(length)") | join(" ")' <<<"$pj" 2>/dev/null)
  # v4: same rule as platform-validate P13 (F-012): only the built-in Discovery and FoundationalCspm may be Standard
  paid=$(jq -r '[.value[] | select(.properties.pricingTier != "Free") | .name] | sort | join(",")' <<<"$pj" 2>/dev/null)
  echo "  Defender pricings: ${tiers:-unreadable}; not Free: [${paid}]"; res "V7 Defender plans = the P13 baseline (only built-in Discovery,FoundationalCspm Standard)" "$([ -n "$tiers" ] && [ "$paid" = "Discovery,FoundationalCspm" ] && echo PASS || { [ -z "$tiers" ] && echo OPEN || echo FAIL; })"
  scj=$(rest get "/subscriptions/$SUB2/providers/Microsoft.Security/securityContacts?api-version=2023-12-01-preview" 2>/dev/null)
  sce=$(jq '[.value[]? | select((.properties.emails // "") != "")] | length' <<<"$scj" 2>/dev/null)
  echo "  security contacts with an email: ${sce:-unreadable} (values not printed)"; res "V8 no security contact on subscription 2 (DP8)" "$([ "$sce" = 0 ] && echo PASS || { [ -z "$sce" ] && echo OPEN || echo FAIL; })"
  pa=$(rest get "/subscriptions/$SUB2/providers/Microsoft.Authorization/policyAssignments?api-version=2023-04-01&\$filter=atScope()" 2>/dev/null)
  echo "  effective policy assignments: $(jq -r '[.value[]? | "\(.name)@\(if (.properties.scope|test("managementGroups")) then "tenant-root" else "sub" end)"] | sort | join(" ")' <<<"$pa" 2>/dev/null)"
  np=$(jq -r '[.value[]? | select(.properties.scope|test("managementGroups")) | .name] | sort | join(" ")' <<<"$pa" 2>/dev/null)
  res "V9 inherited assignments = the 3 Tenant Root sys.* (F-022 pin)" "$([ "$np" = "sys.blockwesteurope sys.mfa-delete sys.mfa-write" ] && echo PASS || echo OPEN)"
  q=$(az vm list-usage --location eastus2 --subscription "$SUB2" -o json 2>/dev/null | jq -r '.[] | select(.name.value == "standardBSFamily") | "\(.currentValue)/\(.limit)"')
  echo "  BS-family vCPU quota eastus2: ${q:-unreadable}"; res "V10 BS-family quota > 0 (plan assumption 4)" "$([ -n "$q" ] && [ "${q#*/}" -gt 0 ] && echo PASS || echo OPEN)"
  sn=$(secretnames); echo "  repository secrets: $sn"; res "V11 repository secrets = the 6 names (ADR-0004 Amendment 1)" "$([ "$sn" = "$SECRETS6" ] && echo PASS || echo FAIL)"
  echo "----"
  [ $o = 0 ] && { echo "STEP3B_DONE: subscription 2 created and read back (V1-V11 PASS)."; exit 0; }
  echo "STEP3B_OPEN: $o item(s) not PASS. Paste this; if only propagation-dependent items are open, re-run verify in 10 minutes."; exit 2; }

finish(){ # after the alias Succeeded: wait until visible and Enabled, secret, providers, read-back (create and resume)
  findsub; [ -n "$SUB2" ] || stop "alias has no subscription ID"
  # az rest resolves a /subscriptions/<id> URL through the local az profile: refresh it, or a new subscription is "not found"
  for i in $(seq 1 90); do [ $((i % 6)) = 1 ] && az account list --all --refresh -o none 2>/dev/null; s=$(rest get "/subscriptions/$SUB2?api-version=2022-12-01" 2>/dev/null | jq -r '.state // empty'); [ "$s" = Enabled ] && break; sleep 10; done
  [ "$s" = Enabled ] || rest get "/subscriptions/$SUB2?api-version=2022-12-01" > /dev/null
  echo "  subscription state: ${s:-not visible yet}"; [ "$s" = Enabled ] || stop "subscription not visible/Enabled after 15 minutes (error above). Run resume later; paste this"
  grep -q "^S3_CREATED_AT=" "$ENVF" || printf 'S3_CREATED_AT=%s\n' "$(date -u +%FT%TZ)" >> "$ENVF"
  echo "== 3 secret AZURE_SUBSCRIPTION_ID_LZ1 (value on stdin, never in argv or output)"
  printf '%s' "$SUB2" | gh secret set AZURE_SUBSCRIPTION_ID_LZ1 -R $R || stop "gh secret set failed. The subscription exists; paste this"
  echo "  secret set; names now: $(secretnames)"
  echo "== 4 provider registrations (S3-3 A)"
  for n in $REG; do rest post "/subscriptions/$SUB2/providers/$n/register?api-version=2021-04-01" > /dev/null || echo "  register $n: request failed"; done
  for _ in $(seq 1 60); do pend=""; pl=$(az provider list --subscription "$SUB2" -o json 2>/dev/null | jq -r '.[] | "\(.namespace)|\(.registrationState)"')
    for n in $REG; do grep -qix "$n|Registered" <<<"$pl" || pend="$pend $n"; done; [ -z "$pend" ] && break; sleep 10; done
  echo "  providers not Registered after waiting:${pend:- none}"
  printf 'S3_REGISTERED_AT=%s\n' "$(date -u +%FT%TZ)" >> "$ENVF"
  verify; }

case "$MODE" in
create)
  echo "== 0 preconditions"
  [ "${WP6_S3_GO:-}" = "$NAME" ] || stop "explicit go missing: run with WP6_S3_GO=$NAME"
  [ ! -f "$ENVF" ] || stop "$ENVF exists: create already ran. Use verify"
  pre; git fetch -q origin && [ "$(git rev-parse --short=7 origin/main)" = $BASE ] || stop "origin/main is not $BASE"
  nn=$(az account list --all --refresh -o json | jq --arg n "$NAME" '[.[] | select(.name == $n)] | length'); [ "$nn" = 0 ] || stop "$nn subscription(s) already named $NAME"
  ex=$(rest get "/providers/Microsoft.Subscription/aliases/$NAME?api-version=2021-10-01" 2>/dev/null | jq -r '.properties.provisioningState // empty'); [ -z "$ex" ] || stop "alias $NAME exists ($ex)"
  sn=$(secretnames); [ "$sn" = "$SECRETS5" ] || stop "repository secrets are not the 5 expected: $sn"
  echo "  name unused; no alias; secrets = 5"
  echo "== 1 billing scope (exactly one account, profile, invoice section; IDs not printed)"
  baj=$(rest get "/providers/Microsoft.Billing/billingAccounts?api-version=2020-05-01") || stop "billing accounts not readable"
  BA=$(jq -r '[.value[] | select(.properties.agreementType=="MicrosoftCustomerAgreement")] | if length == 1 then .[0].name else empty end' <<<"$baj"); [ -n "$BA" ] || stop "not exactly one MCA billing account"
  BP=$(rest get "/providers/Microsoft.Billing/billingAccounts/$BA/billingProfiles?api-version=2020-05-01" | jq -r '.value | if length == 1 then .[0].name else empty end'); [ -n "$BP" ] || stop "not exactly one billing profile"
  IS=$(rest get "/providers/Microsoft.Billing/billingAccounts/$BA/billingProfiles/$BP/invoiceSections?api-version=2020-05-01" | jq -r '.value | if length == 1 then .[0].name else empty end'); [ -n "$IS" ] || stop "not exactly one invoice section"
  echo "  1 account, 1 profile, 1 invoice section"
  echo "== 2 create (alias PUT, workload Production)"
  B=$(mktemp); jq -n --arg n "$NAME" --arg s "/providers/Microsoft.Billing/billingAccounts/$BA/billingProfiles/$BP/invoiceSections/$IS" \
    '{properties: {displayName: $n, billingScope: $s, workload: "Production"}}' > "$B"
  T0=$(date -u +%FT%TZ)
  rest put "/providers/Microsoft.Subscription/aliases/$NAME?api-version=2021-10-01" "$B" > /dev/null; prc=$?; rm -f "$B"
  [ $prc = 0 ] || stop "alias PUT refused (see the error above). Nothing was created; paste this"
  printf 'S3_ALIAS=%s\nS3_CREATE_START=%s\n' "$NAME" "$T0" > "$ENVF"
  st=""; for _ in $(seq 1 60); do st=$(rest get "/providers/Microsoft.Subscription/aliases/$NAME?api-version=2021-10-01" 2>/dev/null | jq -r '.properties.provisioningState // empty')
    [ "$st" = Succeeded ] || [ "$st" = Failed ] && break; sleep 10; done
  echo "  alias provisioningState: $st"; [ "$st" = Succeeded ] || stop "alias not Succeeded after 10 minutes ($st). Do not re-run create; paste this"
  finish
  ;;
resume)
  echo "== 0 preconditions (resume after create stopped past the alias)"
  [ -f "$ENVF" ] && grep -q "^S3_ALIAS=$NAME$" "$ENVF" || stop "$ENVF has no alias record: run create, not resume"
  pre
  st=$(rest get "/providers/Microsoft.Subscription/aliases/$NAME?api-version=2021-10-01" | jq -r '.properties.provisioningState // empty'); echo "  alias provisioningState: $st"
  [ "$st" = Succeeded ] || stop "alias not Succeeded ($st)"
  finish
  ;;
verify) pre; verify;;
*) stop "usage: WP6_S3_GO=$NAME bash wp6-step3b.sh create | bash wp6-step3b.sh resume | bash wp6-step3b.sh verify";;
esac
