#!/usr/bin/env bash
# Register F-024 prevention: a stack's Terraform state blob must exist before its first PR plan. The CI plan identity
# is read-only on state by design (WP1), and the azurerm backend tries to write an empty state when the blob is
# missing, so a new stack's first plan fails with 403/404. The owner initialises the state once, from an Entra
# session with a data role on the state account:  cd stacks/<stack> && terraform init  (writes an empty state).
# Usage (repository root, owner's az login): bash scripts/state-preflight.sh [stack ...]
#   default: every stack directory with *.tf. Run by the step scripts before a PR that adds a stack, and by
#   platform-validate.sh (P20) as detection. READ-ONLY. Exit 0 PASS, 1 FAIL (missing or unreadable).
set -uo pipefail
SA=stlztfstateprodeus2001
stacks=${*:-$(for d in stacks/*/; do compgen -G "${d}*.tf" > /dev/null && basename "$d"; done)}
n=0; bad=""
for s in $stacks; do
  v=stacks/$s/versions.tf
  c=$(sed -nE 's/^[[:space:]]*container_name[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$v" 2>/dev/null)
  k=$(sed -nE 's/^[[:space:]]*key[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$v" 2>/dev/null)
  [ -n "$c" ] && [ -n "$k" ] || { bad="$bad $s(no azurerm backend in $v)"; continue; }
  e=$(timeout 60 az storage blob exists --account-name $SA --container-name "$c" --name "$k" --auth-mode login --query exists -o tsv < /dev/null 2>/dev/null)
  case "$e" in
    true) n=$((n+1));;
    false) bad="$bad $s(no state $c/$k: initialise state first: cd stacks/$s && terraform init)";;
    *) bad="$bad $s(state unreadable: signed in, with a data role on $SA?)";;
  esac
done
[ -z "$bad" ] && [ "$n" -gt 0 ] && { echo "PASS  state preflight: $n stacks have their state blob ($(paste -sd' ' <<<"$stacks"))"; exit 0; }
echo "FAIL  state preflight:${bad:- no stacks found}"; exit 1
