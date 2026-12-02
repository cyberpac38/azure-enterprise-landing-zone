#!/usr/bin/env bash
# Usage: plan-compare.sh <reviewed PR summary> <main summary>
# Exit 0 only if both files exist and list the same changes. Anything else blocks the apply.
set -uo pipefail
pr=${1:?reviewed summary}; main=${2:?main summary}
[ -f "$pr" ] || { echo "::error::No reviewed plan summary ($pr). Refusing to apply."; exit 1; }
[ -f "$main" ] || { echo "::error::No main plan summary ($main)."; exit 1; }
if diff -u --label reviewed-on-PR "$pr" --label planned-on-main "$main"; then
  echo "Plan on main matches the reviewed PR plan ($(wc -l < "$main") change(s))."
else
  echo "::error::Plan on main differs from the plan reviewed on the PR. Not applying. Open a new PR to review the current change."
  exit 1
fi
