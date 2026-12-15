#!/usr/bin/env bash
# WP6 Step 5e: F-047 controls (owner decision 2026-12-15: before stack 40). One implementation of the shared Azure lookups
# (scripts/lib/az-lookups.sh) with a unit test, a lint that fails copies (scripts/lookup-lint.sh) with a self-test, both in
# CI selftest; platform-validate uses the helpers (P1/P2 unreadable = OPEN); .alzlib/ ignored; WP6-LL-001 Amendment 1;
# F-047 closed. No Terraform change, no Azure change. Package: ~/wp6-step5e-pkg/{wp6-step5e.sh,files/,files.sha256}.
#   pr      branch, files, local checks, PR, CI (workflow change: all 4 stacks plan, each "No changes"; selftest lines),
#           both validators on the branch (they run the new helpers live: P1, P2, P25).
#   update  commits a reviewed correction to the open PR.
#   merge   merge; YOU approve production 3 times (10, 20, 30: compare clean, apply skipped); platform-validate on main.
# Run from ~/src/azure-enterprise-landing-zone. Elevation must be OFF. This script is not a closed record: it uses the
# helpers itself (lookup-lint scans it).
# Files (PR, 12): created scripts/lib/az-lookups.sh, scripts/lookup-lint.sh, scripts/tests/az-lookups.test.sh,
#   scripts/tests/lookup-lint.test.sh, scripts/steps/wp6-step5e.sh; modified .github/workflows/terraform-ci.yml (1 selftest
#   step), .gitignore, scripts/platform-validate.sh, scripts/steps/wp6-step5f1.sh (v2 that ran), evidence/findings-register.tsv
#   (F-047 closed), evidence/lessons-learned/WP6-LL-001-VACUOUS-PASS.md (Amendment 1), docs/validation/wp6/README.md (Step 5e).
#   Deleted: none.
# Local: ~/wp6-s5e.env, ~/wp6-s5e-{platform,wp5}-{branch,main}.txt, ~/wp6-step5e.txt (this output).
# Azure: reads only (plans, compare-only applies, validators, validate-only probes). GitHub: 1 branch, 1 PR, 1 merge.
# Rollback: before merge close the PR and delete the branch; after merge revert by PR. Nothing in Azure.
# Security: every output line is masked for GUIDs, emails and phone numbers at the outermost pipe (F-026, F-035).
set -uo pipefail
if [ -z "${WP6_S5E_INNER:-}" ]; then
  WP6_S5E_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step5e.txt"
  exit "${PIPESTATUS[0]}"
fi
R=cyberpac38/azure-enterprise-landing-zone; BR=feat/wp6-step5e-f047-controls; BASE=91b3799
PKG=$(cd "$(dirname "$0")" && pwd); MODE=${1:-}; NREG=48; ENVF=$HOME/wp6-s5e.env
FILES=".github/workflows/terraform-ci.yml .gitignore docs/validation/wp6/README.md evidence/findings-register.tsv evidence/lessons-learned/WP6-LL-001-VACUOUS-PASS.md scripts/lib/az-lookups.sh scripts/lookup-lint.sh scripts/platform-validate.sh scripts/steps/wp6-step5e.sh scripts/steps/wp6-step5f1.sh scripts/tests/az-lookups.test.sh scripts/tests/lookup-lint.test.sh"
NC='No changes. Your infrastructure matches the configuration.'
SELFTEST=("PASS  register: $NREG findings (10 accepted, 32 closed, 6 planned)" "PASS  step-lint: 17 step scripts" "PASS  lookup-lint: __NLINT__ scripts, 8 rules"
  "PASS  lookup-lint self-test: 8 rules each refused" "PASS  az-lookups self-test: 26 cases" "PASS  ci-names self-test")
AID=anthropic.com  # split so that this tracked file holds no email address (P15c)
TRAILER="Co-Authored-By: Claude Opus 5.5 <noreply@${AID}>
Claude-Session: https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF"
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 120 az "$@" < /dev/null; }
# shared lookups from the package copy (identical to the PR's file; main has no copy before this PR merges)
. "$PKG/files/scripts/lib/az-lookups.sh" || { echo "STOP: helper missing in package"; exit 1; }
noesc(){ sed -E $'s/\x1b\\[[0-9;?]*[ -/]*[@-~]//g; s/\x1b//g'; }
fetchlog(){ local i e; e=$(mktemp)
  for i in 1 2 3 4 5 6; do
    if gh api --allow-escape-sequences "repos/$R/actions/jobs/$1/logs" 2> "$e" | noesc > "$2" && [ -s "$2" ]; then rm -f "$e"; return 0; fi
    sleep 10; done
  echo "    log fetch for job $1 failed: $(head -c 200 "$e")"; rm -f "$e"; return 1; }
pre(){
  [ -f stacks/20-alz-core/main.tf ] || stop "run from the repository root"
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
val(){ # $1 platform|wp5, $2 label -> ~/wp6-s5e-$1-$2.txt; returns the validator exit code
  local out="$HOME/wp6-s5e-$1-$2.txt"; bash "scripts/$1-validate.sh" > "$out" 2>&1; local rc=$?
  grep -vE '^(  )?PASS' "$out" | sed 's/^/  /'
  grep -E '^(  )?PASS  (P1 |P2 |P25 |W0)' "$out" | sed 's/^/  /'
  echo "  $(grep -cE '^(  )?PASS' "$out") PASS lines; full output: $out"; return $rc; }
local_checks(){
  for f in scripts/*.sh scripts/lib/*.sh scripts/tests/*.sh scripts/steps/*.sh; do bash -n "$f" || stop "syntax: $f"; done
  local l; l=$(bash scripts/register-check.sh); echo "  $l"; grep -q "^PASS  register: $NREG findings" <<<"$l" || stop "register check"
  bash scripts/tests/register-check.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "register self-test"
  l=$(REGISTER_LEADTIME_DAYS=21 bash scripts/register-check.sh) || stop "lead-time check fails today: $l"; echo "  lead time 21 d: ${l:0:60}..."
  bash scripts/step-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step lint"
  bash scripts/tests/step-lint.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step-lint self-test"
  bash scripts/rehearsal-check.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "rehearsal check"
  bash scripts/tests/ci-names.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "ci-names self-test"
  bash scripts/lookup-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "lookup lint"
  bash scripts/tests/lookup-lint.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "lookup-lint self-test"
  bash scripts/tests/az-lookups.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "az-lookups self-test"
  echo "  live helper reads (values not printed where they are IDs):"
  local tid sub2 p1 p2; tid=$(az account show --query tenantId -o tsv); sub2=$(lz_sub_by_name sub-lz-online-prod-001) || stop "lz_sub_by_name found no single subscription 2"
  p1=$(lz_mg_parent mg-platform); p2=$(lz_sub_parent "$sub2" "$tid" mg-online)
  echo "    lz_mg_parent mg-platform=$p1 (expect mg-alz); lz_sub_parent subscription 2=$p2 (expect mg-online); lz_mg_names count=$(wc -w <<<"$(lz_mg_names "$tid")") (expect 11)"
  [ "$p1" = mg-alz ] && [ "$p2" = mg-online ] && [ "$(wc -w <<<"$(lz_mg_names "$tid")")" = 11 ] || stop "live helper reads not as expected"; }
ciandval(){ # $1 PR, $2 head: CI evidence, then both validators on the branch
  local n=$1 sha=$2 run f bad=0 j st r1 r2 ms t nl
  echo "== 3 CI on ${sha:0:7} (workflow changed: all stacks plan)"
  run=$(runof "$sha" pull_request terraform-ci.yml); [ -n "$run" ] || stop "no terraform-ci run; PR #$n left open"
  echo "terraform-ci run=$run"; watch "$run" || stop "terraform-ci failed; PR #$n left open"
  nl=$(bash scripts/lookup-lint.sh | grep -oE '^PASS  lookup-lint: [0-9]+' | grep -oE '[0-9]+$')
  f=$(mktemp)
  j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="selftest") | .id')
  if fetchlog "$j" "$f"; then
    for t in "${SELFTEST[@]}"; do t=${t/__NLINT__/$nl}
      grep -qF "$t" "$f" && echo "  selftest: $t" || { echo "  selftest: NOT FOUND: $t"; bad=1; }; done
  else bad=1; fi
  for st in 00-bootstrap 10-management 20-alz-core 30-connectivity; do
    j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq ".jobs[] | select(.name==\"plan ($st)\") | .id")
    [ -n "$j" ] || { echo "  plan ($st): not run"; bad=1; continue; }
    fetchlog "$j" "$f" && grep -qF "$NC" "$f" && echo "  plan ($st): No changes" || { echo "  plan ($st): 'No changes.' not found"; bad=1; }
  done; rm -f "$f"; [ $bad = 0 ] || stop "CI evidence incomplete; PR #$n left open"
  echo "== 4 validators on the branch (helpers run live in P1, P2, P25; about 35 minutes)"
  val platform branch; r1=$?; echo "  platform-validate exit=$r1 (expect 0)"
  val wp5 branch; r2=$?; echo "  wp5-validate exit=$r2 (expect 0: no Azure change)"
  printf 'S5E_PR=%s\nS5E_HEAD=%s\nS5E_PR_RUN=%s\n' "$n" "$sha" "$run" > "$ENVF"
  [ $r1 = 0 ] && [ $r2 = 0 ] || stop "validator exit platform=$r1 wp5=$r2; PR #$n left open. Do not merge; paste this"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$n" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  echo "mergeable_state: $ms (expect clean)"; }
copyfiles(){ for f in $FILES; do mkdir -p "$(dirname "$f")"; cp "$PKG/files/$f" "$f"; done
  chmod +x scripts/lookup-lint.sh scripts/tests/lookup-lint.test.sh scripts/tests/az-lookups.test.sh scripts/steps/wp6-step5e.sh scripts/steps/wp6-step5f1.sh; }

case "$MODE" in
pr)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  cmp -s "$PKG/wp6-step5e.sh" "$PKG/files/scripts/steps/wp6-step5e.sh" || stop "package script differs from its repository copy"
  [ ! -f "$ENVF" ] || stop "$ENVF exists: pr already ran (paste it)"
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
  git commit -q -m "chore(wp6): Step 5e: shared Azure lookups, lookup lint and helper tests; close F-047" \
    -m "Step 5 found the same Azure lookups copied into several scripts, and the copies drifted (weaker parent lookup, whole-log error search, re-plan without variables, empty read reported as a wrong parent, unreadable permissions read as elevation off). scripts/lib/az-lookups.sh is now the one implementation (retried reads; unreadable reported OPEN); scripts/lookup-lint.sh fails copies outside it (closed records exempt by name); both have tests in CI selftest. platform-validate uses the helpers. .alzlib/ ignored. WP6-LL-001 Amendment 1. F-047 closed." \
    -m "$TRAILER" || stop "commit failed"
  git log --oneline -1; git push -q -u origin $BR || stop "push failed"; sha=$(git rev-parse HEAD)
  BODY=$(cat <<'MD'
<!-- claude-projects-attribution -->
_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_

## WP6 Step 5e: shared Azure lookups and lookup lint; close F-047 (no Azure change)

| File | Change |
|---|---|
| `scripts/lib/az-lookups.sh` | One implementation of subscription by name, subscription parent, management-group parent and list, elevation state, Terraform variables, Terraform error blocks. Reads retried; an unreadable value is `unreadable` (callers report OPEN) |
| `scripts/tests/az-lookups.test.sh` | 26 cases with a stubbed az, replaying the Step 5 defects |
| `scripts/lookup-lint.sh`, `scripts/tests/lookup-lint.test.sh` | Fails a copy of any of 8 lookup texts outside the helper; closed records exempt by name; self-test plants every rule and finds the 4 real Step 5 copies |
| `.github/workflows/terraform-ci.yml` | One selftest step: lint, lint self-test, helper test |
| `scripts/platform-validate.sh` | Preconditions, P1, P2, P25 use the helpers; P1/P2 unreadable = OPEN, not FAIL |
| `.gitignore` | `**/.alzlib/` |
| `evidence/findings-register.tsv` | F-047 closed |
| `evidence/lessons-learned/WP6-LL-001-VACUOUS-PASS.md` | Amendment 1 (L5-L7) |
| `docs/validation/wp6/README.md` | Step 5e record |
| `scripts/steps/wp6-step5f1.sh` | The v2 that ran (record) |
| `scripts/steps/wp6-step5e.sh` | This step script (uses the helpers) |

The workflow change makes every stack plan; each must show "No changes". Merge applies nothing (compare only).

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF
MD
)
  url=$(gh pr create -R $R --base main --head $BR --title "chore(wp6): Step 5e: shared Azure lookups and lookup lint; close F-047" --body "$BODY")
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || stop "PR not created ($url)"; echo "PR #$n $url"
  ciandval "$n" "$sha"
  echo "STEP5E_PR_DONE: PR #$n; 4 plans No changes; selftest lines present; live helper reads as expected; platform and wp5 validators PASS on the branch. Not merged."
  ;;
update)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  [ -f "$ENVF" ] || stop "$ENVF missing"; . "$ENVF"
  pre
  git switch -q $BR || stop "cannot switch to $BR"
  [ "$(git rev-parse HEAD)" = "$S5E_HEAD" ] && [ "$(gh api repos/$R/pulls/$S5E_PR --jq '"\(.state) \(.head.sha)"')" = "open $S5E_HEAD" ] || stop "PR #$S5E_PR not at the last reviewed head"
  copyfiles; local_checks
  git add $FILES; ch=$(git diff --cached --name-only | paste -sd' '); [ -n "$ch" ] || stop "no change to commit"
  echo "  changed: $ch"
  git commit -q -m "fix(wp6): Step 5e package correction" -m "$TRAILER" || stop "commit failed"
  git push -q || stop "push failed"; sha=$(git rev-parse HEAD)
  ciandval "$S5E_PR" "$sha"
  echo "STEP5E_UPDATE_DONE: PR #$S5E_PR at ${sha:0:7}; validators PASS on the branch. Not merged."
  ;;
merge)
  echo "== 0 preconditions"
  [ -f "$ENVF" ] || stop "$ENVF missing"; . "$ENVF"; [ -n "${S5E_PR_RUN:-}" ] && [ -z "${S5E_MERGE:-}" ] || stop "pr not done, or already merged"
  pre
  p=$(gh api "repos/$R/pulls/$S5E_PR")
  [ "$(jq -r .state <<<"$p")" = open ] && [ "$(jq -r .head.sha <<<"$p")" = "$S5E_HEAD" ] || stop "PR #$S5E_PR not open at the reviewed head"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$S5E_PR" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  [ "$ms" = clean ] || stop "PR #$S5E_PR mergeable_state=$ms"
  echo "== 1 merge (squash)"
  gh pr merge $S5E_PR -R $R --squash --delete-branch --match-head-commit "$S5E_HEAD" > /dev/null || stop "merge failed"
  git switch -q main && git pull -q --ff-only || stop "cannot update main"; M=$(git rev-parse HEAD); git log --oneline -1
  git branch -q -D $BR 2>/dev/null || true
  git diff --quiet "$S5E_HEAD" "$M" || stop "main tree differs from the reviewed PR head"
  echo "== 2 push run: APPROVE production for 10-management, 20-alz-core, 30-connectivity in the browser (compare only)"
  run=$(runof "$M" push terraform-ci.yml); [ -n "$run" ] || stop "no push run"
  echo "run=$run"; watch "$run" || stop "push run failed. Do not re-run; paste this"
  ap=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("apply (")) | "\(.name)=\(([.steps[] | select(.name=="Plan on main and compare with the reviewed plan") | .conclusion] | first) // "-")/\(([.steps[] | select(.name=="Apply the compared plan") | .conclusion] | first) // "-")"] | sort | join(" ")')
  echo "  $ap"
  [ "$ap" = "apply (10-management)=success/skipped apply (20-alz-core)=success/skipped apply (30-connectivity)=success/skipped" ] || stop "applies not compare-only: $ap"
  printf 'S5E_MERGE=%s\nS5E_PUSH_RUN=%s\n' "${M:0:7}" "$run" >> "$ENVF"
  echo "== 3 platform-validate.sh on main"
  val platform main || stop "platform-validate did not PASS on main. Paste this"
  bash scripts/lookup-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "lookup lint fails on main"
  echo "STEP5E_DONE: PR #$S5E_PR merged (${M:0:7}); applies compare-only; platform-validate PASS on main; lookup lint PASS on main; F-047 closed."
  ;;
*) stop "usage: bash wp6-step5e.sh pr|update|merge";;
esac
