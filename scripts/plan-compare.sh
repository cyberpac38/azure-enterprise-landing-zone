#!/usr/bin/env bash
# Usage: plan-compare.sh <reviewed PR summary> <main summary>
# Exit 0 only if both files exist and list the same changes. Anything else blocks the apply.
# Stage A (ADR-0006, F-051): every outcome also prints one record of what was compared, so a later reader can see
# which reviewed run and which main commit were compared and how many changes each side listed:
#   EVIDENCE plan-compare stack= reviewed_run= reviewed_sha= main_sha= reviewed_changes= main_changes= result=
# Env (set by the apply job; "unset" when absent): STACK, REVIEWED_RUN, REVIEWED_SHA, MAIN_SHA.
# The record adds no new pass condition: the exit code and the ::error:: lines are unchanged.
set -uo pipefail
. "$(dirname "$0")/lib/evidence.sh" || { echo "::error::plan-compare: scripts/lib/evidence.sh missing. Refusing to apply."; exit 1; }
pr=${1:?reviewed summary}; main=${2:?main summary}
nl(){ if [ -f "$1" ]; then grep -c . "$1"; else echo unset; fi; }   # grep -c prints 0 and exits 1 on an empty file
rec(){ ev_emit plan-compare stack="${STACK:-}" reviewed_run="${REVIEWED_RUN:-}" reviewed_sha="${REVIEWED_SHA:-}" main_sha="${MAIN_SHA:-}" \
  reviewed_changes="$(nl "$pr")" main_changes="$(nl "$main")" result="$1"; }
[ -f "$pr" ] || { rec FAIL; echo "::error::No reviewed plan summary ($pr). Refusing to apply."; exit 1; }
[ -f "$main" ] || { rec FAIL; echo "::error::No main plan summary ($main)."; exit 1; }
if diff -u --label reviewed-on-PR "$pr" --label planned-on-main "$main"; then
  rec PASS
  echo "Plan on main matches the reviewed PR plan ($(wc -l < "$main") change(s))."
else
  rec FAIL
  echo "::error::Plan on main differs from the plan reviewed on the PR. Not applying. Open a new PR to review the current change."
  exit 1
fi
