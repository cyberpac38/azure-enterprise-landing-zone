# WP2 validation evidence: CI pipeline

Status: in progress. Filled in at close-out from raw outputs reviewed in the project thread.

## Steps

| Step | Date | What | Result |
|---|---|---|---|
| 1. Local checks | | actionlint, shellcheck, self-test, tflint with the new config, checkov, pinning | Pending |
| 2. PR with the workflow | | `terraform-ci` runs on its own PR | Pending |
| 3. Merge and required check | | `ci-result` added to `protect-main` after it has reported once | Pending |
| 4. Acceptance PRs | | V2 formatting error, V3 clean, V4 docs-only | Pending |
| 5. Validator and gate | | `scripts/wp2-validate.sh`, `phase-gate.sh wp2` | Pending |

## Decisions (owner, 2026-12-02)

| # | Decision |
|---|---|
| D1 | `00-bootstrap` is exempt from the destroy-and-rebuild rehearsal rule (local, owner-run stack) |
| D2 | Public-repository controls: no plan artifacts, ID-free summaries, masking, no `pull_request_target`, fork PRs static only |
| D3 | Plan inside the approved apply job, apply only if it matches the reviewed PR plan; no `main` trust for the plan identity |
| D4 | `00-bootstrap` is plan-only in CI |
