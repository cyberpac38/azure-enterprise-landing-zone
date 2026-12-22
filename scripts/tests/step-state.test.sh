#!/usr/bin/env bash
# Unit test for scripts/lib/step-state.sh (F-049, WP6-LL-001 L8): state_set persists the value AND makes it available in
# the current shell at once (exported, readable under set -u); a resumed run sees what an earlier run set; bad keys,
# newlines and a tampered file are refused; the two Step 6 defects (S6_RUN1, S6_MERGE) are replayed and no longer stop.
set -uo pipefail
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; n=0; bad=0
ok(){ n=$((n+1)); echo "ok    $1"; }
no(){ n=$((n+1)); echo "FAIL  $1"; bad=1; }
chk(){ if eval "$2"; then ok "$1"; else no "$1"; fi; }
L=scripts/lib/step-state.sh
F=$T/s.env
run(){ bash -c "set -uo pipefail; . $L; $1" 2>&1; }  # each case in a fresh shell, like a new script run

# persistence and immediate availability
out=$(run "state_init $F new && state_set S_PR 40 && echo \"mem=\$S_PR\" && bash -c 'echo child=\$S_PR'")
chk "state_set: value available in this shell at once" '[[ "$out" == *"mem=40"* ]]'
chk "state_set: value exported to child processes" '[[ "$out" == *"child=40"* ]]'
chk "state_set: value persisted in the file" '[ "$(cat "$F")" = "S_PR=40" ]'
chk "state file mode 600" '[ "$(stat -c %a "$F")" = 600 ]'
out=$(run "state_init $F resume && echo \"resumed=\$S_PR\"")
chk "state_init resume: a new run sees the persisted value" '[ "$out" = "resumed=40" ]'
out=$(run "state_init $F resume && state_set S_PR 41 && state_set S_HEAD abc1234 && echo \"\$S_PR \$S_HEAD\"")
chk "state_set: overwrite updates the shell" '[ "$out" = "41 abc1234" ]'
chk "state_set: overwrite keeps one line per key" '[ "$(grep -c "^S_PR=" "$F")" = 1 ] && [ "$(grep -c . "$F")" = 2 ]'
# values are data, never code
out=$(run "state_init $F resume && state_set S_T 'a b \"q\" \$(touch $T/pwned) \`x\`;y' && echo \"[\$S_T]\"")
chk "state_set: spaces, quotes, \$( ) kept as text" '[ "$out" = "[a b \"q\" \$(touch $T/pwned) \`x\`;y]" ] && [ ! -e "$T/pwned" ]'
out=$(run "state_init $F resume && echo \"[\$S_T]\"")
chk "state_load: same value after a resume, nothing executed" '[ "$out" = "[a b \"q\" \$(touch $T/pwned) \`x\`;y]" ] && [ ! -e "$T/pwned" ]'
out=$(run "state_init $F resume && state_set S_E '' && state_has S_E && echo has || echo empty")
chk "state_has: empty value is not set" '[ "$out" = empty ]'
# refusals
chk "state_init absent: passes for a missing file and creates nothing" 'run "state_init $T/a.env absent" > /dev/null && [ ! -e "$T/a.env" ]'
chk "state_init absent refuses an existing file" '! run "state_init $F absent" > /dev/null'
chk "state_set refuses after state_init absent (no state file yet)" '! run "state_init $T/a.env absent && state_set S_X 1" > /dev/null'
chk "state_init new refuses an existing file (a mode cannot start twice)" '! run "state_init $F new" > /dev/null'
chk "state_init resume refuses a missing file" '! run "state_init $T/none.env resume" > /dev/null'
chk "state_set refuses before state_init" '! run "state_set S_X 1" > /dev/null'
chk "state_set refuses a bad key" '! run "state_init $F resume && state_set s-x 1" > /dev/null && ! run "state_init $F resume && state_set 1X 1" > /dev/null'
chk "state_set refuses a newline in the value" '! run "state_init $F resume && state_set S_X \$'"'"'a\nb'"'"'" > /dev/null'
chk "state_set refuses a missing value argument" '! run "state_init $F resume && state_set S_X" > /dev/null'
cp "$F" "$T/t.env"; echo 'rm -rf /tmp/x' >> "$T/t.env"
chk "state_load refuses a file with a line that is not KEY=value" '! run "state_init $T/t.env resume" > /dev/null'
# files written by the earlier printf form (duplicate keys, last wins) still resume (the Step 6 env file)
printf 'S6_PR=40\nS6_HEAD=fe4c927\nS6_PR_RUN=1\nS6_HEAD=9c5e05b\nS6_PR_RUN=2\n' > "$T/old.env"
out=$(run "state_init $T/old.env resume && echo \"\$S6_HEAD \$S6_PR_RUN\" && state_set S6_PR_RUN 3 && grep -c '^S6_PR_RUN=' $T/old.env")
chk "older env file: last value wins on resume; state_set leaves one line" '[ "$out" = "9c5e05b 2"$'"'"'\n'"'"'"1" ]'
# replay of the Step 6 defects: a value recorded inside a function and used later, under set -u
# shellcheck disable=SC2034  # out is read by the eval'd check on the next line
out=$(run "state_init $T/r.env new; f(){ state_set S6_RUN1 49643402510; }; f; echo \"runs \$S6_RUN1\"; g(){ state_set S6_MERGE f9dbdca; }; g; [ \"\$(git -C . rev-parse --short=7 HEAD 2>/dev/null || echo f9dbdca)\" ] && echo \"merge \$S6_MERGE\"")
chk "replay S6_RUN1/S6_MERGE: set in a function, read later under set -u" '[[ "$out" == *"runs 49643402510"* && "$out" == *"merge f9dbdca"* && "$out" != *unbound* ]]'
[ $bad = 0 ] && echo "PASS  step-state self-test: $n cases (persist, immediate, exported, resume, overwrite, data not code, refusals, older files, Step 6 replay)" \
  || { echo "FAIL  step-state self-test"; exit 1; }
