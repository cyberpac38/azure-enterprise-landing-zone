#!/usr/bin/env bash
# Positive controls for scripts/step-lint.sh (WP4 F-015 lesson): the lint counts only if it is shown to refuse a step
# script that breaks each rule. Mutated copies of a real step script are built in a temp dir.
set -uo pipefail
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0
SRC=$(ls scripts/steps/*.sh 2>/dev/null | head -1); [ -n "$SRC" ] || { echo "FAIL  step-lint self-test: no step script to mutate"; exit 1; }
chk(){ # $1 label, $2 want pass|fail, $3 dir
  local out rc; out=$(bash scripts/step-lint.sh "$3" 2>&1); rc=$?
  if [ "$2" = pass ]; then [ $rc = 0 ] && echo "ok    $1" || { echo "FAIL  $1: $out"; bad=1; }
  else [ $rc = 1 ] && echo "ok    $1 (refused)" || { echo "FAIL  $1: rc=$rc out=$out"; bad=1; }; fi; }
mut(){ mkdir -p "$T/$1"; sed "$2" "$SRC" > "$T/$1/s.sh"; echo "$T/$1"; }
chk "real step scripts pass" pass scripts/steps
chk "no GUID mask refused"      fail "$(mut guid 's#<guid>/g#/g#g')"
chk "no email mask refused"     fail "$(mut email 's#<email>/g#/g#g')"
chk "no phone mask refused"     fail "$(mut phone 's#<phone>/g#/g#g')"
chk "stdin left open refused"   fail "$(mut stdin 's#< /dev/null##g')"
chk "unbuffered sed missing"    fail "$(mut sedu 's#sed -u#sed #g')"
chk "pipefail missing refused"  fail "$(mut pf 's#set -uo pipefail#set -u#g')"
mkdir -p "$T/empty"; chk "empty directory refused" fail "$T/empty"
# Stage A (F-051): the lint states what it scanned; an empty scan records scanned=0 result=FAIL
out=$(bash scripts/step-lint.sh 2>&1); grep -qE "^EVIDENCE step-lint scanned=[1-9][0-9]* rules=7 result=PASS$" <<<"$out" && echo "ok    record: scanned > 0, rules, PASS" || { echo "FAIL  record missing: $out"; bad=1; }
out=$(bash scripts/step-lint.sh "$T/empty" 2>&1); grep -qE "^EVIDENCE step-lint scanned=0 .*result=FAIL$" <<<"$out" && echo "ok    record: empty scan gives scanned=0 result=FAIL" || { echo "FAIL  empty-scan record: $out"; bad=1; }
[ $bad = 0 ] && echo "PASS  step-lint self-test: 1 pass case, 7 failure cases refused, scan record checked" || { echo "FAIL  step-lint self-test"; exit 1; }
