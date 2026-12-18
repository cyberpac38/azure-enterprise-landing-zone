#!/usr/bin/env bash
# Single-write-path lint for step-script workflow state (WP6 Step 6, register F-049, WP6-LL-001 L8). Workflow state files
# (~/wp6-*.env and the like) may be reached only through scripts/lib/step-state.sh (state_init, state_set, state_load,
# state_has). A scanned script fails if a line outside a comment:
#   - names ENVF (the variable every earlier step script used for its state file);
#   - names a home-directory .env path ($HOME/..., ${HOME}/..., ~/... ending in .env), except as the argument of state_init;
#   - names _LZ_SF or _lz_state_ (the helper's internals).
# So a direct write (printf/echo >> , > , tee, sed -i, cp, mv), a direct read (. FILE, source, grep) and a second variable
# pointing at the file are all refused: the path appears once, in the state_init call, and nowhere else.
# Scope: scripts/*.sh, scripts/lib/*.sh, scripts/steps/*.sh. Not scanned: the helper, this file, scripts/tests/ (fixtures),
# and the closed records below, exempt by name: step scripts that ran before this control (a record is not rewritten).
# The exempt list is governed by register finding F-050 (no growth without a new finding). A NEW step script is never
# exempt.
# STATE_LINT_NO_EXEMPT=1 scans the exempt files too (the self-test uses it to show the lint finds the real copies).
# Limits: a text check. A path built at run time from pieces (e.g. "$HOME/x"".env") passes it; the step-lint required
# strings and the owner's review of pasted output stay as the second line. Usage (repository root): bash
# scripts/state-lint.sh [root]. Exit 0 PASS, 1 FAIL.
set -uo pipefail
ROOT=${1:-.}
. "$(dirname "$0")/lib/evidence.sh" || { echo "FAIL  state-lint: scripts/lib/evidence.sh missing"; exit 1; }
# rule = "extended regex|what it catches"; the self-test plants every rule from this list (F-045 L2)
RULES=(
  '(^|[^A-Za-z0-9_])ENVF([^A-Za-z0-9_]|$)|the ENVF state-file variable'
  '(\$HOME|\$\{HOME\}|~)/[^[:space:]"'"'"']*\.env([^A-Za-z0-9_]|$)|a home-directory .env path outside state_init'
  '_LZ_SF|_lz_state_|the helper internals'
)
# Only records that actually hold a direct access may be exempt (the self-test checks each one).
# Exemptions: docs/validation/lint-exemptions.tsv, rows "state-lint<TAB>path<TAB>finding" for this lint. Every row must cite an
# accepted register finding whose boundary declares the count (register-check), and a PR may add a row only under a
# finding that the same PR adds (scripts/exemption-diff.sh, CI). A missing file means no exemptions (everything scanned).
EXEMPT=$(awk -F'	' -v l=state-lint 'NR > 1 && $1 == l {print $2}' "$ROOT/docs/validation/lint-exemptions.tsv" 2>/dev/null)
n=0; bad=""
for f in "$ROOT"/scripts/*.sh "$ROOT"/scripts/lib/*.sh "$ROOT"/scripts/steps/*.sh; do
  [ -f "$f" ] || continue; rel=${f#"$ROOT"/}
  case "$rel" in scripts/lib/step-state.sh|scripts/state-lint.sh) continue;; esac
  if [ -z "${STATE_LINT_NO_EXEMPT:-}" ] && grep -qxF "$rel" <<<"$EXEMPT"; then continue; fi
  n=$((n+1))
  # comment lines blanked (line numbers kept); the one allowed home .env path is the argument of state_init
  body=$(sed -E 's/^[[:space:]]*#.*//' "$f" | sed -E 's/state_init[[:space:]]+"?(\$HOME|\$\{HOME\}|~)\/[^[:space:]"]*\.env"?/state_init <file>/g')
  for r in "${RULES[@]}"; do re=${r%|*}; what=${r##*|}
    m=$(grep -nE -- "$re" <<<"$body" | head -3 | cut -d: -f1 | paste -sd,)
    [ -n "$m" ] && bad="$bad $rel:[$what, lines $m -> use scripts/lib/step-state.sh]"; done
done
ne=$(grep -c . <<<"$EXEMPT")  # Stage A (F-051): the record says how much was scanned; 0 scanned is FAIL
[ "$n" -gt 0 ] || { ev_emit state-lint scanned=0 rules="${#RULES[@]}" exempt="$ne" result=FAIL; echo "FAIL  state-lint: no scripts scanned under $ROOT"; exit 1; }
[ -z "$bad" ] && { ev_emit state-lint scanned="$n" rules="${#RULES[@]}" exempt="$ne" result=PASS; echo "PASS  state-lint: $n scripts, ${#RULES[@]} rules; workflow state only through scripts/lib/step-state.sh"; exit 0; }
ev_emit state-lint scanned="$n" rules="${#RULES[@]}" exempt="$ne" result=FAIL; echo "FAIL  state-lint:$bad"; exit 1
