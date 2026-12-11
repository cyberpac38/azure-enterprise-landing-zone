#!/usr/bin/env bash
# Prints the job and step data that scripts/wp5-validate.sh W3 reads for its 3 push runs (docs/validation/wp5/runs.env),
# as sorted TSV: run, job, step, conclusion. Used to create docs/validation/wp5/w3-snapshot.tsv (WP6 Step 1) and by
# platform-validate.sh P23 to compare live data with it (register F-040). Run IDs, job and step names are public; no
# identifiers. Read-only (gh api GET). Exit 0 when all 3 runs were read, 1 otherwise.
set -uo pipefail
R=cyberpac38/azure-enterprise-landing-zone
# shellcheck disable=SC1091
. docs/validation/wp5/runs.env
echo $'run\tjob\tstep\tconclusion'
for r in "$S2_PUSH_RUN" "$S3_PUSH_RUN" "$S4_PUSH_RUN"; do
  j=$(gh api "repos/$R/actions/runs/$r/jobs?per_page=100" 2>/dev/null) || exit 1
  [ "$(jq '[.jobs[].steps[]?] | length' <<<"$j" 2>/dev/null)" -gt 0 ] 2>/dev/null || exit 1
  jq -r --arg r "$r" '.jobs[] | .name as $n | .steps[]? | [$r, $n, .name, (.conclusion // "-")] | @tsv' <<<"$j"
done | LC_ALL=C sort
exit "${PIPESTATUS[0]}"
