#!/usr/bin/env bash
# WP6 Step 6a: READ-ONLY preflight for stack 40 part 1 (owner decisions 2026-12-15: S6-1..S6-6 = A). Measures before any
# Step 6 code is written:
#   A1 elevation off; subscription 2 found once by name and in mg-online; the az default subscription is subscription 1
#      (wp5 W1 and P-checks without --subscription read the default, so subscription 2 objects cannot reach them: A7)
#   A2 F-024 preflight positive control: state-preflight.sh on stack 40's planned backend must FAIL "initialise state
#      first" (the blob does not exist yet); and its container tfstate-40-landing-zones exists (00-bootstrap), else the
#      owner init in 6c would fail for another reason
#   A3 subscription 2 is empty: 0 resource groups, 0 resources, 0 budgets, 0 subscription diagnostic settings, 0 Defender
#      security contacts. POSITIVE CONTROLS: the same helpers on subscription 1 must find its objects (budget
#      LandingZone-Lab, diag-activitylog-to-law-mgmt with 8 categories, 1 security contact, the network watcher)
#   A4 Contributor's definition allows Microsoft.Consumption/budgets/write and Microsoft.Insights/diagnosticSettings/write
#      (actions minus notActions, wildcards honoured): a definition read, not a write test (the 6d apply is the write test)
#   A5 the central workspace (law-mgmt-prod-eus2-001) is readable and is the workspace subscription 1's activity log goes to
#      (stack 40 reads it through a read-only alias, S6-3 A; Reader includes */read)
#   A6 billing-account month-to-date cost readable through lz_billing_mtd, and below US$25 (P27, S6-4 A)
# Run 1 (2026-12-15 20:13Z): A1-A5 PASS, A6 OPEN with no cause shown; the same query by hand read 0.011 USD at 20:22Z.
# Run 2 (this version): lz_billing_mtd reports its cause class and backs off longer on 429.
# Uses only the shared lookups in scripts/lib/az-lookups.sh (F-047). The Step 6 helpers it calls were drafted for this run
# and ship in the 6b PR unchanged: this script runs with the package copy of the helper file (sha checked).
# Usage (from ~/src/azure-enterprise-landing-zone, on main): bash ~/wp6-step6a-pkg/wp6-step6a.sh; echo "exit=$?"
# Exit 0 all PASS, 2 OPEN, 1 FAIL/STOP. Files: creates ~/wp6-step6a.txt (this output, masked). Modifies nothing in the
# repository (state-preflight runs in a temporary directory). Azure: reads only (GET, the billing cost query POST, the
# blob-exists and container-exists data-plane reads). GitHub: none. Rollback: none. Cost: none.
# Security: output masked at the outermost pipe for GUIDs, emails, phones (F-026, F-035); IDs stay in variables; budget
# contact emails are counted, never printed; billing IDs never leave lz_billing_mtd.
set -uo pipefail
if [ -z "${WP6_S6A_INNER:-}" ]; then
  WP6_S6A_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step6a.txt"
  exit "${PIPESTATUS[0]}"
fi
BASE=80c52cb; NAME=sub-lz-online-prod-001; SA=stlztfstateprodeus2001; C40=tfstate-40-landing-zones
PKG=$(cd "$(dirname "$0")" && pwd)
f=0; o=0
pass(){ echo "PASS  $1"; }; fail(){ echo "FAIL  $1"; f=$((f+1)); }; open(){ echo "OPEN  $1"; o=$((o+1)); }
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 180 az "$@" < /dev/null; }
echo "WP6 Step 6a (read-only)  $(date -u +%FT%TZ)"
[ -f stacks/30-connectivity/main.tf ] && [ -f scripts/state-preflight.sh ] || stop "run from the repository root"
(cd "$PKG" && sha256sum -c --quiet lib.sha256) || stop "package helper file does not match lib.sha256"
# shellcheck source=/dev/null
. "$PKG/lib/az-lookups.sh"
[ "$(git rev-parse --short=7 HEAD)" = $BASE ] || echo "  note: HEAD is $(git rev-parse --short=7 HEAD), plan base $BASE"

echo "== A1 elevation, subscription 2, default subscription"
el=$(lz_elevation_state); [ "$el" = off ] || stop "elevation state: $el (must be off)"
SUB1=$(az account show --query id -o tsv); TID=$(az account show --query tenantId -o tsv)
SUB2=$(lz_sub_by_name "$NAME") || stop "subscription 2 ($NAME) not found exactly once"
p2=$(lz_sub_parent "$SUB2" "$TID" mg-online); p1=$(lz_sub_parent "$SUB1" "$TID" mg-management)
echo "  elevation=$el; subscription 2 parent=$p2; default subscription parent=$p1; default is subscription 2: $([ "$SUB1" = "$SUB2" ] && echo yes || echo no)"
[ "$p2" = mg-online ] && [ "$p1" = mg-management ] && [ "$SUB1" != "$SUB2" ] \
  && pass "A1 elevation off; subscription 2 in mg-online; az default = subscription 1 in mg-management (A7: default-scoped reads stay on subscription 1)" \
  || fail "A1 subscription 2 parent=$p2, default parent=$p1"

echo "== A2 F-024 preflight positive control (stack 40 state must not exist yet; its container must)"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/stacks/40-landing-zones" && cat > "$T/stacks/40-landing-zones/versions.tf" <<'TF'
terraform {
  backend "azurerm" {
    resource_group_name  = "rg-tfstate-prod-eus2-001"
    storage_account_name = "stlztfstateprodeus2001"
    container_name       = "tfstate-40-landing-zones"
    key                  = "40-landing-zones.tfstate"
    use_azuread_auth     = true
  }
}
TF
sp=$(cd "$T" && bash "$OLDPWD/scripts/state-preflight.sh" 40-landing-zones 2>&1); spr=$?
echo "  state-preflight (planned stack 40 backend): exit=$spr: $sp"
ce=$(az storage container exists --account-name $SA --name $C40 --auth-mode login --query exists -o tsv 2>/dev/null)
sr=$(bash scripts/state-preflight.sh 30-connectivity 2>&1); srr=$?
echo "  container $C40 exists=$ce; control: state-preflight 30-connectivity exit=$srr"
if [ "$spr" = 1 ] && grep -qF 'initialise state first' <<<"$sp" && [ "$ce" = true ] && [ "$srr" = 0 ]; then
  pass "A2 state-preflight refuses stack 40 (no state blob: initialise state first); container exists; stack 30 control passes"
elif [ -z "$ce" ] || grep -qF 'state unreadable' <<<"$sp"; then open "A2 state account not readable (signed in, with a data role?)"
else fail "A2 preflight exit=$spr container=$ce control=$srr (the F-024 test in 6b needs: blob missing, container present)"; fi

echo "== A3 subscription 2 empty; the same helpers find subscription 1's objects (positive controls)"
inv2=$(lz_inventory "$SUB2"); i2=$?; inv1=$(lz_inventory "$SUB1"); i1=$?
bud2=$(lz_budgets "$SUB2"); b2=$?; bud1=$(lz_budgets "$SUB1"); b1=$?
dg2=$(lz_sub_diag "$SUB2"); d2=$?; dg1=$(lz_sub_diag "$SUB1"); d1=$?
sc2=$(lz_sec_contacts "$SUB2"); s2=$?; sc1=$(lz_sec_contacts "$SUB1"); s1=$?
echo "  subscription 2: inventory lines=$(grep -c . <<<"$inv2") budgets=$(grep -c . <<<"$bud2") diagnostic settings=$(grep -c . <<<"$dg2") security contacts=${sc2:-?}"
echo "  subscription 1 (control): inventory lines=$(grep -c . <<<"$inv1"), watcher rows=$(grep -c '^res|microsoft.network/networkwatchers|' <<<"$inv1")"
echo "    budgets: $(cut -d'|' -f1-6 <<<"$bud1" | paste -sd' ')   (name|amount|grain|notifications|roles|emails count)"
echo "    diagnostic settings: $(awk -F'|' '{n=split($3,a,","); print $1"|categories="n}' <<<"$dg1" | paste -sd' ')   security contacts=${sc1:-?}"
if [ $i2 != 0 ] || [ $b2 != 0 ] || [ $d2 != 0 ] || [ $s2 != 0 ] || [ $i1 != 0 ] || [ $b1 != 0 ] || [ $d1 != 0 ] || [ $s1 != 0 ]; then
  open "A3 a read failed (inventory $i2/$i1, budgets $b2/$b1, diag $d2/$d1, contacts $s2/$s1; 0 = read)"
elif [ -z "$inv2$bud2$dg2" ] && [ "$sc2" = 0 ] \
  && grep -q '^res|microsoft.network/networkwatchers|NetworkWatcher_eastus2|NetworkWatcherRG$' <<<"$inv1" \
  && grep -q '^LandingZone-Lab|' <<<"$bud1" && grep -q '^diag-activitylog-to-law-mgmt|' <<<"$dg1" \
  && [ "$(awk -F'|' '$1=="diag-activitylog-to-law-mgmt"{print split($3,a,",")}' <<<"$dg1")" = 8 ] && [ "${sc1:-0}" -ge 1 ]; then
  pass "A3 subscription 2 empty (0 RG/resources/budgets/diagnostic settings/contacts); controls found subscription 1's watcher, budget, 8-category setting, contact"
else fail "A3 subscription 2 not empty, or a positive control found nothing on subscription 1 (helpers would be blind)"; fi

echo "== A4 Contributor allows the two write actions stack 40 part 1 needs (definition read)"
cd_j=$(lz_read az role definition list --name Contributor --query "[?roleType=='BuiltInRole'] | [0]" -o json)
a4=""
for act in Microsoft.Consumption/budgets/write Microsoft.Insights/diagnosticSettings/write Microsoft.Network/networkWatchers/write Microsoft.Resources/subscriptions/resourceGroups/write; do
  r=$(jq -r --arg a "$act" 'def m($p): ($a | ascii_downcase) | test("^" + ($p | ascii_downcase | gsub("[.]"; "\\.") | gsub("[*]"; ".*")) + "$");
        ([.permissions[].actions[] | select(m(.))] | length > 0) and ([.permissions[].notActions[] | select(m(.))] | length == 0)' <<<"$cd_j" 2>/dev/null)
  echo "  $act allowed=$r"; [ "$r" = true ] || a4="$a4 $act"; done
[ -z "$cd_j" ] && open "A4 Contributor definition not readable" || { [ -z "$a4" ] && pass "A4 Contributor allows budgets, diagnostic settings, network watcher and resource group writes" || fail "A4 not allowed:$a4"; }

echo "== A5 central workspace readable; it is where subscription 1's activity log goes"
lw=$(lz_get "/subscriptions/$SUB1/resourceGroups/rg-mgmt-prod-eus2-001/providers/Microsoft.OperationalInsights/workspaces/law-mgmt-prod-eus2-001?api-version=2022-10-01")
lid=$(jq -r '.id // empty | ascii_downcase' <<<"$lw" 2>/dev/null); dws=$(awk -F'|' '$1=="diag-activitylog-to-law-mgmt"{print $2}' <<<"$dg1")
echo "  workspace read=$([ -n "$lid" ] && echo yes || echo no) location=$(jq -r '.location // "?"' <<<"$lw" 2>/dev/null) retention=$(jq -r '.properties.retentionInDays // "?"' <<<"$lw" 2>/dev/null); subscription 1 activity log -> this workspace: $([ -n "$lid" ] && [ "$lid" = "$dws" ] && echo yes || echo no)"
[ -n "$lid" ] && [ "$lid" = "$dws" ] && pass "A5 law-mgmt-prod-eus2-001 readable and is subscription 1's activity-log destination" \
  || { [ -z "$lid" ] && open "A5 workspace not readable" || fail "A5 subscription 1's activity log does not go to law-mgmt-prod-eus2-001"; }

echo "== A6 billing-account month-to-date cost (P27 source)"
mtd=$(lz_billing_mtd 2> "$T/a6.err"); m=$?
echo "  month-to-date (all subscriptions on the billing account): ${mtd:-unreadable} $(cat "$T/a6.err")"
if [ $m != 0 ]; then open "A6 billing-account cost not readable ($(sed 's/^lz_billing_mtd: //' "$T/a6.err"))"
elif awk -v c="${mtd%% *}" 'BEGIN{exit !(c+0 < 25)}'; then pass "A6 billing-account month-to-date ${mtd} < 25 (P27 source readable)"
else fail "A6 billing-account month-to-date ${mtd} >= 25"; fi

echo "----"
[ $f -gt 0 ] && { echo "RESULT: FAIL ($f fail, $o open)"; exit 1; }
[ $o -gt 0 ] && { echo "RESULT: OPEN ($o open)"; exit 2; }
echo "RESULT: PASS (A1-A6). A7 (W1 reads the default subscription) is in A1; A8 (budget schema) was read from the provider schema before this run."
echo "STEP6A_DONE"
