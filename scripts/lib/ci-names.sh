# shellcheck shell=bash
# The only parser of GitHub Actions `secrets.<name>` and `vars.<name>` references in this repository (WP6 Step 4, F-045).
# Grammar from GitHub's documentation, not from the names seen so far: a name is letters, digits and underscores and does
# not start with a digit: [A-Za-z_][A-Za-z0-9_]*. P15a/P15b in scripts/platform-validate.sh source this file;
# scripts/tests/ci-names.test.sh tests it and fails if any other script extracts these names itself (one parser only).
CI_NAME_RE='[A-Za-z_][A-Za-z0-9_]*'
# ci_refs secrets|vars FILE... : one line per reference (duplicates kept), the name only
ci_refs(){ local k=$1; shift; grep -hoE "(^|[^A-Za-z0-9_.])$k\\.$CI_NAME_RE" "$@" 2>/dev/null | sed -E "s/^.*$k\\.//"; }
# ci_ref_total secrets|vars FILE... : every "<kind>." occurrence, whatever follows (the count the parser must explain)
ci_ref_total(){ local k=$1; shift; grep -hoE "(^|[^A-Za-z0-9_.])$k\\." "$@" 2>/dev/null | wc -l | tr -d ' '; }
# ci_ref_exact secrets|vars "NAME..." FILE... : references that are exactly one of the allowed names, as whole words
ci_ref_exact(){ local k=$1 names=$2 n c=0; shift 2
  for n in $names; do c=$((c + $(grep -hoE "(^|[^A-Za-z0-9_.])$k\\.$n([^A-Za-z0-9_]|$)" "$@" 2>/dev/null | wc -l))); done; echo "$c"; }
# ci_roundtrip secrets|vars "NAME..." : positive control; plants every name in a workflow-like line, returns 0 only if the
# parser gives back exactly that set
ci_roundtrip(){ local k=$1 names=$2 t got want; t=$(mktemp)
  for n in $names; do printf '      X_%s: ${{ %s.%s }}\n' "$n" "$k" "$n"; done > "$t"
  got=$(ci_refs "$k" "$t" | sort -u | paste -sd' '); want=$(tr ' ' '\n' <<<"$names" | grep -v '^$' | sort -u | paste -sd' '); rm -f "$t"
  [ -n "$want" ] && [ "$got" = "$want" ]; }
