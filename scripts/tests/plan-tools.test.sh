#!/usr/bin/env bash
# ok/ko always return 0, so "A && ok || ko" is a safe if/else here.
# shellcheck disable=SC2015
# Self-test for plan-summary.sh, plan-compare.sh and ci-mask.sh (WP2 V10). No Terraform or Azure needed.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); t=$(mktemp -d); n=0; f=0
ok(){ n=$((n+1)); echo "ok   $1"; }; ko(){ n=$((n+1)); f=$((f+1)); echo "FAIL $1"; }
cat > "$t/plan.json" <<'J'
{"resource_changes":[
 {"address":"azurerm_resource_group.a","change":{"actions":["no-op"]}},
 {"address":"data.azurerm_client_config.c","change":{"actions":["read"]}},
 {"address":"azurerm_storage_account.s","change":{"actions":["update"],"after":{"secret":"x"}}},
 {"address":"azurerm_role_assignment.r[\"plan\"]","change":{"actions":["delete","create"]}},
 {"address":"azurerm_management_lock.l","change":{"actions":["create"]}}]}
J
printf '%s\n' 'create azurerm_management_lock.l' 'delete,create azurerm_role_assignment.r["plan"]' 'update azurerm_storage_account.s' > "$t/want"
bash "$here/plan-summary.sh" "$t/plan.json" > "$t/got"
diff -q "$t/want" "$t/got" >/dev/null && ok "summary keeps changes, drops no-op/read, sorted" || { ko "summary"; diff "$t/want" "$t/got"; }
grep -q secret "$t/got" && ko "summary leaks values" || ok "summary has no attribute values"
echo '{}' | bash "$here/plan-summary.sh" > "$t/empty" && [ ! -s "$t/empty" ] && ok "no resource_changes -> empty summary" || ko "empty summary"
bash "$here/plan-compare.sh" "$t/want" "$t/got" >/dev/null && ok "compare: identical -> 0" || ko "compare identical"
: > "$t/e1"; : > "$t/e2"; bash "$here/plan-compare.sh" "$t/e1" "$t/e2" >/dev/null && ok "compare: both empty -> 0" || ko "compare empty"
printf 'create azurerm_management_lock.l\n' > "$t/diff"
o=$(bash "$here/plan-compare.sh" "$t/want" "$t/diff" 2>&1); rc=$?
[ $rc -eq 1 ] && grep -q "differs from the plan reviewed" <<<"$o" && ok "compare: mismatch -> blocked" || ko "compare: mismatch rc=$rc"
o=$(bash "$here/plan-compare.sh" "$t/missing" "$t/got" 2>&1); rc=$?
[ $rc -eq 1 ] && grep -q "No reviewed plan summary" <<<"$o" && ok "compare: missing PR summary -> blocked" || ko "compare: missing rc=$rc"
m=$(printf 'id 0b1f6471-1bf0-4dda-aec3-111122223333 [id=%s]\n' "$(printf 'x%.0s' {1..48})" | bash "$here/ci-mask.sh")
[ "$m" = "id <guid> [id=<masked>]" ] && ok "mask: GUID and base64 id" || ko "mask: got '$m'"
rm -rf "$t"; echo "$((n-f))/$n passed"; [ $f -eq 0 ]
