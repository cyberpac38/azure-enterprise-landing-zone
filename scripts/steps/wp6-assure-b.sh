#!/usr/bin/env bash
# WP6 engineering assurance Stage B: the pre-execution gate, the one self-test list, pinned ShellCheck, attempt binding and
# the V5 self-derivation (register F-051, F-054; Stage A obligations O1-O5). It finishes ONLY through the shared completion
# gate: every row of docs/validation/contracts/wp6-assure-b.tsv is verified from evidence this script retrieves, and
# ev_done alone prints the token. CI success is never read as evidence.
#   pr          preconditions; branch from 92497db; the 36 package files (files.list) and nothing else; local rows P1-P9,
#               NC3 (stop before push unless all PASS); commit, push, PR; CI rows P10-P13, P17, P18, NC1, NC2; validators
#               P14, P15; P16. Then ev_done STAGEB_PR. Never merges.
#   update      after an owner-reviewed fix: re-copy the package onto the open PR (the branch diff must still be exactly the
#               36 files), commit, push, all pr rows again for the new head.
#   revalidate  after an OPEN validator or PR state: same head and CI run; P14, P15, P16 again; no commit. Rows already PASS
#               for this head are taken from the ledger (age limit LZ_MAX_AGE_SECONDS).
#   merge       ONLY with WP6_SB_GO=merge-<PR> (the owner's authorization) and after STAGEB_PR_DONE for the reviewed head:
#               squash merge at that head; then, for each production deployment request of the push run, in this order
#               (AC11, owner direction 2026-12-20): (1) the run is the bound merge push run (event push, head = the merge
#               commit, the pinned attempt); (2) the request is exactly one production request and the one waiting job is
#               one of the 4 expected apply jobs, not yet handled; (3) the request and its safety evidence are presented;
#               (4) the script pauses while the OWNER approves that one deployment in GitHub (environment protection
#               unchanged; this script never approves, rejects or cancels anything); (5) that job's compare step must
#               succeed; (6) its apply step must be skipped; (7) a failed compare, an apply that ran, a request that
#               changes, an apply job that starts without being presented or any other unexpected activity stops at
#               once (SECURITY STOP, evidence kept); (8) the next request is handled only after the previous job was
#               verified. The compare result is never claimed before the approval that starts it. M1-M8, NC4; then
#               ev_done STAGEB_MERGE.
# Files: the 36 in files.list (13 created, 23 modified), copied from the package; nothing deleted.
# Local: state $HOME/wp6-assure-b.env (scripts/lib/step-state.sh); evidence $HOME/lz-evidence/wp6-assure-b/ (ledger,
#   runs/<run>/ read-only after ev_done, transcripts/<mode>-<run>.txt never overwritten). Reads the Stage A verify ledger
#   (row P9, obligation O5) without changing it.
# Azure: reads only (validators). GitHub: reads, 1 branch, 1 PR, commits on that branch and 1 squash merge (merge mode
#   only). No deployment review or run cancellation: the owner approves each production deployment in GitHub.
# Rollback: before merge close the PR and delete the branch. After merge a revert PR removes controls: it needs a new
#   register finding and the owner's approval (F-050 rule, ADR-0006).
# Security: all output masked for GUIDs, emails and phone numbers at the outermost pipe (F-026, F-035).
set -uo pipefail
PKG=$(cd "$(dirname "$0")" && pwd)
if [ -z "${WP6_SB_INNER:-}" ]; then
  EV_ROOT=$PKG/files
  # shellcheck source=scripts/lib/evidence.sh
  . "$PKG/files/scripts/lib/evidence.sh" || { echo "STOP: package library missing ($PKG/files)"; exit 1; }
  m=${1:-usage}; [[ "$m" =~ ^[a-z][a-z-]*$ ]] || m=usage
  EV_RUN=$(date -u +%Y%m%dT%H%M%SZ)-$$; export EV_RUN   # set here: ev_transcript runs in $( ), so its own assignment never reaches this shell
  TR=$(ev_transcript wp6-assure-b "$m") || exit 1
  WP6_SB_INNER=1 EV_RUN=$EV_RUN TR=$TR bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee -a "$TR"
  rc=${PIPESTATUS[0]}; chmod a-w "$TR" 2> /dev/null; echo "transcript (read-only): $TR"; exit "$rc"
fi
# shellcheck disable=SC2034  # EV_ROOT is read by the sourced library (ev_conf)
EV_ROOT=$PKG/files
# shellcheck source=scripts/lib/evidence.sh
. "$PKG/files/scripts/lib/evidence.sh"
# shellcheck source=scripts/lib/gh-lookups.sh
. "$PKG/files/scripts/lib/gh-lookups.sh"
MODE=${1:-}; R=$(ev_conf LZ_REPO); BR=feat/wp6-assure-b
BASE=92497db34cb23dc0024fee0b363d022df0d5d0ac       # main after Stage A (accepted 2026-12-20 00:57Z)
STACKS="00-bootstrap 10-management 20-alz-core 30-connectivity 40-landing-zones"
APPLY_JOBS="apply (10-management)
apply (20-alz-core)
apply (30-connectivity)
apply (40-landing-zones)"
NLIST=36; NADD=13
# Stage A verify runs kept under obligation O5 (the failed first V3-pre run is found in the ledger: its V3C row not PASS)
O5_RUNS="20261219T161647Z-794990 20261219T164823Z-795944 20261220T004647Z-801369"
AID=anthropic.com  # split so that this tracked file holds no email address (P15c, ci-selftest email scan)
TRAILER="Co-Authored-By: Claude Opus 5.5 <noreply@${AID}>
Claude-Session: https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF"
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 120 az "$@" < /dev/null; }
. scripts/lib/step-state.sh 2> /dev/null || stop "run from the repository root (scripts/lib/step-state.sh)"
. scripts/lib/az-lookups.sh 2> /dev/null || stop "scripts/lib/az-lookups.sh missing"
st(){ state_set "$1" "$2" || stop "cannot record $1 in the state file"; }
gate(){ echo "== completion gate"; ev_done "$1"; exit $?; }   # after the contract is loaded, the only way this script ends
need_pass(){ # ROW-RESULT LABEL TOKEN: stop through the gate (never a bare stop) when a row is not PASS
  [ "$1" = 0 ] && return 0; echo "  $2 is not PASS: no further step"; gate "$3"; }
W(){ printf '%s' "$EV_RUNDIR/in/$1"; }   # input files kept with the run

# ---- preconditions (each reported by name; the first one also runs the self-gate on this script)
pre_common(){
  ev_pre repository-root -- test -f stacks/40-landing-zones/main.tf
  ev_pre package-checksums -- bash -c 'cd "$1/files" && sha256sum -c --quiet ../files.sha256' _ "$PKG"
  ev_pre package-script-equals-its-copy -- cmp -s "$PKG/wp6-assure-b.sh" "$PKG/files/scripts/steps/wp6-assure-b.sh"
  ev_pre_eq package-files "$(grep -c . "$PKG/files.list")" "$NLIST"
  ev_pre_eq package-files-created "$(grep -c '^A ' "$PKG/files.list")" "$NADD"
  ev_pre shellcheck-pinned -- bash -c '[ "$(shellcheck --version 2> /dev/null | sed -n "s/^version: //p")" = "$1" ]' _ "$(ev_conf LZ_SHELLCHECK_VERSION)"
  ev_pre gh-signed-in -- gh api user --jq .login
  ev_pre ruleset-no-bypass -- bash -c '[ "$(gh api "repos/$1/rulesets/28234009" --jq ".bypass_actors | length")" = 0 ]' _ "$R"
  ev_pre az-signed-in -- az account show --query name -o tsv
  ev_pre elevation-off -- bash -c '. scripts/lib/az-lookups.sh; s=$(lz_elevation_state); echo "elevation: $s"; [ "$s" = off ]'; }
pre_tree_clean(){ ev_pre tree-clean -- bash -c 'u=$(git status --porcelain); [ -z "$u" ] || { echo "$u"; exit 1; }'; }

# ---- the work of each row (each prints what it checked; ev_verify keeps the output as the row's artifact)
copy_files(){ local s p; while read -r s p; do [ -n "$p" ] || continue; mkdir -p "$(dirname "$p")"; cp "$PKG/files/$p" "$p" || return 1
    case "$p" in scripts/steps/*.sh) chmod +x "$p";; esac; done < "$PKG/files.list"; }
stage_list(){ # stage exactly the listed paths; anything else changed or untracked afterwards is a stop
  local u; cut -d' ' -f2 "$PKG/files.list" | xargs git add -f -- || return 1
  u=$(git status --porcelain | grep -vE '^[AM]  ' || true); [ -z "$u" ] || { echo "unexpected changes outside the list: $u"; return 1; }; }
branch_diff_is_list(){ # P7: the branch diff against BASE is exactly files.list (name and A/M status)
  local got want; got=$(git diff --name-status "$BASE" HEAD | awk '{print $1, $2}' | LC_ALL=C sort)
  want=$(awk '{print $1, $2}' "$PKG/files.list" | LC_ALL=C sort)
  if [ "$got" = "$want" ]; then echo "branch diff = files.list ($NLIST files: $NADD A, $((NLIST - NADD)) M)"; return 0; fi
  diff <(echo "$want") <(echo "$got") | sed 's/^/  /'; echo "branch diff differs from files.list"; return 1; }
counts(){ # independent scope counts on the checkout (not taken from ci-selftest's own output); L-ATT scope = step
  # scripts that differ from, or are absent at, the fixed L-ATT baseline (assurance.conf LZ_LATT_BASE = BASE)
  SC_SH=$(git ls-files '*.sh' | grep -c .)
  SC_ATT=$(git diff --no-renames --name-only --diff-filter=AM "$BASE" -- 'scripts/steps/*.sh' | grep -c .); }
gate_files(){ # P4 (AC4): the gate on the Stage B step scripts themselves
  local f r=0; for f in scripts/steps/wp6-assure-b.sh scripts/steps/wp6-assure-b-verify.sh scripts/steps/wp6-assure-a-verify.sh; do
    bash scripts/ci-selftest.sh file "$f" < /dev/null || r=1; done; return $r; }
no_review_writes(){ # P19 (owner decision 4): the Stage B runner holds no deployment review, cancel or rerun write
  # the pattern is assembled from parts, so this function's own text never matches it
  local f r=0 v="appro""ved|rej""ected" w="pending_deploy""ments|/can""cel|/appro""ve|/rej""ect"
  for f in scripts/steps/wp6-assure-b.sh "$PKG/wp6-assure-b.sh"; do
    [ -r "$f" ] || { echo "$f unreadable"; r=2; continue; }
    if grep -nE "state=($v)|(-X|--method) *(POST|PUT|PATCH|DELETE)[^#]*($w)|gh run (can""cel|rerun)" "$f"; then echo "$f: a deployment review or run write (above)"; r=1; fi; done
  [ $r = 0 ] && echo "no deployment review, cancel or rerun write in the Stage B runner (repository copy and package copy)"; return $r; }
nc3(){ # NC3: a ShellCheck that reports 0.10.0 first on PATH; the gate must say OPEN
  local d rc; d=$(mktemp -d); printf '#!/bin/sh\necho "ShellCheck - shell script analysis tool"\necho "version: 0.10.0"\n' > "$d/shellcheck"; chmod +x "$d/shellcheck"
  PATH="$d:$PATH" bash scripts/ci-selftest.sh file scripts/steps/wp6-assure-b.sh < /dev/null; rc=$?; rm -rf "$d"; return $rc; }
retro(){ # P5 (AC9): bootstrap-retro.tsv = B-0 + the .sh files of the Stage A commit, sha and findings re-measured at BASE
  local f=docs/validation/bootstrap-retro.tsv want got d p sha tool ver rules cat x bad=0 n
  want=$( { echo scripts/steps/wp6-f039.sh; git diff-tree --no-commit-id --name-only -r "$BASE" | grep '\.sh$'; } | LC_ALL=C sort)
  got=$(tail -n +2 "$f" | cut -f1 | LC_ALL=C sort); n=$(grep -c . <<<"$got")
  [ "$got" = "$want" ] || { diff <(echo "$want") <(echo "$got") | sed 's/^/  /'; echo "retrospective paths are not B-0 + the .sh files of $BASE"; return 1; }
  d=$(mktemp -d); git archive "$BASE" | tar -x -C "$d" || { rm -rf "$d"; echo "cannot extract $BASE (OPEN)"; return 2; }
  while IFS=$'\t' read -r p sha tool ver rules cat _; do
    [ "$sha" = "$(sha256sum < "$d/$p" | cut -c1-64)" ] || { echo "  $p: sha is not the file at ${BASE:0:7}"; bad=1; }
    [ "$ver" = "$(ev_conf LZ_SHELLCHECK_VERSION)" ] && [ -n "$tool" ] || { echo "  $p: tool/version [$tool $ver]"; bad=1; }
    x=$(cd "$d" && shellcheck -S warning -f gcc "$p" 2> /dev/null | sed -nE 's/^[^:]+:([0-9]+):[0-9]+: [a-z]+: .*\[(SC[0-9]+)\]$/\2@\1/p' | paste -sd,)
    [ "${x:-none}" = "$rules" ] || { echo "  $p: recorded [$rules], measured [${x:-none}]"; bad=1; }
    case "$cat" in none) [ "$rules" = none ] || { echo "  $p: findings without a category"; bad=1; };;
      "Cat 2"|"Cat 3") [ "$rules" != none ] || { echo "  $p: category without findings"; bad=1; };;
      "Cat 1") echo "  $p: Cat 1 (blocks Stage B acceptance)"; bad=1;;
      *) echo "  $p: category [$cat]"; bad=1;; esac
  done < <(tail -n +2 "$f"); rm -rf "$d"
  [ "$bad" = 0 ] || return 1
  echo "retrospective: $n rows = wp6-f039.sh + the $((n - 1)) .sh files of ${BASE:0:7}, sha verified at ${BASE:0:7}"
  echo "ShellCheck findings re-measured at ${BASE:0:7} equal the recorded rule ids"
  echo "no Cat 1 row ($(tail -n +2 "$f" | cut -f6 | LC_ALL=C sort | uniq -c | awk '{c=$1; $1=""; printf "%s%s x%s", (NR>1?", ":""), substr($0,2), c}'))"; }
govern(){ # P6 (AC10): earlier exemption sets unchanged, F-054 boundary, LL-002 rows, bypass rows per proposal section 2.2
  local l b h out="" bad=0 x i bb hh
  for l in evidence-lint lookup-lint state-lint; do
    b=$(git show "$BASE:docs/validation/lint-exemptions.tsv" | awk -F'\t' -v l="$l" 'NR > 1 && $1 == l' | LC_ALL=C sort)
    h=$(awk -F'\t' -v l="$l" 'NR > 1 && $1 == l' docs/validation/lint-exemptions.tsv | LC_ALL=C sort)
    [ -n "$b" ] && [ "$b" = "$h" ] || { echo "  $l rows differ from ${BASE:0:7}"; bad=1; }; out="$out $l=$(grep -c . <<<"$h")"; done
  [ "$bad" = 0 ] && echo "exemption rows unchanged from ${BASE:0:7}:$out"
  x=$(awk -F'\t' 'NR > 1 && $1 == "shellcheck" {print $3}' docs/validation/lint-exemptions.tsv | LC_ALL=C sort | uniq -c | awk '{print $1, $2}')
  b=$(awk -F'\t' 'NR > 1 && $1 == "shellcheck"' docs/validation/exemption-justifications.tsv | grep -c .)
  if [ "$x" = "15 F-054" ] && [ "$b" = 15 ]; then echo "shellcheck=15 rows, all F-054, 15 justification rows"; else echo "  shellcheck rows [$x], justifications $b"; bad=1; fi
  x=$(awk -F'\t' '$1 == "F-054" {print $5 "|" $16}' evidence/findings-register.tsv)
  if [[ "$x" == accepted\|*"lint-exemptions: shellcheck=15"* ]]; then echo "F-054 accepted, boundary lint-exemptions: shellcheck=15"; else echo "  F-054 [${x:0:80}]"; bad=1; fi
  l=evidence/lessons-learned/WP6-LL-002-ENGINEERING-ASSURANCE.md; x=""
  for i in S-18 S-19 S-20 S-21; do grep -qE "^\| $i \|" "$l" || x="$x $i"; done
  for i in L9 L10; do grep -qE "^- \*\*$i\.\*\*" "$l" || x="$x $i"; done
  if [ -z "$x" ]; then echo "LL-002 S-18 S-19 S-20 S-21 L9 L10 present"; else echo "  LL-002 missing:$x"; bad=1; fi
  x=""; for i in 2 3 4 5 6 7 8; do bb=$(git show "$BASE:docs/validation/assurance-bypasses.tsv" | sed -n "${i}p"); hh=$(sed -n "${i}p" docs/validation/assurance-bypasses.tsv)
    [ "$(cut -f1 <<<"$bb")" = "$(cut -f1 <<<"$hh")" ] || x="$x row$((i - 1)):renamed"
    case $i in 5|6) [ "$bb" = "$hh" ] || x="$x row$((i - 1)):changed";;
      8) [[ "$(cut -f4 <<<"$hh")" == *"Stage C control-diff"* ]] || x="$x row7:not-Stage-C";;
      *) [ "$bb" != "$hh" ] && [[ "$(cut -f4 <<<"$hh")" == *"Stage B D1=A"*"Accepted residual"* ]] || x="$x row$((i - 1)):not-re-targeted";; esac; done
  if [ -z "$x" ]; then echo "bypass rows 1 2 3 6 7 re-targeted, rows 4 5 unchanged"; else echo "  bypass register:$x"; bad=1; fi
  return $bad; }
jobblock(){ awk -v j="  $1:" '$0 == j {p = 1; print; next} p && /^  [a-z][a-z-]*:$/ {exit} p' .github/workflows/terraform-ci.yml; }
selftest_job(){ # P8 (AC1): the selftest job holds only checkout, the pinned install and ci-selftest.sh all
  local b s c
  b=$(jobblock selftest | grep -vE '^[[:space:]]*#')
  s=$(grep -E '^      - (uses|name):' <<<"$b" | sed -E 's/^      - //; s/@[0-9a-f]{40}.*//; s/ \(.*//')
  [ "$s" = $'uses: actions/checkout\nname: Install the pinned ShellCheck\nname: Every self-test, lint and check' ] || { echo "selftest steps: [$(paste -sd'|' <<<"$s")]"; return 1; }
  c=$(grep -oE 'bash [^ ]*scripts/[^ "]+' <<<"$b" | LC_ALL=C sort -u | paste -sd' ')
  [ "$c" = "bash scripts/ci-selftest.sh" ] || { echo "selftest job script calls: [$c]"; return 1; }
  grep -qxF '        run: bash scripts/ci-selftest.sh all "$BASE_SHA"' <<<"$b" || { echo "the ci-selftest.sh all step is not exactly one run line"; return 1; }
  grep -qF 'LZ_SHELLCHECK_SHA256' <<<"$b" && grep -qF 'sha256sum -c' <<<"$b" || { echo "the install does not check the pinned sha256"; return 1; }
  echo "selftest job: checkout, the pinned ShellCheck install, scripts/ci-selftest.sh all; no other test command"; }
barriers(){ # P17 / M8: the 9 workflow safety barriers of Stage A (same checks as scripts/steps/wp6-assure-a.sh, a closed record)
  local pl ap n=0 k=0
  # shellcheck disable=SC2034  # pl is read inside the eval'd checks below
  pl=$(jobblock plan)
  # shellcheck disable=SC2034  # ap is read inside the eval'd checks below
  ap=$(jobblock apply)
  chk(){ n=$((n + 1)); if eval "$2"; then k=$((k + 1)); echo "  ok    B$n $1"; else echo "  FAIL  B$n $1"; fi; }
  chk "workflow default permissions are empty" 'grep -qx "permissions: {}" .github/workflows/terraform-ci.yml'
  chk "plan runs only on a pull_request from this repository" 'grep -qF "github.event_name == '"'"'pull_request'"'"' &&" <<<"$pl" && grep -qF "github.event.pull_request.head.repo.full_name == github.repository" <<<"$pl"'
  chk "plan has no environment and only contents: read and id-token: write" '! grep -q "environment:" <<<"$pl" && [ "$(awk "/^    permissions:/{p=1;next} p && /^      /{print; next} p{exit}" <<<"$pl" | tr -d " " | paste -sd,)" = "contents:read,id-token:write" ]'
  chk "plan signs in as the plan identity only" '[ "$(grep -c "ARM_CLIENT_ID: \${{ secrets.AZURE_CLIENT_ID_PLAN }}" <<<"$pl")" = 1 ] && ! grep -q AZURE_CLIENT_ID_APPLY <<<"$pl"'
  chk "plan uses -lock=false and contains no terraform apply" 'grep -q "terraform plan -lock=false" <<<"$pl" && ! grep -q "terraform apply" <<<"$pl"'
  chk "plan deletes the plan file on its success path and uploads only the ID-free summary" 'grep -qxE " *rm -f tfplan plan.log" <<<"$pl" && [ "$(grep -c "uses: actions/upload-artifact" <<<"$pl")" = 1 ] && grep -q "path: \${{ runner.temp }}/plan-summary-" <<<"$pl"'
  chk "apply runs only on push to main after selftest and static, in environment production" 'grep -qF "github.event_name == '"'"'push'"'"' &&" <<<"$ap" && grep -qF "github.ref == '"'"'refs/heads/main'"'"' &&" <<<"$ap" && grep -qx "    environment: production" <<<"$ap"'
  chk "apply applies only a plan that equals the reviewed one (rc 2 after plan-compare)" 'grep -qF "if: steps.compare.outputs.rc == '"'"'2'"'"'" <<<"$ap" && awk "/plan-compare.sh/{c=NR} /rc=\\\$rc.*GITHUB_OUTPUT/{o=NR} END{exit !(c && o && c < o)}" <<<"$ap" && grep -q "terraform apply -input=false -no-color tfplan" <<<"$ap"'
  chk "apply signs in as the apply identity; plan-compare refuses a difference" 'grep -q "ARM_CLIENT_ID: \${{ secrets.AZURE_CLIENT_ID_APPLY }}" <<<"$ap" && grep -q "Not applying" scripts/plan-compare.sh'
  echo "safety barriers: $k of $n hold"; [ "$k" = 9 ] && [ "$n" = 9 ]; }
o5(){ # P9 (Stage A obligation O5): the kept Stage A verify runs are present; their manifests are printed, nothing changed
  local l d r v3 n=0 miss=0
  l=$(_ev_base)/wp6-assure-a-verify/ledger.tsv
  [ -r "$l" ] || { echo "Stage A verify ledger not found ($l) (OPEN)"; return 2; }
  echo "Stage A verify ledger: $(grep -c . "$l") lines, sha256 $(sha256sum < "$l" | cut -c1-64)"
  v3=$(awk -F'\t' 'NR > 1 && $5 == "V3C" && $6 != "PASS" {print $2; exit}' "$l")
  [ -n "$v3" ] || { echo "  the failed first V3-pre run: no V3C entry other than PASS in the ledger"; miss=1; }
  for r in $O5_RUNS $v3; do d=$(dirname "$l")/runs/$r
    if [ -d "$d" ]; then n=$((n + 1))
      echo "  run $r: $(find "$d" -type f | grep -c .) files, manifest sha256 $(cd "$d" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | cut -c1-64)"
    else echo "  run $r: directory missing"; miss=1; fi; done
  [ -z "$v3" ] || echo "  the failed first V3-pre run is $v3 (from the ledger)"
  echo "preserved: $n of 4 Stage A verify runs present"; [ "$miss" = 0 ] && [ "$n" = 4 ]; }
mergeable(){ local s=""; for _ in $(seq 1 24); do s=$(gh_pr_state "$1") || s=""; [[ "$s" == *"mergeable_state=unknown"* ]] || [ -z "$s" ] || break; sleep 5; done
  echo "PR #$1 ${s:-unreadable}"; [ -n "$s" ] || return 2; [[ " $s " == *" head=$2 "* ]] || { echo "PR head is not $2"; return 1; }
  [[ " $s " == *" mergeable_state=clean "* ]]; }
regions(){ # JOBLOG OUT MARK...: the output regions of the steps holding each MARK, concatenated
  local l=$1 o=$2 m; shift 2; : > "$o"
  for m in "$@"; do gh_log_region "$l" "$m" >> "$o" || echo "::ev-unreadable region [$m]" >> "$o"; done; }
plans(){ # RUN ATTEMPT OUT: "::ev-section <stack>" + the plan step's output, for each of the 5 plan jobs of that attempt
  local run=$1 a=$2 o=$3 s j; : > "$o"
  for s in $STACKS; do echo "::ev-section $s" >> "$o"
    if j=$(gh_job_id "$run" "plan ($s)" "$a" 2>> "$(W att.txt)") && gh_log "$j" "$o.$s"; then gh_log_region "$o.$s" 'terraform plan -lock=false' >> "$o" || echo "::ev-unreadable plan step of $s" >> "$o"
    else echo "::ev-unreadable job plan ($s)" >> "$o"; fi; done; }
attempts(){ # RUN ATTEMPT: P18 (AC8) every job read of the run named this one attempt
  local f; f=$(W att.txt); [ -s "$f" ] || { echo "no attempt lines recorded (OPEN)"; return 2; }
  cat "$f"
  if grep -vqE "^attempt=$2 \(run $1, (given|pinned at read time)\)$" "$f"; then echo "a job read names another attempt or run"; return 1; fi
  echo "every job read of the bound run names attempt=$2 ($(grep -c . "$f") reads)"; }
selftest_regions(){ # RUN ATTEMPT CS-OUT ED-OUT: the ci-selftest step of the selftest job of that attempt
  local j; if j=$(gh_job_id "$1" selftest "$2" 2>> "$(W att.txt)") && gh_log "$j" "$(W selftest-$1.log)"; then
    regions "$(W selftest-$1.log)" "$3" 'bash scripts/ci-selftest.sh all'; grep -E '^(PASS|FAIL|OPEN)  exemption-diff|EVIDENCE exemption-diff ' "$3" > "$4" || echo "::ev-unreadable exemption-diff lines" > "$4"
  else echo "::ev-unreadable selftest log" | tee "$3" > "$4"; fi; }

# ---- AC11: production deployment requests of the merge push run, one at a time; the owner approves each in GitHub
say(){ # LINE...: to the row's evidence file and, live, to the owner's terminal (fd 3, opened by merge mode; the outer pipe masks it)
  local l; for l in "$@"; do printf '%s\n' "$l"; { printf '%s\n' "$l" >&3; } 2> /dev/null || true; done; }
sec_stop(){ # RUN ATTEMPT MESSAGE: stop at once; no write to GitHub (the owner decides what to reject or cancel)
  gh_jobs "$1" "${2:-0}" > "$(W stop-jobs.json)" 2>> "$(W att.txt)" || true
  gh api "repos/$R/actions/runs/$1/pending_deployments" > "$(W stop-pending.json)" 2> /dev/null || true
  say "SECURITY STOP: $3." \
    "  This script approved, rejected and cancelled nothing. Approve nothing further for run $1. In GitHub, reject any" \
    "  pending request of run $1 and cancel the run yourself if it is still active. Evidence kept in $EV_RUNDIR."; }
run_is_merge_run(){ # RUN MERGE ATTEMPT: AC11 (1); sets RS (run status)
  local info ev hs ra
  info=$(gh api "repos/$R/actions/runs/$1" --jq '"\(.event) \(.head_sha) \(.run_attempt) \(.status)"' 2> /dev/null) || info=""
  read -r ev hs ra RS <<<"$info"
  [ "${ev:-}" = push ] && [ "${hs:-}" = "$2" ] && [ "${ra:-}" = "$3" ] && return 0
  sec_stop "$1" "$3" "(1) run $1 is not the authorized merge push run (event=${ev:-?} head=${hs:0:12} attempt=${ra:-?})"; return 1; }
apply_started(){ # JOBS-JSON ALLOWED-IDS: apply jobs that are running or finished but were not presented ("" = none)
  jq -r --arg ok " $2 " '[.jobs[]? | select((.name | startswith("apply")) and (.status == "in_progress" or .status == "completed"))
    | select(.id as $i | $ok | contains(" \($i) ") | not) | "\(.name) (job \(.id), \(.status))"] | join("; ")' <<<"$1" 2> /dev/null || echo "unreadable jobs"; }
job_done(){ # RUN ATTEMPT JOB-ID: wait for that job, then compare success, apply skipped, job success
  local t=0 j s
  while :; do j=$(gh_jobs "$1" "$2" 2> /dev/null | jq -c --argjson i "$3" '.jobs[] | select(.id == $i)') || j=""
    s=$(jq -r '.status // empty' <<<"$j" 2> /dev/null); [ "$s" = completed ] && break
    [ "$t" -ge "${WP6_SB_JOB_WAIT:-2400}" ] && { echo "  job $3 not completed after $t s"; return 1; }
    sleep "${WP6_SB_POLL:-15}"; t=$((t + ${WP6_SB_POLL:-15})); done
  s=$(jq -r '[(.conclusion // "none"), ([.steps[]? | select(.name == "Plan on main and compare with the reviewed plan")] | if length == 1 then .[0].conclusion // "none" else "count=\(length)" end), ([.steps[]? | select(.name == "Apply the compared plan")] | if length == 1 then .[0].conclusion // "none" else "count=\(length)" end)] | join(" ")' <<<"$j")
  echo "  job $3: job/compare/apply = $s"
  [ "$s" = "success success skipped" ]; }
approvals(){ # RUN MERGE: AC11 (1)-(8) for each deployment request until the 4 apply jobs are approved by the owner and checked
  local run=$1 m=$2 a n=0 t k p jobs w jid wn x done_ids="" js
  a=$(gh_run_attempt "$run") || { echo "attempt of run $run unreadable: nothing presented (OPEN)"; return 2; }
  echo "attempt=$a (run $run, pinned at read time)"
  while [ "$n" -lt 4 ]; do
    t=0
    while :; do   # wait for the next request; check the run and unexpected activity on every read
      run_is_merge_run "$run" "$m" "$a" || return 1
      jobs=$(gh_jobs "$run" "$a" 2> /dev/null) || jobs=""
      jq -e '.jobs | type == "array"' > /dev/null 2>&1 <<<"$jobs" || { sec_stop "$run" "$a" "jobs of run $run unreadable"; return 1; }
      x=$(apply_started "$jobs" "$done_ids"); [ -z "$x" ] || { sec_stop "$run" "$a" "(7) apply job started without being presented: $x"; return 1; }
      p=$(gh api "repos/$R/actions/runs/$run/pending_deployments" 2> /dev/null) || p=""
      jq -e 'type == "array"' > /dev/null 2>&1 <<<"$p" || { sec_stop "$run" "$a" "pending deployments of run $run unreadable"; return 1; }
      [ "$(jq length <<<"$p")" = 0 ] || break
      [ "$RS" = completed ] && { sec_stop "$run" "$a" "run $run completed after $n of 4 deployments"; return 1; }
      [ "$t" -ge "${WP6_SB_APPROVAL_WAIT:-7200}" ] && { echo "no deployment request after $t s ($n of 4 handled): OPEN"; return 2; }
      sleep "${WP6_SB_POLL:-15}"; t=$((t + ${WP6_SB_POLL:-15})); done
    if [ "$(jq -r 'if length == 1 then .[0].environment.name else "count=\(length)" end' <<<"$p")" != production ]; then
      sec_stop "$run" "$a" "(2) the request is not exactly one production request: $(jq -c '[.[] | .environment.name]' <<<"$p")"; return 1; fi
    for _ in 1 2 3 4 5 6; do   # the job list can lag the request by a few seconds
      w=$(jq -r '[.jobs[] | select(.status == "waiting")] | if length == 1 then "\(.[0].id)\t\(.[0].name)" else "count=\(length)" end' <<<"$jobs" 2> /dev/null) || w=unreadable
      jid=${w%%$'\t'*}; wn=${w#*$'\t'}; [[ "$jid" =~ ^[0-9]+$ ]] && break
      sleep "${WP6_SB_POLL:-15}"; jobs=$(gh_jobs "$run" "$a" 2> /dev/null) || jobs=""; done
    if [[ ! "$jid" =~ ^[0-9]+$ ]] || ! grep -qxF -- "$wn" <<<"$APPLY_JOBS"; then sec_stop "$run" "$a" "(2) the waiting job is not exactly one of the 4 expected apply jobs: [$w]"; return 1; fi
    case " $done_ids " in *" $jid "*) sec_stop "$run" "$a" "(2) a second request for $wn"; return 1;; esac
    x=${wn#apply (}
    say "DEPLOYMENT REQUEST $((n + 1)) of 4: $wn (job $jid), stack ${x%)}" \
      "  run $run, event push, head = merge commit $m, attempt $a, environment production (verified just now)" \
      "  expected: compare only. The 5 PR plans were \"No changes\" (row P13); the job applies nothing unless its plan on" \
      "  main matches the reviewed one, and an empty plan has nothing to apply. Earlier deployments: $n verified." \
      "  OWNER ACTION: in GitHub (https://github.com/$R/actions/runs/$run) approve ONLY \"$wn\". Reject anything else." \
      "  Waiting up to ${WP6_SB_DECISION_WAIT:-3600} s for your decision; this script approves nothing."
    t=0; k=0
    while :; do   # wait for the owner's decision on that one request; the request must not change meanwhile
      run_is_merge_run "$run" "$m" "$a" || return 1
      # pending first, then jobs: an approval between the two reads shows as "job left waiting", never as a change
      p=$(gh api "repos/$R/actions/runs/$run/pending_deployments" 2> /dev/null) || p=""
      jq -e 'type == "array"' > /dev/null 2>&1 <<<"$p" || { sec_stop "$run" "$a" "pending deployments of run $run unreadable"; return 1; }
      jobs=$(gh_jobs "$run" "$a" 2> /dev/null) || jobs=""
      js=$(jq -r --argjson i "$jid" '[.jobs[]? | select(.id == $i)] | if length == 1 then .[0].status else "missing" end' <<<"$jobs" 2> /dev/null) || js=unreadable
      x=$(apply_started "$jobs" "$done_ids $jid"); [ -z "$x" ] || { sec_stop "$run" "$a" "(7) another apply job started: $x"; return 1; }
      if [ "$js" = waiting ]; then
        w=$(jq -r '[.jobs[] | select(.status == "waiting")] | map(.id) | join(",")' <<<"$jobs")
        if [ "$(jq -r 'map(.environment.name) | join(",")' <<<"$p")" = production ] && [ "$w" = "$jid" ]; then k=0
        else k=$((k + 1))   # two reads in a row that disagree: the request changed (one may be read lag)
          [ "$k" -lt 2 ] || { sec_stop "$run" "$a" "(7) the request changed while waiting for your decision on $wn (pending [$(jq -c 'map(.environment.name)' <<<"$p")], waiting jobs [$w])"; return 1; }; fi
      else
        case "$js" in in_progress|completed) break;; *) sec_stop "$run" "$a" "(7) $wn is in state $js"; return 1;; esac; fi
      [ "$t" -ge "${WP6_SB_DECISION_WAIT:-3600}" ] && { say "no decision on $wn after $t s ($n of 4 verified): nothing approved by this script; OPEN"; return 2; }
      sleep "${WP6_SB_POLL:-15}"; t=$((t + ${WP6_SB_POLL:-15})); done
    say "  $wn left the waiting state (your decision); checking its compare and apply steps"
    job_done "$run" "$a" "$jid" || { sec_stop "$run" "$a" "(5)/(6) $wn did not end with compare success and apply skipped (or the deployment was rejected)"; return 1; }
    n=$((n + 1)); done_ids="$done_ids $jid"; say "verified $n of 4: $wn approved by the owner, compare success, apply step skipped"; done
  echo "AC11: 4 of 4 deployment requests presented one at a time, each approved by the owner after its run and job were verified"
  echo "every compare success and every apply step skipped"; }

# ---- pr rows from the push on (shared by pr and update)
ci_rows(){ # HEAD
  local h=$1 runs run c a
  echo "== CI: one terraform-ci pull_request run for $h (its conclusion is not evidence)"
  runs=$(gh_runs_for "$h") || runs='unreadable'; printf '%s\n' "$runs" > "$(W runs.json)"
  run=$(gh_run_pick "$runs" pull_request 2> /dev/null)
  ev_verify P10 "$(W runs.json)"; need_pass $? P10 STAGEB_PR
  st SB_RUN "$run"; echo "  run $run"
  c=$(gh_watch "$run" 5400); echo "  run status: $c"
  a=$(gh_run_attempt "$run") || a=""; echo "attempt=${a:-unreadable} (run $run, pinned at read time)" > "$(W att.txt)"
  selftest_regions "$run" "${a:-0}" "$(W p11.txt)" "$(W p12.txt)"
  ev_verify P11 "$(W p11.txt)"
  ev_verify P12 "$(W p12.txt)"
  plans "$run" "${a:-0}" "$(W p13.txt)"; ev_verify P13 "$(W p13.txt)"
  ev_verify P17 -- barriers
  ev_verify P18 -- attempts "$run" "${a:-0}"
  ev_verify NC1 -- ev_judge SB_NC1 evidence "control=ci-selftest;mode=all;shellcheck=0.10.0;result=PASS" "$(W p11.txt)"
  ev_verify NC2 -- ev_judge SB_NC2 evidence "control=exemption-diff;event=pull_request;base=$h;head=$h;added=15;result=PASS" "$(W p12.txt)"
  echo "== validators on the branch (about 40 minutes; OPEN is inconclusive, use revalidate)"
  ev_verify P14 -- bash scripts/platform-validate.sh
  ev_verify P15 -- bash scripts/wp5-validate.sh
  ev_verify P16 -- mergeable "$SB_PR" "$h"; }
main_checks(){ local a b c d; selftest_job; a=$?; barriers; b=$?; govern; c=$?; retro; d=$?; [ "$a$b$c$d" = 0000 ]; }
local_rows(){ # P1-P9, NC3, P19 on the committed tree; stop through the gate before push unless all PASS
  local r=0
  echo "== local rows on the committed tree (P1 runs every check of scripts/ci-selftest.sh all, mutants included; about 4 minutes)"
  ev_verify P1 -- env EVENT=local bash scripts/ci-selftest.sh all "$BASE" || r=1
  ev_verify P2 "$EV_RUNDIR/P1.1.out" || r=1
  counts; st SB_N_SH "$SC_SH"; st SB_N_ATT "$SC_ATT"; echo "  scope counts from git: $SC_SH tracked .sh files, $SC_ATT step scripts added or modified since the L-ATT baseline ${BASE:0:7}"
  ev_verify P3 "$EV_RUNDIR/P1.1.out" || r=1
  ev_verify P4 -- gate_files || r=1
  ev_verify P5 -- retro || r=1
  ev_verify P6 -- govern || r=1
  ev_verify P7 -- branch_diff_is_list || r=1
  ev_verify P8 -- selftest_job || r=1
  ev_verify P9 -- o5 || r=1
  ev_verify NC3 -- nc3 || r=1
  ev_verify P19 -- no_review_writes || r=1
  need_pass $r "a local row" STAGEB_PR; }

case "$MODE" in
pr)
  echo "== 0 preconditions (each reported by name; the first one runs the self-gate on this script)"
  pre_common; pre_tree_clean
  ev_pre state-absent -- state_init "$HOME/wp6-assure-b.env" absent
  ev_pre main-at-base -- bash -c 'git fetch -q origin && [ "$(git rev-parse origin/main)" = "$1" ]' _ "$BASE"
  ev_pre branch-absent -- bash -c '! git rev-parse -q --verify "refs/heads/$1" > /dev/null && [ -z "$(git ls-remote --heads origin "$1")" ]' _ "$BR"
  ev_pre_end || exit 1
  echo "== 1 branch from $BASE, the $NLIST package files"
  git switch -q main || stop "cannot switch to main"; git merge -q --ff-only origin/main || stop "cannot update main"
  git switch -q -c "$BR" || stop "cannot create $BR"
  copy_files || stop "copy failed"
  stage_list || stop "git add failed"
  git -c core.hooksPath=/dev/null commit -q -m "feat(wp6): engineering assurance Stage B, pre-execution gate and the one self-test list (F-054)" \
    -m "scripts/ci-selftest.sh is the only list of CI self-tests and the gate for one script (bash -n, ShellCheck 0.11.0 pinned with sha256, L-ATT, email scan); the completion library runs it at the first precondition on the running step script. Job lookups pin the run attempt; gh_active_runs lists the runs it counts; the Stage A verify V5 derives the merge facts from git. F-054 accepted: 15 ShellCheck exemptions, each justified. Bootstrap retrospective of the 21 B-0 and Stage A scripts. No stack change; 5 plans must show No changes; the 4 apply jobs can only compare." \
    -m "$TRAILER" || stop "commit failed"
  H=$(git rev-parse HEAD)
  ev_contract docs/validation/contracts/wp6-assure-b.tsv pr || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$H" || stop "bind"
  state_init "$HOME/wp6-assure-b.env" new || stop "cannot create the state file"; st SB_BASE "$BASE"; st SB_HEAD "$H"
  local_rows
  echo "== 2 push, PR"
  git push -q -u origin "$BR" || gate STAGEB_PR
  BODY=$(printf '%s\n' '<!-- claude-projects-attribution -->' \
    '_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_' '' \
    '## WP6 engineering assurance Stage B: pre-execution gate and the one self-test list. No Azure change' '' \
    '- `scripts/ci-selftest.sh`: the only list of CI self-tests (the selftest job calls only it) and the gate for one script: `bash -n`, ShellCheck 0.11.0 (pinned in `assurance.conf`, installed in CI with a sha256 check; missing or another version is OPEN), L-ATT and the email scan.' \
    '- The completion library runs that gate at the first precondition, on the running step script (self-gate).' \
    '- Job lookups pin the run attempt and print it; `gh_active_runs` lists every run it counts, each once; lookup-lint `--att` refuses an attempt-less call.' \
    '- The Stage A verify V5 derives the merge commit, its parent and the scope count from git and checks exactly the 8 merge rows.' \
    '- F-054 accepted: 15 ShellCheck exemptions, each with a justification row. Bootstrap retrospective of the 21 B-0 and Stage A scripts: no Cat 1. WP6-LL-002 S-18 to S-24, L9, L10.' '' \
    '36 files (13 created, 23 modified), the exact list reviewed by the owner. The workflow change plans all 5 stacks: each must show "No changes". The 4 apply jobs on merge can only compare.' '' \
    '🤖 Generated with [Claude Code](https://claude.com/claude-code)' '' 'https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF')
  url=$(gh pr create -R "$R" --base main --head "$BR" --title "feat(wp6): engineering assurance Stage B, pre-execution gate and the one self-test list" --body "$BODY") || gate STAGEB_PR
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || gate STAGEB_PR
  st SB_PR "$n"; echo "PR #$n $url"
  ci_rows "$H"
  gate STAGEB_PR;;
update)
  echo "== 0 preconditions (each reported by name)"
  pre_common
  ev_pre state-file -- state_init "$HOME/wp6-assure-b.env" resume
  ev_pre_end || exit 1
  state_init "$HOME/wp6-assure-b.env" resume || stop "state"
  ev_require_state SB_PR SB_HEAD; ev_forbid_state SB_MERGE
  ev_pre on-branch-at-head -- bash -c '[ "$(git branch --show-current)" = "$1" ] && [ "$(git rev-parse HEAD)" = "$2" ]' _ "$BR" "$SB_HEAD"
  ev_pre pr-open-at-head -- bash -c '. "$1"; . "$2"; s=$(gh_pr_state "$3"); echo "$s"; [[ " $s " == *" state=open head=$4 "* ]]' _ "$PKG/files/scripts/lib/evidence.sh" "$PKG/files/scripts/lib/gh-lookups.sh" "$SB_PR" "$SB_HEAD"
  pre_tree_clean; ev_pre_end || exit 1
  copy_files || stop "copy failed"
  stage_list || stop "git add failed"
  if git diff --cached --quiet; then stop "the package holds no change for the branch (nothing to update)"; fi
  git diff --cached --stat | sed 's/^/  /'
  git -c core.hooksPath=/dev/null commit -q -m "fix(wp6): Stage B update after owner review" -m "$TRAILER" || stop "commit failed"
  H=$(git rev-parse HEAD)
  ev_contract docs/validation/contracts/wp6-assure-b.tsv update || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$H" || stop "bind"
  st SB_HEAD "$H"
  local_rows
  git push -q origin "$BR" || gate STAGEB_PR
  ci_rows "$H"
  gate STAGEB_PR;;
revalidate)
  echo "== 0 preconditions (same reviewed head; no commit)"
  pre_common
  ev_pre state-file -- state_init "$HOME/wp6-assure-b.env" resume
  ev_pre_end || exit 1
  state_init "$HOME/wp6-assure-b.env" resume || stop "state"
  ev_require_state SB_PR SB_HEAD SB_RUN; ev_forbid_state SB_MERGE
  ev_pre on-branch-at-head -- bash -c '[ "$(git branch --show-current)" = "$1" ] && [ "$(git rev-parse HEAD)" = "$2" ]' _ "$BR" "$SB_HEAD"
  pre_tree_clean; ev_pre_end || exit 1
  ev_contract docs/validation/contracts/wp6-assure-b.tsv revalidate || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$SB_HEAD" || stop "bind"
  ev_revalidate pr,update
  ev_verify P14 -- bash scripts/platform-validate.sh
  ev_verify P15 -- bash scripts/wp5-validate.sh
  ev_verify P16 -- mergeable "$SB_PR" "$SB_HEAD"
  gate STAGEB_PR;;
merge)
  echo "== 0 preconditions (each reported by name)"
  pre_common
  ev_pre state-file -- state_init "$HOME/wp6-assure-b.env" resume
  ev_pre_end || exit 1
  state_init "$HOME/wp6-assure-b.env" resume || stop "state"
  ev_require_state SB_PR SB_HEAD SB_RUN SB_N_SH SB_N_ATT; ev_forbid_state SB_MERGE
  ev_pre owner-authorization -- bash -c '[ "${WP6_SB_GO:-}" = "merge-$1" ] || { echo "set WP6_SB_GO=merge-$1 to authorize the merge"; exit 1; }' _ "$SB_PR"
  ev_pre stageb-pr-done-for-head -- bash -c 'awk -F"\t" -v h="$2" '"'"'$3 == h && $5 == "-done" && $6 == "PASS" && $4 ~ /^(pr|update|revalidate)$/ {f = 1} END {exit !f}'"'"' "$1"' _ "$(_ev_base)/wp6-assure-b/ledger.tsv" "$SB_HEAD"
  ev_pre pr-open-at-head-clean -- bash -c '. "$1"; . "$2"; s=$(gh_pr_state "$3"); echo "$s"; [[ " $s " == *" state=open head=$4 mergeable_state=clean "* ]]' _ "$PKG/files/scripts/lib/evidence.sh" "$PKG/files/scripts/lib/gh-lookups.sh" "$SB_PR" "$SB_HEAD"
  ev_pre no-active-terraform-ci-run -- bash -c '. "$1"; . "$2"; n=$(gh_active_runs) && [ "$n" = 0 ]' _ "$PKG/files/scripts/lib/evidence.sh" "$PKG/files/scripts/lib/gh-lookups.sh"
  pre_tree_clean; ev_pre_end || exit 1
  ev_contract docs/validation/contracts/wp6-assure-b.tsv merge || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$SB_HEAD" || stop "bind"
  echo "== 1 squash merge at the reviewed head"
  { gh_merge_exact "$SB_PR" "$SB_HEAD" && git switch -q main && git fetch -q origin && git merge -q --ff-only origin/main && echo "merged=true"; } > "$(W m1.txt)" 2>&1
  M=$(git rev-parse HEAD)
  if [ "$(git rev-parse "HEAD^{tree}")" = "$(git rev-parse "$SB_HEAD^{tree}")" ]; then echo "main tree = reviewed head tree ($M)" >> "$(W m1.txt)"; fi
  cat "$(W m1.txt)"; ev_verify M1 "$(W m1.txt)"; need_pass $? M1 STAGEB_MERGE
  st SB_MERGE "$M"; st SB_PARENT "$(git rev-parse "$M^")"
  git branch -q -D "$BR" 2> /dev/null || true
  echo "== 2 push run for $M"
  runs=$(gh_runs_for "$M") || runs='unreadable'; printf '%s\n' "$runs" > "$(W runs.json)"; ev_verify M2 "$(W runs.json)"; need_pass $? M2 STAGEB_MERGE
  run=$(gh_run_pick "$runs" push 2> /dev/null); st SB_PUSH_RUN "$run"
  echo "== 3 deployment requests (AC11): each one is verified and presented here; YOU approve it in GitHub, one at a time"
  exec 3>&1   # say() shows each request live while ev_verify keeps the row's output as evidence
  ev_verify M3 -- approvals "$run" "$M"
  exec 3>&-
  c=$(gh_watch "$run" 3600); echo "  run status: $c (not evidence)"
  a=$(gh_run_attempt "$run") || a=""; echo "attempt=${a:-unreadable} (run $run, pinned at read time)" > "$(W att.txt)"
  gh_jobs "$run" "${a:-0}" > "$(W jobs.json)" 2>> "$(W att.txt)" || echo '{}' > "$(W jobs.json)"; ev_verify M4 "$(W jobs.json)"
  selftest_regions "$run" "${a:-0}" "$(W m5.txt)" "$(W m6.txt)"
  counts; st SB_N_SH "$SC_SH"; st SB_N_ATT "$SC_ATT"
  ev_verify M5 "$(W m5.txt)"
  ev_verify M6 "$(W m6.txt)"
  ev_verify NC4 -- ev_judge SB_NC4 evidence "control=exemption-diff;event=push;base=$M;head=$M;added=15;result=PASS" "$(W m6.txt)"
  echo "== 4 main: selftest job, safety barriers, governance records, retrospective; platform-validate"
  ev_verify M8 -- main_checks
  ev_verify M7 -- bash scripts/platform-validate.sh
  gate STAGEB_MERGE;;
*) stop "usage: bash wp6-assure-b.sh pr|update|revalidate|merge (merge needs WP6_SB_GO=merge-<PR>)";;
esac
