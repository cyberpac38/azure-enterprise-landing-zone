#!/usr/bin/env bash
# Self-test of scripts/lib/ci-names.sh (WP6 Step 4, F-045, WP6-LL-001). A clean P15b counts only if the parser is shown to
# read every allowed name exactly, including names with digits, and to expose truncation. Also the one-parser lint.
set -uo pipefail
. scripts/lib/ci-names.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0; np=0; nf=0
ok(){ echo "ok    $1"; }; no(){ echo "FAIL  $1"; bad=1; }
eqp(){ np=$((np+1)); [ "$2" = "$3" ] && ok "$1" || no "$1: got [$2] want [$3]"; }   # pass case
eqf(){ nf=$((nf+1)); [ "$2" = "$3" ] && ok "$1 (caught)" || no "$1: got [$2] want [$3]"; }  # failure case caught
cat > "$T/wf.yml" <<'YML'
env:
  A: ${{ secrets.AZURE_SUBSCRIPTION_ID_LZ1 }}
  B: ${{secrets.lower_case_2}}
  C: ${{ vars.TAG_OWNER }} # trailing comment
  D: x(secrets.PAREN_3) y
  E: ${{ secrets.ONE }} ${{ secrets.TWO }}
  F: ${{ secrets.END_OF_LINE_4
  G: mysecrets.NOT_A_REF and other.secrets.NOT_EITHER
YML
eqp "digit-bearing name read whole" "$(ci_refs secrets "$T/wf.yml" | grep -c '^AZURE_SUBSCRIPTION_ID_LZ1$')" 1
eqp "lowercase name with digit, no spaces" "$(ci_refs secrets "$T/wf.yml" | grep -c '^lower_case_2$')" 1
eqp "name followed by ) read whole" "$(ci_refs secrets "$T/wf.yml" | grep -c '^PAREN_3$')" 1
eqp "two references on one line" "$(ci_refs secrets "$T/wf.yml" | grep -cE '^(ONE|TWO)$')" 2
eqp "name at end of line" "$(ci_refs secrets "$T/wf.yml" | grep -c '^END_OF_LINE_4$')" 1
eqp "vars reference followed by a comment" "$(ci_refs vars "$T/wf.yml" | paste -sd' ')" TAG_OWNER
eqp "words containing secrets. are not references" "$(ci_refs secrets "$T/wf.yml" | grep -cE 'NOT_')" 0
eqp "total references = parsed references" "$(ci_ref_total secrets "$T/wf.yml")" "$(ci_refs secrets "$T/wf.yml" | wc -l | tr -d ' ')"
# failure cases: truncation and unknown names must show as a count mismatch
eqf "a prefix of an allowed name does not match it exactly" "$(ci_ref_exact secrets "AZURE_SUBSCRIPTION_ID_LZ" "$T/wf.yml")" 0
eqf "the old [A-Z_]+ pattern truncates a digit name (defect reproduced)" "$(grep -hoE 'secrets\.[A-Z_]+' "$T/wf.yml" | grep -c 'secrets.AZURE_SUBSCRIPTION_ID_LZ$')" 1
printf '  Z: ${{ secrets.UNKNOWN_9 }}\n' >> "$T/wf.yml"
eqf "unknown name leaves total != exact allowed matches" "$([ "$(ci_ref_total secrets "$T/wf.yml")" != "$(ci_ref_exact secrets "AZURE_SUBSCRIPTION_ID_LZ1 lower_case_2 PAREN_3 ONE TWO END_OF_LINE_4" "$T/wf.yml")" ] && echo mismatch)" mismatch
# positive control over the whole expected set: every SECRETS member in platform-validate.sh round-trips (F-045 P3)
S=$(sed -nE 's/^SECRETS="([^"]*)".*/\1/p' scripts/platform-validate.sh | head -1); ns=$(wc -w <<<"$S" | tr -d ' ')
np=$((np+1)); [ "$ns" -gt 0 ] && ci_roundtrip secrets "$S" && ok "all $ns allowed secrets round-trip" || no "allowed secrets do not round-trip: [$S]"
nf=$((nf+1)); ! ci_roundtrip secrets "" && ok "empty set refused (caught)" || no "empty set accepted"
# one parser only (F-045 P4): no other script extracts secrets./vars. names; the frozen WP4 record is exempt by name
dup=$(grep -lE "(secrets|vars)\\\\\\.\[" scripts/*.sh scripts/steps/*.sh scripts/tests/*.sh 2>/dev/null | grep -vxF -e scripts/wp4-validate.sh -e scripts/tests/ci-names.test.sh | paste -sd' ')
np=$((np+1)); [ -z "$dup" ] && ok "one parser: no other script extracts secrets./vars. names (wp4-validate.sh exempt, frozen)" || no "second parser in: $dup"
[ $bad = 0 ] && echo "PASS  ci-names self-test: $np pass cases, $nf failure cases caught; $ns allowed secrets round-trip; one parser" || { echo "FAIL  ci-names self-test"; exit 1; }
