#!/usr/bin/env bash
# WP6 B-0: close F-039 (register-daily scheduled path) on the 7-slot evidence the owner reviewed on 2026-12-17, under the
# engineering-assurance BOOTSTRAP contract (the evidence-contract framework does not exist yet; this script is one of the 21
# approved evidence-lint exemptions, F-052 in Stage A, and is re-checked by Stage B/C controls later: BS6).
# Window and rule fixed by the owner before the data was read: slots 2026-12-11..2026-12-17 at 11:17Z; a scheduled run
# belongs to slot S if created_at is in [S, S + 24 h); exactly one completed/success run per slot.
# The script re-fetches every scheduled run of register-daily from the GitHub API, recomputes the table and stops unless it
# equals docs/validation/wp6/f039-slots.tsv exactly (missing, duplicate, changed, unfinished or failed runs all stop it).
# P16b must PASS live (platform-validate on the branch, and on main in merge mode); the slot table never stands in for it.
#   pr     evidence check, branch, 4 files, local checks + 2 negative controls, PR, CI (no stack changes: no plan, no apply),
#          platform-validate and wp5-validate on the branch (P16b PASS required). Does not merge.
#   update v2 only: commits this fixed script to the open PR (v1 stopped on its own CI-evidence matcher), new CI run, validators.
#   revalidate  after an OPEN validator in update/pr: same head, same CI run re-checked, both validators again; no commit.
#   merge  ONLY after the owner has reviewed the pr output: evidence re-check, squash merge at the reviewed head, push run
#          (no apply job may run), register check and platform-validate on main (P16b PASS required).
# Files (PR, 4): created docs/validation/wp6/f039-slots.tsv, scripts/steps/wp6-f039.sh; modified evidence/findings-register.tsv
#   (F-039 planned -> closed, review date cleared, evidence in closure criteria; 50 rows: 11 accepted, 34 closed, 5 planned),
#   docs/validation/wp6/README.md (F-039 closure section). Deleted: none.
# Local: state file wp6-f039.env in $HOME (through scripts/lib/step-state.sh), ~/wp6-f039-*.txt, ~/wp6-f039.txt (this output).
# Azure: reads only (validators). GitHub: GET reads, 1 branch, 1 PR, 1 merge (merge mode only).
# Rollback: before merge close the PR; after merge revert by PR (F-039 back to planned; it lapses again after 2026-12-18).
# Security: every output line is masked for GUIDs, emails and phone numbers at the outermost pipe (F-026, F-035).
set -uo pipefail
if [ -z "${WP6_F039_INNER:-}" ]; then
  WP6_F039_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-f039.txt"
  exit "${PIPESTATUS[0]}"
fi
R=cyberpac38/azure-enterprise-landing-zone; BR=docs/wp6-f039-closure; BASE=e33c66c
PKG=$(cd "$(dirname "$0")" && pwd); MODE=${1:-}; NREG=50; SLOTF=docs/validation/wp6/f039-slots.tsv
FILES="docs/validation/wp6/README.md docs/validation/wp6/f039-slots.tsv evidence/findings-register.tsv scripts/steps/wp6-f039.sh"
SELFTEST=("PASS  register: $NREG findings (11 accepted, 34 closed, 5 planned)" "31 lint exemptions match their accepted findings"
  "PASS  step-lint: 21 step scripts" "PASS  lookup-lint: __NLINT__ scripts, 13 rules" "PASS  state-lint: __NSTATE__ scripts, 3 rules"
  "PASS  exemption-diff: 0 exemptions added since $BASE")
AID=anthropic.com  # split so that this tracked file holds no email address (P15c)
TRAILER="Co-Authored-By: Claude Opus 5.5 <noreply@${AID}>
Claude-Session: https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF"
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 120 az "$@" < /dev/null; }
. scripts/lib/az-lookups.sh 2> /dev/null || { echo "STOP: run from the repository root (scripts/lib/az-lookups.sh)"; exit 1; }
. scripts/lib/step-state.sh 2> /dev/null || { echo "STOP: scripts/lib/step-state.sh missing"; exit 1; }
st(){ state_set "$1" "$2" || stop "cannot record $1 in the state file"; }
noesc(){ sed -E $'s/\x1b\\[[0-9;?]*[ -/]*[@-~]//g; s/\x1b//g'; }
fetchlog(){ local e; e=$(mktemp)
  for _ in 1 2 3 4 5 6; do
    if gh api --allow-escape-sequences "repos/$R/actions/jobs/$1/logs" 2> "$e" | noesc > "$2" && [ -s "$2" ]; then rm -f "$e"; return 0; fi
    sleep 10; done
  echo "    log fetch for job $1 failed: $(head -c 200 "$e")"; rm -f "$e"; return 1; }
pre(){
  [ -f stacks/40-landing-zones/main.tf ] || stop "run from the repository root"
  local u el; u=$(git status --porcelain); [ -z "$u" ] || stop "working tree not clean: $u"
  [ "$(gh api repos/$R/rulesets/28234009 --jq '.bypass_actors | length')" = 0 ] || stop "ruleset has bypass actors"
  az account show > /dev/null 2>&1 || stop "not signed in (az login)"
  el=$(lz_elevation_state); [ "$el" = off ] || stop "elevation state: $el (must be off)"
  echo "  elevation off (lz_elevation_state); ruleset has no bypass actors; tree clean"; }
runof(){ local r="" n; for _ in $(seq 1 36); do
    r=$(gh api "repos/$R/actions/runs?head_sha=$1&event=$2&per_page=20" --jq ".workflow_runs[] | select(.path==\".github/workflows/$3\") | .id" || true)
    n=$(grep -c . <<<"$r"); [ "$n" -ge 1 ] && break; sleep 5; done
  [ "$(grep -c . <<<"$r")" = 1 ] && echo "$r"; }
watch(){ gh run watch "$1" -R $R --interval 15 --exit-status > /dev/null; local rc=$?
  gh api "repos/$R/actions/runs/$1/jobs?per_page=100" --jq '.jobs[] | "  \(.name) | \(.conclusion)"'; return $rc; }
val(){ local out="$HOME/wp6-f039-$1-$2.txt"; bash "scripts/$1-validate.sh" > "$out" 2>&1; local rc=$?
  grep -vE '^(  )?PASS' "$out" | sed 's/^/  /'
  echo "  $(grep -cE '^(  )?PASS' "$out") PASS lines; full output: $out"; return $rc; }
# slot table from scheduled-run records (created, started, updated, status, conclusion, head_sha, id); PROBLEM lines on gaps
slots(){ local c s u stt con sha id d slot cs ss sd rd
  declare -A cnt=() row=()
  while IFS=$'\t' read -r c s u stt con sha id; do [ -n "$c" ] || continue
    d=${c:0:10}; [[ "${c:11:5}" < "11:17" ]] && d=$(date -u -d "$d -1 day" +%F)
    case "$d" in 2026-12-1[1-7]) ;; *) continue;; esac
    slot="${d}T11:17:00Z"; cnt[$d]=$(( ${cnt[$d]:-0} + 1 ))
    cs=$(date -u -d "$c" +%s); ss=$(date -u -d "$s" +%s); sd=$(( cs - $(date -u -d "$slot" +%s) )); rd=$(( ss - cs ))
    row[$d]=$(printf '%s\t%s\t%s\t%s\t%s\t%dh%02dm\t%ds\t%s/%s\t%s' "$slot" "$id" "$c" "$s" "$u" $((sd/3600)) $((sd%3600/60)) "$rd" "$stt" "$con" "$sha")
  done
  for d in 2026-12-11 2026-12-12 2026-12-13 2026-12-14 2026-12-15 2026-12-16 2026-12-17; do
    case "${cnt[$d]:-0}" in 1) printf '%s\n' "${row[$d]}";; 0) echo "PROBLEM slot $d: no scheduled run";; *) echo "PROBLEM slot $d: ${cnt[$d]} runs (duplicate)";; esac
  done; }
evidence(){ # $1 = file holding the committed table
  local j tc raw got want
  j=$(gh api "repos/$R/actions/workflows/register-daily.yml/runs?event=schedule&per_page=100") || stop "scheduled runs not readable (OPEN)"
  tc=$(jq -r '.total_count' <<<"$j"); [[ "$tc" =~ ^[0-9]+$ ]] && [ "$tc" -le 100 ] && [ "$tc" = "$(jq '.workflow_runs | length' <<<"$j")" ] \
    || stop "scheduled run list incomplete (total_count=$tc): OPEN"
  raw=$(jq -r '.workflow_runs[] | [.created_at, .run_started_at, .updated_at, .status, .conclusion, .head_sha, (.id | tostring)] | @tsv' <<<"$j" | LC_ALL=C sort)
  echo "  scheduled runs read: $tc"
  got=$(slots <<<"$raw"); want=$(tail -n +2 "$1")
  grep '^PROBLEM' <<<"$got" | sed 's/^/  /'; grep -q '^PROBLEM' <<<"$got" && stop "slot evidence incomplete: F-039 cannot close"
  [ "$(grep -c . <<<"$got")" = 7 ] || stop "expected 7 slot rows, got $(grep -c . <<<"$got")"
  [ "$(cut -f8 <<<"$got" | sort -u)" = completed/success ] || stop "a slot run is not completed/success: $(cut -f1,2,8 <<<"$got" | paste -sd' ')"
  while IFS=$'\t' read -r _ _ _ _ _ _ _ _ sha; do git merge-base --is-ancestor "$sha" origin/main 2> /dev/null || stop "run commit $sha is not on main"; done <<<"$got"
  if [ "$got" != "$want" ]; then diff <(echo "$want") <(echo "$got") | sed 's/^/  /'; stop "recomputed slot table differs from $1"; fi
  cut -f1,2,6,7,8 <<<"$got" | sed 's/^/  /'
  echo "  PASS  slot evidence: 7 of 7 slots, one completed/success run each, recomputed table = $1 (head commits on main)"; }
local_checks(){
  local l f t rc
  for f in scripts/*.sh scripts/lib/*.sh scripts/tests/*.sh scripts/steps/*.sh; do bash -n "$f" || stop "syntax: $f"; done
  l=$(bash scripts/register-check.sh); echo "  $l"; grep -q "^PASS  register: $NREG findings (11 accepted, 34 closed, 5 planned).*; 31 lint exemptions match" <<<"$l" || stop "register check"
  bash scripts/tests/register-check.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "register self-test"
  l=$(REGISTER_LEADTIME_DAYS=21 bash scripts/register-check.sh) || stop "lead-time check fails today: $l"
  bash scripts/step-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step lint"
  bash scripts/tests/step-lint.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step-lint self-test"
  bash scripts/rehearsal-check.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "rehearsal check"
  bash scripts/tests/ci-names.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "ci-names self-test"
  bash scripts/lookup-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "lookup lint"
  bash scripts/tests/lookup-lint.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "lookup-lint self-test"
  bash scripts/tests/az-lookups.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "az-lookups self-test"
  bash scripts/state-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "state lint"
  bash scripts/tests/state-lint.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "state-lint self-test"
  bash scripts/tests/step-state.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step-state self-test"
  bash scripts/tests/exemption-diff.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "exemption-diff self-test"
  bash scripts/tests/plan-tools.test.sh > /dev/null 2>&1 || stop "plan-tools self-test"
  echo "  -- negative controls"
  t=$(mktemp -d); git show "$BASE:evidence/findings-register.tsv" > "$t/old.tsv"
  l=$(REGISTER_TODAY=2026-12-19 bash scripts/register-check.sh "$t/old.tsv"); rc=$?
  echo "  NC1 register at $BASE on 2026-12-19: exit=$rc ${l:0:110}"
  [ $rc = 1 ] && grep -qF 'F-039: review_date=2026-12-18(lapsed' <<<"$l" || { rm -rf "$t"; stop "NC1: the old register did not fail on F-039's lapsed review"; }
  l=$(cp evidence/findings-register.tsv "$t/new.tsv" && REGISTER_TODAY=2026-12-19 bash scripts/register-check.sh "$t/new.tsv"); rc=$?
  echo "  NC1 counterpart, new register on 2026-12-19: exit=$rc ${l:0:60}"; [ $rc = 0 ] || { rm -rf "$t"; stop "new register fails on 2026-12-19"; }
  mkdir "$t/tree"; git ls-files -co --exclude-standard | tar -cf - -T - | tar -xf - -C "$t/tree"; rm -f "$t/tree/$SLOTF"
  l=$(cd "$t/tree" && bash scripts/register-check.sh); rc=$?
  echo "  NC2 new register without the slot file: exit=$rc ${l:0:110}"
  [ $rc = 1 ] && grep -qF 'F-039: control_ref-unresolved' <<<"$l" || { rm -rf "$t"; stop "NC2: register-check did not fail without the slot file"; }
  rm -rf "$t"; echo "  PASS  negative controls: NC1 and NC2 fail as designed"; }
copyfiles(){ for f in $FILES; do mkdir -p "$(dirname "$f")"; cp "$PKG/files/$f" "$f"; done; chmod +x scripts/steps/wp6-f039.sh; }
cijobs(){ # no plan, no apply, no static: nothing under stacks/ changed
  local bad
  bad=$(gh api "repos/$R/actions/runs/$1/jobs?per_page=100" --jq '.jobs[] | select((.name | test("^(plan|apply|static) \\(")) and .conclusion != "skipped") | .name')
  [ -z "$bad" ] || stop "infrastructure jobs ran: $bad"
  echo "  plan, apply and static jobs: all skipped"; }

ciandval(){ # $1 = head commit of the PR (one terraform-ci pull_request run)
  local sha=$1 run nl ns f j l t bad ac r1 r2 ms
  echo "== 4 CI on $sha (no stack change: no plan, no apply)"
  run=$(runof "$sha" pull_request terraform-ci.yml); [ -n "$run" ] || stop "not exactly one terraform-ci run for $sha; PR left open"
  echo "terraform-ci run=$run (pull_request, head $sha)"; st F039_PR_RUN "$run"
  watch "$run" || stop "terraform-ci failed; PR left open"
  cijobs "$run"
  nl=$(bash scripts/lookup-lint.sh | grep -oE '^PASS  lookup-lint: [0-9]+' | grep -oE '[0-9]+$')
  ns=$(bash scripts/state-lint.sh | grep -oE '^PASS  state-lint: [0-9]+' | grep -oE '[0-9]+$')
  f=$(mktemp); bad=0
  j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="changes") | .id')
  if fetchlog "$j" "$f"; then l=$(grep -oE 'selection: .*' "$f" | head -1); echo "  changes: $l"
    # the rendered line is "apply candidates: [ ]" (ci-changed-stacks.sh joins with spaces); an absent line is not empty
    grep -qF 'apply candidates: [' <<<"$l" && ac=$(sed -nE 's/.*apply candidates: \[([^]]*)\].*/\1/p' <<<"$l") && [ -z "${ac// /}" ] \
      || { echo "  changes: apply candidates line missing or not empty"; bad=1; }; else bad=1; fi
  j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="selftest") | .id')
  if fetchlog "$j" "$f"; then
    for t in "${SELFTEST[@]}"; do t=${t/__NLINT__/$nl}; t=${t/__NSTATE__/$ns}
      grep -qF "$t" "$f" && echo "  selftest: $t" || { echo "  selftest: NOT FOUND: $t"; bad=1; }; done
  else bad=1; fi; rm -f "$f"; [ $bad = 0 ] || stop "CI evidence incomplete; PR left open"
  echo "== 5 validators on the branch (about 40 minutes)"
  val platform branch; r1=$?; echo "  platform-validate exit=$r1 (expect 0)"
  grep -E '^PASS  P16b ' "$HOME/wp6-f039-platform-branch.txt" | sed 's/^/  /'
  val wp5 branch; r2=$?; echo "  wp5-validate exit=$r2 (expect 0)"
  [ $r1 = 0 ] && [ $r2 = 0 ] || stop "validator exit platform=$r1 wp5=$r2 (OPEN = inconclusive); PR left open. Paste this"
  grep -qE '^PASS  P16b ' "$HOME/wp6-f039-platform-branch.txt" || stop "P16b did not PASS on the branch"
  st F039_VAL_OK "$(date -u +%FT%TZ)"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$F039_PR" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  echo "mergeable_state: $ms (expect clean)"; [ "$ms" = clean ] || stop "PR #$F039_PR mergeable_state=$ms"
}

case "$MODE" in
pr)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  cmp -s "$PKG/wp6-f039.sh" "$PKG/files/scripts/steps/wp6-f039.sh" || stop "package script differs from its repository copy"
  state_init "$HOME/wp6-f039.env" absent || stop "pr already ran (paste the state file)"
  pre
  git switch -q main && git pull -q --ff-only || stop "cannot update main"
  [ "$(git rev-parse --short=7 HEAD)" = $BASE ] && [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || stop "main moved from $BASE"
  echo "  main $(git rev-parse HEAD)"
  echo "== 1 slot evidence from the GitHub API (window 2026-12-11..2026-12-17, 11:17Z)"
  evidence "$PKG/files/$SLOTF"
  echo "== 2 branch, files, local checks"
  git switch -q -c $BR || stop "branch $BR exists"
  copyfiles; local_checks
  git add $FILES
  ch=$(git diff --cached --name-only | LC_ALL=C sort | paste -sd' '); w=$(printf '%s\n' $FILES | LC_ALL=C sort | paste -sd' ')
  [ "$ch" = "$w" ] || stop "staged [$ch] != [$w]"
  u=$(git status --porcelain); [ -z "$(grep -v '^[AM] ' <<<"$u")" ] || stop "unexpected changes: $u"
  git diff --cached --stat | sed 's/^/  /'
  echo "== 3 commit, push, PR"
  git commit -q -m "docs(wp6): close F-039 on 7 days of scheduled register-daily runs (B-0)" \
    -m "The owner fixed the window (slots 2026-12-11..2026-12-17 at 11:17Z) and the match rule (created_at in [slot, slot + 24 h)) before reading the runs. Every slot has exactly one completed/success scheduled run; scheduling delay 5h57m to 21h27m, runner delay 0 s (docs/validation/wp6/f039-slots.tsv). scripts/steps/wp6-f039.sh re-fetches the runs and stops unless the recomputed table equals the file. P16b must PASS live on the branch and on main. Bootstrap: this script predates the evidence-contract framework (Stage A) and is re-checked by Stage B/C." \
    -m "$TRAILER" || stop "commit failed"
  bash scripts/exemption-diff.sh $BASE | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "exemption-diff against $BASE"
  git log --oneline -1; git push -q -u origin $BR || stop "push failed"; sha=$(git rev-parse HEAD)
  BODY=$(cat <<'MD'
<!-- claude-projects-attribution -->
_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_

## WP6 B-0: close F-039 on the 7-slot scheduled-run evidence. No Azure change

| File | Change |
|---|---|
| `docs/validation/wp6/f039-slots.tsv` | The 7 slots (2026-12-11..12-17, 11:17Z): run id, created, started, completed, scheduling delay, runner delay, conclusion, full commit |
| `evidence/findings-register.tsv` | F-039 planned -> closed; evidence and observed delays (up to 21h27m) in the closure criteria; detection P16b; review date cleared (50 rows: 11 accepted, 34 closed, 5 planned) |
| `docs/validation/wp6/README.md` | F-039 closure: window, match rule, result, bootstrap note |
| `scripts/steps/wp6-f039.sh` | Re-fetches the runs and stops unless the recomputed table equals the file; two negative controls; P16b live |

Window and match rule were fixed by the owner before the data was read. P16b (live liveness) must PASS on the branch and on main; the table does not replace it. No stack or workflow change: CI runs no plan and no apply.

Bootstrap: this script runs before the evidence-contract framework (Stage A). It is one of the 21 approved evidence-lint exemptions and is re-checked by Stage B/C controls (BS6); a failure reopens this closure.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF
MD
)
  url=$(gh pr create -R $R --base main --head $BR --title "docs(wp6): close F-039 on 7 days of scheduled register-daily runs (B-0)" --body "$BODY")
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || stop "PR not created ($url)"; echo "PR #$n $url"
  state_init "$HOME/wp6-f039.env" new || stop "cannot create the state file"; st F039_PR "$n"; st F039_HEAD "$sha"
  ciandval "$sha"
  echo "F039_PR_DONE: PR #$F039_PR at $F039_HEAD; slot evidence re-fetched and equal; NC1 NC2 fail as designed; CI ran no plan/apply; P16b PASS; platform and wp5 PASS on the branch. NOT merged: owner review first."
  ;;
update)
  echo "== 0 preconditions (PR exists; replace this script on the branch after the v1 CI-evidence matcher defect)"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  cmp -s "$PKG/wp6-f039.sh" "$PKG/files/scripts/steps/wp6-f039.sh" || stop "package script differs from its repository copy"
  state_init "$HOME/wp6-f039.env" resume || stop "no state file: run pr first"
  state_has F039_PR && state_has F039_HEAD && ! state_has F039_VAL_OK || stop "pr not started, or already validated"
  pre
  [ "$(git branch --show-current)" = $BR ] && [ "$(git rev-parse HEAD)" = "$F039_HEAD" ] || stop "not on $BR at $F039_HEAD"
  p=$(gh api "repos/$R/pulls/$F039_PR"); [ "$(jq -r .state <<<"$p")" = open ] && [ "$(jq -r .head.sha <<<"$p")" = "$F039_HEAD" ] || stop "PR #$F039_PR not open at $F039_HEAD"
  git fetch -q origin || stop "fetch failed"
  echo "== 1 slot evidence from the GitHub API (re-check)"
  evidence "$SLOTF"
  cmp -s "$PKG/files/$SLOTF" "$SLOTF" || stop "package slot file differs from the branch"
  echo "== 2 fixed script, local checks"
  cp "$PKG/files/scripts/steps/wp6-f039.sh" scripts/steps/wp6-f039.sh; chmod +x scripts/steps/wp6-f039.sh
  for f in $FILES; do cmp -s "$PKG/files/$f" "$f" || stop "$f differs from the package"; done
  local_checks
  git add scripts/steps/wp6-f039.sh
  [ "$(git diff --cached --name-only)" = scripts/steps/wp6-f039.sh ] || stop "staged files: $(git diff --cached --name-only | paste -sd' ')"
  git diff --cached --stat | sed 's/^/  /'
  echo "== 3 commit, push"
  git commit -q -m "fix(wp6): B-0 script v3: revalidate mode after an OPEN validator" \
    -m "v2 (rendered CI selection line) reached the branch validators: platform-validate PASS incl. P16b, but wp5-validate was OPEN because the billing-account cost read was throttled (P27 inside W0; DC17: wp5 re-runs platform-validate, so a merge reads the billing API twice). v3 adds revalidate: it re-binds the same reviewed head and its single CI run, repeats the CI evidence checks and both validators, and never commits. An OPEN stays OPEN; it is never read as PASS." \
    -m "$TRAILER" || stop "commit failed"
  bash scripts/exemption-diff.sh $BASE | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "exemption-diff against $BASE"
  git log --oneline -1; git push -q origin $BR || stop "push failed"; sha=$(git rev-parse HEAD); st F039_HEAD "$sha"
  ciandval "$sha"
  echo "F039_PR_DONE: PR #$F039_PR at $F039_HEAD; slot evidence re-fetched and equal; NC1 NC2 fail as designed; CI ran no plan/apply; P16b PASS; platform and wp5 PASS on the branch. NOT merged: owner review first."
  ;;
revalidate)
  echo "== 0 preconditions (same reviewed head; validators only)"
  state_init "$HOME/wp6-f039.env" resume || stop "no state file: run pr first"
  state_has F039_PR && state_has F039_HEAD && state_has F039_PR_RUN && ! state_has F039_VAL_OK || stop "nothing to revalidate (pr not run, or already validated)"
  pre
  [ "$(git branch --show-current)" = $BR ] && [ "$(git rev-parse HEAD)" = "$F039_HEAD" ] || stop "not on $BR at $F039_HEAD"
  p=$(gh api "repos/$R/pulls/$F039_PR"); [ "$(jq -r .state <<<"$p")" = open ] && [ "$(jq -r .head.sha <<<"$p")" = "$F039_HEAD" ] || stop "PR #$F039_PR not open at $F039_HEAD"
  git fetch -q origin || stop "fetch failed"
  echo "== 1 slot evidence from the GitHub API (re-check)"
  evidence "$SLOTF"
  ciandval "$F039_HEAD"
  echo "F039_PR_DONE: PR #$F039_PR at $F039_HEAD; slot evidence re-fetched and equal; CI ran no plan/apply; P16b PASS; platform and wp5 PASS on the branch. NOT merged: owner review first."
  ;;
merge)
  echo "== 0 preconditions"
  state_init "$HOME/wp6-f039.env" resume || stop "no state file: run pr first"
  state_has F039_VAL_OK && ! state_has F039_MERGE || stop "pr not done, or already merged"
  pre
  p=$(gh api "repos/$R/pulls/$F039_PR")
  [ "$(jq -r .state <<<"$p")" = open ] && [ "$(jq -r .head.sha <<<"$p")" = "$F039_HEAD" ] || stop "PR #$F039_PR not open at the reviewed head"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$F039_PR" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  [ "$ms" = clean ] || stop "PR #$F039_PR mergeable_state=$ms"
  git fetch -q origin || stop "fetch failed"
  echo "== 1 slot evidence re-check"
  git show "$F039_HEAD:$SLOTF" > "$HOME/wp6-f039-slots-head.tsv" || stop "cannot read $SLOTF at the reviewed head"
  evidence "$HOME/wp6-f039-slots-head.tsv"
  echo "== 2 merge (squash)"
  gh pr merge $F039_PR -R $R --squash --delete-branch --match-head-commit "$F039_HEAD" > /dev/null || stop "merge failed"
  git switch -q main && git pull -q --ff-only || stop "cannot update main"; M=$(git rev-parse HEAD); git log --oneline -1
  git branch -q -D $BR 2>/dev/null || true
  git diff --quiet "$F039_HEAD" "$M" || stop "main tree differs from the reviewed PR head"
  st F039_MERGE "$M"
  echo "== 3 push run (no plan, no apply expected; nothing to approve)"
  run=$(runof "$M" push terraform-ci.yml); [ -n "$run" ] || stop "not exactly one push run for $M"
  echo "run=$run (push, head $M)"; st F039_PUSH_RUN "$run"
  watch "$run" || stop "push run failed. Do not re-run; paste this"
  cijobs "$run"
  echo "== 4 register and platform-validate on main"
  l=$(bash scripts/register-check.sh); echo "  $l"; grep -q "^PASS  register: $NREG findings (11 accepted, 34 closed, 5 planned)" <<<"$l" || stop "register check on main"
  val platform main; r1=$?; echo "  platform-validate exit=$r1 (expect 0)"
  grep -E '^PASS  P16b ' "$HOME/wp6-f039-platform-main.txt" | sed 's/^/  /'
  [ $r1 = 0 ] || stop "platform-validate exit=$r1 on main (OPEN = re-run later is not supported by this mode: paste this)"
  grep -qE '^PASS  P16b ' "$HOME/wp6-f039-platform-main.txt" || stop "P16b did not PASS on main"
  st F039_DONE "$(date -u +%FT%TZ)"
  echo "F039_MERGE_DONE: PR #$F039_PR merged ($M); push run $run ran no plan/apply; register 50 (34 closed) and platform-validate incl. P16b PASS on main. F-039 closure awaits owner acceptance."
  ;;
*) stop "usage: bash wp6-f039.sh pr|update|revalidate|merge";;
esac
