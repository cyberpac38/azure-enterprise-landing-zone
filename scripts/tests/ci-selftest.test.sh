#!/usr/bin/env bash
# Self-test of scripts/ci-selftest.sh (engineering assurance Stage B, B-4; register F-054). Every case runs the real gate
# on a throwaway tree, never on this checkout, so it cannot pass by reading the files it judges.
#   seeded  each scripts/tests/fixtures/seeded/*.fixture copied in as a step script: C0 passes; S1 (SC2154, the real
#           B-0 defect), S2 (bash -n), S3 (SC2046), S4 (SC2088) and S6 (L-ATT) are refused with their rule; S5 (an
#           address assembled here at run time) is refused by the email scan. S7 (edit of an exempt file) is
#           exemption-diff's case (scripts/tests/exemption-diff.test.sh).
#   tool    ShellCheck missing from PATH: OPEN; a stub reporting 0.10.0: OPEN; an unreadable target: OPEN. Never PASS.
#   scan    in a small git repository: clean tree PASS; a stale exemption (exempt file with no finding) FAIL; an exempt
#           path that is not tracked FAIL; an unexempted finding FAIL; an exempt file with a finding PASS.
#   latt    L-ATT against the fixed baseline LZ_LATT_BASE (owner decision 1): a new attempt-less step script FAIL; an
#           accepted attempt-less script unchanged since the baseline PASS (kept, not rewritten); the same script edited
#           (committed or not) or renamed FAIL; file mode: unchanged PASS, edited FAIL, unverifiable baseline FAIL (checked,
#           never skipped); a baseline that is missing from the file, not a full id, absent or not an ancestor of HEAD
#           OPEN; the repository's own pin is the accepted Stage A merge commit; mutants LATT2 (edit not detected) and
#           LATT3 (ancestor check removed).
#   record  one EVIDENCE ci-selftest record per run with mode, version and result.
#   S-28    every case runs with a PATH holding directories with spaces (WSL style); a spaced PATH override reaches the
#           gate. Mutants (CS1 CS2 LATT2 LATT3) count as killed only on a gate verdict (exit 0-2 with its EVIDENCE record),
#           never on a helper failure such as exit 127.
# Needs ShellCheck exactly at the docs/validation/assurance.conf pin (CI installs it; locally see the D4 procedure).
set -uo pipefail
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0; n=0
# S-28: WSL appends Windows directories with spaces to PATH; every case below runs with such a PATH, here and in CI
mkdir -p "$T/Program Files/WindowsApps/MicrosoftCorporationII.WindowsSubsystemForLinux_x64"
PATH="$PATH:$T/Program Files/WindowsApps/MicrosoftCorporationII.WindowsSubsystemForLinux_x64:/mnt/c/Program Files/WindowsApps"
ok(){ n=$((n + 1)); echo "ok    $1"; }; ko(){ n=$((n + 1)); bad=1; echo "FAIL  $1"; }
WANT=$(sed -n 's/^LZ_SHELLCHECK_VERSION=//p' docs/validation/assurance.conf)
GOT=$(shellcheck --version 2> /dev/null | sed -n 's/^version: //p')
[ -n "$WANT" ] && [ "$GOT" = "$WANT" ] || { echo "OPEN  ci-selftest self-test: ShellCheck ${GOT:-missing}, the pin is ${WANT:-missing}"; exit 2; }
tree(){ # a throwaway copy of the files the gate needs
  rm -rf "$T/t"; mkdir -p "$T/t/scripts/lib" "$T/t/scripts/steps" "$T/t/docs/validation"
  cp scripts/ci-selftest.sh scripts/lookup-lint.sh "$T/t/scripts/"; cp scripts/lib/evidence.sh "$T/t/scripts/lib/"
  cp docs/validation/assurance.conf "$T/t/docs/validation/"; printf 'lint\tpath\tfinding\n' > "$T/t/docs/validation/lint-exemptions.tsv"; }
gate(){ (cd "$T/t" && env ${3:+"PATH=$3"} bash scripts/ci-selftest.sh "$1" ${2:+"$2"} 2>&1); }
mverdict(){ # NAME RC OUTPUT RC-OF-THE-REAL-GATE: killed only by a real gate verdict (exit 0-2 and its EVIDENCE record) that differs
  case $2 in 0|1|2) ;; *) ko "mutant $1 INCONCLUSIVE: exit $2 is not a gate verdict (a helper failure never kills a mutant)"; return;; esac
  grep -qE '^EVIDENCE ci-selftest mode=' <<<"$3" || { ko "mutant $1 INCONCLUSIVE: no EVIDENCE record"; return; }
  [ "$2" = "$4" ] && ko "mutant $1 SURVIVED (exit $2)" || ok "mutant $1 killed (exit $2, the real gate $4)"; }
seed(){ # LABEL FIXTURE WANT-RC WANT-TEXT
  local o rc; tree; cp "scripts/tests/fixtures/seeded/$2" "$T/t/scripts/steps/seed.sh"; o=$(gate file scripts/steps/seed.sh); rc=$?
  if [ "$rc" = "$3" ] && grep -qF -- "$4" <<<"$o"; then ok "seeded $1"; else ko "seeded $1: rc=$rc $(tail -2 <<<"$o")"; fi; }
seed "C0 compliant: PASS" c0-compliant.fixture 0 "PASS  ci-selftest file"
seed "S1 real B-0 defect (\$F039_PRl): FAIL SC2154" s1-f039-unbound.fixture 1 "SC2154"
seed "S2 syntax error: FAIL bash -n" s2-syntax.fixture 1 "[bash-n syntax]"
seed "S3 unquoted substitution: FAIL SC2046" s3-unquoted-subst.fixture 1 "SC2046"
seed "S4 quoted tilde: FAIL SC2088" s4-tilde-quoted.fixture 1 "SC2088"
seed "S6 attempt-less job read: FAIL L-ATT" s6-attempt-less.fixture 1 "L-ATT gh_job_id without an attempt"
[ "$(find scripts/tests/fixtures/seeded -name '*.fixture' | grep -c .)" = 6 ] && ok "seeded: 6 fixture files, none named .sh (the tracked-.sh scan never sees them)" || ko "seeded fixture count"
tree; at=@; printf '#!/usr/bin/env bash\necho "contact: %s%s%s"\n' first.last "$at" example.org > "$T/t/scripts/steps/s5.sh"
o=$(gate file scripts/steps/s5.sh); [ $? = 1 ] && grep -qF '[email address, lines 2]' <<<"$o" && ok "seeded S5 an address (assembled at run time): FAIL email scan, line named" || ko "S5: $o"
# tool negative controls: never PASS without the pinned tool
mkdir -p "$T/nosc"; for d in /usr/local/bin /usr/bin /bin; do for f in "$d"/*; do b=${f##*/}; [ "$b" = shellcheck ] || [ -e "$T/nosc/$b" ] || ln -s "$f" "$T/nosc/$b"; done; done
tree; cp scripts/tests/fixtures/seeded/c0-compliant.fixture "$T/t/scripts/steps/c0.sh"
o=$(gate file scripts/steps/c0.sh "$T/nosc"); [ $? = 2 ] && grep -q 'result=OPEN' <<<"$o" && grep -q 'shellcheck=missing' <<<"$o" && ok "tool: ShellCheck missing from PATH gives OPEN (exit 2)" || ko "tool missing: $o"
mkdir -p "$T/sc010"; printf '#!/usr/bin/env bash\necho "version: 0.10.0"\n' > "$T/sc010/shellcheck"; chmod +x "$T/sc010/shellcheck"
o=$(gate file scripts/steps/c0.sh "$T/sc010:$PATH"); [ $? = 2 ] && grep -q 'shellcheck=0.10.0' <<<"$o" && grep -q 'result=OPEN' <<<"$o" && ok "tool: a ShellCheck reporting 0.10.0 gives OPEN (exit 2)" || ko "tool 0.10: $o"
case $PATH in *' '*) ok "S-28: the test PATH carries a directory with a space (WSL style)";; *) ko "S-28: no space in the test PATH";; esac
mkdir -p "$T/with space"; o=$(gate file scripts/steps/c0.sh "$T/with space:$PATH"); [ $? = 0 ] && grep -qE '^EVIDENCE ci-selftest mode=file .* result=PASS$' <<<"$o" && ok "S-28: a PATH override with spaces reaches the gate (PASS, exit 0)" || ko "S-28 spaced PATH override: $o"
o=$(gate file scripts/steps/none.sh); [ $? = 2 ] && grep -q 'target=unreadable result=OPEN' <<<"$o" && ok "tool: an unreadable target gives OPEN (exit 2)" || ko "unreadable target: $o"
o=$(gate file scripts/steps/c0.sh); grep -qE '^EVIDENCE ci-selftest mode=file shellcheck=[0-9.]+ target=c0.sh sha=[0-9a-f]{12} findings=0 result=PASS$' <<<"$o" && ok "record: file mode names version, target, sha and PASS" || ko "file record: $o"
# scan mode in a small git repository
latt(){ # SHA|-: set (or with - remove) LZ_LATT_BASE in the throwaway tree's assurance.conf (working tree only)
  sed -i '/^LZ_LATT_BASE=/d' "$T/t/docs/validation/assurance.conf"; [ "$1" = - ] || printf 'LZ_LATT_BASE=%s\n' "$1" >> "$T/t/docs/validation/assurance.conf"; }
repo(){ tree; cp scripts/tests/fixtures/seeded/c0-compliant.fixture "$T/t/scripts/steps/c0.sh"
  (cd "$T/t" && git init -q . && git add -A && git -c user.name=t -c user.email=t commit -qm base); latt "$(base)"; }
commit(){ (cd "$T/t" && git add -A && git -c user.name=t -c user.email=t commit -qm "$1"); }
base(){ git -C "$T/t" rev-parse HEAD; }
scase(){ # LABEL WANT-RC WANT-TEXT [BASE]
  local o rc; o=$(gate scan "${4:-$(base)}"); rc=$?
  if [ "$rc" = "$2" ] && grep -qF -- "$3" <<<"$o"; then ok "scan $1"; else ko "scan $1: rc=$rc $(tail -3 <<<"$o")"; fi; }
repo; scase "clean tree: PASS" 0 "result=PASS"
repo; o=$(gate scan "$(base)"); grep -qE '^EVIDENCE ci-selftest mode=scan shellcheck=[0-9.]+ suites=0 failed=0 sh_scanned=4 sh_exempt=0 email_hits=0 att_checked=0 result=PASS$' <<<"$o" && ok "record: scan mode counts files, exemptions, addresses and L-ATT scope" || ko "scan record: $o"
repo; printf 'shellcheck\tscripts/steps/c0.sh\tF-900\n' >> "$T/t/docs/validation/lint-exemptions.tsv"; commit ex; scase "stale exemption (exempt file without a finding): FAIL" 1 "stale shellcheck exemption"
repo; printf 'shellcheck\tscripts/steps/gone.sh\tF-900\n' >> "$T/t/docs/validation/lint-exemptions.tsv"; commit ex; scase "exempt path not tracked: FAIL" 1 "exempt path not tracked"
repo; cp scripts/tests/fixtures/seeded/s4-tilde-quoted.fixture "$T/t/scripts/steps/old.sh"; commit old; scase "a finding in a tracked file that is not exempt: FAIL" 1 "scripts/steps/old.sh:[5:SC2088]"
printf 'shellcheck\tscripts/steps/old.sh\tF-900\n' >> "$T/t/docs/validation/lint-exemptions.tsv"; commit ex; scase "the same file exempt (and its finding still there): PASS" 0 "1 shellcheck-exempt (F-054)"
# L-ATT against the fixed baseline (the conf edit itself is never committed in these cases; ev_conf reads the work tree)
repo; cp scripts/tests/fixtures/seeded/s6-attempt-less.fixture "$T/t/scripts/steps/new.sh"; commit new
scase "L-ATT: a new attempt-less step script after the baseline: FAIL" 1 "L-ATT gh_job_id without an attempt"
latt "$(base)"; scase "L-ATT: an accepted attempt-less script unchanged since the baseline: PASS, not rewritten" 0 "att_checked=0"
o=$(gate file scripts/steps/new.sh); [ $? = 0 ] && grep -qF 'unchanged since the L-ATT baseline' <<<"$o" && ok "L-ATT file mode: the unchanged accepted script passes the self-gate" || ko "file unchanged: $o"
printf '# edited\n' >> "$T/t/scripts/steps/new.sh"
scase "L-ATT: the accepted script edited, not committed: FAIL" 1 "L-ATT gh_job_id without an attempt"
o=$(gate file scripts/steps/new.sh); [ $? = 1 ] && grep -qF 'L-ATT gh_job_id without an attempt' <<<"$o" && ok "L-ATT file mode: the edited accepted script: FAIL" || ko "file edited: $o"
commit edit; scase "L-ATT: the accepted script edited and committed: FAIL" 1 "L-ATT gh_job_id without an attempt"
repo; cp scripts/tests/fixtures/seeded/s6-attempt-less.fixture "$T/t/scripts/steps/old.sh"; commit old; latt "$(base)"
(cd "$T/t" && git mv scripts/steps/old.sh scripts/steps/renamed.sh); commit mv
scase "L-ATT: the accepted script renamed: FAIL" 1 "renamed.sh"
repo; cp scripts/tests/fixtures/seeded/s6-attempt-less.fixture "$T/t/scripts/steps/old.sh"; commit old; latt 0000000000000000000000000000000000000000
scase "L-ATT: baseline commit absent: OPEN" 2 "latt-base=0000000"
o=$(gate file scripts/steps/old.sh); [ $? = 1 ] && grep -qF 'L-ATT gh_job_id' <<<"$o" && ok "L-ATT file mode: unverifiable baseline: the script is checked (FAIL), never skipped" || ko "file unverifiable: $o"
latt "$(base | cut -c1-12)"; scase "L-ATT: baseline not a full commit id: OPEN" 2 "result=OPEN"
latt -; scase "L-ATT: no LZ_LATT_BASE in assurance.conf: OPEN" 2 "latt-base=missing"
b=$(base); (cd "$T/t" && git checkout -q -b side && printf 'x\n' > side.txt) && commit side; s=$(base); (cd "$T/t" && git checkout -q -); latt "$s"
scase "L-ATT: baseline not an ancestor of HEAD: OPEN" 2 "result=OPEN"
[ "$(sed -n 's/^LZ_LATT_BASE=//p' docs/validation/assurance.conf)" = 92497db34cb23dc0024fee0b363d022df0d5d0ac ] && ok "L-ATT pin: LZ_LATT_BASE is the accepted Stage A merge commit 92497db" || ko "L-ATT pin moved"
repo; b=$(base); printf 'x\n' >> "$T/t/README"; at=@; printf 'mail %s%s%s\n' a "$at" b.org >> "$T/t/README"; commit mail; scase "S5 an address in any tracked file: FAIL" 1 "address pattern in README" "$b"
repo; o=$(gate scan "$(base)" "$T/sc010:$PATH"); [ $? = 2 ] && grep -q 'result=OPEN' <<<"$o" && ok "scan: ShellCheck 0.10.0 gives OPEN, never PASS" || ko "scan 0.10: $o"
# mutant: the version check removed must be caught by the tool cases above (run them against the copy)
sed 's/^tool_ok(){ \[ -n "\$WANT" \] && \[ "\$GOT" = "\$WANT" \]; }$/tool_ok(){ true; }/' scripts/ci-selftest.sh > "$T/m1.sh"
if [ "$(diff scripts/ci-selftest.sh "$T/m1.sh" | grep -c '^>')" = 1 ]; then tree; cp "$T/m1.sh" "$T/t/scripts/ci-selftest.sh"; cp scripts/tests/fixtures/seeded/c0-compliant.fixture "$T/t/scripts/steps/c0.sh"
  o=$(gate file scripts/steps/c0.sh "$T/sc010:$PATH"); mverdict "CS1 version pin not checked" $? "$o" 2
else ko "mutant CS1 not applied (update the mutant)"; fi
sed 's/\[ "\$k" -gt 0 \] || shbad="\$shbad \$f:\[stale/true || shbad="$shbad $f:[stale/' scripts/ci-selftest.sh > "$T/m2.sh"
if [ "$(diff scripts/ci-selftest.sh "$T/m2.sh" | grep -c '^>')" = 1 ]; then repo; cp "$T/m2.sh" "$T/t/scripts/ci-selftest.sh"; printf 'shellcheck\tscripts/steps/c0.sh\tF-900\n' >> "$T/t/docs/validation/lint-exemptions.tsv"; commit m2
  o=$(gate scan "$(base)"); mverdict "CS2 stale-exemption check removed" $? "$o" 1
else ko "mutant CS2 not applied (update the mutant)"; fi
# mutants of the L-ATT baseline rule (owner decision 1): each must be caught by the cases above, run on the copy
lmut(){ # NAME SED-EXPR SETUP-FN RC-OF-THE-REAL-GATE: killed only per mverdict (a real gate verdict that differs)
  local rc; sed "$2" scripts/ci-selftest.sh > "$T/$1.sh"
  [ "$(diff scripts/ci-selftest.sh "$T/$1.sh" | grep -c '^>')" = 1 ] || { ko "mutant $1 not applied (update the mutant)"; return; }
  local o; "$3"; gate scan "$(base)" > /dev/null; rc=$?; [ "$rc" = "$4" ] || { ko "mutant $1: the real gate gave $rc, not $4"; return; }
  "$3"; cp "$T/$1.sh" "$T/t/scripts/ci-selftest.sh"; o=$(gate scan "$(base)"); mverdict "$1" $? "$o" "$4"; }
edited(){ repo; cp scripts/tests/fixtures/seeded/s6-attempt-less.fixture "$T/t/scripts/steps/old.sh"; commit old; latt "$(base)"; printf '# edited\n' >> "$T/t/scripts/steps/old.sh"; commit e; }
sideb(){ repo; (cd "$T/t" && git checkout -q -b side && printf 'x\n' > side.txt) && commit side; s=$(base); (cd "$T/t" && git checkout -q -); latt "$s"; }
lmut LATT2 's/^  \[ "\$(git hash-object -- "\$1" 2> \/dev\/null)" != "\$b" \]; }$/  [ -z "\$b" ]; }/' edited 1
lmut LATT3 's/ \&\& git merge-base --is-ancestor "\$LB" HEAD 2> \/dev\/null; }$/; }/' sideb 2
[ $bad = 0 ] && echo "PASS  ci-selftest self-test: $n cases (seeded C0 S1-S6, tool OPEN cases, scan sh-lint/stale/untracked/email, L-ATT baseline cases, records, S-28 spaced PATH, mutants CS1 CS2 LATT2 LATT3)" \
  || { echo "FAIL  ci-selftest self-test"; exit 1; }
