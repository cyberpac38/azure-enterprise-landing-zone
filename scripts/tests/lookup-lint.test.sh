#!/usr/bin/env bash
# Positive controls for scripts/lookup-lint.sh (F-047; F-045 L2): the lint counts only if it is shown to refuse a copy of
# EVERY rule it lists (the rules are read from the lint itself, so a new rule is planted automatically), to honour its
# exemptions and comment lines, and to find the real Step 5 copies when the exemptions are lifted.
set -uo pipefail
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0; nf=0
chk(){ # $1 label, $2 want pass|fail, $3 root, [$4 env assignment]
  local out rc; out=$(env ${4:-X_=1} bash scripts/lookup-lint.sh "$3" 2>&1); rc=$?
  if [ "$2" = pass ]; then [ $rc = 0 ] && echo "ok    $1" || { echo "FAIL  $1: $out"; bad=1; }
  else [ $rc = 1 ] && echo "ok    $1 (refused)" || { echo "FAIL  $1: rc=$rc out=$out"; bad=1; }; fi; }
tree(){ rm -rf "$T/r"; mkdir -p "$T/r/scripts/lib" "$T/r/scripts/steps" "$T/r/docs/validation"; cp scripts/lib/az-lookups.sh "$T/r/scripts/lib/"; cp docs/validation/lint-exemptions.tsv "$T/r/docs/validation/"
  printf '#!/usr/bin/env bash\n. scripts/lib/az-lookups.sh\nx=$(lz_sub_parent "$S" "$T" mg-online)\n' > "$T/r/scripts/steps/wp6-new.sh"; }
chk "real repository passes" pass .
# the exempt list lives in docs/validation/lint-exemptions.tsv; its size is governed by F-050 through register-check
ne=$(awk -F'\t' 'NR > 1 && $1 == "lookup-lint"' docs/validation/lint-exemptions.tsv | grep -c .)
[ "$ne" -ge 1 ] && echo "ok    exempt list read from lint-exemptions.tsv: $ne names (count governed by F-050, register-check)" || { echo "FAIL  no lookup-lint exemptions read"; bad=1; }
tree; chk "a new step script that calls the helpers passes" pass "$T/r"
mapfile -t RULES < <(sed -n "/^RULES=(/,/^)/p" scripts/lookup-lint.sh | grep -oE "^  '[^']+'" | tr -d "' " )
[ "${#RULES[@]}" -ge 8 ] || { echo "FAIL  could read only ${#RULES[@]} rules from the lint"; exit 1; }
for r in $(sed -n "/^RULES=(/,/^)/p" scripts/lookup-lint.sh | grep -oE "^  '[^|]+" | sed "s/^  '//" | tr ' ' '\001'); do
  t=$(tr '\001' ' ' <<<"$r"); nf=$((nf+1))
  tree; printf 'y=$(echo "%s")\n' "$t" >> "$T/r/scripts/steps/wp6-new.sh"; chk "copy of [$t] in a new step script" fail "$T/r"
  tree; printf 'y=$(echo "%s")\n' "$t" >> "$T/r/scripts/lib/az-lookups.sh"; chk "the same text inside the helper file" pass "$T/r"
done
tree; printf '# a comment may name getEntities\n' >> "$T/r/scripts/steps/wp6-new.sh"; chk "comment line ignored" pass "$T/r"
tree; cp "$T/r/scripts/steps/wp6-new.sh" "$T/r/scripts/steps/wp6-step5.sh"; echo 'getEntities' >> "$T/r/scripts/steps/wp6-step5.sh"
chk "exempt record (wp6-step5.sh) skipped" pass "$T/r"
chk "exempt record scanned when exemptions are lifted" fail "$T/r" LOOKUP_LINT_NO_EXEMPT=1
mkdir -p "$T/empty"; chk "nothing to scan refused" fail "$T/empty"
# Stage A (F-051): the lint states what it scanned; an empty scan records scanned=0 result=FAIL
out=$(bash scripts/lookup-lint.sh 2>&1); grep -qE "^EVIDENCE lookup-lint scanned=[1-9][0-9]* rules=${#RULES[@]} exempt=[0-9]+ result=PASS$" <<<"$out" && echo "ok    record: scanned > 0, rules, exempt, PASS" || { echo "FAIL  record missing: $out"; bad=1; }
out=$(bash scripts/lookup-lint.sh "$T/empty" 2>&1); grep -qE "^EVIDENCE lookup-lint scanned=0 .*result=FAIL$" <<<"$out" && echo "ok    record: empty scan gives scanned=0 result=FAIL" || { echo "FAIL  empty-scan record: $out"; bad=1; }
# real copies: with exemptions lifted, the lint must name the Step 5 scripts that copied the parent lookup
out=$(LOOKUP_LINT_NO_EXEMPT=1 bash scripts/lookup-lint.sh 2>&1)
for f in wp6-step5.sh wp6-step5a.sh wp6-step5d.sh wp6-step5f1.sh; do
  grep -qF "scripts/steps/$f:[management-group subscription show" <<<"$out" && echo "ok    real copy found: $f" || { echo "FAIL  real copy not found: $f"; bad=1; }; done
# L-ATT (Stage B, B-3): attempt-less gh_jobs / gh_job_id calls refused, the compliant calls pass, comments ignored
att(){ # LABEL WANT-RC FILE-CONTENT [MUTANT-LINT]
  local o rc; printf '%s\n' "$3" > "$T/att.sh"; o=$(bash "${4:-scripts/lookup-lint.sh}" --att "$T/att.sh" 2>&1); rc=$?
  [ "$rc" = "$2" ] && echo "ok    L-ATT $1" || { echo "FAIL  L-ATT $1: rc=$rc $o"; bad=1; }; }
att "gh_job_id without an attempt refused" 1 'j=$(gh_job_id "$run" selftest)'
att "gh_jobs without an attempt refused" 1 'gh_jobs "$run" > "$(W jobs.json)"'
att "a quoted job name with spaces is one argument; still refused without an attempt" 1 'j=$(gh_job_id "$run" "plan ($s)")'
att "an unreadable argument (command substitution) refused, fail closed" 1 'j=$(gh_job_id $(cat r) a b)'
att "a redirection is not an attempt (gh_jobs \"\$run\" 2> f) refused" 1 'js=$(gh_jobs "$run" 2> /dev/null)'
att "an empty literal attempt (\"\") is no attempt: refused" 1 'j=$(gh_job_id "$run" selftest "")'
att "gh_job_id with an attempt passes" 0 'j=$(gh_job_id "$run" "plan ($s)" "$att")'
att "gh_jobs with an attempt passes" 0 'gh_jobs "$run" "$att" > "$(W jobs.json)"'
att "gh_job_bound (attempt in its signature) passes" 0 'l=$(gh_job_bound "$run" "$j" "$att" "$sha")'
att "a comment line is ignored" 0 '  # gh_job_id "$run" selftest'
o=$(bash scripts/lookup-lint.sh --att "$T/missing.sh" 2>&1); [ $? = 2 ] && echo "ok    L-ATT an unreadable file gives exit 2 (OPEN)" || { echo "FAIL  L-ATT unreadable: $o"; bad=1; }
o=$(bash scripts/lookup-lint.sh --att scripts/steps/wp6-assure-a.sh 2>&1)
[ $? = 1 ] && [ "$(grep -o 'L-ATT gh_job' <<<"$o" | grep -c .)" = 5 ] && echo "ok    L-ATT finds the 5 real attempt-less calls in the Stage A record (which it does not scan by default)" || { echo "FAIL  L-ATT real calls: $o"; bad=1; }
sed 's/\[ "\$fn" = gh_job_id \] && want=3/true/' scripts/lookup-lint.sh > "$T/latt-m1.sh"
if [ "$(diff scripts/lookup-lint.sh "$T/latt-m1.sh" | grep -c '^>')" = 1 ]; then mkdir -p "$T/lib"; cp scripts/lib/evidence.sh "$T/lib/"
  printf '%s\n' 'j=$(gh_job_id "$run" selftest)' > "$T/att.sh"; bash "$T/latt-m1.sh" --att "$T/att.sh" > /dev/null 2>&1; mrc=$?
  [ "$mrc" != 1 ] && echo "ok    mutant LATT1 (gh_job_id needs only 2 arguments) killed" || { echo "FAIL  mutant LATT1 SURVIVED"; bad=1; }
else echo "FAIL  mutant LATT1 not applied (update the mutant)"; bad=1; fi
[ $bad = 0 ] && echo "PASS  lookup-lint self-test: $nf rules each refused in a new script and allowed in the helper; exemptions, comments and 4 real Step 5 copies checked; exempt list from lint-exemptions.tsv; L-ATT refuses attempt-less calls" \
  || { echo "FAIL  lookup-lint self-test"; exit 1; }
