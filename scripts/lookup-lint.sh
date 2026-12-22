#!/usr/bin/env bash
# One-implementation lint for shared Azure lookups (WP6 Step 5, register F-047). Each rule names a text that marks a copy
# of a lookup and the helper in scripts/lib/az-lookups.sh that must be used instead. A script that contains the text
# outside a comment line fails. Scope: scripts/*.sh, scripts/lib/*.sh, scripts/steps/*.sh. Not scanned: the helper file,
# this file, scripts/tests/ (fixtures), and the closed records below, exempt by name: frozen work-package validators and
# step scripts that have already run (a record is not rewritten). A NEW step script is never exempt.
# LOOKUP_LINT_NO_EXEMPT=1 scans the exempt files too (the self-test uses it to show the lint finds the real Step 5 copies).
# Limits: a text check. A copy written another way (different command spelling) passes it; the helpers' own unit test and
# the validators' checks are the second line. Usage (repository root): bash scripts/lookup-lint.sh [root]. Exit 0/1.
# L-ATT (Stage B, B-3; register F-051 S-16): bash scripts/lookup-lint.sh --att FILE... refuses a gh_jobs call without
# ATTEMPT (fewer than 2 arguments) and a gh_job_id call without ATTEMPT (fewer than 3) on a code line. An argument is a
# quoted string or a word without shell operators (a word followed by < or > is a redirection, not an argument; an
# empty literal "" as the attempt is no attempt); a call whose arguments cannot be read that way is refused too (fail
# closed). Scope: the files given. scripts/ci-selftest.sh gives every step script added or modified against the PR base
# (CI) and, through the ev_contract self-gate, the running step script itself. It does not scan the tree: the Stage A
# record scripts/steps/wp6-assure-a.sh (accepted, not rewritten) predates the rule, and an edit of it is a modification
# that the CI scope then checks. Exit 0 PASS, 1 FAIL, 2 a file unreadable (OPEN).
set -uo pipefail
. "$(dirname "$0")/lib/evidence.sh" || { echo "FAIL  lookup-lint: scripts/lib/evidence.sh missing"; exit 1; }
att_calls(){ # FILE: "line:function:arguments-read" for every attempt-less (or unreadable) gh_jobs / gh_job_id call
  local n=0 l rest fn k want nx lastempty=""
  while IFS= read -r l || [ -n "$l" ]; do n=$((n + 1)); [[ "$l" =~ ^[[:space:]]*# ]] && continue; rest=$l
    while [[ "$rest" =~ (^|[^A-Za-z0-9_])(gh_job_id|gh_jobs)([[:space:]].*|$) ]]; do
      fn=${BASH_REMATCH[2]}; rest=${BASH_REMATCH[3]}; k=0; want=2; [ "$fn" = gh_job_id ] && want=3
      while [ "$k" -lt "$want" ] && [[ "$rest" =~ ^[[:space:]]+(\"[^\"]*\"|\'[^\']*\'|[^[:space:]\"\';|\&\<\>\(\)]+)(.*)$ ]]; do
        nx=${BASH_REMATCH[2]}; case "$nx" in '<'*|'>'*) break;; esac   # "2> file": a redirection, not an argument
        k=$((k + 1)); rest=$nx; lastempty=""; [ "$k" = "$want" ] && [[ "${BASH_REMATCH[1]}" =~ ^(\"\"|\'\')$ ]] && lastempty=1; done
      [ "$k" -ge "$want" ] && [ -z "${lastempty:-}" ] || echo "$n:$fn:$k"; lastempty=""; done
  done < "$1"; }
if [ "${1:-}" = --att ]; then shift; nf=0; bad=""; unread=""
  for f in "$@"; do [ -r "$f" ] || { unread="$unread $f"; continue; }; nf=$((nf + 1))
    res=$(att_calls "$f") || { unread="$unread $f(scan error)"; continue; }   # a scan that fails never passes
    while IFS=: read -r ln fn k; do [ -n "$ln" ] || continue; bad="$bad $f:$ln:[L-ATT $fn without an attempt ($k arguments read); pass the attempt]"; done <<<"$res"; done
  [ -z "$unread" ] || { echo "OPEN  lookup-lint L-ATT: unreadable:$unread"; exit 2; }
  [ -z "$bad" ] && { echo "PASS  lookup-lint L-ATT: $nf file(s), every gh_jobs / gh_job_id call names its attempt"; exit 0; }
  echo "FAIL  lookup-lint L-ATT:$bad"; exit 1; fi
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
# The exempt list is governed by register finding F-050 (owner rule 2026-12-16: no growth without a new finding).
# Exemptions: docs/validation/lint-exemptions.tsv, rows "lookup-lint<TAB>path<TAB>finding" for this lint. Every row must cite an
# accepted register finding whose boundary declares the count (register-check), and a PR may add a row only under a
# finding that the same PR adds (scripts/exemption-diff.sh, CI). A missing file means no exemptions (everything scanned).
EXEMPT=$(awk -F'	' -v l=lookup-lint 'NR > 1 && $1 == l {print $2}' "$ROOT/docs/validation/lint-exemptions.tsv" 2>/dev/null)
n=0; bad=""
for f in "$ROOT"/scripts/*.sh "$ROOT"/scripts/lib/*.sh "$ROOT"/scripts/steps/*.sh; do
  [ -f "$f" ] || continue; rel=${f#"$ROOT"/}
  case "$rel" in scripts/lib/az-lookups.sh|scripts/lookup-lint.sh) continue;; esac
  if [ -z "${LOOKUP_LINT_NO_EXEMPT:-}" ] && grep -qxF "$rel" <<<"$EXEMPT"; then continue; fi
  n=$((n+1)); body=$(grep -vE '^[[:space:]]*#' "$f")
  for r in "${RULES[@]}"; do t=${r%%|*}; h=${r##*|}
    grep -qF -- "$t" <<<"$body" && bad="$bad $rel:[$t -> use $h]"; done
done
ne=$(grep -c . <<<"$EXEMPT")  # Stage A (F-051): the record says how much was scanned; 0 scanned is FAIL
[ "$n" -gt 0 ] || { ev_emit lookup-lint scanned=0 rules="${#RULES[@]}" exempt="$ne" result=FAIL; echo "FAIL  lookup-lint: no scripts scanned under $ROOT"; exit 1; }
[ -z "$bad" ] && { ev_emit lookup-lint scanned="$n" rules="${#RULES[@]}" exempt="$ne" result=PASS; echo "PASS  lookup-lint: $n scripts, ${#RULES[@]} rules; shared Azure lookups only in scripts/lib/az-lookups.sh"; exit 0; }
ev_emit lookup-lint scanned="$n" rules="${#RULES[@]}" exempt="$ne" result=FAIL; echo "FAIL  lookup-lint:$bad"; exit 1
