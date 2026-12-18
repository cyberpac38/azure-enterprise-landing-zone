#!/usr/bin/env bash
# Step-script lint (WP6 DP12 A, register F-035). Owner-run step scripts live in scripts/steps/. Each must show, in its
# own text, the rules WP5-LL-001 L5/L6 made: all output masked at the outermost pipe for GUIDs, emails and phone
# numbers (sed -u, streamed), stdin closed (< /dev/null), pipefail, and the exit status taken from the masked pipe.
# This is a text check: it proves the rules are written into every script, not that each command obeys them. The owner's
# review of pasted output (F-026) stays as the second line.
# Usage (repository root): bash scripts/step-lint.sh [dir]   Exit 0 PASS, 1 FAIL.
set -uo pipefail
D=${1:-scripts/steps}; n=0; bad=""
. "$(dirname "$0")/lib/evidence.sh" || { echo "FAIL  step-lint: scripts/lib/evidence.sh missing"; exit 1; }
REQ=('set -uo pipefail' 'sed -u' '<guid>/g' '<email>/g' '<phone>/g' '< /dev/null' 'PIPESTATUS[0]')
for f in "$D"/*.sh; do
  [ -f "$f" ] || continue; n=$((n+1)); miss=""
  for r in "${REQ[@]}"; do grep -qF -- "$r" "$f" || miss="$miss [$r]"; done
  bash -n "$f" 2>/dev/null || miss="$miss [syntax]"
  [ -z "$miss" ] || bad="$bad $(basename "$f"):$miss;"
done
# Stage A (F-051): the record says how much was scanned; 0 scanned is FAIL
[ "$n" -gt 0 ] || { ev_emit step-lint scanned=0 rules="${#REQ[@]}" result=FAIL; echo "FAIL  step-lint: no step scripts in $D"; exit 1; }
[ -z "$bad" ] && { ev_emit step-lint scanned="$n" rules="${#REQ[@]}" result=PASS; echo "PASS  step-lint: $n step scripts mask GUIDs, emails and phones at the outer pipe, close stdin, use pipefail"; exit 0; }
ev_emit step-lint scanned="$n" rules="${#REQ[@]}" result=FAIL; echo "FAIL  step-lint:$bad"; exit 1
