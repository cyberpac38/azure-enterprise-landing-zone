# shellcheck shell=bash
# The only implementations of the Azure lookups that platform-validate.sh and the WP6 step scripts share (WP6 Step 5,
# register F-047). Step 5 found the same lookups copied into several scripts, and the copies drifted: a weaker parent
# lookup, a log search that matched plan text, a re-plan without its variables, a read error reported as a wrong value.
# scripts/lookup-lint.sh fails any copy outside this file; scripts/tests/az-lookups.test.sh tests these functions with a
# stubbed az. Rules for every function here:
#   - every Azure read is retried (LZ_RETRIES attempts, LZ_RETRY_SLEEP seconds apart);
#   - a value that cannot be read is the word "unreadable" (or a non-zero return), never an empty or default value that a
#     caller could compare as a real answer; callers report OPEN, not FAIL or PASS, for it;
#   - nothing here prints an identifier; callers keep IDs in variables and mask output at the outermost pipe (F-026).
# Callers provide `az` (normally a wrapper with a time limit and stdin closed) and jq.
LZ_RETRIES=${LZ_RETRIES:-3}
LZ_RETRY_SLEEP=${LZ_RETRY_SLEEP:-5}
LZ_MGP=/providers/Microsoft.Management/managementGroups
LZ_TAG_OWNER=cyber38  # public handle (register F-017)

# lz_read CMD...: stdout of the first attempt that exits 0 with non-empty output; returns 1 if no attempt does.
lz_read(){ local i out
  for ((i = 1; i <= LZ_RETRIES; i++)); do
    out=$("$@" 2>/dev/null) && [ -n "$out" ] && { printf '%s\n' "$out"; return 0; }
    [ "$i" -lt "$LZ_RETRIES" ] && sleep "$LZ_RETRY_SLEEP"; done
  return 1; }

# lz_elevation_state: on | off | unreadable. "on" = the signed-in user can write role assignments at mg-alz (Global
# Administrator elevation, or any role that grants it). An unreadable permission list is not "off" (the old copies
# treated it as off: fail-open).
lz_elevation_state(){ local perm
  perm=$(lz_read az rest --method get --url "$LZ_MGP/mg-alz/providers/Microsoft.Authorization/permissions?api-version=2022-04-01" -o json) \
    && jq -e '.value | type == "array"' <<<"$perm" > /dev/null 2>&1 || { echo unreadable; return; }
  if jq -e '[.value[].actions[]] | any(. == "*" or . == "Microsoft.Authorization/*" or . == "Microsoft.Authorization/roleAssignments/write")' <<<"$perm" > /dev/null 2>&1
  then echo on; else echo off; fi; }

# lz_sub_by_name NAME: the subscription ID if exactly one subscription has that display name; else empty, return 1.
# --refresh: az resolves /subscriptions/<id> through the local profile, which does not know a subscription created
# after the last login (WP6 Step 3b).
lz_sub_by_name(){ local j id
  j=$(lz_read az account list --all --refresh -o json) || return 1
  id=$(jq -r --arg n "$1" '[.[] | select(.name == $n)] | if length == 1 then .[0].id else empty end' <<<"$j" 2>/dev/null)
  [ -n "$id" ] || return 1; echo "$id"; }

# lz_sub_parent SUB TENANT CANDIDATE_MG: root | <management group name> | unreadable.
# Three reads, in the order 5a A1, P25 and the Step 5 scripts used: direct child of the Tenant Root group, direct child
# of the candidate group, else the management-group entities API (a read-only POST), retried. A failed direct read is
# not evidence of absence, so only the entities API can answer "somewhere else".
lz_sub_parent(){ local sub=$1 tid=$2 cand=$3 ej pid
  if az account management-group subscription show -n "$tid" -s "$sub" > /dev/null 2>&1; then echo root; return; fi
  if az account management-group subscription show -n "$cand" -s "$sub" > /dev/null 2>&1; then echo "$cand"; return; fi
  ej=$(lz_read az rest --method post --url "/providers/Microsoft.Management/getEntities?api-version=2021-04-01" -o json) || { echo unreadable; return; }
  pid=$(jq -r --arg s "$sub" '.value[]? | select(.name == $s) | .properties.parent.id // empty' <<<"$ej" 2>/dev/null | head -1)
  case "$pid" in "") echo unreadable;; */"$tid") echo root;; *) echo "${pid##*/}";; esac; }

# lz_mg_parent MG: the parent group's name (the tenant ID for the Tenant Root group) | none | unreadable.
lz_mg_parent(){ local j
  j=$(lz_read az account management-group show -n "$1" -o json) && jq -e .name <<<"$j" > /dev/null 2>&1 || { echo unreadable; return; }
  jq -r '.details.parent.name // "none"' <<<"$j"; }

# lz_mg_names TENANT: the names of all management groups except the Tenant Root group, sorted, space-separated; return 1
# if the list cannot be read.
lz_mg_names(){ local j
  j=$(lz_read az account management-group list -o json) || return 1
  jq -r --arg t "$1" '[.[] | select(.name != $t) | .name] | sort | join(" ")' <<<"$j"; }

# lz_tfvars SUB1 SUB2 OWNER_OBJECT_ID: exports every variable any stack declares (a stack ignores the ones it does not
# declare), so a plan never stops on "No value for required variable" (WP6 Step 5 defect 3). Returns 1 if any is empty.
lz_tfvars(){
  [ -n "${1:-}" ] && [ -n "${2:-}" ] && [ -n "${3:-}" ] || return 1
  export TF_VAR_subscription_id="$1" TF_VAR_subscription_id_lz1="$2" TF_VAR_state_owner_object_id="$3" \
    TF_VAR_tag_owner="$LZ_TAG_OWNER" TF_IN_AUTOMATION=1 TF_INPUT=0; }

# lz_tf_errors LOG: only Terraform's error blocks ("Error:" up to the block's end), never plan text. A search for an
# error word must read this output: plan text can contain the same words (WP6 Step 5 defect 2: the module's retry list
# named AuthorizationFailed and a whole-log search reported a refusal that had a different cause).
lz_tf_errors(){
  awk '/Error: /{p=1; n=0} p{print; n++} p && (/╵/ || /^[0-9TZ:.-]+ *}$/ || n >= 60){p=0}' "$1" | sed -E 's/^[0-9]{4}-[0-9T:.Z-]+ //'; }
