#!/usr/bin/env bash
# One-implementation lint for shared Azure lookups (WP6 Step 5, register F-047). Each rule names a text that marks a copy
# of a lookup and the helper in scripts/lib/az-lookups.sh that must be used instead. A script that contains the text
# outside a comment line fails. Scope: scripts/*.sh, scripts/lib/*.sh, scripts/steps/*.sh. Not scanned: the helper file,
# this file, scripts/tests/ (fixtures), and the closed records below, exempt by name: frozen work-package validators and
# step scripts that have already run (a record is not rewritten). A NEW step script is never exempt.
# LOOKUP_LINT_NO_EXEMPT=1 scans the exempt files too (the self-test uses it to show the lint finds the real Step 5 copies).
# Limits: a text check. A copy written another way (different command spelling) passes it; the helpers' own unit test and
# the validators' checks are the second line. Usage (repository root): bash scripts/lookup-lint.sh [root]. Exit 0/1.
set -uo pipefail
ROOT=${1:-.}
# rule = "text|helper"; the self-test plants every rule from this list, so a new rule is exercised automatically (F-045 L2)
RULES=(
  'management-group subscription show|lz_sub_parent'
  'getEntities|lz_sub_parent'
  'account management-group show|lz_mg_parent'
  'account management-group list|lz_mg_names'
  'Microsoft.Authorization/roleAssignments/write"|lz_elevation_state'
  'account list --all|lz_sub_by_name'
  'TF_VAR_|lz_tfvars'
  'AuthorizationFailed|lz_tf_errors'
  'providers/Microsoft.Consumption/budgets|lz_budgets'
  'providers/Microsoft.Insights/diagnosticSettings|lz_sub_diag'
  'providers/Microsoft.Security/securityContacts|lz_sec_contacts'
  'group list --subscription|lz_inventory'
  'resource list --subscription|lz_inventory'
)
# The three REST rules match the URL form (providers/...) so an action name in a role check (wp6-step6a.sh A4) is not a copy.
# No rule for the billing-account cost query (lz_billing_mtd): P13 reads subscription 1's Defender cost with a different,
# subscription-scope query, which a text rule could not tell apart. The helper's unit test covers lz_billing_mtd.
# The exempt list is closed (WP6 Step 6 plan §6): the self-test fails if it ever holds more than 21 names.
EXEMPT="scripts/wp1-validate.sh scripts/wp2-validate.sh scripts/wp3-validate.sh scripts/wp4-validate.sh scripts/wp5-validate.sh
scripts/steps/wp6-step0.sh scripts/steps/wp6-step0b.sh scripts/steps/wp6-step0c.sh scripts/steps/wp6-step1.sh scripts/steps/wp6-step2.sh
scripts/steps/wp6-step2r.sh scripts/steps/wp6-step3a.sh scripts/steps/wp6-step3b-diag.sh scripts/steps/wp6-step3b.sh scripts/steps/wp6-step3c.sh
scripts/steps/wp6-step4.sh scripts/steps/wp6-step4a.sh scripts/steps/wp6-step5.sh scripts/steps/wp6-step5a.sh scripts/steps/wp6-step5d.sh
scripts/steps/wp6-step5f1.sh"
n=0; bad=""
for f in "$ROOT"/scripts/*.sh "$ROOT"/scripts/lib/*.sh "$ROOT"/scripts/steps/*.sh; do
  [ -f "$f" ] || continue; rel=${f#"$ROOT"/}
  case "$rel" in scripts/lib/az-lookups.sh|scripts/lookup-lint.sh) continue;; esac
  if [ -z "${LOOKUP_LINT_NO_EXEMPT:-}" ] && grep -qxF "$rel" <<<"$(tr ' ' '\n' <<<"$EXEMPT")"; then continue; fi
  n=$((n+1)); body=$(grep -vE '^[[:space:]]*#' "$f")
  for r in "${RULES[@]}"; do t=${r%%|*}; h=${r##*|}
    grep -qF -- "$t" <<<"$body" && bad="$bad $rel:[$t -> use $h]"; done
done
[ "$n" -gt 0 ] || { echo "FAIL  lookup-lint: no scripts scanned under $ROOT"; exit 1; }
[ -z "$bad" ] && { echo "PASS  lookup-lint: $n scripts, ${#RULES[@]} rules; shared Azure lookups only in scripts/lib/az-lookups.sh"; exit 0; }
echo "FAIL  lookup-lint:$bad"; exit 1
