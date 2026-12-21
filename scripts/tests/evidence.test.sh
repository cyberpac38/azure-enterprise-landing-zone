#!/usr/bin/env bash
# Tests for scripts/lib/evidence.sh, the shared completion gate (engineering assurance Stage A, F-051). Each case runs
# in a fresh subshell with its own evidence directory and binds to a fixed head; the gate's final line must be exactly
# one of X_DONE, X_FAILED, X_OPEN, and it must be the expected one. Classes: positive, missing, incorrect, ambiguous,
# CI success is not proof, rendered form (real log fixtures in scripts/tests/fixtures/rendered), preconditions (B-0
# defect 2), transcripts (B-0 defect 3), partial runs, revalidate, tampering.
# Mutation: mutants M1-M12 each change one marked line ("# @Mn") of a copy of evidence.sh; the whole suite is run again
# against the copy and must fail (the mutant is "killed"). A mutant whose marker is gone fails this test: the guard
# moved, so the mutant must be updated, never dropped. Usage (repository root): bash scripts/tests/evidence.test.sh
# shellcheck disable=SC1090,SC2034  # the library under test is a variable (mutant runs swap it); state keys are read by the library
set -uo pipefail
# hermetic (Stage A build defect S-14): P1 runs this suite inside a step-script run, whose exported run id and wrapper
# flags would otherwise leak into every case (a reused run directory; a wrapper that skips to its inner run)
unset EV_RUN EV_RUNDIR EV_HOME EV_SCRIPT WP6_SA_INNER WP6_SV_INNER TR
SRC=$(pwd); LIB=${EV_LIB_UNDER_TEST:-$SRC/scripts/lib/evidence.sh}; GHL=$SRC/scripts/lib/gh-lookups.sh
FX=$SRC/scripts/tests/fixtures/rendered
T=$(mktemp -d); trap 'chmod -R u+w "$T" 2> /dev/null; rm -rf "$T"' EXIT
bad=0; n=0; declare -A cls=()
ok(){ n=$((n + 1)); cls[$1]=$((${cls[$1]:-0} + 1)); echo "ok    [$1] $2"; }
ko(){ n=$((n + 1)); bad=$((bad + 1)); echo "FAIL  [$1] $2"; }
A=$(printf 'a%.0s' {1..40}); B=$(printf 'b%.0s' {1..40}); C=$(printf 'c%.0s' {1..40})
HDR=$'id\tmode\tkind\tneed\tspec\tcriterion'
fx(){ grep -v '^#fixture:' "$FX/$1" | (. "$LIB"; . "$GHL"; gh_norm); }   # a stored real log, normalised as gh_log does
ctr(){ local f=$T/c$n.tsv; printf '%s\n' "$HDR" > "$f"; printf '%s\n' "$@" >> "$f"; echo "$f"; }
rec(){ printf 'EVIDENCE exemption-diff event=%s base=%s head=%s checkout=%s base_rows=31 head_rows=52 added=%s result=%s\n' "$1" "$2" "$3" "$3" "$4" "$5"; }
# gate CLASS LABEL WANT BODY: BODY runs after ev_contract (mode m) and ev_bind $A, then ev_done X; WANT DONE|FAILED|OPEN
gate(){ local cl=$1 lbl=$2 want=$3 body=$4 out tok
  out=$(mkdir -p "$T/w$n" && cd "$T/w$n" && export EV_HOME="$T/h$n" EV_ROOT="$SRC" EV_SCRIPT=t && unset EV_RUN && . "$LIB" && . "$GHL" \
    && ev_contract "$CF" "${MODE:-m}" > /dev/null && ev_bind "${HEADV:-$A}" && eval "$body"; ev_done X 2>&1)
  tok=$(grep -E '^X_(DONE|FAILED|OPEN)$' <<<"$out")
  if [ "$(grep -c . <<<"$tok")" = 1 ] && [ "$tok" = "X_$want" ]; then ok "$cl" "$lbl -> X_$want"
  else ko "$cl" "$lbl: want X_$want, got [$(paste -sd' ' <<<"$tok")]: $(tail -8 <<<"$out")"; fi; }
w(){ printf '%s\n' "$2" > "$T/$1"; echo "$T/$1"; }   # write an artifact input file

# ---------------------------------------------------------------- positive
CF=$(ctr $'R1\tm\tevidence\tmandatory\tcontrol=exemption-diff;event=pull_request;base=@SB;head=@SH;added=21;result=PASS\tc')
f=$(w r1 "$(rec pull_request "$B" "$A" 21 PASS)")
SB=$B SH=$A gate positive "record with the right base, head and count" DONE "ev_verify R1 $f"
CF=$(ctr $'V1\tm\tvalidator\tmandatory\tids=P16b,P27\tc')
gate positive "validator exit 0, RESULT: PASS, required ids present" DONE "ev_verify V1 -- printf 'PASS  P16b x\nPASS  P27 y\nRESULT: PASS\n'"
CF=$(ctr $'L1\tm\tlog_region\tmandatory\tprefix=No changes.;count=1;absent=Plan:;sections=2\tc')
f=$(w lr "$(printf '::ev-section 10-management\nNo changes. Your infrastructure matches the configuration.\n::ev-section 20-alz-core\nNo changes. Your infrastructure matches the configuration.')")
gate positive "log region: No changes. once in each of 2 plan jobs" DONE "ev_verify L1 $f"
CF=$(ctr $'E1\tm\tlist_empty\tmandatory\tlabel=apply candidates\tc')
fx changes-50130578570.log > "$T/ch"
gate positive "real rendered 'apply candidates: [ ]' (run 50130578570) is empty (B-0 defect 1)" DONE "ev_verify E1 $T/ch"
CF=$(ctr $'R1\tm\tevidence\tmandatory\tcontrol=exemption-diff;event=push;base=@SB;head=@SH;result=PASS\tc' \
         $'R2\tm\tevidence\tif:dispatch-no-base\tcontrol=exemption-diff;event=push;base=@SH;head=@SH;result=PASS\tc')
f=$(w ok1 "$(rec push "$B" "$A" 21 PASS)"); g=$(w na1 "$(rec workflow_dispatch "$A" "$A" 0 NOT_APPLICABLE)")
SB=$B SH=$A gate positive "conditional row whose reviewed rule holds: NOT_APPLICABLE for that row only" DONE "ev_verify R1 $f; ev_verify R2 $g"
g2=$(w na2 "$(rec workflow_dispatch "$C" "$C" 0 NOT_APPLICABLE)")
SB=$B SH=$A gate incorrect "NOT_APPLICABLE record of another commit on a conditional row: FAILED (identity still compared)" FAILED "ev_verify R1 $f; ev_verify R2 $g2"

# ---------------------------------------------------------------- missing
CF=$(ctr $'R1\tm\tevidence\tmandatory\tcontrol=exemption-diff;event=pull_request;base=@SB;head=@SH;result=PASS\tc')
SB=$B SH=$A gate missing "log unreadable (no file): OPEN" OPEN "ev_verify R1 $T/no-such-log"
fx selftest-49862058579.log > "$T/l49"; (. "$LIB"; . "$GHL"; gh_log_region "$T/l49" 'bash scripts/exemption-diff.sh') > "$T/r49"
grep -q '^PASS  exemption-diff: 31 exemptions added since f9dbdca' "$T/r49" && ok missing "real run 49862058579: the step region is read (old PASS line present)" || ko missing "region of 49862058579 not read: $(cat "$T/r49")"
SB=$B SH=$A gate missing "real run 49862058579: no EVIDENCE record, so OPEN although the step printed PASS" OPEN "ev_verify R1 $T/r49"
o=$( (export EV_HOME="$T/hx" EV_ROOT="$SRC"; . "$LIB"; ev_contract "$T/none.tsv" m) 2>&1); [ $? = 1 ] && ok missing "missing contract refused" || ko missing "missing contract: $o"
f=$(ctr $'R1\tother\tcmd\tmandatory\trc=0\tc'); o=$( (export EV_HOME="$T/hy" EV_ROOT="$SRC"; . "$LIB"; ev_contract "$f" m) 2>&1)
[ $? = 1 ] && grep -q 'no rows for mode m' <<<"$o" && ok missing "contract without rows for the mode refused" || ko missing "empty mode: $o"
f=$(ctr $'R1\tm\tguess\tmandatory\trc=0\tc'); o=$( (export EV_HOME="$T/hz" EV_ROOT="$SRC"; . "$LIB"; ev_contract "$f" m) 2>&1)
[ $? = 1 ] && grep -q 'unknown kind' <<<"$o" && ok missing "contract row of unknown kind refused" || ko missing "unknown kind: $o"
# S-7: a tab IFS merged an empty field away, so an empty spec shifted the criterion into it and the row ran unchecked
f=$(ctr $'R1\tm\tcmd\tmandatory\t\tcriterion text'); o=$( (export EV_HOME="$T/hw" EV_ROOT="$SRC"; . "$LIB"; ev_contract "$f" m) 2>&1)
[ $? = 1 ] && grep -q 'not 6 non-empty columns: R1' <<<"$o" && ok missing "contract row with an empty spec refused (not shifted into the criterion)" || ko missing "empty spec: $o"
r=$( . "$LIB"; IFS=$'\037' read -r a b c <<<"$(printf 'x\t\tz' | tr '\t' '\037')"; echo "$a|$b|$c")
[ "$r" = "x||z" ] && ok missing "field reader keeps an empty middle field in place (\\037 separator)" || ko missing "reader shifted fields: $r"
f=$(w r1b "$(rec pull_request "$B" "$A" 21 PASS)")
SB=$B gate missing "state value @SH unset: OPEN" OPEN "unset SH; ev_verify R1 $f"
CF=$(ctr $'V1\tm\tvalidator\tmandatory\tids=P16b\tc')
gate missing "validator PASS but required id absent: OPEN" OPEN "ev_verify V1 -- printf 'PASS  P27 y\nRESULT: PASS\n'"
gate missing "validator exit 2 (throttled read): OPEN, never PASS" OPEN "ev_verify V1 -- bash -c 'printf \"OPEN  P27 throttled\nRESULT: OPEN\n\"; exit 2'"
CF=$(ctr $'E1\tm\tlist_empty\tmandatory\tlabel=apply candidates\tc')
f=$(w nosel "selection: changed stacks only -> [ ]")
gate missing "selection line without 'apply candidates': OPEN, not empty" OPEN "ev_verify E1 $f"

# ---------------------------------------------------------------- incorrect
CF=$(ctr $'R1\tm\tevidence\tmandatory\tcontrol=exemption-diff;event=pull_request;base=@SB;head=@SH;added=21;result=PASS\tc')
f=$(w wb "$(rec pull_request "$C" "$A" 21 PASS)")
SB=$B SH=$A gate incorrect "record base is another commit: FAILED" FAILED "ev_verify R1 $f"
f=$(w self "$(rec pull_request "$A" "$A" 0 PASS)")
SB=$B SH=$A gate incorrect "base = head with added=0 where 21 expected: FAILED" FAILED "ev_verify R1 $f"
f=$(w self2 "$(rec pull_request "$A" "$A" 21 PASS)")
SB=$A SH=$A gate incorrect "base = head even when the contract expects it: FAILED (self-comparison)" FAILED "ev_verify R1 $f"
f=$(w short "EVIDENCE exemption-diff event=pull_request base=bbbbbbb head=$A checkout=$A base_rows=31 head_rows=52 added=21 result=PASS")
SB=bbbbbbb SH=$A gate incorrect "short base commit in the record: FAILED" FAILED "ev_verify R1 $f"
CF=$(ctr $'B1\tm\trun_bind\tmandatory\tevent=pull_request;head=@SH;workflow=.github/workflows/terraform-ci.yml\tc')
f=$(w rb1 "[{\"id\":1,\"event\":\"pull_request\",\"head_sha\":\"$C\",\"path\":\".github/workflows/terraform-ci.yml\"}]")
SH=$A gate incorrect "run head_sha is not the bound commit: FAILED" FAILED "ev_verify B1 $f"
f=$(w rb2 "[{\"id\":1,\"event\":\"pull_request\",\"head_sha\":\"$A\",\"path\":\".github/workflows/terraform-ci.yml\"}]")
CF=$(ctr $'B1\tm\trun_bind\tmandatory\tevent=push;head=@SH;workflow=.github/workflows/terraform-ci.yml\tc')
SH=$A gate incorrect "event pull_request where push is expected: FAILED" FAILED "ev_verify B1 $f"
CF=$(ctr $'E1\tm\tlist_empty\tmandatory\tlabel=apply candidates\tc')
f=$(w ne "selection: changed stacks only -> [10-management ]; apply candidates: [10-management ]")
gate incorrect "apply candidates: [10-management ]: FAILED" FAILED "ev_verify E1 $f"
CF=$(ctr $'V1\tm\tvalidator\tmandatory\t-\tc')
gate incorrect "validator exit 0 with RESULT: PASS beside a FAIL line: FAILED" FAILED "ev_verify V1 -- printf 'FAIL  P9 x\nRESULT: PASS\n'"
gate incorrect "validator exit 1: FAILED (FAIL stays FAIL)" FAILED "ev_verify V1 -- bash -c 'echo RESULT: FAIL; exit 1'"

# ---------------------------------------------------------------- ambiguous
CF=$(ctr $'R1\tm\tevidence\tmandatory\tcontrol=exemption-diff;event=pull_request;base=@SB;head=@SH;added=21;result=PASS\tc')
f=$(w two "$(rec pull_request "$B" "$A" 21 PASS; rec pull_request "$B" "$A" 21 PASS)")
SB=$B SH=$A gate ambiguous "two records for one control: OPEN" OPEN "ev_verify R1 $f"
f=$(w st "$(rec pull_request "$B" "$A" 21 PASS)")
SB=$B SH=$A gate ambiguous "evidence older than the age limit: OPEN" OPEN "ev_verify R1 $f > /dev/null; sed -i -E \$'s/^[0-9]+\\t([^\\t]*\\t[^\\t]*\\tm\\tR1\\t)/1000\\t\\\\1/' \"\$EV_LEDGER\""
f=$(w nam "$(rec workflow_dispatch "$A" "$A" 0 NOT_APPLICABLE)")
SB=$A SH=$A gate ambiguous "NOT_APPLICABLE (dispatch) on a mandatory row: OPEN" OPEN "ev_verify R1 $f"
CF=$(ctr $'R2\tm\tevidence\tif:no-such-rule\tcontrol=exemption-diff;event=push;base=@SB;head=@SH;result=PASS\tc')
SB=$A SH=$A gate ambiguous "NOT_APPLICABLE under a rule that is not in applicability.tsv: OPEN" OPEN "ev_verify R2 $f"
CF=$(ctr $'B1\tm\trun_bind\tmandatory\tevent=pull_request;head=@SH\tc')
f=$(w rb3 "[{\"id\":1,\"event\":\"pull_request\",\"head_sha\":\"$A\"},{\"id\":2,\"event\":\"pull_request\",\"head_sha\":\"$A\"}]")
SH=$A gate ambiguous "two runs for the head: OPEN" OPEN "ev_verify B1 $f"
f=$(w rb4 "[]"); SH=$A gate ambiguous "no run for the head: OPEN" OPEN "ev_verify B1 $f"

# ---------------------------------------------------------------- CI success is not proof
J=$(w jobs '{"jobs":[{"name":"selftest","status":"completed","conclusion":"success","steps":[{"name":"Lint exemptions","conclusion":"success"}]}]}')
CF=$(ctr $'J1\tm\tjob_steps\tmandatory\tjob=^selftest$;jobs=1;step:Lint exemptions=success\tc' \
         $'R1\tm\tevidence\tmandatory\tcontrol=exemption-diff;event=pull_request;base=@SB;head=@SH;result=PASS\tc')
f=$(w rf "$(rec pull_request "$B" "$A" 21 FAIL)")
SB=$B SH=$A gate ci "job and step succeeded, record says FAIL: FAILED" FAILED "ev_verify J1 $J; ev_verify R1 $f"
f=$(w rn "PASS  exemption-diff: 21 exemptions added")
SB=$B SH=$A gate ci "job and step succeeded, no record (only a PASS line): OPEN" OPEN "ev_verify J1 $J; ev_verify R1 $f"
CF=$(ctr $'J2\tm\tjob_conclusion\tmandatory\tjob=^selftest$;conclusion=success\tc')
gate ci "a mandatory row on a job conclusion alone: FAILED" FAILED "ev_verify J2 $J"
CF=$(ctr $'J1\tm\tjob_steps\tmandatory\tjob=^apply \\(;jobs=2;step:Apply the compared plan=skipped\tc')
J2=$(w jobs2 '{"jobs":[{"name":"apply (10-management)","status":"completed","conclusion":"success","steps":[{"name":"Apply the compared plan","conclusion":"skipped"}]},{"name":"apply (20-alz-core)","status":"completed","conclusion":"success","steps":[{"name":"Apply the compared plan","conclusion":"success"}]}]}')
gate ci "an apply step that ran where the contract says skipped: FAILED" FAILED "ev_verify J1 $J2"

# ---------------------------------------------------------------- rendered form (real logs)
fx f024-49643402510.log > "$T/f024"; (. "$LIB"; . "$GHL"; gh_log_region "$T/f024" 'terraform init -input=false') > "$T/f024r"
CF=$(ctr $'F1\tm\tlog_region\tmandatory\tprefix=##[error]F-024: 40-landing-zones has no state yet;count=1\tc')
gate rendered "##[error]F-024 (rendered, run 49643402510) found in the init step's region" DONE "ev_verify F1 $T/f024r"
CF=$(ctr $'F1\tm\tlog_region\tmandatory\tprefix=::error::F-024;count=1\tc')
gate rendered "the source form ::error::F-024 is not in a rendered log: FAILED" FAILED "ev_verify F1 $T/f024r"
fx f024-49645213751.log > "$T/f024b"
grep -qx '##\[error\]F-024: 40-landing-zones has no state yet' "$T/f024b" && ok rendered "run 49645213751 line keeps the ##[error] prefix after normalisation" || ko rendered "49645213751 normalisation"
fx apply-49360257497.log > "$T/ap"
nb=$(grep -c 'AuthorizationFailed' "$T/ap"); ne=$(grep -c '^Error: ' "$T/ap")
[ "$nb" = 1 ] && [ "$ne" = 1 ] && grep -q '^ *+ "AuthorizationFailed",$' "$T/ap" && grep -qx 'Error: Failed to create/update resource' "$T/ap" \
  && ok rendered "run 49360257497: 'AuthorizationFailed' is the module retry setting in the plan, the one Error: line is the apply's 400" || ko rendered "apply fixture: nb=$nb ne=$ne"
[ -z "$(head -c 0 "$T/ap"; grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}T' "$T/ap")" ] && ok rendered "timestamps removed by gh_norm" || ko rendered "timestamps left"
(. "$LIB"; . "$GHL"; gh_log_region "$T/ap" 'rm -f tfplan') | grep -qx 'Post job cleanup.' && ok rendered "region after the 'rm -f tfplan' step group read" || ko rendered "region after group"
(. "$LIB"; . "$GHL"; gh_log_region "$T/ap" 'no-such-step' > /dev/null 2>&1); [ $? = 2 ] && ok rendered "region of a step that is not in the log: exit 2 (OPEN)" || ko rendered "missing step region"

# ---------------------------------------------------------------- preconditions (B-0 defect 2)
o=$( (export EV_HOME="$T/hp" EV_ROOT="$SRC"; . "$LIB"; X1=; F039_PR=42; ev_pre tree-clean -- bash -c 'echo " M scripts/x.sh"; exit 1'; ev_require_state F039_PR X1; ev_forbid_state F039_PR; ev_pre_eq branch main docs/x; ev_pre_end; echo "rc=$?") 2>&1)
grep -q 'FAIL  pre tree-clean: exit 1; observed:  M scripts/x.sh' <<<"$o" && grep -q 'FAIL  pre state X1: missing' <<<"$o" \
  && grep -q 'FAIL  pre state F039_PR: already set (42)' <<<"$o" && grep -q 'FAIL  pre branch: observed \[main\], expected \[docs/x\]' <<<"$o" && grep -q 'STOP: 4 precondition' <<<"$o" && grep -q 'rc=1' <<<"$o" \
  && ok pre "four failing conditions give four named lines with observed values, then one stop" || ko pre "$o"
o=$( (export EV_HOME="$T/hq" EV_ROOT="$SRC"; . "$LIB"; ev_pre a -- true; ev_pre_eq b x x; ev_pre_end; echo "rc=$?") 2>&1)
grep -q 'rc=0' <<<"$o" && ok pre "all preconditions hold: no stop" || ko pre "$o"

# ---------------------------------------------------------------- transcripts (B-0 defect 3)
o=$( (export EV_HOME="$T/ht" EV_ROOT="$SRC"; . "$LIB"; EV_RUN=20261218T100000Z-1; f1=$(ev_transcript wp6-x pr); echo first > "$f1"
  EV_RUN=20261218T110000Z-2; f2=$(ev_transcript wp6-x pr); echo second > "$f2"; echo "$f1|$f2|$(cat "$f1")|$(cat "$f2")") 2>&1)
IFS='|' read -r t1 t2 c1 c2 <<<"$o"
[ -n "$t1" ] && [ "$t1" != "$t2" ] && [ "$c1" = first ] && [ "$c2" = second ] && ok transcript "two runs of one mode: two files, the first kept" || ko transcript "$o"
o=$( (export EV_HOME="$T/ht" EV_ROOT="$SRC"; . "$LIB"; EV_RUN=20261218T100000Z-1; ev_transcript wp6-x pr; echo "rc=$?") 2>&1)
grep -q 'rc=1' <<<"$o" && [ "$(cat "$t1")" = first ] && ok transcript "a run that reuses a run id is refused; the earlier transcript is untouched" || ko transcript "$o"
o=$( (export EV_HOME="$T/hu" EV_ROOT="$SRC"; . "$LIB"; ev_contract "$(ctr $'R1\tm\tcmd\tmandatory\trc=0\tc')" m; ev_bind "$A"; ev_verify R1 -- true; ev_verify R1 -- true; ls "$EV_RUNDIR") 2>&1)
grep -qx 'R1.1.out' <<<"$o" && grep -qx 'R1.2.out' <<<"$o" && ok transcript "the same row verified twice keeps both artifacts" || ko transcript "$o"
o=$( (export EV_HOME="$T/hu" EV_ROOT="$SRC" EV_RUN=20261218T120000Z-9; . "$LIB"; ev_contract "$(ctr $'R1\tm\tcmd\tmandatory\trc=0\tc')" m && echo first; ev_contract "$(ctr $'R1\tm\tcmd\tmandatory\trc=0\tc')" m; echo "rc=$?") 2>&1)
grep -q 'never reused' <<<"$o" && grep -q 'rc=1' <<<"$o" && ok transcript "a run directory is never reused" || ko transcript "$o"

# the step scripts' outer wrappers (Stage A build defect S-13): ev_transcript runs in $( ), so a wrapper that relied on its
# EV_RUN assignment died of "unbound variable" before any work. Each wrapper must reach its inner run and keep a transcript.
mkdir -p "$T/pk/files/scripts/lib" "$T/pk/files/docs/validation"; cp "$SRC/scripts/steps/wp6-assure-a.sh" "$T/pk/"
cp "$SRC/scripts/lib/evidence.sh" "$SRC/scripts/lib/gh-lookups.sh" "$T/pk/files/scripts/lib/"; cp "$SRC/docs/validation/assurance.conf" "$T/pk/files/docs/validation/"
for wr in "$T/pk/wp6-assure-a.sh" "$SRC/scripts/steps/wp6-assure-a-verify.sh"; do
  o=$(EV_HOME="$T/hw" HOME="$T/hw" bash "$wr" 2>&1 < /dev/null); rc=$?
  { [ "$rc" = 1 ] && grep -q '^STOP: usage' <<<"$o" && grep -q '^transcript (read-only): ' <<<"$o" && ! grep -q 'unbound variable' <<<"$o"; } \
    && ok transcript "wrapper of ${wr##*/} reaches its inner run under set -u and keeps a transcript" || ko transcript "wrapper of ${wr##*/}: rc=$rc $(tail -3 <<<"$o")"; done

# ---------------------------------------------------------------- partial runs
CF=$(ctr $'R1\tm\tcmd\tmandatory\trc=0\tc' $'R2\tm\tcmd\tmandatory\trc=0\tc' $'R3\tm\tcmd\tmandatory\trc=0\tc')
gate partial "2 of 3 rows verified: OPEN (ev_done evaluates every row)" OPEN "ev_verify R1 -- true; ev_verify R2 -- true"
gate partial "every row verified: DONE" DONE "ev_verify R1 -- true; ev_verify R2 -- true; ev_verify R3 -- true"
o=$( (export EV_HOME="$T/hv" EV_ROOT="$SRC" EV_SCRIPT=t; . "$LIB"; ev_contract "$CF" m; ev_bind "$A"; ev_verify R1 -- false; exit 1; ev_done X) 2>&1)
grep -qE '^X_' <<<"$o" && ko partial "a stop before ev_done printed a token" || ok partial "a stop before ev_done prints no token"
CF=$(ctr $'R1\tm\tcmd\tmandatory\trc=0;has=PASS  a\tc')
gate partial "a row that fails is reported FAILED, never DONE" FAILED "ev_verify R1 -- echo nothing"
gate partial "a command that exits 2 (could not decide) is OPEN, not FAILED" OPEN "ev_verify R1 -- bash -c 'echo PASS  a; exit 2'"

# ---------------------------------------------------------------- revalidate
CF=$(ctr $'R1\tpr,revalidate\tcmd\tmandatory\trc=0\tc' $'V1\tpr,revalidate\tvalidator\tmandatory\t-\tc')
o=$( (export EV_HOME="$T/hr" EV_ROOT="$SRC" EV_SCRIPT=t; . "$LIB"; ev_contract "$CF" pr > /dev/null; ev_bind "$A"; ev_verify R1 -- true > /dev/null
  ev_verify V1 -- bash -c 'echo RESULT: OPEN; exit 2' > /dev/null; ev_done X | tail -1) 2>&1)
[ "$o" = X_OPEN ] && ok revalidate "run 1: validator OPEN (throttled): X_OPEN" || ko revalidate "run 1: $o"
o=$( (export EV_HOME="$T/hr" EV_ROOT="$SRC" EV_SCRIPT=t; . "$LIB"; ev_contract "$CF" revalidate > /dev/null; ev_bind "$A"; ev_revalidate pr > /dev/null 2>&1
  ev_verify V1 -- bash -c 'echo RESULT: PASS' > /dev/null; ev_done X | tail -1) 2>&1)
[ "$o" = X_DONE ] && ok revalidate "run 2 (revalidate, same head): validator again PASS, R1 carried: X_DONE" || ko revalidate "run 2: $o"
grep -cP '\tV1\tOPEN\t' "$T/hr/lz-evidence/t/ledger.tsv" | grep -qx 1 && grep -cP '\tV1\tPASS\t' "$T/hr/lz-evidence/t/ledger.tsv" | grep -qx 1 \
  && ok revalidate "the ledger keeps both the OPEN and the later PASS" || ko revalidate "ledger: $(cut -f5,6 "$T/hr/lz-evidence/t/ledger.tsv" | paste -sd' ')"
o=$( (export EV_HOME="$T/hr" EV_ROOT="$SRC" EV_SCRIPT=t; . "$LIB"; ev_contract "$CF" revalidate > /dev/null; ev_bind "$B"; ev_verify V1 -- bash -c 'echo RESULT: PASS' > /dev/null; ev_done X | tail -1) 2>&1)
[ "$o" = X_OPEN ] && ok revalidate "revalidate on another head carries nothing: X_OPEN" || ko revalidate "other head: $o"

# ---------------------------------------------------------------- tampering (the gate re-evaluates; it never trusts the ledger outcome)
CF=$(ctr $'R1\tm\tevidence\tmandatory\tcontrol=exemption-diff;event=pull_request;base=@SB;head=@SH;result=PASS\tc')
f=$(w tp "$(rec pull_request "$C" "$A" 21 PASS)")
SB=$B SH=$A gate tamper "ledger outcome edited from FAIL to PASS: still FAILED" FAILED "ev_verify R1 $f > /dev/null; sed -i \$'s/\\tR1\\tFAIL\\t/\\tR1\\tPASS\\t/' \"\$EV_LEDGER\""
f=$(w tp2 "$(rec pull_request "$B" "$A" 21 PASS)")
SB=$B SH=$A gate tamper "artifact edited after it was recorded: FAILED" FAILED "ev_verify R1 $f > /dev/null; chmod u+w \"\$EV_RUNDIR\"/R1.1.out; echo x >> \"\$EV_RUNDIR\"/R1.1.out"
CF=$(ctr $'N1\tm\tnegative_control\tmandatory\texpect=FAILED;token=SA_NC1\tc')
gate tamper "negative control that printed the success token: FAILED" FAILED "ev_verify N1 -- echo SA_NC1_DONE"
gate tamper "negative control that failed as designed: DONE" DONE "ev_verify N1 -- bash -c 'echo SA_NC1_FAILED; exit 1'"
o=$( (. "$LIB"; ev_emit x-y a=1 b='two words') 2>&1); grep -q 'invalid-field=b result=FAIL' <<<"$o" && ok tamper "ev_emit refuses a value with spaces (records stay parseable)" || ko tamper "$o"
o=$( (. "$LIB"; ev_emit x-y a=) 2>&1); [ "$o" = "EVIDENCE x-y a=unset" ] && ok tamper "ev_emit writes an empty value as unset" || ko tamper "$o"

# ---------------------------------------------------------------- one-row judgment (ev_judge)
f=$(w jg "$(rec pull_request "$B" "$A" 21 PASS)")
o=$( (export EV_HOME="$T/hj1" EV_ROOT="$SRC"; . "$LIB"; ev_judge J1 evidence "control=exemption-diff;base=$C;head=$A;result=PASS" "$f" "$A") 2>&1); rc=$?
[ $rc = 1 ] && grep -qx 'J1_FAILED (one-row judgment, not a completion)' <<<"$o" && ! grep -qx 'J1_FAILED' <<<"$o" && ok tamper "ev_judge: wrong base gives J1_FAILED, suffixed (exit 1)" || ko tamper "judge failed: rc=$rc $o"
o=$( (export EV_HOME="$T/hj2" EV_ROOT="$SRC"; . "$LIB"; ev_judge J2 evidence "control=exemption-diff;base=$B;head=$A;result=PASS" "$f" "$A") 2>&1); rc=$?
[ $rc = 0 ] && grep -qx 'J2_DONE (one-row judgment, not a completion)' <<<"$o" && ! grep -qx 'J2_DONE' <<<"$o" && ok tamper "ev_judge: a passing row never prints a bare completion line (J2_DONE is suffixed)" || ko tamper "judge pass: rc=$rc $o"
o=$( (export EV_HOME="$T/hj3" EV_ROOT="$SRC"; . "$LIB"; ev_judge J3 evidence "control=exemption-diff;result=PASS" "$T/none" "$A") 2>&1); rc=$?
[ $rc = 3 ] && ! grep -q 'J3_' <<<"$o" && ok missing "ev_judge: missing input judges nothing (exit 3, no token)" || ko missing "judge missing: rc=$rc $o"
CF=$(ctr $'N1\tm\tnegative_control\tmandatory\texpect=FAILED;token=J4\tc')
gate tamper "a negative control whose judgment printed DONE (suffixed): FAILED" FAILED "ev_verify N1 -- bash -c 'echo \"J4_DONE (one-row judgment, not a completion)\"; exit 0'"
gate positive "a negative control that FAILED as designed (suffixed line): DONE" DONE "ev_verify N1 -- bash -c 'echo \"J4_FAILED (one-row judgment, not a completion)\"; exit 1'"

# ---------------------------------------------------------------- self-gate (Stage B, B-4a)
# a tree with the library under test, the real gate and lint; a step script there calls ev_contract (or ev_pre first)
sgt(){ rm -rf "$T/sg"; mkdir -p "$T/sg/scripts/lib" "$T/sg/scripts/steps" "$T/sg/docs/validation/contracts" "$T/sg/bin"
  cp "$LIB" "$T/sg/scripts/lib/evidence.sh"; cp "$SRC/scripts/ci-selftest.sh" "$SRC/scripts/lookup-lint.sh" "$T/sg/scripts/"
  cp "$SRC/docs/validation/assurance.conf" "$SRC/docs/validation/lint-exemptions.tsv" "$T/sg/docs/validation/"
  printf '%s\n' "$HDR" $'S1\tm\tcmd\tmandatory\trc=0\tc' > "$T/sg/docs/validation/contracts/sg.tsv"
  printf '%s\n' '#!/usr/bin/env bash' 'set -uo pipefail' '. scripts/lib/evidence.sh' "$1" > "$T/sg/scripts/steps/sg.sh"; }
sgrun(){ (cd "$T/sg" && unset _EV_GATE_RC && env EV_HOME="$T/sgh$n" PATH="${2:-$PATH}" bash scripts/steps/sg.sh 2>&1); }
printf '%s\n' '#!/usr/bin/env bash' 'echo "ShellCheck - shell script analysis tool"; echo "version: 0.10.0"' > "$T/sc010"; chmod +x "$T/sc010"
sgt 'ev_contract docs/validation/contracts/sg.tsv m && echo CONTRACT_LOADED'
o=$(sgrun); grep -qx CONTRACT_LOADED <<<"$o" && ok pre "self-gate PASS: a clean step script loads its contract" || ko pre "self-gate pass: $o"
sgt 'unused=1
ev_contract docs/validation/contracts/sg.tsv m && echo CONTRACT_LOADED'
o=$(sgrun); ! grep -q CONTRACT_LOADED <<<"$o" && grep -q 'self-gate FAILED' <<<"$o" && grep -q 'SC2034' <<<"$o" && ok pre "self-gate FAIL: a ShellCheck finding in the running script refuses the contract (FAILED, rule named)" || ko pre "self-gate fail: $o"
sgt 'ev_pre first -- true; ev_pre_end || exit 1; unused=1; echo AFTER_PRE'
o=$(sgrun); ! grep -q AFTER_PRE <<<"$o" && grep -q 'FAIL  pre self-gate' <<<"$o" && ok pre "self-gate runs before the first precondition: a finding stops at ev_pre_end" || ko pre "self-gate pre: $o"
mkdir -p "$T/sgbin"; cp "$T/sc010" "$T/sgbin/shellcheck"
sgt 'ev_contract docs/validation/contracts/sg.tsv m && echo CONTRACT_LOADED'
o=$(sgrun x "$T/sgbin:$PATH"); ! grep -q CONTRACT_LOADED <<<"$o" && grep -q 'self-gate OPEN' <<<"$o" && ok pre "self-gate OPEN: ShellCheck 0.10.0 (not the pin) refuses the contract" || ko pre "self-gate 0.10: $o"
sgt 'ev_pre a -- true; ev_pre b -- true; ev_pre_end && ev_contract docs/validation/contracts/sg.tsv m && echo TWICE'
o=$(sgrun); grep -qx TWICE <<<"$o" && [ "$(grep -c 'EVIDENCE ci-selftest' <<<"$o")" = 1 ] && ok pre "self-gate runs once per process (second contract call not re-gated)" || ko pre "self-gate once: $o"
# sa_merge_facts (Stage B, B-1) on a synthetic repository: the commit that added evidence.sh, its parent, the
# non-exempt step scripts in THAT commit's tree; the environment is never read; a missing input is OPEN (exit 2)
SF(){ (unset SA_MERGE SA_PARENT SA_N_EVID; export SA_MERGE="${3:-}"; cd "$SRC" && WP6_SV_INNER=1 WP6_SV_FUNCS_ONLY=1 . scripts/steps/wp6-assure-a-verify.sh > /dev/null 2>&1
  cd "$1" && sa_merge_facts > /dev/null 2>&1; echo "rc=$? $SA_MERGE ${SA_PARENT:-} ${SA_N_EVID:-}"); }
G=$T/sfr; mkdir -p "$G/scripts/lib" "$G/scripts/steps" "$G/docs/validation"; git -C "$G" init -q; gc(){ git -C "$G" add -A && git -C "$G" -c user.name=t -c user.email=test commit -qm "$1"; }
echo a > "$G/README"; gc c1; c1=$(git -C "$G" rev-parse HEAD)
printf 'lint\tpath\tfinding\nevidence-lint\tscripts/steps/x.sh\tF-052\n' > "$G/docs/validation/lint-exemptions.tsv"
: > "$G/scripts/lib/evidence.sh"; : > "$G/scripts/steps/a.sh"; : > "$G/scripts/steps/b.sh"; : > "$G/scripts/steps/x.sh"; : > "$G/scripts/steps/c.txt"; gc c2; c2=$(git -C "$G" rev-parse HEAD)
: > "$G/scripts/steps/later.sh"; gc c3
[ "$(SF "$G")" = "rc=0 $c2 $c1 2" ] && ok positive "sa_merge_facts: merge commit, parent, and 2 non-exempt step scripts counted in the merge commit's tree (a later script ignored)" || ko positive "sa_merge_facts: $(SF "$G")"
[ "$(SF "$G" x "$C")" = "rc=0 $c2 $c1 2" ] && ok tamper "sa_merge_facts: an SA_MERGE in the environment is ignored (derived from git)" || ko tamper "sa_merge_facts env: $(SF "$G" x "$C")"
H=$T/sfn; mkdir -p "$H"; git -C "$H" init -q; echo a > "$H/f"; git -C "$H" add -A; git -C "$H" -c user.name=t -c user.email=test commit -qm c
[[ "$(SF "$H")" == "rc=2 "* ]] && ok missing "sa_merge_facts: no commit added evidence.sh: exit 2 (OPEN), nothing set" || ko missing "sa_merge_facts none: $(SF "$H")"
I=$T/sfi; mkdir -p "$I/scripts/lib"; git -C "$I" init -q; : > "$I/scripts/lib/evidence.sh"; git -C "$I" add -A; git -C "$I" -c user.name=t -c user.email=test commit -qm c
[[ "$(SF "$I")" == "rc=2 "* ]] && ok missing "sa_merge_facts: a root commit (no parent) and no exemption file: exit 2 (OPEN)" || ko missing "sa_merge_facts root: $(SF "$I")"

# ---------------------------------------------------------------- mutants
if [ -z "${EV_LIB_UNDER_TEST:-}" ]; then
  M=('M1 drop the comparison of expected values|/# @M1$/s/elif \[ "\$got" != "\$v" \]/elif false/'
     'M2 OPEN counted as PASS|/# @M2$/s/\*\) \[ "\$worst" = FAIL \] \|\| worst=OPEN;;/*) ;;/'
     'M3 recorded outcome trusted, no re-evaluation|/# @M3$/s/else o=\$\(ev_eval "\$kind" "\$spec" "\$art"\); fi; fi/else o=$(cut -f6 <<<"$e"); fi; fi/'
     'M4 more than one record accepted|/# @M4$/s/elif \[ "\$n" -gt 1 \]/elif false/'
     'M5 run head not compared (run_bind ignored)|/# @M5$/s/\[ "\$n" = "\$\(_ev_get head "\$s"\)" \] \|\|/true ||/'
     'M6 NOT_APPLICABLE accepted on any row|/# @M6$/s/if \[ "\$\{o%% \*\}" = NOT_APPLICABLE \] &&/if false \&\&/'
     'M7 freshness not checked|/# @M7$/s/if \[ \$\(\(now - ts\)\) -gt "\$maxage" \]/if false/'
     'M8 token printed before the checks|/# @M8$/s/^/  echo "${name}_DONE"; /'
     'M9 absent list read as empty|/# @M9$/s/echo ABSENT; return 0;/echo EMPTY; return 0;/'
     'M10 transcript written to one fixed file per mode|/# @M10$/s/.*/  f=$d\/$m.txt; : > "$f" # @M10/'
     'M11 preconditions merged into one message|/# @M11$/s/.*/  _EV_PRE_FAILS=1; echo "  FAIL  a precondition failed" # @M11/'
     'M12 self-gate result ignored by ev_contract (Stage B)|/# @M12$/s/_ev_self_gate >\&2 \|\|/_ev_self_gate >\&2; true ||/')
  # mut_apply EXPR SRC OUT: a mutant counts only if sed succeeded and exactly one line changed.
  # (A failed sed leaves an empty file that every suite "kills": that is a vacuous kill, found in B-0 of this build.)
  mut_apply() { sed -E "$1" "$2" > "$3" 2> "$3.err" || { echo "sed failed: $(head -1 "$3.err")"; return 1; }
    local d; d=$(diff "$2" "$3" | grep -c '^[<>]'); [ "$d" = 2 ] || { echo "$d lines differ (want 1 changed line)"; return 1; }; }
  why=$(mut_apply 's/(/x/' "$SRC/scripts/lib/evidence.sh" "$T/h.sh") && ko mutant "harness: an invalid sed expression was accepted as a mutant" \
    || ok mutant "harness: an invalid sed expression is refused, not counted as killed ($why)"
  why=$(mut_apply '/# @M/s/^/#/' "$SRC/scripts/lib/evidence.sh" "$T/h.sh") && ko mutant "harness: a mutant changing many lines was accepted" \
    || ok mutant "harness: a mutant that changes more than one line is refused ($why)"
  for m in "${M[@]}"; do nm=${m%%|*}; ex=${m#*|}
    why=$(mut_apply "$ex" "$SRC/scripts/lib/evidence.sh" "$T/mut.sh") || { ko mutant "${nm%% *}: not applied ($why; update the mutant)"; continue; }
    bash -n "$T/mut.sh" 2> /dev/null || { ko mutant "${nm%% *}: mutant is not valid bash (it would be killed for the wrong reason)"; continue; }
    if EV_LIB_UNDER_TEST="$T/mut.sh" bash "$0" > "$T/mut.out" 2>&1; then ko mutant "${nm%% *} SURVIVED: $nm"
    else ok mutant "${nm%% *} killed ($nm; $(grep -c '^FAIL  \[' "$T/mut.out") cases fail)"; fi
  done
fi
summary=$(for k in positive missing incorrect ambiguous ci rendered pre transcript partial revalidate tamper mutant; do [ -n "${cls[$k]:-}" ] && printf '%s %s, ' "$k" "${cls[$k]}"; done)
[ "$bad" = 0 ] && echo "PASS  evidence self-test: $n cases (${summary%, })${EV_LIB_UNDER_TEST:+ [mutant run]}" || { echo "FAIL  evidence self-test: $bad of $n cases failed"; exit 1; }
