#!/usr/bin/env bash
# WP5 (connectivity) validator: the gate for docs/validation/wp5. Run by ~/engineering-standards/validators/
# wp5-validator.sh through phase-gate.sh wp5. READ-ONLY: az (GET; preflight validate inside platform-validate), gh api
# (GET), git. Elevation must be OFF. Exit 0 PASS, 1 FAIL, 2 OPEN. Inputs: docs/validation/wp5/runs.env.
#   W0  every inherited and WP5 platform control: scripts/platform-validate.sh P0-P22 must return PASS
#   W1  subscription resource types = the WP5 baseline (successor of WP4 V13; register F-023)
#   W2  WP5 acceptance "no billable network resource": none of the paid network types exists
#   W3  the three Azure changes went through reviewed, compared CI applies (Steps 2, 3, 4)
#   W4  register rows WP5 resolved are in their recorded state
#   W5  WP5 decisions and evidence are in the repository (ADR-0005, ADR-0002 Amendment 2, lessons learned, README)
# Carried lessons: no set -e; every check prints the values it compared (WP3 D-7, D-10); az stdin closed, time-limited.
set -uo pipefail
f=0; o=0
pass(){ echo "PASS  $1"; }; fail(){ echo "FAIL  $1"; f=$((f+1)); }; open(){ echo "OPEN  $1"; o=$((o+1)); }
R=cyberpac38/azure-enterprise-landing-zone; RUNS=docs/validation/wp5/runs.env; REG=evidence/findings-register.tsv
az(){ timeout 120 az "$@" < /dev/null; }
[ -f stacks/30-connectivity/main.tf ] || { echo "Run from the repository root"; exit 2; }
[ -f "$RUNS" ] || { echo "OPEN  $RUNS missing"; exit 2; }
# shellcheck disable=SC1090
. "$RUNS"
for v in S2_PUSH_RUN S3_PUSH_RUN S4_PUSH_RUN RESOURCE_TYPES; do [ -n "${!v:-}" ] || { echo "OPEN  $RUNS has no $v"; exit 2; }; done
echo "WP5 validator  $(date -u +%FT%TZ)  $(git rev-parse --short HEAD) $(git branch --show-current)"

# W0 platform controls (P0-P21). Their lines are printed as they are, so every inherited check stays visible.
pl=$(bash scripts/platform-validate.sh 2>&1); pr=$?
grep -E '^(PASS|FAIL|OPEN)  ' <<<"$pl" | sed 's/^/  /'
np=$(grep -c '^PASS  ' <<<"$pl"); nf=$(grep -c '^FAIL  ' <<<"$pl"); no=$(grep -c '^OPEN  ' <<<"$pl")
case $pr in
  0) [ "$nf $no" = "0 0" ] && pass "W0 platform-validate.sh RESULT PASS ($np checks, P0-P22)" || fail "W0 platform-validate exit 0 but FAIL=$nf OPEN=$no";;
  2) open "W0 platform-validate.sh OPEN ($no open)";;
  *) fail "W0 platform-validate.sh exit $pr (FAIL=$nf, OPEN=$no)";;
esac

# W1 resource-type baseline (F-023: the WP4 V13 baseline ends with WP5; this one carries it)
rt=$(az resource list -o json 2>/dev/null | jq -r '[.[].type] | sort | join(",")')
[ -n "$rt" ] && [ "$rt" = "$RESOURCE_TYPES" ] && pass "W1 subscription resource types = WP5 baseline ($(tr ',' '\n' <<<"$rt" | grep -c .): WP4 baseline + network watcher, NSG, VNet)" \
  || fail "W1 resource types: [${rt:-unreadable}] baseline [$RESOURCE_TYPES]"

# W2 WP5 acceptance: no billable network resource (ADR-0003 D6, US$25 budget)
PAID="Microsoft.Network/publicIPAddresses Microsoft.Network/azureFirewalls Microsoft.Network/firewallPolicies Microsoft.Network/virtualNetworkGateways Microsoft.Network/bastionHosts Microsoft.Network/ddosProtectionPlans Microsoft.Network/natGateways Microsoft.Network/loadBalancers Microsoft.Network/applicationGateways Microsoft.Network/privateEndpoints Microsoft.Network/virtualHubs Microsoft.Network/virtualWans Microsoft.Network/expressRouteCircuits Microsoft.Network/networkWatchers/flowLogs Microsoft.Network/networkWatchers/connectionMonitors"
if [ -z "$rt" ]; then open "W2 resource list unreadable"
else hit=$(for t in $PAID; do tr ',' '\n' <<<"$rt" | grep -qixF "$t" && echo "$t"; done | paste -sd' ')
  [ -z "$hit" ] && pass "W2 no billable network resource ($(wc -w <<<"$PAID") paid types checked: none present)" || fail "W2 billable network resources present: $hit"; fi

# W3 Azure changes only through reviewed, compared CI applies
CMP='Plan on main and compare with the reviewed plan'; APL='Apply the compared plan'
runchk(){ # $1 run id -> "event branch workflow conclusion | apply(stack)=compare/apply ..."
  local r j; r=$(gh api "repos/$R/actions/runs/$1" 2>/dev/null) || { echo unreadable; return; }
  j=$(gh api "repos/$R/actions/runs/$1/jobs?per_page=100" 2>/dev/null) || { echo unreadable; return; }
  printf '%s | %s' "$(jq -r '"\(.event) \(.head_branch) \(.path | split("/") | last) \(.conclusion)"' <<<"$r")" \
    "$(jq -r --arg c "$CMP" --arg a "$APL" '[.jobs[] | select(.name | startswith("apply (")) | "\(.name)=\(([.steps[] | select(.name==$c) | .conclusion] | first) // "-")/\(([.steps[] | select(.name==$a) | .conclusion] | first) // "-")"] | sort | join(" ")' <<<"$j")"; }
for k in S2_PUSH_RUN S3_PUSH_RUN S4_PUSH_RUN; do
  case $k in
    S2_PUSH_RUN) w="apply (10-management)=success/skipped apply (20-alz-core)=success/success";;
    S3_PUSH_RUN) w="apply (30-connectivity)=success/success";;
    S4_PUSH_RUN) w="apply (10-management)=success/skipped apply (20-alz-core)=success/skipped apply (30-connectivity)=success/success";;
  esac
  x=$(runchk "${!k}")
  if [ "$x" = unreadable ]; then open "W3 $k ${!k} not readable"
  elif [ "$x" = "push main terraform-ci.yml success | $w" ]; then pass "W3 $k ${!k}: push to main, compared with the reviewed plan; $w"
  else fail "W3 $k ${!k}: [$x] want [push main terraform-ci.yml success | $w]"; fi
done

# W4 register rows resolved in WP5
st=$(awk -F'\t' '$1 ~ /^F-0(13|20|22|23|24|25|26|27|28)$/ {print $1"="$5}' "$REG" | sort | paste -sd' ')
want="F-013=closed F-020=closed F-022=closed F-023=accepted F-024=closed F-025=accepted F-026=closed F-027=closed F-028=closed"
[ "$st" = "$want" ] && pass "W4 register: $st" || fail "W4 register: [$st] want [$want]"

# W5 decisions and evidence in the repository
miss=""
for fx in "docs/adr/0005-hub-network-address-plan.md#10.100.0.0/22" "docs/adr/0002-naming-and-region.md#Amendment 2" \
  "docs/architecture/architecture-decision-log.md#0005-hub-network-address-plan.md" "docs/architecture/landing-zone-architecture.md#vnet-hub-prod-eus2-001" \
  "evidence/lessons-learned/WP5-LL-001-CONNECTIVITY.md#Status" "docs/validation/wp5/README.md### Step 5" \
  "stacks/30-connectivity/tests/hub.tftest.hcl#hub_matches_adr_0005" "stacks/30-connectivity/tests/network-watcher.tftest.hcl#watcher_matches_wp5_design"; do
  fl=${fx%%#*}; tx=${fx#*#}; [ -f "$fl" ] && grep -qF -- "$tx" "$fl" || miss="$miss $fl"; done
[ -z "$miss" ] && pass "W5 ADR-0005, ADR-0002 Amendment 2, decision log, architecture diagram, WP5-LL-001, README Step 5, both terraform tests present" \
  || fail "W5 missing or incomplete:$miss"

echo "----"
[ $f -gt 0 ] && { echo "RESULT: FAIL ($f fail, $o open)"; exit 1; }
[ $o -gt 0 ] && { echo "RESULT: OPEN ($o open)"; exit 2; }
echo "RESULT: PASS"
