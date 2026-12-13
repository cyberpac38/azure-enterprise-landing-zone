#!/usr/bin/env bash
# WP6 Step 3b diagnostic: READ-ONLY. The alias PUT was refused with NoAzurePlanFound ("Not all Azure plans are enabled /
# active for this billing profile"). Reads the billing profile's plan and status fields and the invoice states, which
# public reports tie to this error (an enabled plan list, a locked or unpaid invoice). Prints values, never billing IDs.
# Usage: bash ~/wp6-step3b-diag.sh; echo "exit=$?"   Files: ~/wp6-step3b-diag.txt (masked). Azure: GET only. Cost: none.
set -uo pipefail
if [ -z "${WP6_S3D_INNER:-}" ]; then
  WP6_S3D_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step3b-diag.txt"
  exit "${PIPESTATUS[0]}"
fi
BA=""; BP=""; IS=""
az(){ timeout 120 az "$@" < /dev/null; }
scrub(){ local m=$1 x; for x in $BA $BP $IS; do [ -n "$x" ] && m=${m//$x/<billing-id>}; done; printf '%s' "${m:0:300}"; }
get(){ local out e; e=$(mktemp); out=$(az rest --method get --url "$1" -o json 2> "$e") && { rm -f "$e"; echo "$out"; return 0; }
  echo "    GET failed: $(scrub "$(tr '\n' ' ' < "$e")")" >&2; rm -f "$e"; return 1; }
az account show > /dev/null 2>&1 || { echo "STOP: not signed in"; exit 1; }
baj=$(get "/providers/Microsoft.Billing/billingAccounts?api-version=2024-04-01") || baj=$(get "/providers/Microsoft.Billing/billingAccounts?api-version=2020-05-01")
BA=$(jq -r '[.value[] | select(.properties.agreementType=="MicrosoftCustomerAgreement")][0].name // empty' <<<"$baj"); [ -n "$BA" ] || { echo "STOP: no MCA account"; exit 1; }
echo "== billing account"
jq -r '.value[0].properties | "  status=\(.accountStatus // "-") statusReason=\(.accountStatusReasonCode // .accountSubType // "-") type=\(.accountType // "-") hasReadAccess=\(.hasReadAccess // "-")"' <<<"$baj"
echo "== billing profile"
for v in 2024-04-01 2020-05-01; do bpj=$(get "/providers/Microsoft.Billing/billingAccounts/$BA/billingProfiles?api-version=$v") && break; done
BP=$(jq -r '.value[0].name // empty' <<<"$bpj")
jq -r '.value[0].properties | "  status=\(.status // "-") statusReasonCode=\(.statusReasonCode // "-") spendingLimit=\(.spendingLimit // "-") billingRelationshipType=\(.billingRelationshipType // "-") hasReadAccess=\(.hasReadAccess // "-")",
  "  enabledAzurePlans: \([.enabledAzurePlans[]? | "\(.skuId // "-")=\(.skuDescription // .productId // "-")"] | if length == 0 then "none" else join(", ") end)",
  "  targetClouds: \(.targetClouds // [] | join(","))"' <<<"$bpj"
echo "== invoice section"
isj=$(get "/providers/Microsoft.Billing/billingAccounts/$BA/billingProfiles/$BP/invoiceSections?api-version=2020-05-01")
IS=$(jq -r '.value[0].name // empty' <<<"$isj"); jq -r '.value[0].properties | "  state=\(.state // "-")"' <<<"$isj"
echo "== invoices on the billing profile since 2024-01 (states and amounts only; invoice numbers not printed)"
ij=$(get "/providers/Microsoft.Billing/billingAccounts/$BA/billingProfiles/$BP/invoices?api-version=2020-05-01&periodStartDate=2024-01-01&periodEndDate=$(date -u +%F)")
if [ -n "$ij" ]; then
  jq -r '"  invoices: \(.value | length); by status: \([.value[] | .properties.status] | group_by(.) | map("\(.[0])=\(length)") | join(" "))",
    (.value[] | select(.properties.status != "Paid" and .properties.status != "Void") | "  not paid: status=\(.properties.status) date=\(.properties.invoiceDate[0:10]) due=\(.properties.dueDate[0:10] // "-") amountDue=\(.properties.amountDue.value // "-") \(.properties.amountDue.currency // "")")' <<<"$ij"
else echo "  invoices not readable"; fi
echo "== existing subscriptions billed to this invoice section (count only)"
sj=$(get "/providers/Microsoft.Billing/billingAccounts/$BA/billingProfiles/$BP/invoiceSections/$IS/billingSubscriptions?api-version=2020-05-01") \
  && jq -r '"  billing subscriptions: \(.value | length); statuses: \([.value[] | .properties.subscriptionBillingStatus // .properties.status // "-"] | join(" ")); skus: \([.value[] | .properties.skuId // "-"] | join(" "))"' <<<"$sj"
echo "STEP3B_DIAG_DONE (read-only; nothing changed)"
