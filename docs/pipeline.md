# How infrastructure changes reach Azure

Every change goes through a pull request. Nobody applies from a laptop except the owner for `00-bootstrap`.

| Stage | What runs | Identity | Can change Azure? |
|---|---|---|---|
| Pull request | `terraform-ci`: changed-stack detection, fmt, validate, `terraform test`, tflint, checkov, plan | Plan identity (Reader + state Blob Data Reader), federated for `pull_request` only | No. Plans run with `-lock=false` and the identity cannot write state |
| Merge | `protect-main` requires `ci-result` to pass on an up-to-date branch | n/a | No |
| Push to `main` | `apply` job per changed stack, waits for approval in the `production` environment | Apply identity (Contributor on the subscription + state Blob Data Contributor), federated for `environment:production` only | Yes, after approval, and only if the plan on `main` lists exactly the changes reviewed on the PR |

## Rules built into the workflow

- **One required check, `ci-result`.** It always runs and reports, so docs-only PRs are never blocked. It fails if any job it needs failed.
- **`00-bootstrap` is plan-only in CI.** It creates the pipeline identities and their role assignments, which the apply identity is not allowed to write. The owner applies it locally (WP1 runbook).
- **Public repository.** Plan files are never uploaded; only `<actions> <address>` summaries (`scripts/plan-summary.sh`). GUIDs and long data-source IDs are masked in logs (`scripts/ci-mask.sh`). Logs are treated as public artifacts (ADR-0004). The tenant, subscription and client IDs and the state owner's object ID are identifiers, not credentials, and are stored as GitHub **secrets** only so that GitHub masks them before it prints a step header; `::add-mask::` cannot, because headers are printed before the step runs. This replaces WP2 B2 (accepted exposure). No credential is a secret (OIDC only), and no personal data enters CI (WP4-LL-001).
- **Fork pull requests** get static checks only, because GitHub does not issue OIDC tokens to them. `pull_request_target` is not used.
- **Approved means compared.** After approval the apply job plans on `main`, compares it with the PR's plan summary (`scripts/plan-compare.sh`) and stops if they differ. Limitation: it compares which resources change and how, not attribute values.
- **Pinned tools.** Actions by commit SHA; Terraform 1.17.2, tflint v0.66.0 with a pinned azurerm ruleset, checkov 3.3.30. Updates arrive by pull request.

## Making a change

1. Branch, change one stack, open a PR. Read the plan summary on the PR run.
2. Merge when `ci-result` passes.
3. Approve the `production` deployment for each stack that changed. If the apply job stops on a mismatch, open a new PR so the current change is reviewed.
