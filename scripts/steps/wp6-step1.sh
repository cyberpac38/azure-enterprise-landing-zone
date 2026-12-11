#!/usr/bin/env bash
# WP6 Step 1: governance carry-forward (owner decisions 2026-12-11: DP9-DP12 A, N1-N11, F-039 72 h liveness).
# No Terraform, no Azure change. Package: ~/wp6-step1-pkg/{wp6-step1.sh,files/,files.sha256}.
#   bash ~/wp6-step1-pkg/wp6-step1.sh pr;     echo "exit=$?"  branch, files, W3 snapshot, local checks, PR, CI (workflow
#                                                             change: all 4 stacks plan, each must say "No changes"),
#                                                             platform-validate.sh and wp5-validate.sh on the branch. Not merged.
#   bash ~/wp6-step1-pkg/wp6-step1.sh update; echo "exit=$?"  commits a reviewed correction to the open PR; CI and validators again.
#   bash ~/wp6-step1-pkg/wp6-step1.sh merge;  echo "exit=$?"  merge; YOU approve production 3 times (10, 20, 30: compare
#                                                             clean, apply skipped); one register-daily dispatch (both
#                                                             steps); platform-validate.sh on main.
# Run from ~/src/azure-enterprise-landing-zone. Elevation must be OFF.
# Files (PR, 21): created scripts/step-lint.sh, scripts/tests/step-lint.test.sh, scripts/w3-snapshot.sh,
#   scripts/steps/wp6-step{0,0b,0c,1}.sh, docs/validation/wp6/{README,inherited-obligations,plan,step0-evidence,
#   dp2-analysis}.md, docs/validation/wp5/w3-snapshot.tsv (generated here from GitHub, public run data); modified
#   evidence/findings-register.tsv (40 rows), scripts/platform-validate.sh (P14, P16b, P23), scripts/register-check.sh
#   (lead time), scripts/tests/register-check.test.sh, .github/workflows/terraform-ci.yml (1 selftest step),
#   .github/workflows/register-daily.yml (lead-time step, comments), docs/adr/0004-ci-logs-are-public-artifacts.md
#   (Amendment 1), docs/architecture/architecture-decision-log.md. Deleted: none.
# Local: ~/wp6-s1.env, ~/wp6-s1-{platform,wp5}-{branch,main}.txt, ~/wp6-step1.txt (this output).
# Azure: reads only (plans, compare-only applies, validators). GitHub: 1 branch, 1 PR, 1 merge, 1 workflow dispatch.
# Rollback: before merge close the PR and delete the branch; after merge revert the merge commit by PR. Nothing in Azure.
# Security: every output line is masked for GUIDs, emails and phone numbers at the outermost pipe (F-026, F-035).
set -uo pipefail
if [ -z "${WP6_S1_INNER:-}" ]; then
  WP6_S1_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step1.txt"
  exit "${PIPESTATUS[0]}"
fi
R=cyberpac38/azure-enterprise-landing-zone; BR=feat/wp6-step1-governance; BASE=2f257d3
PKG=$(cd "$(dirname "$0")" && pwd); MODE=${1:-}; NREG=40; SNAP=docs/validation/wp5/w3-snapshot.tsv
FILES=".github/workflows/register-daily.yml .github/workflows/terraform-ci.yml docs/adr/0004-ci-logs-are-public-artifacts.md docs/architecture/architecture-decision-log.md docs/validation/wp6/README.md docs/validation/wp6/dp2-analysis.md docs/validation/wp6/inherited-obligations.md docs/validation/wp6/plan.md docs/validation/wp6/step0-evidence.md evidence/findings-register.tsv scripts/platform-validate.sh scripts/register-check.sh scripts/step-lint.sh scripts/steps/wp6-step0.sh scripts/steps/wp6-step0b.sh scripts/steps/wp6-step0c.sh scripts/steps/wp6-step1.sh scripts/tests/register-check.test.sh scripts/tests/step-lint.test.sh scripts/w3-snapshot.sh"
NC='No changes. Your infrastructure matches the configuration.'
AID=anthropic.com  # split so that this tracked file holds no email address (P15c)
TRAILER="Co-Authored-By: Claude Opus 5.5 <noreply@${AID}>
Claude-Session: https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF"
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 120 az "$@" < /dev/null; }
noesc(){ sed -E $'s/\x1b\\[[0-9;?]*[ -/]*[@-~]//g; s/\x1b//g'; }
fetchlog(){ local i e; e=$(mktemp)
  for i in 1 2 3 4 5 6; do
    if gh api --allow-escape-sequences "repos/$R/actions/jobs/$1/logs" 2> "$e" | noesc > "$2" && [ -s "$2" ]; then rm -f "$e"; return 0; fi
    sleep 10; done
  echo "    log fetch for job $1 failed: $(head -c 200 "$e")"; rm -f "$e"; return 1; }
pre(){
  [ -f stacks/20-alz-core/main.tf ] || stop "run from the repository root"
  local u; u=$(git status --porcelain); [ -z "$u" ] || stop "working tree not clean: $u"
  [ "$(gh api repos/$R/rulesets/28234009 --jq '.bypass_actors | length')" = 0 ] || stop "ruleset has bypass actors"
  local e; e=$(mktemp); az account show > /dev/null 2>&1 || stop "not signed in (az login)"
  perm=$(az rest --method get --url "/providers/Microsoft.Management/managementGroups/mg-alz/providers/Microsoft.Authorization/permissions?api-version=2022-04-01" -o json 2> "$e") || { cat "$e"; stop "cannot read permissions"; }; rm -f "$e"
  jq -e '[.value[].actions[]] | any(. == "*" or . == "Microsoft.Authorization/*" or . == "Microsoft.Authorization/roleAssignments/write")' <<<"$perm" > /dev/null && stop "elevation is on; turn it off"
  echo "  elevation off; ruleset has no bypass actors; tree clean"; }
runof(){ local r=""; for _ in $(seq 1 ${4:-36}); do
    r=$(gh api "repos/$R/actions/runs?head_sha=$1&event=$2&per_page=20" --jq ".workflow_runs[] | select(.path==\".github/workflows/$3\") | .id" | head -1 || true)
    [ -n "$r" ] && break; sleep 5; done; echo "$r"; }
watch(){ gh run watch "$1" -R $R --interval 15 --exit-status > /dev/null; local rc=$?
  gh api "repos/$R/actions/runs/$1/jobs?per_page=100" --jq '.jobs[] | "  \(.name) | \(.conclusion)"'; return $rc; }
val(){ # $1 platform|wp5, $2 label -> ~/wp6-s1-$1-$2.txt; returns the validator exit code
  local out="$HOME/wp6-s1-$1-$2.txt"; bash "scripts/$1-validate.sh" > "$out" 2>&1; local rc=$?
  grep -vE '^(  )?PASS' "$out" | sed 's/^/  /'
  grep -E '^(  )?PASS  (P16b|P23|P14|W0)' "$out" | sed 's/^/  /'
  echo "  $(grep -cE '^(  )?PASS' "$out") PASS lines; full output: $out"; return $rc; }
local_checks(){
  for f in scripts/*.sh scripts/tests/*.sh scripts/steps/*.sh; do bash -n "$f" || stop "syntax: $f"; done
  local l; l=$(bash scripts/register-check.sh); echo "  $l"; grep -q "^PASS  register: $NREG findings" <<<"$l" || stop "register check"
  bash scripts/tests/register-check.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "register self-test"
  l=$(REGISTER_LEADTIME_DAYS=21 bash scripts/register-check.sh) || stop "lead-time check fails today: $l"; echo "  lead time 21 d: ${l:0:60}..."
  bash scripts/step-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step lint"
  bash scripts/tests/step-lint.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step-lint self-test"; }
ciandval(){ # $1 PR, $2 head: CI evidence, then both validators on the branch
  local n=$1 sha=$2 run f bad=0 j st r1 r2 ms
  echo "== 3 CI on ${sha:0:7} (workflow changed: all stacks plan)"
  run=$(runof "$sha" pull_request terraform-ci.yml); [ -n "$run" ] || stop "no terraform-ci run; PR #$n left open"
  echo "terraform-ci run=$run"; watch "$run" || stop "terraform-ci failed; PR #$n left open"
  f=$(mktemp)
  j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="selftest") | .id')
  if fetchlog "$j" "$f"; then
    for t in "PASS  register: $NREG findings" "PASS  register-check self-test: 2 pass cases, 10 failure cases caught" "PASS  step-lint: 4 step scripts" "PASS  step-lint self-test: 1 pass case, 7 failure cases refused"; do
      grep -qF "$t" "$f" && echo "  selftest: $t" || { echo "  selftest: NOT FOUND: $t"; bad=1; }; done
  else bad=1; fi
  for st in 00-bootstrap 10-management 20-alz-core 30-connectivity; do
    j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq ".jobs[] | select(.name==\"plan ($st)\") | .id")
    [ -n "$j" ] || { echo "  plan ($st): not run"; bad=1; continue; }
    fetchlog "$j" "$f" && grep -qF "$NC" "$f" && echo "  plan ($st): No changes" || { echo "  plan ($st): 'No changes.' not found"; bad=1; }
  done; rm -f "$f"; [ $bad = 0 ] || stop "CI evidence incomplete; PR #$n left open"
  echo "== 4 validators on the branch (P15d includes this PR's CI logs; about 15 minutes)"
  val platform branch; r1=$?; echo "  platform-validate exit=$r1 (expect 0)"
  val wp5 branch; r2=$?; echo "  wp5-validate exit=$r2 (expect 0: F-023/F-025 unchanged, no Azure change)"
  printf 'S1_PR=%s\nS1_HEAD=%s\nS1_PR_RUN=%s\n' "$n" "$sha" "$run" > "$HOME/wp6-s1.env"
  [ $r1 = 0 ] && [ $r2 = 0 ] || stop "validator exit platform=$r1 wp5=$r2; PR #$n left open. Do not merge; paste this"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$n" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  echo "mergeable_state: $ms (expect clean)"; }
copyfiles(){ for f in $FILES; do mkdir -p "$(dirname "$f")"; cp "$PKG/files/$f" "$f"; done  # cp keeps an existing file's mode
  chmod +x scripts/step-lint.sh scripts/w3-snapshot.sh scripts/tests/step-lint.test.sh scripts/steps/*.sh; }

case "$MODE" in
pr)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  cmp -s "$PKG/wp6-step1.sh" "$PKG/files/scripts/steps/wp6-step1.sh" || stop "package script differs from its repository copy"
  pre
  git switch -q main && git pull -q --ff-only || stop "cannot update main"
  [ "$(git rev-parse --short=7 HEAD)" = $BASE ] && [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || stop "main moved from $BASE"
  echo "  main $BASE"
  echo "== 1 branch, files, W3 snapshot, local checks"
  git switch -q -c $BR || stop "branch $BR exists"
  copyfiles
  bash scripts/w3-snapshot.sh > "$SNAP" || stop "W3 snapshot: GitHub did not return the 3 runs"
  echo "  $SNAP: $(($(wc -l < "$SNAP") - 1)) job steps of runs $(tail -n +2 "$SNAP" | cut -f1 | sort -u | paste -sd' ')"
  local_checks
  git add $FILES "$SNAP"
  ch=$(git diff --cached --name-only | sort | paste -sd' '); w=$(printf '%s\n' $FILES "$SNAP" | sort | paste -sd' ')
  [ "$ch" = "$w" ] || stop "staged [$ch] != [$w]"
  u=$(git status --porcelain); [ -z "$(grep -v '^[AM] ' <<<"$u")" ] || stop "unexpected changes: $u"
  git diff --cached --stat | sed 's/^/  /'
  echo "== 2 commit, push, PR"
  git commit -q -m "chore(wp6): Step 1 governance: register F-029..F-040, P16b liveness, lead time, step lint, W3 snapshot" \
    -m "WP6 inherited obligations as controls before any Azure change: register rows for N1-N11, DP9 and DP11; platform-validate P16b (register-daily active with a scheduled run in 72 h), P23 (W3 snapshot), P14 covers wp6 docs; register-check lead time (daily only); step-script lint in CI selftest; ADR-0004 Amendment 1 (sixth identifier, created in Step 3)." \
    -m "$TRAILER" || stop "commit failed"
  git log --oneline -1; git push -q -u origin $BR || stop "push failed"; sha=$(git rev-parse HEAD)
  BODY=$(cat <<'MD'
<!-- claude-projects-attribution -->
_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_

## WP6 Step 1: inherited obligations become controls (no Azure change)

| File | Change |
|---|---|
| `evidence/findings-register.tsv` | F-029 to F-040 (N1-N11, DP9, DP11); F-019 says "within about 2 days" |
| `scripts/platform-validate.sh` | P16b: register-daily active and a successful scheduled run within 72 h (F-034, F-039); P23: W3 snapshot (F-040); P14 covers `docs/validation/wp6/` |
| `scripts/register-check.sh`, `scripts/tests/register-check.test.sh` | `REGISTER_LEADTIME_DAYS`: accepted risks due within N days fail; used only by the daily run (DP10) |
| `.github/workflows/register-daily.yml` | Lead-time step (21 days); comments corrected |
| `scripts/step-lint.sh`, `scripts/tests/step-lint.test.sh`, `scripts/steps/` | Step scripts must mask GUIDs, emails and phones at the outer pipe, close stdin, use pipefail (F-035) |
| `.github/workflows/terraform-ci.yml` | One selftest step: the step lint and its self-test |
| `scripts/w3-snapshot.sh`, `docs/validation/wp5/w3-snapshot.tsv` | Snapshot of the job and step data wp5 W3 reads (public run data) |
| `docs/adr/0004-ci-logs-are-public-artifacts.md`, decision log | Amendment 1: sixth identifier secret, created with subscription 2 in Step 3 |
| `docs/validation/wp6/` | Inherited obligations, decisions, Step 0 evidence, DP2 analysis, plan |

The workflow change makes every stack plan; each must show "No changes". Merge applies nothing (compare only).

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF
MD
)
  url=$(gh pr create -R $R --base main --head $BR --title "chore(wp6): Step 1 governance carry-forward (register F-029..F-040, P16b, step lint)" --body "$BODY")
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || stop "PR not created ($url)"; echo "PR #$n $url"
  ciandval "$n" "$sha"
  echo "STEP1_PR_DONE: PR #$n; 4 plans No changes; selftest lines present; platform and wp5 validators PASS on the branch. Not merged."
  ;;
update)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  [ -f "$HOME/wp6-s1.env" ] || stop "~/wp6-s1.env missing"; . "$HOME/wp6-s1.env"
  pre
  git switch -q $BR || stop "cannot switch to $BR"
  [ "$(git rev-parse HEAD)" = "$S1_HEAD" ] && [ "$(gh api repos/$R/pulls/$S1_PR --jq '"\(.state) \(.head.sha)"')" = "open $S1_HEAD" ] || stop "PR #$S1_PR not at the last reviewed head"
  copyfiles; local_checks
  git add $FILES; ch=$(git diff --cached --name-only | paste -sd' '); [ -n "$ch" ] || stop "no change to commit"
  echo "  changed: $ch"
  git commit -q -m "fix(wp6): Step 1 package correction" -m "$TRAILER" || stop "commit failed"
  git push -q || stop "push failed"; sha=$(git rev-parse HEAD)
  ciandval "$S1_PR" "$sha"
  echo "STEP1_UPDATE_DONE: PR #$S1_PR at ${sha:0:7}; validators PASS on the branch. Not merged."
  ;;
merge)
  echo "== 0 preconditions"
  [ -f "$HOME/wp6-s1.env" ] || stop "~/wp6-s1.env missing"; . "$HOME/wp6-s1.env"
  pre
  p=$(gh api "repos/$R/pulls/$S1_PR")
  [ "$(jq -r .state <<<"$p")" = open ] && [ "$(jq -r .head.sha <<<"$p")" = "$S1_HEAD" ] || stop "PR #$S1_PR not open at the reviewed head"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$S1_PR" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  [ "$ms" = clean ] || stop "PR #$S1_PR mergeable_state=$ms"
  echo "== 1 merge (squash)"
  gh pr merge $S1_PR -R $R --squash --delete-branch --match-head-commit "$S1_HEAD" > /dev/null || stop "merge failed"
  git switch -q main && git pull -q --ff-only || stop "cannot update main"; M=$(git rev-parse HEAD); git log --oneline -1
  git branch -q -D $BR 2>/dev/null || true
  git diff --quiet "$S1_HEAD" "$M" || stop "main tree differs from the reviewed PR head"
  echo "== 2 push run: APPROVE production for 10-management, 20-alz-core, 30-connectivity in the browser (compare only)"
  run=$(runof "$M" push terraform-ci.yml); [ -n "$run" ] || stop "no push run"
  echo "run=$run"; watch "$run" || stop "push run failed. Do not re-run; paste this"
  ap=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("apply (")) | "\(.name)=\(([.steps[] | select(.name=="Plan on main and compare with the reviewed plan") | .conclusion] | first) // "-")/\(([.steps[] | select(.name=="Apply the compared plan") | .conclusion] | first) // "-")"] | sort | join(" ")')
  echo "  $ap"
  [ "$ap" = "apply (10-management)=success/skipped apply (20-alz-core)=success/skipped apply (30-connectivity)=success/skipped" ] || stop "applies not compare-only: $ap"
  printf 'S1_MERGE=%s\nS1_PUSH_RUN=%s\n' "${M:0:7}" "$run" >> "$HOME/wp6-s1.env"
  echo "== 3 register-daily dispatch (both steps: register check and 21-day lead time)"
  gh workflow run register-daily.yml -R $R --ref main || stop "dispatch failed"
  d=$(runof "$M" workflow_dispatch register-daily.yml); [ -n "$d" ] || stop "no register-daily run"
  echo "run=$d"; watch "$d" || stop "register-daily failed"
  gh api "repos/$R/actions/runs/$d/jobs" --jq '.jobs[].steps[] | select(.name | test("register|lead time"; "i")) | "  \(.name) | \(.conclusion)"'
  printf 'S1_DISPATCH=%s\n' "$d" >> "$HOME/wp6-s1.env"
  echo "== 4 platform-validate.sh on main"
  val platform main || stop "platform-validate did not PASS on main. Paste this"
  echo "STEP1_DONE: PR #$S1_PR merged (${M:0:7}); applies compare-only; register-daily dispatch green; platform-validate PASS on main."
  ;;
*) stop "usage: bash wp6-step1.sh pr|update|merge";;
esac
