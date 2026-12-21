#!/usr/bin/env bash
# Positive controls for scripts/exemption-diff.sh (F-050; record and self-comparison guard: Stage A, F-051): in a
# throwaway git repository, every way of growing the lint exemptions without a new finding must fail, the governed
# ways (a new finding, or shrinking) must pass, and the record must show what was compared. A comparison that compared
# nothing (base = head, no event, a manual dispatch) is never a PASS. Mutants ED1 and ED2 remove the two Stage A
# guards from a copy; each must make at least one case fail (the test is run again against the copy).
set -uo pipefail
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0; n=0
SRC=$(pwd); UNDER=${ED_UNDER_TEST:-$SRC/scripts/exemption-diff.sh}
AT=@  # assembled at run time: tracked files hold no email address (P15c)
H=$'id\ttitle\tsource\ttype\tstatus\tcontrol_type\tcontrol_ref\tprevention_control\tdetection_method\towner\treview_date\texpiry_date\tclosure_criteria\taccepted\tnot_accepted\tboundary\texpansion_control'
fr(){ printf '%s\tt\ts\tx\taccepted\t9\t\tp\td\to\t2099-01-01\t\tc\ta\tn\tlint-exemptions: %s\te\n' "$1" "$2"; }  # finding row
setup(){ rm -rf "$T/r"; mkdir -p "$T/r/scripts/steps" "$T/r/scripts/lib" "$T/r/evidence" "$T/r/docs/validation"; cd "$T/r" || exit 1
  git init -q . && git config user.email "t${AT}t.invalid" && git config user.name t
  cp "$UNDER" scripts/exemption-diff.sh; cp "$SRC/scripts/lib/evidence.sh" scripts/lib/
  echo 'old' > scripts/steps/a.sh; echo 'old' > scripts/steps/b.sh; echo 'new' > scripts/steps/c.sh
  { echo "$H"; fr F-900 'state-lint=1'; } > evidence/findings-register.tsv
  printf 'lint\tpath\tfinding\nstate-lint\tscripts/steps/a.sh\tF-900\n' > docs/validation/lint-exemptions.tsv
  git add -A && git commit -qm base && BASE=$(git rev-parse HEAD); }
OUT=""
chk(){ # $1 label, $2 want pass|fail|na, $3 expected text, [$4 event (default local)], [$5 HEAD_SHA]
  local rc; git add -A; [ -n "${NOCOMMIT:-}" ] || git commit -qm change --allow-empty; [ "$BASE" = HEAD ] && BASE=$(git rev-parse HEAD)
  OUT=$(EVENT=${4-local} HEAD_SHA=${5:-} bash scripts/exemption-diff.sh "$BASE" 2>&1); rc=$?; n=$((n+1))
  case "$2" in
    pass) [ $rc = 0 ] && grep -q 'result=PASS$' <<<"$OUT" && echo "ok    $1" || { echo "FAIL  $1: $OUT"; bad=1; };;
    na) [ $rc = 0 ] && grep -qF -- "$3" <<<"$OUT" && echo "ok    $1 ($3)" || { echo "FAIL  $1: rc=$rc out=$OUT"; bad=1; };;
    *) [ $rc = 1 ] && grep -qF -- "$3" <<<"$OUT" && grep -q 'result=FAIL$' <<<"$OUT" && echo "ok    $1 (refused: $3)" || { echo "FAIL  $1: rc=$rc out=$OUT"; bad=1; };;
  esac
  cd "$SRC" || exit 1; }
addrow(){ printf 'state-lint\t%s\t%s\n' "$1" "$2" >> docs/validation/lint-exemptions.tsv; }
setup; chk "no change passes" pass ""
setup; addrow scripts/steps/b.sh F-900; sed -i 's/state-lint=1/state-lint=2/' evidence/findings-register.tsv
chk "exemption added under an existing finding, count raised with it" fail "added under F-900, which already existed"
setup; sed -i 's/state-lint=1/state-lint=2/' evidence/findings-register.tsv
chk "count raised on an existing finding" fail "F-900 raised state-lint from 1 to 2"
setup; sed -i 's/lint-exemptions: state-lint=1/lint-exemptions: state-lint=1 lookup-lint=1/' evidence/findings-register.tsv; printf 'lookup-lint\tscripts/steps/b.sh\tF-900\n' >> docs/validation/lint-exemptions.tsv
chk "existing finding newly declares another lint" fail "F-900 (existing finding) newly declares lookup-lint=1"
setup; addrow scripts/steps/b.sh F-901; fr F-901 'state-lint=1' >> evidence/findings-register.tsv
chk "exemption added under a new finding in the same change" pass ""
# the record names both commits in full and counts what was compared (Stage A)
h=$(git -C "$T/r" rev-parse HEAD); b=$(git -C "$T/r" rev-parse HEAD~1); n=$((n+1))
grep -qx "EVIDENCE exemption-diff event=local base=$b head=$h checkout=$h base_rows=1 head_rows=2 added=1 result=PASS" <<<"$OUT" \
  && echo "ok    record: full base and head, base_rows=1 head_rows=2 added=1" || { echo "FAIL  record: $OUT"; bad=1; }
setup; printf 'lint\tpath\tfinding\n' > docs/validation/lint-exemptions.tsv; sed -i 's/ state-lint=1/ state-lint=0/' evidence/findings-register.tsv
chk "exemption removed (shrinking) passes" pass ""
setup; echo 'edited' >> scripts/steps/a.sh
chk "exempt file edited while exempt" fail "scripts/steps/a.sh changed while exempt from state-lint"
setup; echo 'edited' >> scripts/steps/c.sh
chk "a non-exempt file may change" pass ""
setup; git rm -q docs/validation/lint-exemptions.tsv; git commit -qm 'no file at base'; BASE=$(git rev-parse HEAD)
mkdir -p docs/validation; printf 'lint\tpath\tfinding\nstate-lint\tscripts/steps/a.sh\tF-901\n' > docs/validation/lint-exemptions.tsv; fr F-901 'state-lint=1' >> evidence/findings-register.tsv
chk "first exemption file, under a new finding" pass ""
setup; BASE=0000000000000000000000000000000000000000; chk "missing base commit refused" fail "not available"
# Stage B (D3, F-054): the lint name "shellcheck" is governed the same way (S7: an edit of a shellcheck-exempt file)
setup; printf 'shellcheck\tscripts/steps/b.sh\tF-902\n' >> docs/validation/lint-exemptions.tsv; fr F-902 'shellcheck=1' >> evidence/findings-register.tsv
chk "shellcheck: a new row under a new finding passes" pass ""
sc_setup(){ setup; printf 'shellcheck\tscripts/steps/b.sh\tF-902\n' >> docs/validation/lint-exemptions.tsv; fr F-902 'shellcheck=1' >> evidence/findings-register.tsv
  git add -A && git commit -qm 'shellcheck exemption' && BASE=$(git rev-parse HEAD); }
sc_setup; printf 'shellcheck\tscripts/steps/c.sh\tF-902\n' >> docs/validation/lint-exemptions.tsv; sed -i 's/shellcheck=1/shellcheck=2/' evidence/findings-register.tsv
chk "shellcheck: a row added and the count raised on the existing finding fails" fail "added under F-902, which already existed"
sc_setup; echo 'edited' >> scripts/steps/b.sh
chk "shellcheck: S7 an edit of a shellcheck-exempt file fails" fail "scripts/steps/b.sh changed while exempt from shellcheck"
# Stage A: vacuous comparisons
setup; BASE=HEAD; chk "base = head refused (self-comparison)" fail "self-comparison"
setup; chk "workflow_dispatch: NOT_APPLICABLE, exit 0, record says so" na "result=NOT_APPLICABLE" workflow_dispatch
setup; chk "EVENT missing refused" fail "EVENT not set" ""
setup; echo 'edited' >> scripts/steps/c.sh; chk "push with base = the previous commit passes" pass "" push
setup; chk "HEAD_SHA that is not the checked-out commit refused" fail "is not the checked-out commit" pull_request "$BASE"
setup; git switch -qc pr; echo pr >> scripts/steps/c.sh; git commit -qam pr; P=$(git rev-parse HEAD); git switch -q -; git merge -q --no-ff -m merge pr
NOCOMMIT=1 chk "pull_request: head = second parent of the merge commit GitHub checks out" pass "" pull_request "$P"
if [ -z "${ED_UNDER_TEST:-}" ]; then
  # mutants: each removes one Stage A guard from a copy; the cases above, run against the copy, must fail
  M=("ED1 self-comparison guard removed|/self-comparison proves nothing/s/^/true || /"
     "ED2 dispatch rule removed|/^if \[ \"\$EVENT\" = workflow_dispatch \]/,/exit 0; fi/d")
  for m in "${M[@]}"; do nm=${m%%|*}; ex=${m#*|}
    # a failed sed leaves an empty file that every case "kills": require sed success and a small, real change
    if ! sed "$ex" scripts/exemption-diff.sh > "$T/mut.sh" 2> /dev/null; then echo "FAIL  mutant $nm: sed expression invalid"; bad=1; continue; fi
    d=$(diff scripts/exemption-diff.sh "$T/mut.sh" | grep -c '^[<>]')
    if [ "$d" = 0 ] || [ "$d" -gt 6 ]; then echo "FAIL  mutant $nm: not applied or too large ($d lines differ)"; bad=1; continue; fi
    bash -n "$T/mut.sh" 2> /dev/null || { echo "FAIL  mutant $nm: not valid bash"; bad=1; continue; }
    if ED_UNDER_TEST="$T/mut.sh" bash "$0" > "$T/mut.out" 2>&1; then echo "FAIL  mutant $nm SURVIVED"; bad=1
    else echo "ok    mutant $nm killed ($(grep -c '^FAIL  [a-z]' "$T/mut.out") cases fail)"; fi; done
fi
[ $bad = 0 ] && echo "PASS  exemption-diff self-test: $n cases (4 growth paths, exempt edit, shellcheck lint name (new finding, raised count, S7 edit), missing base, self-comparison, missing event, foreign head refused; dispatch NOT_APPLICABLE; record checked)${ED_UNDER_TEST:+ [mutant run]}$([ -z "${ED_UNDER_TEST:-}" ] && echo "; mutants ED1 ED2 killed")" \
  || { echo "FAIL  exemption-diff self-test"; exit 1; }
