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
# real copies: with exemptions lifted, the lint must name the Step 5 scripts that copied the parent lookup
out=$(LOOKUP_LINT_NO_EXEMPT=1 bash scripts/lookup-lint.sh 2>&1)
for f in wp6-step5.sh wp6-step5a.sh wp6-step5d.sh wp6-step5f1.sh; do
  grep -qF "scripts/steps/$f:[management-group subscription show" <<<"$out" && echo "ok    real copy found: $f" || { echo "FAIL  real copy not found: $f"; bad=1; }; done
[ $bad = 0 ] && echo "PASS  lookup-lint self-test: $nf rules each refused in a new script and allowed in the helper; exemptions, comments and 4 real Step 5 copies checked; exempt list from lint-exemptions.tsv" \
  || { echo "FAIL  lookup-lint self-test"; exit 1; }
