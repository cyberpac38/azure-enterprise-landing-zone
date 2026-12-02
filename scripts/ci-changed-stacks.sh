#!/usr/bin/env bash
# Prints GitHub step outputs: the stacks CI must check, and the subset CI may apply.
# Env: EVENT (github.event_name), PR_BASE (pull_request base sha), PUSH_BEFORE (push before sha).
# A stack is a directory under stacks/ that contains *.tf. 00-bootstrap is never applied by CI (WP2 D4).
set -euo pipefail
all=$(for d in stacks/*/; do d=${d%/}; compgen -G "$d/*.tf" >/dev/null && basename "$d"; done | sort || true)
case "${EVENT:-}" in pull_request) base=${PR_BASE:-};; push) base=${PUSH_BEFORE:-};; *) base="";; esac
if [ -z "$base" ] || [ "$base" = 0000000000000000000000000000000000000000 ] || ! git cat-file -e "${base}^{commit}" 2>/dev/null; then
  sel=$all; why="full run (${EVENT:-manual}: no usable base commit)"
else
  files=$(git diff --name-only "$base" HEAD)
  if grep -qE '^(lib/alz/|\.tflint\.hcl$|\.github/workflows/terraform-ci\.yml$|scripts/(ci-|plan-))' <<<"$files"; then
    sel=$all; why="shared CI or library file changed"
  else
    sel=$(sed -nE 's#^stacks/([^/]+)/.*#\1#p' <<<"$files" | sort -u | grep -Fx -f <(printf '%s\n' "$all") || true)
    why="changed stacks only"
  fi
fi
apply=$(grep -vx '00-bootstrap' <<<"$sel" || true)
j(){ jq -R . | jq -sc 'map(select(length > 0))'; }
echo "selection: $why -> [$(tr '\n' ' ' <<<"$sel")]; apply candidates: [$(tr '\n' ' ' <<<"$apply")]" >&2
echo "stacks=$(j <<<"$sel")"
echo "apply_stacks=$(j <<<"$apply")"
echo "any=$([ -n "$sel" ] && echo true || echo false)"
echo "any_apply=$([ -n "$apply" ] && echo true || echo false)"
