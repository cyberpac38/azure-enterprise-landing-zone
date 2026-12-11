#!/usr/bin/env bash
# Positive controls for scripts/register-check.sh: a clean result counts only if the check is shown to catch each
# failure it claims to catch (WP4 F-015 lesson). Builds mutated copies of the real register in a temp dir.
set -uo pipefail
REG=evidence/findings-register.tsv; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0
chk(){ # $1 label, $2 want pass|fail, $3 register file, $4 expected text in output (fail cases)
  local out rc; out=$(bash scripts/register-check.sh "$3" 2>&1); rc=$?
  if [ "$2" = pass ]; then [ $rc = 0 ] && echo "ok    $1" || { echo "FAIL  $1: $out"; bad=1; }
  else [ $rc = 1 ] && grep -qF -- "$4" <<<"$out" && echo "ok    $1 (caught: $4)" || { echo "FAIL  $1: rc=$rc out=$out"; bad=1; }; fi; }
mut(){ awk -F'\t' -v OFS='\t' "$1" "$REG" > "$T/$2"; echo "$T/$2"; }
chk "real register passes" pass "$REG"
chk "lapsed expiry fails"            fail "$(mut 'NR>1 && $5=="accepted" && !d {$12="2000-01-01"; d=1} 1' exp.tsv)" "expired=2000-01-01"
chk "lapsed review fails"            fail "$(mut 'NR>1 && $5!="closed" && !d {$11="2000-01-01"; d=1} 1' rev.tsv)" "review_date=2000-01-01"
chk "unresolvable prevention fails"  fail "$(mut 'NR==2 {$8="validator:platform:P99z"} 1' prev.tsv)" "prevention_control-unresolved"
chk "prevention = detection fails"   fail "$(mut 'NR==2 {$9=$8} 1' sep.tsv)" "prevention=detection"
chk "unbounded accepted risk fails"  fail "$(mut 'NR>1 && $5=="accepted" && !d {$16=""; d=1} 1' bnd.tsv)" "missing:bnd"
chk "unresolvable expansion fails"   fail "$(mut 'NR>1 && $5=="accepted" && !d {$17="file:no/such/file#x"; d=1} 1' expc.tsv)" "expansion_control-unresolved"
chk "missing prevention fails"       fail "$(mut 'NR==2 {$8=""} 1' miss.tsv)" "missing:prev"
chk "duplicate id fails"             fail "$(mut '1; NR==2' dup.tsv)" "duplicate-id"
chk "bad status fails"               fail "$(mut 'NR==2 {$5="noted"} 1' st.tsv)" "status=noted"
# WP6 DP10 A lead time (fixed dates, so the test does not depend on the day it runs)
lt(){ local out rc; out=$(REGISTER_TODAY=2026-12-11 REGISTER_LEADTIME_DAYS=21 bash scripts/register-check.sh "$2" 2>&1); rc=$?
  if [ "$3" = pass ]; then [ $rc = 0 ] && echo "ok    $1" || { echo "FAIL  $1: $out"; bad=1; }
  else [ $rc = 1 ] && grep -qF -- "$4" <<<"$out" && echo "ok    $1 (caught: $4)" || { echo "FAIL  $1: rc=$rc out=$out"; bad=1; }; fi; }
lt "lead time: register passes on 2026-12-11" "$REG" pass
lt "lead time: accepted review in 9 days fails" "$(mut 'NR>1 && $5=="accepted" && !d {$11="2026-12-20"; d=1} 1' lead.tsv)" fail "due:2026-12-20(within-21d)"
[ $bad = 0 ] && echo "PASS  register-check self-test: 2 pass cases, 10 failure cases caught" || { echo "FAIL  register-check self-test"; exit 1; }
