# 0001: Repository strategy

- **Status:** Accepted
- **Date:** 2026-11-26 (accepted 2026-11-27)
- **Amended:** 2026-12-01 by ADR-0003 (stack layout)

## Context

The landing zone needs one place for IaC, pipelines and documentation that reviewers can read, with enforced protection on the main branch, on GitHub Free.

## Decision

- Single public repository with one Terraform root module ("stack") per layer under `stacks/`, numbered in deployment order, each with separate state.
- Public visibility, because branch rulesets do not apply to private repositories on GitHub Free. Public also enables secret scanning push protection.
- `main` is protected by the `protect-main` ruleset: changes only through pull requests, no force pushes, no deletion. Squash merge only.
- Commits use the GitHub noreply email address.
- Environment-specific IDs are never committed: GitHub Actions variables in CI, gitignored `*.tfvars` locally.

## Consequences

- Positive: one place to review; a failure in one layer's state cannot corrupt another; protection is enforced, not optional (verified: direct push rejected with GH013).
- Negative: cross-stack values must be passed explicitly (outputs / remote state); everything pushed is public, so evidence must be redacted and `git ls-files` checked before pushing.
- Required approvals are set to 0 because a solo maintainer cannot approve their own PR. The PR path still forces review and, from the CI phase, required checks.

## Alternatives considered

- **Private repository:** rejected; no enforceable branch protection on GitHub Free.
- **Repository per layer:** rejected; harder for a reviewer to follow and more pipeline duplication for one person.
- **Single Terraform state for everything:** rejected; every change would put the whole platform at risk.

## Amendment 1 (2026-12-01, ADR-0003): stack layout

The principle (one root module per layer, numbered in deployment order, separate state) is unchanged. The layer list changes, because the ALZ pattern module chosen in ADR-0003 creates the management group hierarchy and policy in one module call, and the policies that deploy resources need the management resources (Log Analytics, DCRs, managed identity) to exist first.

| Before | After | Contents |
|---|---|---|
| `00-bootstrap` | `00-bootstrap` | State storage account, GitHub OIDC identity and its role assignments |
| `30-management` | `10-management` | Log Analytics workspace, DCRs, AMA identity, subscription activity-log diagnostic setting |
| `10-management-groups` + `20-policy` | `20-alz-core` | `avm-ptn-alz`: management groups, tailored policy, subscription placement |
| `40-connectivity` | `30-connectivity` | Hub VNet and NSGs only |
| `50-landing-zones` | `40-landing-zones` | Workload subscription, spoke, sample workload |

`lib/policies/` is replaced by `lib/alz/` (our architecture definition, archetype overrides, custom policies, and a README listing every excluded assignment with its reason).

Consequence: `20-alz-core` reads `10-management` outputs (workspace, DCR and identity IDs) through remote state.
