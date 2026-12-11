#!/usr/bin/env bash
# Positive controls for scripts/rehearsal-check.sh (WP6 Step 2, F-029): a clean result counts only if the check is shown
# to catch each failure it claims to catch (WP4 F-015 lesson). Mutated copies of the real record and stack tree in a temp dir.
set -uo pipefail
F=docs/validation/rehearsals.tsv; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0; np=0; nf=0
chk(){ # $1 label, $2 pass|fail, $3 record file, $4 stacks dir, $5 expected text (fail cases), $6 REHEARSAL_NO_PLANNED
  local out rc; out=$(REHEARSAL_NO_PLANNED=${6:-0} bash scripts/rehearsal-check.sh "$3" "$4" 2>&1); rc=$?
  if [ "$2" = pass ]; then np=$((np+1)); [ $rc = 0 ] && echo "ok    $1" || { echo "FAIL  $1: $out"; bad=1; }
  else nf=$((nf+1)); [ $rc = 1 ] && grep -qF -- "$5" <<<"$out" && echo "ok    $1 (caught: $5)" || { echo "FAIL  $1: rc=$rc out=$out"; bad=1; }; fi; }
mut(){ awk -F'\t' -v OFS='\t' "$1" "$F" > "$T/$2"; echo "$T/$2"; }
# a stack tree with one more CI stack (40-test), as stack 40's first PR will have
mkdir -p "$T/stacks"; for d in stacks/*/; do d=${d%/}; mkdir -p "$T/$d"; compgen -G "$d/*.tf" > /dev/null && touch "$T/$d/main.tf"; done
mkdir -p "$T/stacks/40-test"; touch "$T/stacks/40-test/main.tf"
PL=$(mut '1; END {print "40-test\tWP6\tplanned\t\tfile:docs/validation/rehearsals.tsv#stack\tStep 9"}' planned.tsv)
chk "real record passes"                 pass "$F" stacks
chk "planned row passes while open"      pass "$PL" "$T/stacks"
chk "new stack without a row fails"      fail "$F" "$T/stacks" "40-test: no-row"
chk "planned row fails at a gate"        fail "$PL" "$T/stacks" "planned(gate-refuses)" 1
chk "unresolved evidence fails"          fail "$(mut 'NR==2 {$5="file:docs/validation/wp3/README.md#no such text"} 1' ev.tsv)" stacks "evidence-unresolved"
chk "non-file evidence fails"            fail "$(mut 'NR==2 {$5="trust me"} 1' ev2.tsv)" stacks "evidence=trust me"
chk "unknown kind fails"                 fail "$(mut 'NR==2 {$3="discussed"} 1' kind.tsv)" stacks "kind=discussed"
chk "rehearsed without a date fails"     fail "$(mut 'NR==2 {$4=""} 1' date.tsv)" stacks "date="
chk "duplicate row fails"                fail "$(mut '1; NR==2' dup.tsv)" stacks "duplicate"
chk "row for a missing stack fails"      fail "$(mut '1; END {print "99-none\tWP9\trehearsed\t2026-12-11\tfile:docs/validation/rehearsals.tsv#stack\tx"}' none.tsv)" stacks "99-none: no-such-stack"
chk "00-bootstrap row fails (exempt)"    fail "$(mut '1; END {print "00-bootstrap\tWP1\trehearsed\t2026-12-11\tfile:docs/validation/rehearsals.tsv#stack\tx"}' boot.tsv)" stacks "exempt(WP2-D1)"
chk "missing note fails"                 fail "$(mut 'NR==2 {$6=""} 1' note.tsv)" stacks "missing:note"
chk "changed header fails"               fail "$(mut 'NR==1 {$3="type"} 1' hdr.tsv)" stacks "header differs"
[ $bad = 0 ] && echo "PASS  rehearsal-check self-test: $np pass cases, $nf failure cases caught" || { echo "FAIL  rehearsal-check self-test"; exit 1; }
