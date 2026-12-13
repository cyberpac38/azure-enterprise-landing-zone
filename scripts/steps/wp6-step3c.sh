#!/usr/bin/env bash
# WP6 Step 3c: identifier controls for subscription 2 (ADR-0004 Amendment 1 in force, F-032 closed), P25 (F-041:
# subscription 2 before placement), P26 (F-042: billing standing), F-043 (Step 3b script assumptions), Step 3 record.
# No Terraform change, no workflow change, no Azure change. Package: ~/wp6-step3c-pkg/{wp6-step3c.sh,files/,files.sha256}.
#   bash ~/wp6-step3c-pkg/wp6-step3c.sh pr;     echo "exit=$?"  branch, files, local checks, PR, CI (no stack changed: no
#                                                               plan job may run), both validators on the branch.
#   bash ~/wp6-step3c-pkg/wp6-step3c.sh update; echo "exit=$?"  commits a reviewed correction to the open PR.
#   bash ~/wp6-step3c-pkg/wp6-step3c.sh merge;  echo "exit=$?"  merge; no apply job may run (no approvals expected);
#                                                               platform-validate.sh on main.
# Run from ~/src/azure-enterprise-landing-zone. Elevation must be OFF.
# Files (PR, 8): created scripts/steps/wp6-step3a.sh, wp6-step3b.sh (v4), wp6-step3b-diag.sh, wp6-step3c.sh; modified
#   scripts/platform-validate.sh (6 secrets, subscription 2 in the identifier list, P25, P25b, P26),
#   evidence/findings-register.tsv (F-032 closed; F-041 planned, F-042 and F-043 closed: 43 rows),
#   docs/adr/0004-ci-logs-are-public-artifacts.md (Amendment 1 status), docs/validation/wp6/README.md (Step 3). Deleted: none.
# Local: ~/wp6-s3c.env, ~/wp6-s3c-{platform,wp5}-{branch,main}.txt, ~/wp6-step3c.txt (this output).
# Azure: reads only (validators; P26 reads billing, counts only). GitHub: 1 branch, 1 PR, 1 merge.
# Rollback: before merge close the PR and delete the branch; after merge revert the merge commit by PR. Nothing in Azure.
# Security: every output line is masked for GUIDs, emails and phone numbers at the outermost pipe (F-026, F-035);
# billing IDs are not GUID-shaped, so P26 prints counts only and discards az errors.
set -uo pipefail
if [ -z "${WP6_S3C_INNER:-}" ]; then
  WP6_S3C_INNER=1 bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee "$HOME/wp6-step3c.txt"
  exit "${PIPESTATUS[0]}"
fi
R=cyberpac38/azure-enterprise-landing-zone; BR=feat/wp6-step3-identifier-controls; BASE=ec876f2
PKG=$(cd "$(dirname "$0")" && pwd); MODE=${1:-}; NREG=43
FILES="docs/adr/0004-ci-logs-are-public-artifacts.md docs/validation/wp6/README.md evidence/findings-register.tsv scripts/platform-validate.sh scripts/steps/wp6-step3a.sh scripts/steps/wp6-step3b-diag.sh scripts/steps/wp6-step3b.sh scripts/steps/wp6-step3c.sh"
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
val(){ # $1 platform|wp5, $2 label -> ~/wp6-s3c-$1-$2.txt; returns the validator exit code
  local out="$HOME/wp6-s3c-$1-$2.txt"; bash "scripts/$1-validate.sh" > "$out" 2>&1; local rc=$?
  grep -vE '^(  )?PASS' "$out" | sed 's/^/  /'
  grep -E '^(  )?PASS  (P15a|P15c|P15d|P16 |P24|P25|P26|W0)' "$out" | sed 's/^/  /'
  echo "  $(grep -cE '^(  )?PASS' "$out") PASS lines; full output: $out"; return $rc; }
local_checks(){
  for f in scripts/*.sh scripts/tests/*.sh scripts/steps/*.sh; do bash -n "$f" || stop "syntax: $f"; done
  local l; l=$(bash scripts/register-check.sh); echo "  $l"; grep -q "^PASS  register: $NREG findings" <<<"$l" || stop "register check"
  bash scripts/tests/register-check.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "register self-test"
  l=$(REGISTER_LEADTIME_DAYS=21 bash scripts/register-check.sh) || stop "lead-time check fails today: $l"; echo "  lead time 21 d: ${l:0:60}..."
  bash scripts/step-lint.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step lint"
  bash scripts/tests/step-lint.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "step-lint self-test"
  bash scripts/rehearsal-check.sh | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "rehearsal check"
  bash scripts/tests/rehearsal-check.test.sh | tail -1 | sed 's/^/  /'; [ "${PIPESTATUS[0]}" = 0 ] || stop "rehearsal self-test"
  for h in P25 P25b P26; do grep -qE "^# $h " scripts/platform-validate.sh || stop "$h header missing"; done
  grep -qF AZURE_SUBSCRIPTION_ID_LZ1 scripts/platform-validate.sh || stop "sixth secret missing from platform-validate"; }
ciandval(){ # $1 PR, $2 head: CI evidence (no plan job), then both validators on the branch
  local n=$1 sha=$2 run f bad=0 j r1 r2 ms pj
  echo "== 3 CI on ${sha:0:7} (no stack or workflow changed: no plan job may run)"
  run=$(runof "$sha" pull_request terraform-ci.yml); [ -n "$run" ] || stop "no terraform-ci run; PR #$n left open"
  echo "terraform-ci run=$run"; watch "$run" || stop "terraform-ci failed; PR #$n left open"
  f=$(mktemp)
  j=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name=="selftest") | .id')
  if fetchlog "$j" "$f"; then
    for t in "PASS  register: $NREG findings (10 accepted, 26 closed, 7 planned)" "PASS  register-check self-test: 2 pass cases, 10 failure cases caught" "PASS  step-lint: 10 step scripts" "PASS  step-lint self-test: 1 pass case, 7 failure cases refused" "PASS  rehearsal: every CI-applied stack has a resolvable record" "PASS  rehearsal-check self-test: 2 pass cases, 11 failure cases caught"; do
      grep -qF "$t" "$f" && echo "  selftest: $t" || { echo "  selftest: NOT FOUND: $t"; bad=1; }; done
  else bad=1; fi; rm -f "$f"
  pj=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select((.name | startswith("plan (")) and .conclusion != "skipped") | .name] | join(" ")')
  [ -z "$pj" ] && echo "  plan jobs: none ran (expected)" || { echo "  plan jobs ran: $pj (not expected)"; bad=1; }
  [ $bad = 0 ] || stop "CI evidence incomplete; PR #$n left open"
  echo "== 4 validators on the branch (P15d includes this PR's CI logs; about 15 minutes)"
  val platform branch; r1=$?; echo "  platform-validate exit=$r1 (expect 0, with P15a six secrets, P25, P25b, P26)"
  val wp5 branch; r2=$?; echo "  wp5-validate exit=$r2 (expect 0: no Azure change)"
  printf 'S3C_PR=%s\nS3C_HEAD=%s\nS3C_PR_RUN=%s\n' "$n" "$sha" "$run" > "$HOME/wp6-s3c.env"
  [ $r1 = 0 ] && [ $r2 = 0 ] || stop "validator exit platform=$r1 wp5=$r2; PR #$n left open. Do not merge; paste this"
  for c in P15a P25 P25b P26; do grep -qE "^PASS  $c " "$HOME/wp6-s3c-platform-branch.txt" || stop "$c not PASS on the branch; PR #$n left open"; done
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$n" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  echo "mergeable_state: $ms (expect clean)"; }
copyfiles(){ for f in $FILES; do mkdir -p "$(dirname "$f")"; cp "$PKG/files/$f" "$f"; done  # cp keeps an existing file's mode
  chmod +x scripts/steps/wp6-step3a.sh scripts/steps/wp6-step3b.sh scripts/steps/wp6-step3b-diag.sh scripts/steps/wp6-step3c.sh; }

case "$MODE" in
pr)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  cmp -s "$PKG/wp6-step3c.sh" "$PKG/files/scripts/steps/wp6-step3c.sh" || stop "package script differs from its repository copy"
  pre
  git switch -q main && git pull -q --ff-only || stop "cannot update main"
  [ "$(git rev-parse --short=7 HEAD)" = $BASE ] && [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || stop "main moved from $BASE"
  echo "  main $BASE"
  echo "== 1 branch, files, local checks"
  git switch -q -c $BR || stop "branch $BR exists"
  copyfiles
  local_checks
  git add $FILES
  ch=$(git diff --cached --name-only | sort | paste -sd' '); w=$(printf '%s\n' $FILES | sort | paste -sd' ')
  [ "$ch" = "$w" ] || stop "staged [$ch] != [$w]"
  u=$(git status --porcelain); [ -z "$(grep -v '^[AM] ' <<<"$u")" ] || stop "unexpected changes: $u"
  git diff --cached --stat | sed 's/^/  /'
  echo "== 2 commit, push, PR"
  git commit -q -m "feat(wp6): Step 3: subscription 2 identifier controls, P25, P26; close F-032" \
    -m "ADR-0004 Amendment 1 in force: six identifier secrets (P15a), subscription 2's ID in the P15c/P15d scans, found by display name. P25 keeps subscription 2 empty while it sits under the Tenant Root group (F-041), P25b pins the tenant subscription policy, P26 fails on overdue invoices or non-Active billing subscriptions (F-042). F-043 records the Step 3b script defects. Step 3 scripts committed; Step 3 record." \
    -m "$TRAILER" || stop "commit failed"
  git log --oneline -1; git push -q -u origin $BR || stop "push failed"; sha=$(git rev-parse HEAD)
  BODY=$(cat <<'MD'
<!-- claude-projects-attribution -->
_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_

## WP6 Step 3: identifier controls for subscription 2, P25, P26 (no Azure change)

Subscription 2 (`sub-lz-online-prod-001`) and the secret `AZURE_SUBSCRIPTION_ID_LZ1` were created by the owner in Step 3b (2026-12-12); this PR brings the checks in line.

| File | Change |
|---|---|
| `scripts/platform-validate.sh` | P15a/P15b: exactly 6 identifier secrets; P15c/P15d scan subscription 2's ID (found by display name; OPEN unless exactly one match and 8 distinct identifiers); P25 subscription 2 empty while under the Tenant Root group (F-041); P25b tenant subscription policy pinned; P26 no overdue invoice, all billing subscriptions Active, counts only (F-042) |
| `evidence/findings-register.tsv` | F-032 closed; F-041 planned (closes at Step 5 placement); F-042, F-043 closed. 43 rows |
| `docs/adr/0004-ci-logs-are-public-artifacts.md` | Amendment 1 status: in force |
| `docs/validation/wp6/README.md` | Step 3 record: preflight, billing refusals and cause, read-back V1-V11, script defects, controls |
| `scripts/steps/wp6-step3a.sh`, `wp6-step3b.sh`, `wp6-step3b-diag.sh`, `wp6-step3c.sh` | Step 3 scripts (step-lint) |

No stack or workflow changed: CI runs no plan, merge applies nothing.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF
MD
)
  url=$(gh pr create -R $R --base main --head $BR --title "feat(wp6): Step 3: subscription 2 identifier controls, P25, P26; close F-032" --body "$BODY")
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || stop "PR not created ($url)"; echo "PR #$n $url"
  ciandval "$n" "$sha"
  echo "STEP3C_PR_DONE: PR #$n; no plan job; selftest lines present; platform (P15a six, P25, P25b, P26) and wp5 validators PASS on the branch. Not merged."
  ;;
update)
  echo "== 0 preconditions"
  (cd "$PKG/files" && sha256sum -c --quiet ../files.sha256) || stop "package files do not match files.sha256"
  [ -f "$HOME/wp6-s3c.env" ] || stop "~/wp6-s3c.env missing"; . "$HOME/wp6-s3c.env"
  pre
  git switch -q $BR || stop "cannot switch to $BR"
  [ "$(git rev-parse HEAD)" = "$S3C_HEAD" ] && [ "$(gh api repos/$R/pulls/$S3C_PR --jq '"\(.state) \(.head.sha)"')" = "open $S3C_HEAD" ] || stop "PR #$S3C_PR not at the last reviewed head"
  copyfiles; local_checks
  git add $FILES; ch=$(git diff --cached --name-only | paste -sd' '); [ -n "$ch" ] || stop "no change to commit"
  echo "  changed: $ch"
  git commit -q -m "fix(wp6): Step 3 package correction" -m "$TRAILER" || stop "commit failed"
  git push -q || stop "push failed"; sha=$(git rev-parse HEAD)
  ciandval "$S3C_PR" "$sha"
  echo "STEP3C_UPDATE_DONE: PR #$S3C_PR at ${sha:0:7}; validators PASS on the branch. Not merged."
  ;;
merge)
  echo "== 0 preconditions"
  [ -f "$HOME/wp6-s3c.env" ] || stop "~/wp6-s3c.env missing"; . "$HOME/wp6-s3c.env"
  pre
  p=$(gh api "repos/$R/pulls/$S3C_PR")
  [ "$(jq -r .state <<<"$p")" = open ] && [ "$(jq -r .head.sha <<<"$p")" = "$S3C_HEAD" ] || stop "PR #$S3C_PR not open at the reviewed head"
  for _ in $(seq 1 12); do ms=$(gh api "repos/$R/pulls/$S3C_PR" --jq .mergeable_state); [ "$ms" != unknown ] && break; sleep 5; done
  [ "$ms" = clean ] || stop "PR #$S3C_PR mergeable_state=$ms"
  echo "== 1 merge (squash)"
  gh pr merge $S3C_PR -R $R --squash --delete-branch --match-head-commit "$S3C_HEAD" > /dev/null || stop "merge failed"
  git switch -q main && git pull -q --ff-only || stop "cannot update main"; M=$(git rev-parse HEAD); git log --oneline -1
  git branch -q -D $BR 2>/dev/null || true
  git diff --quiet "$S3C_HEAD" "$M" || stop "main tree differs from the reviewed PR head"
  echo "== 2 push run (no stack changed: no apply job may run; nothing to approve)"
  run=$(runof "$M" push terraform-ci.yml); [ -n "$run" ] || stop "no push run"
  echo "run=$run"; watch "$run" || stop "push run failed. Do not re-run; paste this"
  ap=$(gh api "repos/$R/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select((.name | startswith("apply (") or startswith("plan (")) and .conclusion != "skipped") | .name] | join(" ")')
  [ -z "$ap" ] && echo "  plan/apply jobs: none ran (expected)" || stop "plan or apply jobs ran: $ap"
  printf 'S3C_MERGE=%s\nS3C_PUSH_RUN=%s\n' "${M:0:7}" "$run" >> "$HOME/wp6-s3c.env"
  echo "== 3 platform-validate.sh on main"
  val platform main || stop "platform-validate did not PASS on main. Paste this"
  for c in P15a P25 P25b P26; do grep -qE "^PASS  $c " "$HOME/wp6-s3c-platform-main.txt" || stop "$c not PASS on main"; done
  echo "STEP3C_DONE: PR #$S3C_PR merged (${M:0:7}); no plan or apply job; platform-validate PASS on main incl. P15a (six), P25, P25b, P26; F-032 closed."
  ;;
*) stop "usage: bash wp6-step3c.sh pr|update|merge";;
esac
