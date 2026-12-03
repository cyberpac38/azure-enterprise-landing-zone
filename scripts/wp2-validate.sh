#!/usr/bin/env bash
# WP2 acceptance checks V1-V11 (CI pipeline). READ-ONLY (gh/az/git reads). Exit 0 PASS, 1 FAIL, 2 OPEN.
# Acceptance run IDs come from docs/validation/wp2/runs.env (V2_RUN, V3_RUN, V4_RUN), committed at close-out.
set -uo pipefail
f=0; o=0
pass(){ echo "PASS  $1"; }; fail(){ echo "FAIL  $1"; f=$((f+1)); }; open(){ echo "OPEN  $1"; o=$((o+1)); }
R=cyberpac38/azure-enterprise-landing-zone; RULESET=28234009; RG=rg-tfstate-prod-eus2-001
WF=.github/workflows/terraform-ci.yml
[ -f "$WF" ] || { echo "Run from the repository root ($WF not found)"; exit 2; }
echo "WP2 validator  $(date -u +%FT%TZ)"
# Prints one job's block (from "  <job>:" to the next top-level job) from the CI workflow.
job(){ awk -v j="  $1:" '$0==j{p=1;print;next} p&&/^  [a-z][a-z0-9_-]*:$/{exit} p' "$WF"; }

# V1 ruleset requires ci-result, strict, and nobody can bypass it
rs=$(gh api "repos/$R/rulesets/$RULESET" 2>/dev/null)
if [ -z "$rs" ]; then fail "V1 ruleset $RULESET not readable"; else
  echo "$rs" | jq -e '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[].context] | index("ci-result")' >/dev/null \
    && pass "V1 ruleset requires ci-result" || fail "V1 ruleset does not require ci-result"
  [ "$(echo "$rs" | jq -r '[.rules[] | select(.type=="required_status_checks") | .parameters.strict_required_status_checks_policy][0]')" = true ] \
    && pass "V1 branches must be up to date before merge" || fail "V1 strict (up-to-date) policy off"
  [ "$(echo "$rs" | jq -r '.enforcement')" = active ] && pass "V1 ruleset active" || fail "V1 ruleset not active"
  n=$(echo "$rs" | jq '.bypass_actors | length'); [ "$n" = 0 ] && pass "V1 no bypass actors" || fail "V1 $n bypass actor(s) can skip the required check"
fi

# V2-V4 acceptance runs
RUNS=docs/validation/wp2/runs.env
if [ ! -f "$RUNS" ]; then open "V2-V4 $RUNS not committed yet"; else
  # shellcheck disable=SC1090
  . "$RUNS"
  jobs(){ gh run view -R "$R" "$1" --json jobs -q '.jobs[] | "\(.name)|\(.conclusion)"' 2>/dev/null; }
  meta(){ gh api "repos/$R/actions/runs/$1" --jq '"\(.event)|\(.conclusion)|\(.path)|\(.pull_requests[0].number // "")"' 2>/dev/null; }
  # V2: formatting error fails ci-result at the fmt step, and that PR was not merged
  m=$(meta "${V2_RUN:-0}"); IFS='|' read -r ev co wf pr <<<"$m"
  pr=${pr:-${V2_PR:-}}   # GitHub empties a run's pull_requests once its PR is closed; runs.env records the number
  fmt=$(gh run view -R "$R" "${V2_RUN:-0}" --json jobs -q '.jobs[] | select(.name|startswith("static")) | .steps[] | select(.name=="fmt") | .conclusion' 2>/dev/null)
  merged=$( [ -n "$pr" ] && gh api "repos/$R/pulls/$pr" --jq '.merged_at // "no"' 2>/dev/null )
  if [ "$ev" = pull_request ] && [ "$co" = failure ] && [ "$wf" = "$WF" ] && grep -qx failure <<<"$fmt" \
     && jobs "$V2_RUN" | grep -qx 'ci-result|failure' && [ "$merged" = no ]; then pass "V2 fmt error fails ci-result, PR #$pr not merged (run $V2_RUN)"
  else fail "V2 run ${V2_RUN:-unset}: event=$ev conclusion=$co fmt=[$(echo $fmt)] pr=$pr merged=$merged"; fi
  # V3: clean PR passes, with static, plan and selftest all successful
  m=$(meta "${V3_RUN:-0}"); IFS='|' read -r ev co wf pr <<<"$m"; j=$(jobs "${V3_RUN:-0}")
  if [ "$ev" = pull_request ] && [ "$co" = success ] && [ "$wf" = "$WF" ] && grep -qx 'ci-result|success' <<<"$j" \
     && grep -qE '^static \(.+\)\|success$' <<<"$j" && grep -qE '^plan \(.+\)\|success$' <<<"$j" && grep -qx 'selftest|success' <<<"$j"; then
    pass "V3 clean PR passes with static and plan (run $V3_RUN)"
  else fail "V3 run ${V3_RUN:-unset}: event=$ev conclusion=$co"; fi
  # V4: docs-only PR passes ci-result without running Terraform
  m=$(meta "${V4_RUN:-0}"); IFS='|' read -r ev co wf pr <<<"$m"; j=$(jobs "${V4_RUN:-0}")
  if [ "$ev" = pull_request ] && [ "$co" = success ] && grep -qx 'ci-result|success' <<<"$j" \
     && ! grep -qE '^(static|plan) .*\|(success|failure)$' <<<"$j"; then pass "V4 docs-only PR passes ci-result with no Terraform jobs (run $V4_RUN)"
  else fail "V4 run ${V4_RUN:-unset}: event=$ev conclusion=$co"; fi
fi

# V5 apply only from main through the protected environment
a=$(job apply)
grep -q 'environment: production' <<<"$a" && grep -q "github.ref == 'refs/heads/main'" <<<"$a" && grep -q "github.event_name == 'push'" <<<"$a" \
  && pass "V5 apply job: push to main + environment production" || fail "V5 apply job conditions missing"
env=$(gh api "repos/$R/environments/production" 2>/dev/null)
pol=$(gh api "repos/$R/environments/production/deployment-branch-policies" --jq '[.branch_policies[].name] | join(",")' 2>/dev/null)
[ "$(echo "$env" | jq -r '.deployment_branch_policy.custom_branch_policies')" = true ] && [ "$pol" = main ] \
  && [ "$(echo "$env" | jq '[.protection_rules[] | select(.type=="required_reviewers")] | length')" -ge 1 ] \
  && pass "V5 production: required reviewer, branch policy main only" || fail "V5 production environment protection changed (policies: $pol)"
grep -q 'environment:' <<<"$(job plan)" && fail "V5 plan job uses an environment" || pass "V5 plan job has no environment (no apply identity on PRs)"

# V6 every action pinned to a full commit SHA
bad=$(grep -hnE '^\s*-?\s*uses:' .github/workflows/*.yml | grep -vE 'uses: [^@ ]+@[0-9a-f]{40}( |$)')
[ -z "$bad" ] && pass "V6 all actions pinned by SHA ($(cat .github/workflows/*.yml | grep -cE '^\s*-?\s*uses:') uses)" || { fail "V6 unpinned:"; echo "$bad" | sed 's/^/        /'; }

# V7 token permissions
grep -rq 'pull_request_target' .github/workflows && fail "V7 pull_request_target used" || pass "V7 no pull_request_target"
grep -qx 'permissions: {}' "$WF" && pass "V7 workflow default permissions: {}" || fail "V7 default permissions not empty"
idj=$(for j in $(grep -E '^  [a-z][a-z0-9_-]*:$' "$WF" | tr -d ' :'); do job "$j" | grep -q 'id-token: write' && echo "$j"; done | paste -sd,)
[ "$idj" = "plan,apply" ] && pass "V7 id-token: write only on plan and apply" || fail "V7 id-token: write on [$idj]"
grep -q 'persist-credentials: false' "$WF" && [ "$(grep -c 'actions/checkout@' "$WF")" = "$(grep -c 'persist-credentials: false' "$WF")" ] \
  && pass "V7 checkout never persists the token" || fail "V7 a checkout persists credentials"

# V8 no plan files or full plan output as artifacts
paths=$(grep -A6 'actions/upload-artifact@' "$WF" | grep -E '^\s+path:')
[ -n "$paths" ] && ! grep -vq 'plan-summary-' <<<"$paths" && pass "V8 only ID-free plan summaries are uploaded" || fail "V8 artifact paths: $paths"
[ "$(grep -c 'terraform show -json tfplan' "$WF")" = "$(grep -c 'terraform show -json tfplan | bash "$GITHUB_WORKSPACE/scripts/plan-summary.sh"' "$WF")" ] \
  && pass "V8 plan JSON only ever piped to plan-summary.sh" || fail "V8 plan JSON used elsewhere"

# V9 no secrets
[ -z "$(gh secret list -R $R 2>/dev/null)" ] && pass "V9 no GitHub Actions secrets" || fail "V9 repository has secrets"
# Pattern assembled from pieces so this file never matches its own search (or WP1's V8 grep).
pat="client""_secret|ARM_CLIENT""_SECRET|Account""Key="
[ -z "$(git grep -nE "$pat" -- ':!scripts/wp1-validate.sh' 2>/dev/null)" ] \
  && pass "V9 no secret patterns in repo" || fail "V9 secret patterns found"

# V10 plan comparison guard self-test
out=$(bash scripts/tests/plan-tools.test.sh 2>&1); rc=$?
[ $rc -eq 0 ] && pass "V10 plan summary/compare self-test: $(tail -1 <<<"$out")" || { fail "V10 self-test failed"; echo "$out" | sed 's/^/        /'; }

# V11 WP2 created nothing in Azure
rgs=$(az group list --query "[?name!='NetworkWatcherRG'].name" -o tsv 2>/dev/null | sort | paste -sd,)
inv=$(az resource list -g $RG --query "length(@)" -o tsv 2>/dev/null)
[ "$rgs" = "$RG" ] && [ "$inv" = 3 ] && pass "V11 Azure unchanged: only $RG with 3 resources" || fail "V11 resource groups [$rgs], $RG has $inv resources"

echo "----"
[ $f -gt 0 ] && { echo "RESULT: FAIL ($f fail, $o open)"; exit 1; }
[ $o -gt 0 ] && { echo "RESULT: OPEN ($o open)"; exit 2; }
echo "RESULT: PASS"
