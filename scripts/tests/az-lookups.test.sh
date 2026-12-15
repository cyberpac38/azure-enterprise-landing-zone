#!/usr/bin/env bash
# Unit test for scripts/lib/az-lookups.sh (WP6 Step 5, F-047) with a stubbed az: every function is shown to give the
# right answer, to retry a failed read, and to say "unreadable" (never a wrong value) when a read keeps failing.
# Each case replays a Step 5 defect where one applies. No Azure access; fixture IDs are not real identifiers.
set -uo pipefail
. scripts/lib/az-lookups.sh
LZ_RETRY_SLEEP=0; bad=0; n=0
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
S=sub-0002; TID=tenant-0001
# Stub az: behaviour from files in $T. $T/fail-N = fail the next N calls of any read. $T/child-<mg> = subscription is a
# direct child of <mg>. $T/entities, $T/perm, $T/accounts, $T/mg-<name>, $T/mglist = JSON answers.
az(){ local k
  if [ -f "$T/fail" ] && [ "$(cat "$T/fail")" -gt 0 ]; then echo $(( $(cat "$T/fail") - 1 )) > "$T/fail"; echo "transient" >&2; return 1; fi
  echo "$*" >> "$T/calls"
  case "$*" in
    "account management-group subscription show -n "*) k=$6; [ -f "$T/child-$k" ];;
    "account management-group show -n "*) [ -f "$T/mg-$5" ] && cat "$T/mg-$5" || return 1;;
    "account management-group list"*) [ -f "$T/mglist" ] && cat "$T/mglist" || return 1;;
    "rest --method post --url /providers/Microsoft.Management/getEntities"*) [ -f "$T/entities" ] && cat "$T/entities" || return 1;;
    "rest --method get --url "*permissions*) [ -f "$T/perm" ] && cat "$T/perm" || return 1;;
    "account list --all --refresh -o json") [ -f "$T/accounts" ] && cat "$T/accounts" || return 1;;
    *) echo "stub: unexpected az $*" >&2; return 1;;
  esac; }
reset(){ rm -f "$T"/*; }
eq(){ n=$((n+1)); [ "$2" = "$3" ] && echo "ok    $1" || { echo "FAIL  $1: got [$2] want [$3]"; bad=1; }; }
ent(){ printf '{"value":[{"name":"%s","properties":{"parent":{"id":"%s/%s"}}}]}' "$S" "$LZ_MGP" "$1" > "$T/entities"; }

# lz_sub_parent
reset; touch "$T/child-$TID";                eq "parent: direct child of Tenant Root -> root" "$(lz_sub_parent $S $TID mg-online)" root
reset; touch "$T/child-mg-online";           eq "parent: direct child of candidate -> mg-online" "$(lz_sub_parent $S $TID mg-online)" mg-online
reset; ent mg-corp;                          eq "parent: elsewhere, entities API -> mg-corp" "$(lz_sub_parent $S $TID mg-online)" mg-corp
reset; ent "$TID";                           eq "parent: direct reads fail, entities says Tenant Root -> root (Step 5b v1 defect)" "$(lz_sub_parent $S $TID mg-online)" root
reset; ent mg-online; echo 3 > "$T/fail";    eq "parent: transient failures, then entities read on retry -> mg-online" "$(lz_sub_parent $S $TID mg-online)" mg-online
reset;                                       eq "parent: nothing readable -> unreadable" "$(lz_sub_parent $S $TID mg-online)" unreadable
reset; echo '{"value":[]}' > "$T/entities";  eq "parent: entities without the subscription -> unreadable" "$(lz_sub_parent $S $TID mg-online)" unreadable

# lz_mg_parent (P1 defect, WP6 Step 5d: a failed read printed as parent=)
reset; echo '{"name":"mg-platform","details":{"parent":{"name":"mg-alz"}}}' > "$T/mg-mg-platform"
eq "mg parent: read -> mg-alz" "$(lz_mg_parent mg-platform)" mg-alz
echo 2 > "$T/fail"; eq "mg parent: 2 transient failures, third read -> mg-alz" "$(lz_mg_parent mg-platform)" mg-alz
echo 3 > "$T/fail"; eq "mg parent: every attempt fails -> unreadable, not empty" "$(lz_mg_parent mg-platform)" unreadable
reset; echo '{"name":"mg-x","details":{}}' > "$T/mg-mg-x"; eq "mg parent: readable, no parent -> none" "$(lz_mg_parent mg-x)" none
reset; echo '[{"name":"mg-b"},{"name":"'$TID'"},{"name":"mg-a"}]' > "$T/mglist"; eq "mg names: sorted, Tenant Root left out" "$(lz_mg_names $TID)" "mg-a mg-b"
reset; lz_mg_names $TID > /dev/null; eq "mg names: unreadable list returns non-zero" "$?" 1

# lz_elevation_state (old copies: unreadable permissions = off, fail-open)
reset; echo '{"value":[{"actions":["*/read"]}]}' > "$T/perm";                                eq "elevation: read-only -> off" "$(lz_elevation_state)" off
reset; echo '{"value":[{"actions":["Microsoft.Authorization/roleAssignments/write"]}]}' > "$T/perm"; eq "elevation: roleAssignments/write -> on" "$(lz_elevation_state)" on
reset; echo '{"value":[{"actions":["*"]}]}' > "$T/perm";                                     eq "elevation: * -> on" "$(lz_elevation_state)" on
reset;                                                                                        eq "elevation: unreadable -> unreadable, not off" "$(lz_elevation_state)" unreadable
reset; echo 'not json' > "$T/perm";                                                           eq "elevation: malformed answer -> unreadable" "$(lz_elevation_state)" unreadable

# lz_sub_by_name
reset; echo '[{"name":"a","id":"id-a"},{"name":"sub-lz","id":"id-2"}]' > "$T/accounts"; eq "sub by name: exactly one -> its id" "$(lz_sub_by_name sub-lz)" id-2
reset; echo '[{"name":"sub-lz","id":"x"},{"name":"sub-lz","id":"y"}]' > "$T/accounts"; eq "sub by name: two -> empty" "$(lz_sub_by_name sub-lz)" ""
reset; echo '[]' > "$T/accounts"; lz_sub_by_name sub-lz > /dev/null;                   eq "sub by name: none -> non-zero" "$?" 1

# lz_tfvars (Step 5 defect 3: re-plan without the subscription variables)
( unset TF_VAR_subscription_id TF_VAR_subscription_id_lz1 TF_VAR_state_owner_object_id TF_VAR_tag_owner
  lz_tfvars s1 s2 o1; echo "$TF_VAR_subscription_id|$TF_VAR_subscription_id_lz1|$TF_VAR_state_owner_object_id|$TF_VAR_tag_owner|$TF_INPUT" ) > "$T/tv"
eq "tfvars: all four exported" "$(cat "$T/tv")" "s1|s2|o1|cyber38|0"
lz_tfvars s1 "" o1; eq "tfvars: an empty value returns non-zero" "$?" 1

# lz_tf_errors (Step 5 defect 2: whole-log search matched the module's retry list in plan text)
cat > "$T/log" <<'L'
2026-12-14T18:30:00.0000000Z   + retry = { error_message_regex = ["AuthorizationFailed"] }
2026-12-14T18:31:00.0000000Z │ Error: Failed to create/update resource
2026-12-14T18:31:00.0000000Z │ RESPONSE 400: 400 Bad Request
2026-12-14T18:31:00.0000000Z │   "code": "BadRequest",
2026-12-14T18:31:00.0000000Z ╵
2026-12-14T18:31:01.0000000Z Plan text after the block: AuthorizationFailed
L
eq "tf errors: error block kept" "$(lz_tf_errors "$T/log" | grep -c 'BadRequest')" 1
eq "tf errors: plan text with AuthorizationFailed left out" "$(lz_tf_errors "$T/log" | grep -c 'AuthorizationFailed')" 0
printf 'Plan: 1 to add\n' > "$T/log2"; eq "tf errors: a log without errors gives nothing" "$(lz_tf_errors "$T/log2")" ""

[ $bad = 0 ] && echo "PASS  az-lookups self-test: $n cases (parent, management-group parent, elevation, subscription by name, Terraform variables, error blocks), each unreadable path gives unreadable or non-zero" \
  || { echo "FAIL  az-lookups self-test"; exit 1; }
