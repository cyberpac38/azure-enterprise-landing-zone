#!/usr/bin/env bash
# WP6 Step 6 controls (owner decisions 2026-12-16): one write path for workflow state (F-049, WP6-LL-001 L8), and lint
# exemptions as a governed exception (F-050: docs/validation/lint-exemptions.tsv, register-check counts, exemption-diff).
# scripts/lib/step-state.sh (state_init/state_set/state_load/state_has) with a unit test; scripts/state-lint.sh fails any
# other access to a state file (10 closed records exempt by name, cap 10) with a self-test; both in the CI selftest;
# wp6-step6.sh v3 uses the helper (its merge mode then finishes the Step 6 read-back). No Terraform change, no Azure change.
# This script uses the helper itself (state-lint scans it). Package: ~/wp6-step6s-pkg/{wp6-step6s.sh,wp6-step6.sh,files/,
# files.sha256}. Run from ~/src/azure-enterprise-landing-zone, elevation OFF.
#   pr     branch, files, local checks, PR, CI (workflow change: all 5 stacks plan, each "No changes"; selftest lines incl.
#          the new step), platform-validate and wp5-validate on the branch.
#   merge  merge; YOU approve production 4 times (10, 20, 30, 40: compare clean, apply skipped); state lint and
#          platform-validate on main.
# Files (PR, 17): created scripts/lib/step-state.sh, scripts/state-lint.sh, scripts/exemption-diff.sh,
#   docs/validation/lint-exemptions.tsv, scripts/tests/{step-state,state-lint,exemption-diff}.test.sh, scripts/steps/wp6-step6s.sh;
#   modified .github/workflows/terraform-ci.yml (2 selftest steps, full-history checkout in selftest), scripts/lookup-lint.sh
#   and its test (exemptions from the TSV), scripts/register-check.sh and its test (exemption counts),
#   scripts/steps/wp6-step6.sh (v3), evidence/findings-register.tsv (F-049 closed, F-050 accepted; 50 rows),
#   evidence/lessons-learned/WP6-LL-001-VACUOUS-PASS.md (Amendment 2, L8), docs/validation/wp6/README.md. Deleted: none.
# Local: state file wp6-s6s.env in $HOME (through the helper), ~/wp6-s6s-*.txt, ~/wp6-step6s.txt (this output).
# Azure: reads only (plans, compare-only applies, validators). GitHub: 1 branch, 1 PR, 1 merge.
# Rollback: before merge close the PR; after merge revert by PR. Nothing in Azure.
# Security: every output line is masked for GUIDs, emails and phone numbers at the outermost pipe (F-026, F-035).
set -uo pipefail
if [ -z "${WP6_S6S_INNER:-}" ]; then
  WP6_S6S_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step6s.txt"
  exit "${PIPESTATUS[0]}"
fi
R=cyberpac38/azure-enterprise-landing-zone; BR=feat/wp6-step6-state-control; BASE=f9dbdca
PKG=$(cd "$(dirname "$0")" && pwd); MODE=${1:-}; NREG=50
FILES=".github/workflows/terraform-ci.yml docs/validation/lint-exemptions.tsv docs/validation/wp6/README.md evidence/findings-register.tsv
evidence/lessons-learned/WP6-LL-001-VACUOUS-PASS.md scripts/exemption-diff.sh scripts/lib/step-state.sh scripts/lookup-lint.sh scripts/register-check.sh
scripts/state-lint.sh scripts/steps/wp6-step6.sh scripts/steps/wp6-step6s.sh scripts/tests/exemption-diff.test.sh scripts/tests/lookup-lint.test.sh
scripts/tests/register-check.test.sh scripts/tests/state-lint.test.sh scripts/tests/step-state.test.sh"
STACKS="00-bootstrap 10-management 20-alz-core 30-connectivity 40-landing-zones"
NC='No changes. Your infrastructure matches the configuration.'
SELFTEST=("PASS  register: $NREG findings (11 accepted, 33 closed, 6 planned)" "31 lint exemptions match their accepted findings" "PASS  register-check self-test: 3 pass cases, 16 failure" "PASS  step-lint: 20 step scripts" "PASS  lookup-lint: __NLINT__ scripts, 13 rules"
  "PASS  az-lookups self-test: 45 cases" "PASS  state-lint: __NSTATE__ scripts, 3 rules" "PASS  state-lint self-test: 13 direct-access forms refused"
  "PASS  step-state self-test: 22 cases" "PASS  exemption-diff: 31 exemptions added since f9dbdca" "PASS  exemption-diff self-test: 10 cases")
AID=anthropic.com  # split so that this tracked file holds no email address (P15c)
TRAILER="Co-Authored-By: Claude Opus 5.5 <noreply@${AID}>
Claude-Session: https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF"
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 120 az "$@" < /dev/null; }
# helpers from the package copy (identical to the PR's files; main has no step-state.sh before this PR merges)
. "$PKG/files/scripts/lib/az-lookups.sh" || { echo "STOP: az-lookups helper missing in package"; exit 1; }
. "$PKG/files/scripts/lib/step-state.sh" || { echo "STOP: step-state helper missing in package"; exit 1; }
st(){ state_set "$1" "$2" || stop "cannot record $1 in the state file"; }
noesc(){ sed -E $'s/\x1b\\[[0-9;?]*[ -/]*[@-~]//g; s/\x1b//g'; }
fetchlog(){ local i e; e=$(mktemp)
  for i in 1 2 3 4 5 6; do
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
runof(){ local r=""; for _ in $(seq 1 ${4:-36}); do
    r=$(gh api "repos/$R/actions/runs?head_sha=$1&event=$2&per_page=20" --jq ".workflow_runs[] | select(.path==\".github/workflows/$3\") | .id" | head -1 || true)
    [ -n "$r" ] && break; sleep 5; done; echo "$r"; }
watch(){ gh run watch "$1" -R $R --interval 15 --exit-status > /dev/null; local rc=$?
  gh api "repos/$R/actions/runs/$1/jobs?per_page=100" --jq '.jobs[] | "  \(.name) | \(.conclusion)"'; return $rc; }
val(){ local out="$HOME/wp6-s6s-$1-$2.txt"; bash "scripts/$1-validate.sh" > "$out" 2>&1; local rc=$?
  grep -vE '^(  )?PASS' "$out" | sed 's/^/  /'
  echo "  $(grep -cE '^(  )?PASS' "$out") PASS lines; full output: $out"; return $rc; }
local_checks(){
  local l f
  for f in scripts/*.sh scripts/lib/*.sh scripts/tests/*.sh scripts/steps/*.sh; do bash -n "$f" || stop "syntax: $f"; done
  l=$(bash scripts/register-check.sh); echo "  $l"; grep -q "^PASS  register: $NREG findings (11 accepted, 33 closed, 6 planned).*; 31 lint exemptions match" <<<"$l" || stop "register check"
  bash scripts/tests/register-check.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "register self-test"
  l=$(REGISTER_LEADTIME_DAYS=21 bash scripts/register-check.sh) || stop "lead-time check fails today: $l"
  bash scripts/step-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step lint"
  bash scripts/tests/step-lint.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step-lint self-test"
  bash scripts/rehearsal-check.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "rehearsal check"
  bash scripts/tests/ci-names.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "ci-names self-test"
  bash scripts/lookup-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "lookup lint"
  bash scripts/tests/lookup-lint.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "lookup-lint self-test"
  bash scripts/tests/az-lookups.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "az-lookups self-test"
  echo "  -- new control"
  bash scripts/state-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "state lint"
  bash scripts/tests/state-lint.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "state-lint self-test"
  bash scripts/tests/step-state.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step-state self-test"
  bash scripts/tests/exemption-diff.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "exemption-diff self-test"
  # negative control on the real defect: the Step 6 v2 script (main before this PR) must FAIL the lint
  l=$(git show "$BASE:scripts/steps/wp6-step6.sh" > "$HOME/wp6-s6s-v2.sh" && mkdir -p "$HOME/wp6-s6s-neg/scripts/steps" "$HOME/wp6-s6s-neg/scripts/lib" \
      && cp "$HOME/wp6-s6s-v2.sh" "$HOME/wp6-s6s-neg/scripts/steps/wp6-step6.sh" && cp scripts/state-lint.sh "$HOME/wp6-s6s-neg/scripts/" \
      && bash scripts/state-lint.sh "$HOME/wp6-s6s-neg"); rc=$?; rm -rf "$HOME/wp6-s6s-neg" "$HOME/wp6-s6s-v2.sh"
  echo "  negative control, wp6-step6.sh v2 (main $BASE): exit=$rc ${l:0:110}..."
  [ $rc = 1 ] && grep -q 'wp6-step6.sh:\[the [E]NVF state-file variable' <<<"$l" || stop "the lint did not refuse the v2 Step 6 script"; }
ciandval(){ # $1 PR, $2 head
  local n=$1 sha=$2 run f bad=0 j s t r1 r2 ms nl ns
  echo "== 3 CI on ${sha:0:7} (workflow changed: all stacks plan)"
  run=$(runof "$sha" pull_request terraform-ci.yml); [ -n "$run" ] || stop "no terraform-ci run; PR #$n left open"
  echo "terraform-ci run=$run"; st S6S_PR_RUN "$run"
  watch "$run" || stop "terraform-ci failed; PR #$n left open"
  nl=$(bash scripts/lookup-lint.sh | grep -oE '^PASS  lookup-lint: [0-9]+' | grep -oE '[0-9]+$')
  ns=$(bash scripts/state-lint.sh | grep -oE '^PASS  state-lint: [0-9]+' | grep -oE '[0-9]+$')
  f=$(mktemp); j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="selftest") | .id')
  if fetchlog "$j" "$f"; then
    for t in "${SELFTEST[@]}"; do t=${t/__NLINT__/$nl}; t=${t/__NSTATE__/$ns}
      grep -qF "$t" "$f" && echo "  selftest: $t" || { echo "  selftest: NOT FOUND: $t"; bad=1; }; done
  else bad=1; fi
  for s in $STACKS; do
    j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq ".jobs[] | select(.name==\"plan ($s)\") | .id")
    [ -n "$j" ] || { echo "  plan ($s): not run"; bad=1; continue; }
    fetchlog "$j" "$f" && grep -qF "$NC" "$f" && echo "  plan ($s): No changes" || { echo "  plan ($s): 'No changes.' not found"; bad=1; }
  done; rm -f "$f"; [ $bad = 0 ] || stop "CI evidence incomplete; PR #$n left open"
  echo "== 4 validators on the branch (about 40 minutes)"
  val platform branch; r1=$?; echo "  platform-validate exit=$r1 (expect 0)"
  val wp5 branch; r2=$?; echo "  wp5-validate exit=$r2 (expect 0)"
  [ $r1 = 0 ] && [ $r2 = 0 ] || stop "validator exit platform=$r1 wp5=$r2 (OPEN = inconclusive); PR #$n left open. Paste this"
  st S6S_VAL_OK "$(date -u +%FT%TZ)"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$n" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  echo "mergeable_state: $ms (expect clean)"; }
copyfiles(){ for f in $FILES; do mkdir -p "$(dirname "$f")"; cp "$PKG/files/$f" "$f"; done
  chmod +x scripts/exemption-diff.sh scripts/tests/exemption-diff.test.sh scripts/state-lint.sh scripts/tests/state-lint.test.sh scripts/tests/step-state.test.sh scripts/steps/wp6-step6.sh scripts/steps/wp6-step6s.sh; }

case "$MODE" in
pr)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  cmp -s "$PKG/wp6-step6s.sh" "$PKG/files/scripts/steps/wp6-step6s.sh" && cmp -s "$PKG/wp6-step6.sh" "$PKG/files/scripts/steps/wp6-step6.sh" \
    || stop "package scripts differ from their repository copies"
  state_init "$HOME/wp6-s6s.env" absent || stop "pr already ran (paste the state file)"
  pre
  git switch -q main && git pull -q --ff-only || stop "cannot update main"
  [ "$(git rev-parse --short=7 HEAD)" = $BASE ] && [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || stop "main moved from $BASE"
  echo "  main $BASE"
  echo "== 1 branch, files, local checks"
  git switch -q -c $BR || stop "branch $BR exists"
  copyfiles; local_checks
  git add $FILES
  ch=$(git diff --cached --name-only | LC_ALL=C sort | paste -sd' '); w=$(printf '%s\n' $FILES | LC_ALL=C sort | paste -sd' ')
  [ "$ch" = "$w" ] || stop "staged [$ch] != [$w]"
  u=$(git status --porcelain); [ -z "$(grep -v '^[AM] ' <<<"$u")" ] || stop "unexpected changes: $u"
  git diff --cached --stat | sed 's/^/  /'
  echo "== 2 commit, push, PR"
  git commit -q -m "chore(wp6): one write path for workflow state (F-049); lint exemptions as a governed exception (F-050)" \
    -m "wp6-step6.sh stopped twice under set -u after its work was done: S6_RUN1 and S6_MERGE were written to the state file but never set in the shell. scripts/lib/step-state.sh is now the only write path (state_set writes the file atomically, sets and exports the variable, and verifies both); scripts/state-lint.sh fails any other access to a state file (10 closed records exempt by name, cap 10); both have self-tests in the CI selftest. wp6-step6.sh v3 uses the helper. WP6-LL-001 Amendment 2 (L8). F-049 closed. Lint exemptions now live in docs/validation/lint-exemptions.tsv; register-check requires every row to cite an accepted finding whose boundary declares the count, and exemption-diff (CI, against the base) requires a new exemption to come with a new register row, no count raised on an existing finding and no edit to an exempt file. F-050 accepted." \
    -m "$TRAILER" || stop "commit failed"
  bash scripts/exemption-diff.sh $BASE | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "exemption-diff against $BASE"
  git log --oneline -1; git push -q -u origin $BR || stop "push failed"; sha=$(git rev-parse HEAD)
  BODY=$(cat <<'MD'
<!-- claude-projects-attribution -->
_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_

## WP6: one write path for workflow state (F-049); lint exemptions as a governed exception (F-050). No Azure change

Rule (WP6-LL-001 L8): workflow state must have a single write path. Persisted state and in-memory state may not be maintained separately.

| File | Change |
|---|---|
| `scripts/lib/step-state.sh` | `state_init FILE absent/new/resume`, `state_set KEY VALUE` (atomic write + set and export in the shell + re-read check), `state_load` (KEY=value lines only, never executed), `state_has` |
| `scripts/tests/step-state.test.sh` | 22 cases incl. a replay of the two Step 6 stops (`S6_RUN1`, `S6_MERGE`) |
| `scripts/state-lint.sh`, `scripts/tests/state-lint.test.sh` | Fails any step script that names the old state-file variable, a home `.env` path outside `state_init`, or the helper internals; 10 closed records exempt by name (cap 10); 13 direct-access forms planted and refused |
| `.github/workflows/terraform-ci.yml` | Two selftest steps (state lint + tests; exemption-diff + test); selftest checkout with full history |
| `scripts/steps/wp6-step6.sh` | v3: all state through the helper |
| `scripts/steps/wp6-step6s.sh` | This step script (uses the helper) |
| `docs/validation/lint-exemptions.tsv`, `scripts/lookup-lint.sh`, `scripts/state-lint.sh` | Both lints read their exemptions from one file (31 rows, all citing F-050) |
| `scripts/register-check.sh`, `scripts/tests/register-check.test.sh` | Every exemption row cites an accepted finding whose boundary declares the count, both ways (6 new cases) |
| `scripts/exemption-diff.sh`, `scripts/tests/exemption-diff.test.sh` | Against the PR base: a new exemption needs a new register row; no count raised on an existing finding; no edit to an exempt file (10 cases) |
| `evidence/findings-register.tsv` | F-049 closed; F-050 accepted, review 2027-03-08 (50 rows) |
| `evidence/lessons-learned/WP6-LL-001-VACUOUS-PASS.md` | Amendment 2 (L8) |
| `docs/validation/wp6/README.md` | Step 6 control section |

The workflow change makes every stack plan; each must show "No changes". Merge applies nothing (compare only).

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF
MD
)
  url=$(gh pr create -R $R --base main --head $BR --title "chore(wp6): one write path for workflow state (F-049); governed lint exemptions (F-050)" --body "$BODY")
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || stop "PR not created ($url)"; echo "PR #$n $url"
  state_init "$HOME/wp6-s6s.env" new || stop "cannot create the state file"; st S6S_PR "$n"; st S6S_HEAD "$sha"
  ciandval "$S6S_PR" "$S6S_HEAD"
  echo "STEP6S_PR_DONE: PR #$S6S_PR; 5 plans No changes; selftest lines present; v2 Step 6 script refused by the lint; platform and wp5 validators PASS on the branch. Not merged."
  ;;
merge)
  echo "== 0 preconditions"
  state_init "$HOME/wp6-s6s.env" resume || stop "no state file: run pr first"
  state_has S6S_VAL_OK && ! state_has S6S_MERGE || stop "pr not done, or already merged"
  pre
  p=$(gh api "repos/$R/pulls/$S6S_PR")
  [ "$(jq -r .state <<<"$p")" = open ] && [ "$(jq -r .head.sha <<<"$p")" = "$S6S_HEAD" ] || stop "PR #$S6S_PR not open at the reviewed head"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$S6S_PR" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  [ "$ms" = clean ] || stop "PR #$S6S_PR mergeable_state=$ms"
  echo "== 1 merge (squash)"
  gh pr merge $S6S_PR -R $R --squash --delete-branch --match-head-commit "$S6S_HEAD" > /dev/null || stop "merge failed"
  git switch -q main && git pull -q --ff-only || stop "cannot update main"; M=$(git rev-parse HEAD); git log --oneline -1
  git branch -q -D $BR 2>/dev/null || true
  git diff --quiet "$S6S_HEAD" "$M" || stop "main tree differs from the reviewed PR head"
  st S6S_MERGE "$M"
  echo "== 2 push run: APPROVE production 4 times (10, 20, 30, 40: compare only)"
  run=$(runof "$S6S_MERGE" push terraform-ci.yml); [ -n "$run" ] || stop "no push run"
  echo "run=$run"; st S6S_PUSH_RUN "$run"
  watch "$S6S_PUSH_RUN" || stop "push run failed. Do not re-run; paste this"
  ap=$(gh api "repos/$R/actions/runs/$S6S_PUSH_RUN/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("apply (")) | "\(.name)=\(([.steps[] | select(.name=="Plan on main and compare with the reviewed plan") | .conclusion] | first) // "-")/\(([.steps[] | select(.name=="Apply the compared plan") | .conclusion] | first) // "-")"] | sort | join(" ")')
  echo "  $ap"
  [ "$ap" = "apply (10-management)=success/skipped apply (20-alz-core)=success/skipped apply (30-connectivity)=success/skipped apply (40-landing-zones)=success/skipped" ] || stop "applies not compare-only: $ap"
  echo "== 3 state lint and platform-validate on main"
  bash scripts/state-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "state lint fails on main"
  val platform main || stop "platform-validate did not PASS on main. Paste this"
  st S6S_DONE "$(date -u +%FT%TZ)"
  echo "STEP6S_DONE: PR #$S6S_PR merged (${S6S_MERGE:0:7}); applies compare-only; state lint and platform-validate PASS on main; F-049 closed. Next: wp6-step6.sh merge (v3) finishes the Step 6 read-back."
  ;;
*) stop "usage: bash wp6-step6s.sh pr|merge";;
esac
