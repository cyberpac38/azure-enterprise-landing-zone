#!/usr/bin/env bash
# Reduce `terraform show -json <plan>` to sorted lines "<actions> <address>".
# No attribute values, so the output is safe for a public job summary or artifact.
set -euo pipefail
jq -r '[.resource_changes[]?
        | (.change.actions | join(",")) as $a
        | select($a != "no-op" and $a != "read")
        | "\($a) \(.address)"] | sort | .[]' "${1:-/dev/stdin}"
