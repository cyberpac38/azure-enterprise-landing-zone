#!/usr/bin/env bash
# WP6 Step 0c: READ-ONLY. Closes the two Step 0b OPEN items, or records why they stay open.
#   C1 VM SKU restrictions in eastus2 (0b B2 failed: `--all` listing timed out or errored; this run shows the error)
#   C2 register-daily: scheduled runs (second data point) + why it may not fire: Actions enabled, default branch,
#      cron line on the default branch, last commit date
#   C3 azurerm 5.15.0 azurerm_virtual_network.subnet attribute type (0b B4 read nested_type; it is a typed attribute)
# Run now for C1/C3, and again after 11:30 UTC on 2026-12-11 for C2's second data point.
#   cd ~/src/azure-enterprise-landing-zone && bash ~/wp6-step0c.sh; echo "exit=$?"
# Files: writes only ~/wp6-step0c.txt and a temp dir (removed). Azure: GET only. GitHub: GET only. git: unchanged.
# Rollback: none. Security: GUID/email/phone mask at the outermost pipe. Cost: US$0.
set -uo pipefail
if [ -z "${WP6_S0C_INNER:-}" ]; then
  WP6_S0C_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step0c.txt"
  exit "${PIPESTATUS[0]}"
fi
R=cyberpac38/azure-enterprise-landing-zone; o=0; okc=0
ok(){ echo "PASS  $1"; okc=$((okc+1)); }; open(){ echo "OPEN  $1"; o=$((o+1)); }; info(){ echo "  $1"; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
echo "WP6 Step 0c (read-only)  $(date -u +%FT%TZ)"
[ -f stacks/30-connectivity/main.tf ] || { echo "STOP: run from the repository root"; exit 2; }
az account show > /dev/null 2>&1 || { echo "STOP: not signed in"; exit 2; }

echo "== C1 VM SKU restrictions in eastus2 (subscription 1)"
C='^Standard_(B1ls|B1s|B1ms|B2s|B2ts_v2|B2ats_v2|B2pts_v2|B2als_v2|B2ls_v2)$'
timeout 600 az vm list-skus -l eastus2 --resource-type virtualMachines -o json < /dev/null > "$TMP/sku.json" 2> "$TMP/err"; rc=$?
info "az vm list-skus exit=$rc bytes=$(wc -c < "$TMP/sku.json") stderr: $(head -c 200 "$TMP/err" | tr '\n' ' ')"
if [ "$rc" = 0 ] && jq -e 'length > 0' "$TMP/sku.json" > /dev/null 2>&1; then
  jq -r --arg c "$C" '.[] | select(.name|test($c)) | "    \(.name)  family=\(.family)  \(if (.restrictions|length)==0 then "no restrictions" else ([.restrictions[] | "\(.type):\(.reasonCode // "-"):\(if .type=="Zone" then "zones=" + ((.restrictionInfo.zones // [])|join(",")) else "locations=" + ((.restrictionInfo.locations // [])|join(",")) end)"] | join(" ")) end)"' "$TMP/sku.json" | sort
  reg=$(jq -r --arg c "$C" '[.[] | select(.name|test($c)) | select(([.restrictions[]? | select(.type=="Location")]|length)==0) | .name] | sort | join(" ")' "$TMP/sku.json")
  ok "C1 regionally deployable candidates (no Location restriction): [${reg:-none}]"
else open "C1 SKU list still unreadable (exit $rc)"; fi
az vm list-usage -l eastus2 -o json < /dev/null 2>/dev/null | jq -r '[.[] | select(.name.value|test("standardBSFamily|standardBasv2Family|standardBsv2Family|standardBpsv2Family|^cores$")) | "\(.name.value)=\(.currentValue)/\(.limit)"] | join(" ")' | sed 's/^/  quota: /'

echo "== C2 register-daily"
ap=$(gh api "repos/$R/actions/permissions" 2>/dev/null); info "actions: enabled=$(jq -r .enabled <<<"$ap") allowed=$(jq -r .allowed_actions <<<"$ap")"
db=$(gh api "repos/$R" --jq .default_branch 2>/dev/null); info "default branch: $db"
git fetch -q origin 2>/dev/null
info "cron on origin/$db: $(git show "origin/$db:.github/workflows/register-daily.yml" 2>/dev/null | grep -E '^\s*- cron:' | sed 's/^ *//')"
wf=$(gh api "repos/$R/actions/workflows/register-daily.yml" 2>/dev/null); info "workflow state=$(jq -r .state <<<"$wf") path=$(jq -r .path <<<"$wf")"
gh api "repos/$R/actions/workflows/register-daily.yml/runs?per_page=10" --jq '.workflow_runs[] | "    \(.created_at) \(.event) \(.status) \(.conclusion)"' 2>/dev/null
ns=$(gh api "repos/$R/actions/workflows/register-daily.yml/runs?event=schedule&per_page=1" --jq .total_count 2>/dev/null)
info "last commit on $db: $(gh api "repos/$R/commits/$db" --jq .commit.committer.date 2>/dev/null); now $(date -u +%FT%TZ); scheduled runs ever: ${ns:-?}"
[ "${ns:-0}" -ge 1 ] && ok "C2 register-daily has $ns scheduled run(s)" || open "C2 register-daily still has NO scheduled run"

echo "== C3 azurerm 5.15.0 azurerm_virtual_network.subnet attribute type"
mkdir -p "$TMP/s" && printf 'terraform {\n  required_providers {\n    azurerm = { source = "hashicorp/azurerm", version = "= 5.15.0" }\n  }\n}\n' > "$TMP/s/v.tf"
if (cd "$TMP/s" && terraform init -backend=false -input=false -no-color > i.log 2>&1 && terraform providers schema -json > s.json 2>/dev/null); then
  jq -c '.provider_schemas[] | .resource_schemas.azurerm_virtual_network.block.attributes.subnet | {optional, computed, write_only: (.write_only // false), type}' "$TMP/s/s.json" | sed 's/^/  /'
  ok "C3 subnet attribute type read"
else open "C3 terraform init failed"; fi

echo "----"
echo "Step 0c: $okc PASS, $o OPEN. Output saved to ~/wp6-step0c.txt (masked)."
[ $o -gt 0 ] && exit 2; exit 0
