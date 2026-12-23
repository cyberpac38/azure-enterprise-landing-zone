#!/usr/bin/env bash
# The pre-execution gate and the one list of CI self-tests (WP6 engineering assurance Stage B, B-4; register F-051, F-054).
#   all [BASE]   everything the CI selftest job runs, in one place (the job calls only this): every lint, check and
#                self-test, then sh-lint over every tracked .sh file, the email scan over every tracked file, and L-ATT.
#                BASE (default $BASE_SHA; CI: the PR base or the previous push) is exemption-diff's comparison base only.
#   scan [BASE]  only the three tree checks of all (sh-lint, email scan, L-ATT); scripts/tests/ci-selftest.test.sh runs
#                it on small throwaway repositories (all would run the test itself again)
#   file PATH    the gate for one script: bash -n, ShellCheck, L-ATT (step scripts) and the email scan. scripts/lib/evidence.sh runs it on
#                the running step script before its first precondition (B-4a, the self-gate).
# L-ATT (owner decision 1, 2026-12-20): lookup-lint --att on every tracked step script (scripts/steps/*.sh) whose content
# differs from its blob at the fixed baseline commit LZ_LATT_BASE of docs/validation/assurance.conf, or that is absent
# there. The baseline must be a full 40-hex commit that exists and is an ancestor of HEAD, else OPEN (never PASS). So an
# accepted script kept byte-identical is not rewritten, and any edit or rename of it (committed or not) is checked. It
# does not depend on the CI event (a workflow_dispatch run gets no vacuous empty scope). In file mode the same rule
# applies to a step script of this tree; a baseline that cannot be verified means the script is checked (never skipped);
# a script outside the tree (a package copy) is always checked.
# ShellCheck: exactly LZ_SHELLCHECK_VERSION of docs/validation/assurance.conf, run "-S warning". Missing or another
# version is OPEN (exit 2): the gate cannot decide, it never passes without the tool.
# sh-lint: a finding in a tracked .sh file is FAIL unless the file has a "shellcheck" row in
# docs/validation/lint-exemptions.tsv (closed list, F-054, governed by register-check and exemption-diff). An exempt file
# with no finding is FAIL too (a stale exemption must be removed), and so is an exempt path that is not tracked.
# Email scan: EV_EMAIL_RE of scripts/lib/evidence.sh (the pattern ev_mask masks) in any tracked file is FAIL. The commit
# trailer and test fixtures assemble addresses at run time, so the tree holds none.
# Prints one "EVIDENCE ci-selftest" record (mode, version, counts, result). Exit 0 PASS, 1 FAIL, 2 OPEN.
# Limits: ShellCheck and these text rules do not prove a script correct; contracts, the completion gate and review stay.
# AC11 TEST STIMULUS (WP6 Stage B, owner-approved 2026-12-23, F-055/F-056): no function, not a control; it only makes this PR change a scripts/ci-* path so that all 5 stacks plan and the merge run raises the 4 compare-only production requests AC11 needs.
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=scripts/lib/evidence.sh
. "$ROOT/scripts/lib/evidence.sh" || { echo "OPEN  ci-selftest: scripts/lib/evidence.sh missing"; exit 2; }
# shellcheck disable=SC2034  # EV_ROOT is read by the sourced library (ev_conf)
EV_ROOT=$ROOT
MODE=${1:-}; WANT=$(ev_conf LZ_SHELLCHECK_VERSION) || WANT=""
EXEMPT=$(awk -F'\t' 'NR > 1 && $1 == "shellcheck" {print $2}' "$ROOT/docs/validation/lint-exemptions.tsv" 2> /dev/null)
sc_version(){ command -v shellcheck > /dev/null 2>&1 || return 1; shellcheck --version 2> /dev/null | sed -n 's/^version: //p' | head -1; }
GOT=$(sc_version) || GOT=""
tool_ok(){ [ -n "$WANT" ] && [ "$GOT" = "$WANT" ]; }
sc_findings(){ # FILE: one "line:SCnnnn" per finding at severity warning or above
  shellcheck -S warning -f gcc "$1" 2> /dev/null | sed -nE 's/^[^:]+:([0-9]+):[0-9]+: [a-z]+: .*\[(SC[0-9]+)\]$/\1:\2/p'; }
email_hits(){ grep -nIE -- "$EV_EMAIL_RE" "$1" 2> /dev/null | cut -d: -f1 | paste -sd, ; }
LB=$(ev_conf LZ_LATT_BASE) || LB=""
latt_base_ok(){ # the L-ATT baseline: a full commit id, present, an ancestor of HEAD (run inside the checkout)
  [[ "$LB" =~ ^[0-9a-f]{40}$ ]] && git cat-file -e "$LB^{commit}" 2> /dev/null && git merge-base --is-ancestor "$LB" HEAD 2> /dev/null; }
latt_changed(){ # PATH (relative to the checkout): 0 if its working-tree content differs from its blob at the baseline
  local b; b=$(git rev-parse -q --verify "$LB:$1" 2> /dev/null) || return 0
  [ "$(git hash-object -- "$1" 2> /dev/null)" != "$b" ]; }
latt_scope(){ local f; while IFS= read -r f; do latt_changed "$f" && printf '%s\n' "$f"; done < <(git ls-files 'scripts/steps/*.sh'); }
rel(){ case "$1" in "$ROOT"/*) printf '%s' "${1#"$ROOT"/}";; *) printf '%s' "$1";; esac; }

scan(){ # BASE: sh-lint, email scan and L-ATT over the checkout (sets nsh nex ne na shbad; adds to failed and open)
  local base=$1 f x k att
  echo "== sh-lint: bash -n and ShellCheck ${GOT:-missing} -S warning on every tracked .sh file"
  nsh=0; nex=0; shbad=""; ne="unset"; na="unset"
  git rev-parse --is-inside-work-tree > /dev/null 2>&1 || { open="$open not-a-git-checkout"; return; }
  while IFS= read -r f; do nsh=$((nsh + 1)); bash -n "$f" 2> /dev/null || shbad="$shbad $f:[bash-n]"
    tool_ok || continue; x=$(sc_findings "$f"); k=$(grep -c . <<<"$x")
    if grep -qxF "$f" <<<"$EXEMPT"; then nex=$((nex + 1)); [ "$k" -gt 0 ] || shbad="$shbad $f:[stale shellcheck exemption: no finding, remove the row]"
    elif [ "$k" -gt 0 ]; then shbad="$shbad $f:[$(paste -sd' ' <<<"$x")]"; fi
  done < <(git ls-files '*.sh')
  while IFS= read -r f; do [ -n "$f" ] || continue; git ls-files --error-unmatch -- "$f" > /dev/null 2>&1 || shbad="$shbad $f:[exempt path not tracked]"; done <<<"$EXEMPT"
  [ "$nsh" -gt 0 ] || shbad="$shbad [no tracked .sh file: nothing scanned]"
  if [ -n "$shbad" ]; then failed="$failed [sh-lint]"; echo "FAIL  sh-lint:$shbad"
  elif tool_ok; then echo "PASS  sh-lint: $nsh tracked .sh files, $nex shellcheck-exempt (F-054), none stale"; fi
  echo "== email scan: tracked files"
  x=$(git ls-files -z | xargs -0 grep -lIE -- "$EV_EMAIL_RE" 2> /dev/null | paste -sd' '); ne=$(wc -w <<<"$x")
  if [ "$ne" = 0 ]; then echo "PASS  email scan: no address pattern in any of $(git ls-files | grep -c .) tracked files"
  else failed="$failed [email]"; echo "FAIL  email scan: address pattern in $x"; fi
  echo "== L-ATT: step scripts added or modified since the baseline ${LB:-?} (LZ_LATT_BASE)"
  if latt_base_ok; then
    mapfile -t att < <(latt_scope)
    na=${#att[@]}; if [ "$na" -gt 0 ]; then bash "$ROOT/scripts/lookup-lint.sh" --att "${att[@]}" || failed="$failed [L-ATT]"; else echo "  none"; fi
  else open="$open latt-base=${LB:-missing}"; echo "OPEN  L-ATT: baseline ${LB:-missing} is not a full commit id that exists and is an ancestor of HEAD"; fi; }
finish(){ # MODE: one record, the result line, the exit code
  local r=PASS; [ -z "$open" ] || r=OPEN; [ -z "$failed" ] || r=FAIL
  ev_emit ci-selftest mode="$1" shellcheck="${GOT:-missing}" suites="$ns" failed="$(grep -o '\[' <<<"$failed" | grep -c .)" sh_scanned="$nsh" sh_exempt="$nex" email_hits="$ne" att_checked="$na" result="$r"
  case "$r" in PASS) echo "PASS  ci-selftest $1: $ns checks, sh-lint, email scan, L-ATT; ShellCheck $GOT"; exit 0;;
    FAIL) echo "FAIL  ci-selftest $1:$failed${open:+ (also OPEN:$open)}"; exit 1;;
    *) echo "OPEN  ci-selftest $1:$open"; exit 2;; esac; }

case "$MODE" in
file)
  t=${2:-}; [ -n "$t" ] && [ -r "$t" ] && [ -f "$t" ] || { ev_emit ci-selftest mode=file shellcheck="${GOT:-missing}" target=unreadable result=OPEN; echo "OPEN  ci-selftest file: ${t:-no path} unreadable"; exit 2; }
  a=$(cd "$(dirname "$t")" && pwd)/$(basename "$t"); r=$(rel "$a"); bad=""; nf=0
  bash -n "$a" 2> /dev/null || bad="$bad [bash-n syntax]"
  if tool_ok; then
    if grep -qxF "$r" <<<"$EXEMPT"; then echo "  $r: shellcheck-exempt (F-054); ShellCheck not judged here"
    else f=$(sc_findings "$a"); nf=$(grep -c . <<<"$f"); [ "$nf" = 0 ] || bad="$bad [ShellCheck $(paste -sd' ' <<<"$f")]"; fi; fi
  # L-ATT: step scripts (and a copy outside the tree, such as a package runner); the libraries, lints and tests define or
  # name the functions and are not step scripts
  case "$r" in scripts/steps/*) chk=1;; scripts/*) chk="";; *) chk=1;; esac
  if [ -n "$chk" ] && [ "$r" != "$a" ] && (cd "$ROOT" && latt_base_ok && ! latt_changed "$r"); then
    chk=""; echo "  $r: unchanged since the L-ATT baseline ${LB:0:7}; L-ATT not applied"; fi
  if [ -n "$chk" ]; then o=$(bash "$ROOT/scripts/lookup-lint.sh" --att "$a" 2>&1) || bad="$bad [${o#FAIL  lookup-lint }]"; fi
  e=$(email_hits "$a"); [ -z "$e" ] || bad="$bad [email address, lines $e]"
  sha=$(sha256sum < "$a" | cut -c1-12)
  if [ -n "$bad" ]; then ev_emit ci-selftest mode=file shellcheck="${GOT:-missing}" target="$(basename "$a")" sha="$sha" findings="$nf" result=FAIL; echo "FAIL  ci-selftest file $r:$bad"; exit 1; fi
  tool_ok || { ev_emit ci-selftest mode=file shellcheck="${GOT:-missing}" target="$(basename "$a")" sha="$sha" result=OPEN; echo "OPEN  ci-selftest file $r: ShellCheck ${GOT:-missing}, the gate needs ${WANT:-an assurance.conf pin} (bash -n, L-ATT and email passed)"; exit 2; }
  ev_emit ci-selftest mode=file shellcheck="$GOT" target="$(basename "$a")" sha="$sha" findings=0 result=PASS
  echo "PASS  ci-selftest file $r: bash -n, ShellCheck $GOT -S warning, L-ATT, email scan"; exit 0;;
scan|all)
  cd "$ROOT" || exit 2
  base=${2:-${BASE_SHA:-}}; failed=""; ns=0; open=""
  tool_ok || open="$open shellcheck=${GOT:-missing}(want ${WANT:-unpinned})"
  # the self-test list (all only): one entry per line, run in order; each must exit 0
  LIST='bash scripts/tests/plan-tools.test.sh
env REGISTER_RECORD=1 bash scripts/register-check.sh
bash scripts/tests/register-check.test.sh
bash scripts/step-lint.sh
bash scripts/tests/step-lint.test.sh
bash scripts/rehearsal-check.sh
bash scripts/tests/rehearsal-check.test.sh
bash scripts/tests/ci-names.test.sh
bash scripts/lookup-lint.sh
bash scripts/tests/lookup-lint.test.sh
bash scripts/tests/az-lookups.test.sh
bash scripts/state-lint.sh
bash scripts/tests/state-lint.test.sh
bash scripts/tests/step-state.test.sh
bash scripts/exemption-diff.sh @BASE
bash scripts/tests/exemption-diff.test.sh
bash scripts/evidence-lint.sh
bash scripts/tests/evidence.test.sh
bash scripts/tests/evidence-lint.test.sh
bash scripts/tests/gh-lookups.test.sh
bash scripts/tests/deploy-approval.test.sh
bash scripts/tests/ci-selftest.test.sh'
  if [ "$MODE" = all ]; then
    while IFS= read -r c; do [ -n "$c" ] || continue; ns=$((ns + 1)); c=${c//@BASE/${base:-missing-base}}
      echo "== $c"; read -ra w <<<"$c"; "${w[@]}" < /dev/null; rc=$?
      [ $rc = 0 ] || { failed="$failed [$c: exit $rc]"; echo "FAIL  ci-selftest: [$c] exit $rc"; }; done <<<"$LIST"; fi
  scan "$base"; finish "$MODE";;
*) echo "usage: bash scripts/ci-selftest.sh all [BASE] | scan [BASE] | file PATH"; exit 2;;
esac
