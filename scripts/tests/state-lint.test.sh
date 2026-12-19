#!/usr/bin/env bash
# Positive controls for scripts/state-lint.sh (F-049; F-045 L2): the lint counts only if it refuses every direct form of
# state-file access seen in the step scripts (writes, reads, a second variable), lets a script that uses the helper pass,
# honours comments and its closed exemptions, finds the real direct writes when exemptions are lifted, and keeps the
# exempt list closed.
set -uo pipefail
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0; nf=0
chk(){ # $1 label, $2 want pass|fail, $3 root, [$4 env assignment]
  local out rc; out=$(env ${4:-X_=1} bash scripts/state-lint.sh "$3" 2>&1); rc=$?
  if [ "$2" = pass ]; then [ $rc = 0 ] && echo "ok    $1" || { echo "FAIL  $1: $out"; bad=1; }
  else [ $rc = 1 ] && echo "ok    $1 (refused)" || { echo "FAIL  $1: rc=$rc out=$out"; bad=1; }; fi; }
tree(){ rm -rf "$T/r"; mkdir -p "$T/r/scripts/lib" "$T/r/scripts/steps" "$T/r/docs/validation"; cp scripts/lib/step-state.sh "$T/r/scripts/lib/"; cp docs/validation/lint-exemptions.tsv "$T/r/docs/validation/"
  cat > "$T/r/scripts/steps/wp6-new.sh" <<'SH'
#!/usr/bin/env bash
. scripts/lib/step-state.sh
state_init "$HOME/wp6-new.env" new || exit 1
state_set N_PR 41 || exit 1
echo "PR #$N_PR"
SH
}
chk "real repository passes" pass .
tree; chk "a new step script that uses the helper passes" pass "$T/r"
# every direct form found in the Step 1-6 scripts, plus the obvious variants
FORMS=(
  "printf 'N_PR=%s\\n' 41 >> \"\$ENVF\""
  "printf 'N_PR=%s\\n' 41 > \"\$HOME/wp6-s1.env\""
  "echo N_PR=41 >> ~/wp6-new.env"
  "echo N_PR=41 | tee -a \"\${HOME}/wp6-new.env\""
  "sed -i 's/^N_PR=.*/N_PR=42/' \"\$ENVF\""
  ". \"\$ENVF\""
  "source \$HOME/wp6-new.env"
  "[ -f \"\$ENVF\" ] || exit 1"
  "ENVF=\$HOME/wp6-new.env"
  "S=\$HOME/wp6-new.env; echo x >> \"\$S\""
  "cp /tmp/x \$HOME/wp6-new.env"
  "_LZ_SF=/tmp/x.env"
  "_lz_state_read \"\$F\" N_PR"
)
for x in "${FORMS[@]}"; do nf=$((nf+1)); tree; printf '%s\n' "$x" >> "$T/r/scripts/steps/wp6-new.sh"; chk "direct access refused: $x" fail "$T/r"; done
tree; printf '# a comment may name ENVF and ~/wp6-s6.env\n' >> "$T/r/scripts/steps/wp6-new.sh"; chk "comment line ignored" pass "$T/r"
tree; printf 'state_init ~/wp6-other.env resume\n' >> "$T/r/scripts/steps/wp6-new.sh"; chk "state_init with a ~ path allowed" pass "$T/r"
tree; printf 'echo x >> "$ENVF"\n' >> "$T/r/scripts/lib/step-state.sh"; chk "the helper file itself is not scanned" pass "$T/r"
tree; printf 'echo x >> "$ENVF"\n' > "$T/r/scripts/steps/wp6-step5d.sh"; chk "exempt record (wp6-step5d.sh) skipped" pass "$T/r"
chk "exempt record scanned when exemptions are lifted" fail "$T/r" STATE_LINT_NO_EXEMPT=1
mkdir -p "$T/empty"; chk "nothing to scan refused" fail "$T/empty"
# Stage A (F-051): the lint states what it scanned; an empty scan records scanned=0 result=FAIL
out=$(bash scripts/state-lint.sh 2>&1); grep -qE "^EVIDENCE state-lint scanned=[1-9][0-9]* rules=3 exempt=[0-9]+ result=PASS$" <<<"$out" && echo "ok    record: scanned > 0, rules, exempt, PASS" || { echo "FAIL  record missing: $out"; bad=1; }
out=$(bash scripts/state-lint.sh "$T/empty" 2>&1); grep -qE "^EVIDENCE state-lint scanned=0 .*result=FAIL$" <<<"$out" && echo "ok    record: empty scan gives scanned=0 result=FAIL" || { echo "FAIL  empty-scan record: $out"; bad=1; }
# the real direct writes: with exemptions lifted the lint must name every exempt record
out=$(STATE_LINT_NO_EXEMPT=1 bash scripts/state-lint.sh 2>&1)
ex=$(awk -F'\t' 'NR > 1 && $1 == "state-lint" {print $2}' docs/validation/lint-exemptions.tsv)
for f in $ex; do grep -qF "$f:[" <<<"$out" && echo "ok    real direct access found: $f" || { echo "FAIL  exempt but holds no direct access (drop it from EXEMPT): $f"; bad=1; }; done
ne=$(grep -c . <<<"$ex")
[ "$ne" -ge 1 ] && echo "ok    exempt list read from lint-exemptions.tsv: $ne names (count governed by F-050, register-check)" || { echo "FAIL  no state-lint exemptions read"; bad=1; }
[ $bad = 0 ] && echo "PASS  state-lint self-test: $nf direct-access forms refused; helper use, comments, state_init path, exemptions and $ne real records checked; exempt list from lint-exemptions.tsv" \
  || { echo "FAIL  state-lint self-test"; exit 1; }
