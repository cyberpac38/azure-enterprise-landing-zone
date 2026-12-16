#!/usr/bin/env bash
# Positive controls for scripts/exemption-diff.sh (F-050): in a throwaway git repository, every way of growing the
# lint exemptions without a new finding must fail, and the governed ways (a new finding, or shrinking) must pass.
set -uo pipefail
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0; n=0
SRC=$(pwd)
AT=@  # assembled at run time: tracked files hold no email address (P15c)
H=$'id\ttitle\tsource\ttype\tstatus\tcontrol_type\tcontrol_ref\tprevention_control\tdetection_method\towner\treview_date\texpiry_date\tclosure_criteria\taccepted\tnot_accepted\tboundary\texpansion_control'
fr(){ printf '%s\tt\ts\tx\taccepted\t9\t\tp\td\to\t2099-01-01\t\tc\ta\tn\tlint-exemptions: %s\te\n' "$1" "$2"; }  # finding row
setup(){ rm -rf "$T/r"; mkdir -p "$T/r/scripts/steps" "$T/r/evidence" "$T/r/docs/validation"; cd "$T/r" || exit 1
  git init -q . && git config user.email "t${AT}t.invalid" && git config user.name t
  cp "$SRC/scripts/exemption-diff.sh" scripts/; echo 'old' > scripts/steps/a.sh; echo 'old' > scripts/steps/b.sh; echo 'new' > scripts/steps/c.sh
  { echo "$H"; fr F-900 'state-lint=1'; } > evidence/findings-register.tsv
  printf 'lint\tpath\tfinding\nstate-lint\tscripts/steps/a.sh\tF-900\n' > docs/validation/lint-exemptions.tsv
  git add -A && git commit -qm base && BASE=$(git rev-parse HEAD); }
chk(){ # $1 label, $2 want pass|fail, $3 expected text (fail)
  local out rc; git add -A; git commit -qm change --allow-empty; out=$(bash scripts/exemption-diff.sh "$BASE" 2>&1); rc=$?; n=$((n+1))
  if [ "$2" = pass ]; then [ $rc = 0 ] && echo "ok    $1" || { echo "FAIL  $1: $out"; bad=1; }
  else [ $rc = 1 ] && grep -qF -- "$3" <<<"$out" && echo "ok    $1 (refused: $3)" || { echo "FAIL  $1: rc=$rc out=$out"; bad=1; }; fi
  cd "$SRC" || exit 1; }
addrow(){ printf 'state-lint\t%s\t%s\n' "$1" "$2" >> docs/validation/lint-exemptions.tsv; }
setup; chk "no change passes" pass
setup; addrow scripts/steps/b.sh F-900; sed -i 's/state-lint=1/state-lint=2/' evidence/findings-register.tsv
chk "exemption added under an existing finding, count raised with it" fail "added under F-900, which already existed"
setup; sed -i 's/state-lint=1/state-lint=2/' evidence/findings-register.tsv
chk "count raised on an existing finding" fail "F-900 raised state-lint from 1 to 2"
setup; sed -i 's/lint-exemptions: state-lint=1/lint-exemptions: state-lint=1 lookup-lint=1/' evidence/findings-register.tsv; printf 'lookup-lint\tscripts/steps/b.sh\tF-900\n' >> docs/validation/lint-exemptions.tsv
chk "existing finding newly declares another lint" fail "F-900 (existing finding) newly declares lookup-lint=1"
setup; addrow scripts/steps/b.sh F-901; fr F-901 'state-lint=1' >> evidence/findings-register.tsv
chk "exemption added under a new finding in the same change" pass
setup; printf 'lint\tpath\tfinding\n' > docs/validation/lint-exemptions.tsv; sed -i 's/ state-lint=1/ state-lint=0/' evidence/findings-register.tsv
chk "exemption removed (shrinking) passes" pass
setup; echo 'edited' >> scripts/steps/a.sh
chk "exempt file edited while exempt" fail "scripts/steps/a.sh changed while exempt from state-lint"
setup; echo 'edited' >> scripts/steps/c.sh
chk "a non-exempt file may change" pass
setup; git rm -q docs/validation/lint-exemptions.tsv; git commit -qm 'no file at base'; BASE=$(git rev-parse HEAD)
mkdir -p docs/validation; printf 'lint\tpath\tfinding\nstate-lint\tscripts/steps/a.sh\tF-901\n' > docs/validation/lint-exemptions.tsv; fr F-901 'state-lint=1' >> evidence/findings-register.tsv
chk "first exemption file, under a new finding (this PR's case)" pass
setup; BASE=0000000000000000000000000000000000000000; chk "missing base commit refused" fail "not available"
[ $bad = 0 ] && echo "PASS  exemption-diff self-test: $n cases (4 growth paths refused, edit of an exempt file refused, missing base refused; new finding, shrink, unrelated edit, first file pass)" \
  || { echo "FAIL  exemption-diff self-test"; exit 1; }
