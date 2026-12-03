# WP2 validation evidence: CI pipeline

Raw outputs were reviewed in the project thread before each step was accepted. No subscription, tenant, client or object IDs appear here. The gate result is recorded by the engineering-standards gate (`phase-gate.sh wp2`, `gate-log.txt`), not in this file.

## Steps

| Step | Date | What | Result |
|---|---|---|---|
| 1. Local checks | 2026-12-02 | Package unpacked and verified, actions pinned by SHA, tflint ruleset pinned, self-test, changed-stack detection, static checks | Accepted by the owner. The tflint failure below was present but hidden by the Step 1 script (defect D-1) |
| 2. PR #6 | 2026-12-02 | `terraform-ci` on its own PR; `TAG_OWNER` variable | Run 46950293040 failed at tflint (D-2). Fixed in 8f4d55f; run 46962250342 green but the bootstrap plan proposed replacing the owner's state role assignment (D-3). Fixed in 9bd30be; run 46963811767 green, local and PR plans "No changes" |
| 2f. Log exposure check | 2026-12-02 | Every `AZURE_*` value searched for in the public log | 5 lines, all in the environment header of the plan job's first step (before masking). Accepted as B2 |
| 3. Merge and required check | 2026-12-02 | PR #6 merged (419546f); push run 46967755763 reported `ci-result`; then `protect-main` requires `ci-result` from GitHub Actions on up-to-date branches | No bypass actors; validator: all PASS except V2-V4 OPEN |
| 4. Acceptance PRs | 2026-12-02 | V2 formatting error (PR #7), V3 clean stack change (PR #8), V4 docs-only (PR #9) | V2 run 46968741895 failed at `fmt`, PR blocked, closed unmerged. V3 run 46968925882 static + plan passed, plan summary empty, merged. V4 run 46969259672 passed with no Terraform jobs, merged |
| 5. Validator and gate | 2026-12-02 | `scripts/wp2-validate.sh`, `phase-gate.sh wp2` on clean `main` | See gate log |

Run IDs used by the validator are in [`runs.env`](runs.env).

## Decisions (owner, 2026-12-02)

| # | Decision |
|---|---|
| D1 | `00-bootstrap` is exempt from the destroy-and-rebuild rehearsal rule (local, owner-run stack) |
| D2 | Public-repository controls: no plan artifacts, ID-free summaries, masking, no `pull_request_target`, fork PRs static only |
| D3 | Plan inside the approved apply job, apply only if it matches the reviewed PR plan; no `main` trust for the plan identity |
| D4 | `00-bootstrap` is plan-only in CI |
| B1 | Inline `#checkov:skip=CKV2_AZURE_21` on the state containers documents the WP3 deferral. **Remove in WP3** |
| B2 | Tenant, subscription and client IDs and the owner's object ID appear once per Azure job in the first step's environment header. Accepted as identifiers, not credentials; GitHub secrets would contradict the WP1 "no secrets" control |
| T1 | tflint `azurerm_resources_missing_prevent_destroy`: inline `tflint-ignore` on the bootstrap storage account and containers (RG CanNotDelete lock already blocks deletion; `prevent_destroy` would block the bootstrap rollback). Rule stays active for other stacks |
| O1 | Owner state access comes from `state_owner_object_id` (repository variable `AZURE_STATE_OWNER_OBJECT_ID` in CI), never from the Terraform caller |

## Defects found during WP2

| # | Found at | Defect | Fix |
|---|---|---|---|
| D-1 | Step 2 | Step 1 script ran `tflint ... && echo OK` inside a `set -e` subshell, so a tflint failure did not stop it | Later scripts stop on every failed check |
| D-2 | Step 2 PR run | Pinning "latest" tflint-ruleset-azurerm (0.33.0) brought an untested rule; 6 warnings fail CI | T1 |
| D-3 | Step 2d PR run | `owner_state` used `data.azurerm_client_config.current.object_id`, so a plan as the CI identity proposed moving the owner's state access to the pipeline identity (and so would a local plan by anyone else) | O1; a test assertion now requires the owner principal to come from the variable |
| D-4 | Step 2 | Run lookup by workflow file (`/actions/workflows/<file>/runs`) returns 404 until the file exists on `main` | Lookups use `/actions/runs?head_sha=` filtered by path |
| D-5 | Step 2d | The log exposure check reported "none" although the identifiers were in the first step header | Replaced by a direct per-value search (Step 2f) |
| D-6 | Step 5 | Validator V2 read the PR number from the run, which GitHub empties once the PR is closed | `runs.env` records `V2_PR`; validator falls back to it |
| R7 | Step 2 | Unknown whether the Reader plan identity could plan `00-bootstrap` | Resolved: plans succeed |
