#!/usr/bin/env bash
# WP1 acceptance checks V1-V10. READ-ONLY (az/gh/git reads). Exit 0 PASS, 1 FAIL, 2 OPEN.
# GUIDs are masked in output. Run from the repo root after the steps in wp1-plan.md section 7.
set -uo pipefail
f=0; o=0
pass(){ echo "PASS  $1"; }; fail(){ echo "FAIL  $1"; f=$((f+1)); }; open(){ echo "OPEN  $1"; o=$((o+1)); }
mask(){ sed -E 's#[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}#<guid>#g'; }
RG=rg-tfstate-prod-eus2-001; SA=stlztfstateprodeus2001; REPO_SLUG=cyberpac38/azure-enterprise-landing-zone
SUB=$(az account show --query id -o tsv 2>/dev/null) || { echo "Not signed in"; exit 2; }
echo "WP1 validator  $(date -u +%FT%TZ)"

# V1 storage hardening
sa=$(az storage account show -g $RG -n $SA -o json 2>/dev/null)
if [ -z "$sa" ]; then fail "V1 storage account $SA not found"; else
  chk(){ v=$(echo "$sa" | jq -r "$1"); [ "$v" = "$2" ] && pass "V1 $3 = $v" || fail "V1 $3 = $v (want $2)"; }
  chk '.allowSharedKeyAccess' false "allowSharedKeyAccess"
  chk '.minimumTlsVersion' TLS1_2 "minimumTlsVersion"
  chk '.allowBlobPublicAccess' false "allowBlobPublicAccess"
  chk '.enableHttpsTrafficOnly' true "httpsOnly"
  bs=$(az storage account blob-service-properties show -g $RG -n $SA -o json 2>/dev/null)
  [ "$(echo "$bs" | jq -r .isVersioningEnabled)" = true ] && pass "V1 blob versioning on" || fail "V1 blob versioning off"
  [ "$(echo "$bs" | jq -r .deleteRetentionPolicy.days)" = 7 ] && pass "V1 blob soft delete 7d" || fail "V1 blob soft delete not 7d"
  [ "$(echo "$bs" | jq -r .containerDeleteRetentionPolicy.days)" = 7 ] && pass "V1 container soft delete 7d" || fail "V1 container soft delete not 7d"
fi

# V2 lock
[ "$(az lock list -g $RG --query "[?level=='CanNotDelete'] | length(@)" -o tsv 2>/dev/null)" = 1 ] && pass "V2 CanNotDelete lock on $RG" || fail "V2 lock missing"

# V3 state migrated
ls stacks/00-bootstrap/terraform.tfstate* >/dev/null 2>&1 && fail "V3 local terraform.tfstate still present" || pass "V3 no local state file"
[ "$(az storage blob exists --auth-mode login --account-name $SA -c tfstate-00-bootstrap -n 00-bootstrap.tfstate --query exists -o tsv 2>/dev/null)" = true ] \
  && pass "V3 remote state blob exists" || fail "V3 remote state blob missing"

# V4 federated credentials (GitHub subject format: repo:<owner>@<owner_id>/<repo>@<repo_id>:<context>)
IDS=$(gh api "repos/$REPO_SLUG" --jq '"\(.owner.login)@\(.owner.id)/\(.name)@\(.id)"' 2>/dev/null)
for p in plan:pull_request apply:environment:production; do
  id=${p%%:*}; want="repo:$IDS:${p#*:}"; name=id-github-$id-prod-eus2-001
  fc=$(az identity federated-credential list -g $RG --identity-name $name -o json 2>/dev/null)
  n=$(echo "$fc" | jq length); s=$(echo "$fc" | jq -r '.[0].subject'); i=$(echo "$fc" | jq -r '.[0].issuer'); a=$(echo "$fc" | jq -r '.[0].audiences|join(",")')
  [ "$n" = 1 ] && [ "$s" = "$want" ] && [ "$i" = https://token.actions.githubusercontent.com ] && [ "$a" = api://AzureADTokenExchange ] \
    && pass "V4 $name: 1 credential, subject $s" || fail "V4 $name: n=$n subject=$s issuer=$i aud=$a"
done

# V5 role assignments: exact sets, nothing at MG/root, no Owner/UAA
SA_ID="/subscriptions/$SUB/resourceGroups/$RG/providers/Microsoft.Storage/storageAccounts/$SA"
expect_plan=$(printf '%s\n' "Reader|/subscriptions/$SUB" "Storage Blob Data Reader|$SA_ID" | sort)
expect_apply=$(printf '%s\n' "Contributor|/subscriptions/$SUB" "Storage Blob Data Contributor|$SA_ID" | sort)
for id in plan apply; do
  pid=$(az identity show -g $RG -n id-github-$id-prod-eus2-001 --query principalId -o tsv 2>/dev/null)
  got=$(az role assignment list --assignee "$pid" --all --query "[].[roleDefinitionName, scope]" -o tsv 2>/dev/null | tr '\t' '|' | sort)
  want=$([ $id = plan ] && echo "$expect_plan" || echo "$expect_apply")
  if [ "$got" = "$want" ]; then pass "V5 $id identity has exactly its 2 roles"
  else fail "V5 $id identity roles differ:"; echo "$got" | mask | sed 's/^/        got  /'; echo "$want" | mask | sed 's/^/        want /'; fi
  echo "$got" | grep -qE '\|/providers/Microsoft.Management|\|/$' && fail "V5 $id has an MG/root-scope role" || pass "V5 $id nothing at MG/root scope"
  echo "$got" | grep -qE '^(Owner|User Access Administrator)\|' && fail "V5 $id has Owner/UAA" || pass "V5 $id no Owner/UAA"
done

# V5a / V6 / V7 from the oidc-smoke workflow
pr_run=$(gh run list -R $REPO_SLUG --workflow oidc-smoke.yml --event pull_request -L 1 --json databaseId -q '.[0].databaseId' 2>/dev/null)
if [ -z "$pr_run" ]; then open "V5a/V6/V7 no pull_request run of oidc-smoke yet"; else
  jobs=$(gh run view -R $REPO_SLUG "$pr_run" --json jobs -q '.jobs[] | "\(.name)|\(.conclusion)"')
  echo "$jobs" | grep -q '^V6 plan identity login + V5a cannot write state|success$' && pass "V6+V5a plan identity (PR run $pr_run)" || fail "V6/V5a plan identity job not successful"
  echo "$jobs" | grep -q '^V7 apply identity must be refused on a PR|success$' && pass "V7 apply identity refused on PR (run $pr_run)" || fail "V7 job not successful"
fi
# gh 2.103.3 with --workflow returned no runs for --event workflow_dispatch or --branch main (WP1 Step 6g), so filter in jq
d_run=$(gh run list -R $REPO_SLUG --workflow oidc-smoke.yml -L 50 --json databaseId,event,headBranch,conclusion -q '[.[] | select(.event=="workflow_dispatch" and .headBranch=="main")][0] | "\(.databaseId)|\(.conclusion)"' 2>/dev/null)
case "$d_run" in *"|success") pass "V6 apply identity via production environment (run ${d_run%%|*})";; ""|"null|null") open "V6 no workflow_dispatch run on main yet";; *"|") open "V6 dispatch run ${d_run%%|*} still in progress";; *) fail "V6 apply run ${d_run}";; esac

# V8 no secrets
[ -z "$(gh secret list -R $REPO_SLUG 2>/dev/null)" ] && pass "V8 no GitHub Actions secrets" || fail "V8 repository has secrets"
[ -z "$(git grep -nE 'client_secret|ARM_CLIENT_SECRET|AccountKey=' -- ':!scripts/wp1-validate.sh' 2>/dev/null)" ] && pass "V8 no secret patterns in repo" || fail "V8 secret patterns found"

# V9 inventory: exactly 1 storage account + 2 identities
inv=$(az resource list -g $RG --query "[].type" -o tsv 2>/dev/null | sort | uniq -c | awk '{print $2"="$1}' | tr '\n' ' ')
[ "$inv" = "Microsoft.ManagedIdentity/userAssignedIdentities=2 Microsoft.Storage/storageAccounts=1 " ] && pass "V9 inventory: $inv" || fail "V9 inventory: $inv"

# V10 tags on RG and every resource
missing=$( { az group show -n $RG --query tags -o json; az resource list -g $RG --query "[].tags" -o json | jq -c '.[]'; } 2>/dev/null \
  | jq -r '[ "owner","environment","workload","cost-center","managed-by","repository" ] - (keys) | .[]' | sort -u)
[ -z "$missing" ] && pass "V10 required tags present" || fail "V10 missing tags: $missing"

echo "----"
[ $f -gt 0 ] && { echo "RESULT: FAIL ($f fail, $o open)"; exit 1; }
[ $o -gt 0 ] && { echo "RESULT: OPEN ($o open)"; exit 2; }
echo "RESULT: PASS"
