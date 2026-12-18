#!/usr/bin/env bash
# Self-test for scripts/evidence-lint.sh (engineering assurance Stage A, F-051, F-052).
# Each rule E1-E7 is refused in a planted new step script and allowed in its helper form; comments are ignored; an
# empty scope is FAIL; the exempt list is read from the TSV; each of the real exempt records really breaks a rule (no
# exemption is vacuous); a missing justification row is FAIL (E5); the real B-0 script and the Step 6 script with their
# exemption lifted are refused for E1, E6 and E7 (regression on actual files); contract lint E4 cases.
# ok/ko always return 0, so "A && ok || ko" is a safe if/else here.
# shellcheck disable=SC2015
set -uo pipefail
SRC=$(cd "$(dirname "$0")/../.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
n=0; bad=0; declare -A cls
ok(){ n=$((n + 1)); cls[$1]=$((${cls[$1]:-0} + 1)); echo "ok    [$1] $2"; }
ko(){ n=$((n + 1)); bad=$((bad + 1)); echo "FAIL  [$1] $2"; }
HDR=$'id\tmode\tkind\tneed\tspec\tcriterion'
# root ROOTDIR: a minimal repository with the lint, the library, the governance files and one valid contract
root(){ local r=$1; mkdir -p "$r/scripts/lib" "$r/scripts/steps" "$r/docs/validation/contracts"
  cp "$SRC/scripts/evidence-lint.sh" "$SRC/scripts/register-check.sh" "$r/scripts/"
  cp "$SRC/scripts/lib/evidence.sh" "$r/scripts/lib/"
  cp "$SRC/docs/validation/applicability.tsv" "$SRC/docs/validation/evidence-controls.tsv" "$r/docs/validation/"
  printf 'lint\tpath\tfinding\n' > "$r/docs/validation/lint-exemptions.tsv"
  head -1 "$SRC/docs/validation/exemption-justifications.tsv" > "$r/docs/validation/exemption-justifications.tsv"
  { echo "$HDR"; printf 'R1\tpr\tcmd\tmandatory\trc=0\tc\n'; printf 'B1\tmerge\trun_bind\tmandatory\tevent=push;head=@X\tc\n'
    printf 'E1\tmerge\tevidence\tmandatory\tcontrol=exemption-diff;base=@SB;head=@SH;result=PASS\tc\n'; } > "$r/docs/validation/contracts/t.tsv"; }
GOOD='#!/usr/bin/env bash
set -uo pipefail
. scripts/lib/evidence.sh; . scripts/lib/gh-lookups.sh
case "${1:-}" in
pr) ev_contract docs/validation/contracts/t.tsv pr
  ev_pre branch -- test -n "$B"; ev_pre head -- test -n "$H"; ev_pre_end || exit 1
  ev_transcript t pr
  gh_log "$JOB" "$EV_RUNDIR/log"
  ev_done T_PR;;
merge) ev_contract docs/validation/contracts/t.tsv merge; ev_done T_MERGE;;
esac'
# lint LABEL CLASS WANT(pass|RULE) SCRIPT-BODY: plant scripts/steps/new.sh in a fresh root and lint it
lint(){ local r=$T/r$n out rc; root "$r"; printf '%s\n' "$4" > "$r/scripts/steps/new.sh"
  out=$(bash "$r/scripts/evidence-lint.sh" "$r" 2>&1); rc=$?
  if [ "$3" = pass ]; then [ $rc = 0 ] && grep -q '^EVIDENCE evidence-lint scanned=1 .* result=PASS$' <<<"$out" && ok "$2" "$1" || ko "$2" "$1: rc=$rc $out"
  else [ $rc = 1 ] && grep -q "scripts/steps/new.sh:\[$3 " <<<"$out" && grep -q 'result=FAIL$' <<<"$out" && ok "$2" "$1 (refused: $3)" || ko "$2" "$1: want $3, rc=$rc $out"; fi; }
bad1(){ printf '%s\n' "$GOOD" | sed "$1"; }   # GOOD with one edit

# ---------------------------------------------------------------- each rule refused, helper form allowed
lint "helper form (ev_contract, ev_pre, ev_transcript, gh_log, ev_done) passes" allowed pass "$GOOD"
lint "E1 echo of a completion token" refused E1 "$(bad1 's/ev_done T_PR;;/echo T_PR_DONE;;/')"
lint "E1 printf of a completion token" refused E1 "$(bad1 's/ev_done T_PR;;/printf "%s\\n" T_PR_DONE;;/')"
lint "E1 allowed: the token in a comment" allowed pass "$(bad1 's/^set -uo pipefail$/set -uo pipefail\n# echo T_PR_DONE is printed by ev_done only/')"
lint "E2 no ev_contract call" refused E2 "$(bad1 's/ev_contract docs\/validation\/contracts\/t.tsv [a-z]*/: no contract/g')"
lint "E2 contract file missing" refused E2 "$(bad1 's/contracts\/t.tsv pr/contracts\/none.tsv pr/')"
lint "E2 ev_contract on a throwaway contract (could print a completion token)" refused E2 "$(bad1 's/ev_done T_MERGE;;/ev_contract "$d\/c.tsv" merge; ev_done T_MERGE;;/')"
lint "E2 allowed: ev_judge for a one-row negative control" allowed pass "$(bad1 's/ev_done T_PR;;/ev_verify NC1 -- ev_judge T_NC1 evidence "control=x" "$f"; ev_done T_PR;;/')"
r=$T/two; root "$r"; { echo "$HDR"; printf 'V1\tv1\tcmd\tmandatory\trc=0\tc\n'; } > "$r/docs/validation/contracts/u.tsv"
printf '%s\n' "$GOOD" | sed 's/^esac$/v1) ev_contract docs\/validation\/contracts\/u.tsv v1; ev_done T_V1;;\nesac/' > "$r/scripts/steps/new.sh"
out=$(bash "$r/scripts/evidence-lint.sh" "$r" 2>&1) && ok allowed "E2 two reviewed contracts: each mode has a row in one of them" || ko allowed "two contracts: $out"
printf '%s\n' "$GOOD" | sed 's/^esac$/v1|v9) ev_contract docs\/validation\/contracts\/u.tsv v1; ev_done T_V1;;\nesac/' > "$r/scripts/steps/new.sh"
out=$(bash "$r/scripts/evidence-lint.sh" "$r" 2>&1); grep -q 'new.sh:\[E2 mode v9 has no row' <<<"$out" && ok refused "E2 two reviewed contracts: a mode in neither is refused" || ko refused "two contracts v9: $out"
lint "E2 a mode without a contract row" refused E2 "$(bad1 's/^merge) /merge|update) /')"
lint "E3 job log endpoint" refused E3 "$(bad1 's/gh_log "\$JOB" "\$EV_RUNDIR\/log"/gh api "repos\/x\/actions\/jobs\/$JOB\/logs" > "$EV_RUNDIR\/log"/')"
lint "E3 run list endpoint" refused E3 "$(bad1 's/gh_log "\$JOB" "\$EV_RUNDIR\/log"/gh api "repos\/x\/actions\/runs?head_sha=$H"/')"
lint "E3 gh run view --log" refused E3 "$(bad1 's/gh_log "\$JOB" "\$EV_RUNDIR\/log"/gh run view "$R" --log > "$EV_RUNDIR\/log"/')"
lint "E6 one stop message for two && conditions" refused E6 "$(bad1 's/ev_pre branch -- test -n "\$B"; ev_pre head -- test -n "\$H"; ev_pre_end || exit 1/[ -n "$B" ] \&\& [ -n "$H" ] || stop "preconditions"/')"
lint "E6 allowed: one condition per stop" allowed pass "$(bad1 's/ev_pre_end || exit 1/ev_pre_end || exit 1; [ -n "$B" ] || stop "branch"/')"
lint "E7 tee to a fixed home file" refused E7 "$(bad1 's/ev_transcript t pr/exec > >(tee "$HOME\/t-pr.txt") 2>\&1/')"
lint "E7 redirect > to a fixed home file" refused E7 "$(bad1 's/ev_transcript t pr/date > ~\/t-pr.txt/')"
lint "E7 append >> to a fixed home file" refused E7 "$(bad1 's/ev_transcript t pr/date >> "${HOME}\/t-pr.txt"/')"
lint "E7 allowed: output into the run directory" allowed pass "$(bad1 's/ev_transcript t pr/ev_transcript t pr; date > "$EV_RUNDIR\/started"/')"

# ---------------------------------------------------------------- scope and exemptions
r=$T/empty; root "$r"; out=$(bash "$r/scripts/evidence-lint.sh" "$r" 2>&1); rc=$?
[ $rc = 1 ] && grep -q '^EVIDENCE evidence-lint scanned=0 .*result=FAIL$' <<<"$out" && ok scope "no step script in scope: scanned=0, FAIL (not a vacuous PASS)" || ko scope "empty: rc=$rc $out"
r=$T/ex; root "$r"; bad1 's/ev_done T_PR;;/echo T_PR_DONE;;/' > "$r/scripts/steps/old.sh"; printf '%s\n' "$GOOD" > "$r/scripts/steps/new.sh"
printf 'evidence-lint\tscripts/steps/old.sh\tF-052\n' >> "$r/docs/validation/lint-exemptions.tsv"
printf 'evidence-lint\tscripts/steps/old.sh\tF-052\tw\tE1-E7\tcc\t2099-01-01\tcl\tev\n' >> "$r/docs/validation/exemption-justifications.tsv"
out=$(bash "$r/scripts/evidence-lint.sh" "$r" 2>&1); rc=$?
[ $rc = 0 ] && grep -q '^EVIDENCE evidence-lint scanned=1 exempt=1 total=2 ' <<<"$out" && ok scope "exempt list read from lint-exemptions.tsv: exempt=1, scanned=1" || ko scope "exempt: rc=$rc $out"
out=$(EVIDENCE_LINT_NO_EXEMPT=1 bash "$r/scripts/evidence-lint.sh" "$r" 2>&1); rc=$?
[ $rc = 1 ] && grep -q 'scripts/steps/old.sh:\[E1 ' <<<"$out" && ok scope "EVIDENCE_LINT_NO_EXEMPT=1 scans the exempt file and refuses it" || ko scope "no-exempt: rc=$rc $out"
sed -i '$d' "$r/docs/validation/exemption-justifications.tsv"
out=$(bash "$r/scripts/evidence-lint.sh" "$r" 2>&1); rc=$?
[ $rc = 1 ] && grep -q 'exemption-justifications.tsv:\[E5 ' <<<"$out" && ok scope "E5 exemption row without its justification row: FAIL" || ko scope "E5: rc=$rc $out"

# ---------------------------------------------------------------- the real tree
out=$(cd "$SRC" && bash scripts/evidence-lint.sh 2>&1); rc=$?
ne=$(awk -F'\t' 'NR > 1 && $1 == "evidence-lint"' "$SRC/docs/validation/lint-exemptions.tsv" | grep -c .)
tot=$(find "$SRC/scripts/steps" -maxdepth 1 -name '*.sh' | grep -c .)
[ $rc = 0 ] && grep -qx "EVIDENCE evidence-lint scanned=$((tot - ne)) exempt=$ne total=$tot contracts=[0-9]* rules=7 result=PASS" <<<"$out" \
  && ok real "real tree: PASS, scanned = $((tot - ne)) non-exempt step scripts, exempt = $ne rows of lint-exemptions.tsv" || ko real "real tree: rc=$rc $out"
[ "$ne" = 21 ] && ok real "exempt list has exactly the 21 approved F-052 rows" || ko real "exempt rows: $ne (approved 21)"
out=$(cd "$SRC" && EVIDENCE_LINT_NO_EXEMPT=1 bash scripts/evidence-lint.sh 2>&1)
nv=0; while IFS=$'\t' read -r l p _; do [ "$l" = evidence-lint ] || continue
  grep -qE "$p:\[E[1367] " <<<"$out" || { ko real "exempt record $p breaks no behaviour rule (E1/E3/E6/E7): a vacuous exemption"; nv=1; }
done < <(tail -n +2 "$SRC/docs/validation/lint-exemptions.tsv")
[ $nv = 0 ] && ok real "each of the $ne exempt records really breaks a behaviour rule (E1, E3, E6 or E7), not only E2"
for s in wp6-f039.sh wp6-step6.sh; do for e in E1 E6 E7; do
  grep -q "scripts/steps/$s:\[$e " <<<"$out" && ok real "real $s with its exemption lifted is refused for $e" || ko real "real $s not refused for $e"; done; done

# ---------------------------------------------------------------- E4 contract lint
c4(){ local r=$T/c$n out rc; root "$r"; printf '%s\n' "$GOOD" > "$r/scripts/steps/new.sh"; { echo "$HDR"; printf '%s\n' "$2"; } > "$r/docs/validation/contracts/u.tsv"
  [ -n "${3:-}" ] && { echo "$3"; printf '%s\n' "$2"; } > "$r/docs/validation/contracts/u.tsv"
  out=$(bash "$r/scripts/evidence-lint.sh" "$r" 2>&1); rc=$?
  [ $rc = 1 ] && grep -q "contracts/u.tsv:\[E4 " <<<"$out" && ok contract "$1" || ko contract "$1: rc=$rc $out"; }
c4 "header that is not the contract header" $'R1\tpr\tcmd\tmandatory\trc=0\tc' $'id\tmode\tkind'
c4 "unknown kind" $'R1\tpr\tguess\tmandatory\trc=0\tc'
c4 "need neither mandatory nor if:<rule>" $'R1\tpr\tcmd\toptional\trc=0\tc'
c4 "if:<rule> not in applicability.tsv" $'R1\tpr\tcmd\tif:no-such-rule\trc=0\tc'
c4 "mandatory row on a job conclusion alone" $'B1\tpr\trun_bind\tmandatory\thead=@X\tc\nJ1\tpr\tjob_conclusion\tmandatory\tjob=^plan;conclusion=success\tc'
c4 "literal base on a comparison control (must be @STATE)" $'B1\tpr\trun_bind\tmandatory\thead=@X\tc\nE1\tpr\tevidence\tmandatory\tcontrol=exemption-diff;base=33168f5016164e3d18d95d009b38a77e313cc950;head=@SH\tc'
c4 "evidence row without a run_bind row in its mode" $'E1\tpr\tevidence\tmandatory\tcontrol=exemption-diff;base=@SB;head=@SH\tc'
c4 "obligation whose by= reference resolves to nothing" $'O1\tbootstrap\tobligation\tmandatory\tby=t.tsv:NOPE\tc'
c4 "row with an empty middle field (S-7)" $'R1\tpr\tcmd\tmandatory\t\tc'
c4 "row with 7 columns" $'R1\tpr\tcmd\tmandatory\trc=0\tc\textra'
r=$T/c4ok; root "$r"; printf '%s\n' "$GOOD" > "$r/scripts/steps/new.sh"
{ echo "$HDR"; printf 'O1\tbootstrap\tobligation\tmandatory\tby=t.tsv:R1,stage:B,build:scan,owner:review\tc\n'; } > "$r/docs/validation/contracts/u.tsv"
out=$(bash "$r/scripts/evidence-lint.sh" "$r" 2>&1) && ok contract "allowed: obligation refs to a row, a stage, a build check and an owner action" || ko contract "valid obligation refused: $out"

summary=$(for k in allowed refused scope real contract; do [ -n "${cls[$k]:-}" ] && printf '%s %s, ' "$k" "${cls[$k]}"; done)
[ "$bad" = 0 ] && echo "PASS  evidence-lint self-test: $n cases (${summary%, })" || { echo "FAIL  evidence-lint self-test: $bad of $n cases failed"; exit 1; }
