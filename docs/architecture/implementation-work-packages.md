# Implementation work packages

Derived from [ADR-0003](../adr/0003-landing-zone-architecture.md). Rules for every package:

- **One package at a time.** A package closes only on `phase-gate.sh` PASS, with raw output reviewed.
- **Before any command:** change control covering files created, modified and deleted, Azure resources affected, expected `git status`, and rollback.
- **Before any Azure resource:** a cost line.
- **Every package that creates resources** ends with a destroy-and-rebuild rehearsal before the next package builds on it. Recorded in `docs/validation/rehearsals.tsv` and checked by `scripts/rehearsal-check.sh` in CI and as platform-validate P24; a work-package gate refuses a `planned` row (WP6 Step 2, register F-029).
- **One PR per package,** squash-merged into `main`.

| WP | Name | Depends on | Creates in Azure | Expected cost/month |
|---|---|---|---|---|
| WP0 | Repository restructure | ADR-0003 accepted | Nothing | US$0 |
| WP1 | Bootstrap: state and OIDC | WP0 | Storage account, 2 user-assigned identities + federated credentials, role assignments | < US$1 |
| WP2 | CI pipeline | WP1 | Nothing | US$0 (GitHub Actions minutes on a public repo) |
| WP3 | Management | WP2 | Log Analytics (daily cap), DCRs, user-assigned identity, activity-log diagnostic setting | ≤ US$5 at the cap |
| WP4 | ALZ core | WP3 | 11 MGs, tailored policy, subscription placement | US$0 |
| WP5 | Connectivity | WP4 | Hub VNet, NSGs | US$0 |
| WP6 | Landing zone | WP5 | Second subscription, spoke VNet, sample workload | Priced in WP6 |
| WP7 | Operations and close-out | WP6 | Nothing new | Actuals vs US$25 |

---

## WP0: Repository restructure (docs and folders only)

| | |
|---|---|
| Objective | Make the repo match ADR-0001 Amendment 1 and ADR-0003 before any Terraform is written |
| Deliverables | ADR-0003 (Accepted), ADR-0001/0002 amendments, `docs/architecture/landing-zone-architecture.md`, this file, ADR index in `architecture-decision-log.md`, stack folders renamed, `lib/policies/` → `lib/alz/` with a README skeleton listing ADR-0003 D5 decisions, README architecture section and phase table updated, redacted Phase 4 evidence in `docs/validation/phase-4/` |
| Acceptance | Mermaid renders on GitHub; `git grep -nE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' docs/validation` returns only built-in role/policy GUIDs (no tenant, subscription or principal IDs); old stack names don't appear anywhere (`git grep -nE '10-management-groups\|20-policy\|50-landing-zones'` is empty) |
| Rollback | Close the PR unmerged |

## WP1: Bootstrap (state and OIDC)

| | |
|---|---|
| Objective | Remote state and a secretless pipeline identity |
| Deliverables | `stacks/00-bootstrap`: storage account `stlztfstateprodeus2001` (Standard LRS, TLS 1.2, shared keys and local users disabled, no anonymous access, blob versioning, 7-day blob and container soft delete), one container per stack, CanNotDelete lock; two user-assigned managed identities with GitHub federated credentials (plan: pull requests, Reader + Storage Blob Data Reader; apply: `production` environment only, Contributor on subscription 1 + Storage Blob Data Contributor); protected GitHub environment `production`. Applied locally once; its own state migrated into the account. Evidence: `docs/validation/wp1/` |
| Acceptance | `scripts/wp1-validate.sh` PASS: remote state in use; OIDC login works for both identities from GitHub Actions; a pull request can neither obtain the apply identity (AADSTS70021) nor write state; no secrets in the repo or in GitHub; Tenant Root roles still present (removed in WP4) |
| Cost line | Storage account, LRS, a few MB of state: cents per month |
| Rollback | Migrate state back to local, then `terraform destroy` of 00 (the lock is destroyed first); delete the GitHub variables and the `production` environment |

**Deployment identity** (ADR-0003 D7, confirmed by the owner 2026-12-01):

| Role | Scope | Why |
|---|---|---|
| Management Group Contributor | `mg-alz` | MGs and subscription placement |
| Resource Policy Contributor | `mg-alz` | Policy definitions and assignments |
| Role Based Access Control Administrator, conditioned to the E4 allow-list | `mg-alz` | Role assignments for the 2 policy identities |
| Contributor | **each subscription only**; never a management group, never Tenant Root | Deploying resources in WP3, WP5 and WP6 (subscription 1 granted in WP1) |
| Storage Blob Data Contributor | state storage account, which holds only the stack containers (granted in WP1) | Terraform state with Entra auth |

This Contributor is the *deployer's* right to create resources in its own subscriptions. It isn't on the allow-list the pipeline may assign to policy identities, and that allow-list still excludes Owner, Contributor and User Access Administrator.

## WP2: CI pipeline

| | |
|---|---|
| Objective | Every PR is validated before merge |
| Deliverables | Workflow on `pull_request`: `terraform fmt -check`, `validate`, tflint, checkov, `plan` per changed stack with the summary posted to the job summary; `apply` only on `main` with a GitHub Environment requiring manual approval; the required status checks added to `protect-main` |
| Acceptance | A PR with a formatting error fails; a clean PR passes; a direct `apply` from a PR branch is impossible |
| Rollback | Revert the workflow PR |

## WP3: Management

| | |
|---|---|
| Objective | Central logging that cannot overspend |
| Deliverables | `stacks/10-management` using `avm-ptn-alz-management = 0.10.0` (or AVM resource modules if that module forces unwanted components): Log Analytics workspace `law-mgmt-prod-eus2-001` with a **daily cap**, DCRs and AMA identity required by deferred policies, subscription activity-log diagnostic setting (replaces `Deploy-AzActivity-Log`, ADR-0003); outputs for `20-alz-core` |
| Acceptance | Activity log rows arrive in the workspace; cap visible on the workspace; outputs readable through remote state |
| Cost line | Ingestion up to the cap (set the cap so the worst case is ≤ US$5/month); activity log ingestion itself is not charged |
| Rollback | `terraform destroy` of 10 |

**Amended 2026-12-03 (owner decisions DP1-DP6, `docs/validation/wp3/`):** native azurerm resources instead of the module (ADR-0003 Amendment 1); daily cap 0.05 GB; DCRs and AMA identity deferred with their policies; state-account blob logging owned by `00-bootstrap`, because it sits inside that stack's CanNotDelete lock (DP4 revised from A to B after the rehearsal hit the lock, R3); `prevent_destroy` on the resource group and workspace after the destroy-and-rebuild rehearsal; rehearsal is an owner destroy followed by a CI rebuild.

## WP4: ALZ core

| | |
|---|---|
| Objective | Hierarchy and guardrails, as designed |
| Deliverables | `stacks/20-alz-core` with `avm-ptn-alz = 0.23.0`, `Azure/alz = 0.22.1`, library `platform/alz@2026.04.2` + `lib/alz/` (architecture definition with 11 `mg-` IDs, archetype overrides, `policy_assignments_to_modify` for the TLS effects, custom allowed-locations and required-tags policies, own copy of the TLS set without its two Contributor members (R4)); subscription 1 placed in `mg-management`; Tenant Root role assignments from Phase 2 removed after the pipeline and owner roles exist at `mg-alz`; legacy secret-based Contributors removed (WP4 Step 4) |
| Acceptance | **ADR-0003 follow-up 1:** the plan shows no Owner, Contributor or User Access Administrator role assignment for any policy identity. **Follow-up 2:** E4 raw rows map to E4.5. Plus: 11 MGs exist; the assignment list equals the `lib/alz/README.md` intent; a resource in a non-allowed region and a resource without required tags are refused on the platform subscription (preflight probes, nothing created); landing-zone denies (e.g. non-HTTPS storage) are present with effect Deny at `mg-landingzones` and proven live in WP6, where a landing zone subscription exists (WP4 DP5 A); nothing remains at Tenant Root. Deploy-AzActivity-Log has no audit-only effect, so no assignment replaces it (DP8 B) |
| Cost line | US$0 (policy layer, E3) |
| Rollback | Owner `terraform destroy` of 20 under time-boxed elevation, after the 00-bootstrap role assignments at `mg-alz` are removed; the subscription moves to the tenant default management group (Tenant Root while hierarchy settings are unset, `subscription_placement_destroy_behavior = "default"`). Proven by a reviewed `plan -destroy` (DP10 A) |

## WP5: Connectivity

| | |
|---|---|
| Objective | Minimal hub network |
| Deliverables | `stacks/30-connectivity`: hub VNet in subscription 1, NSGs, no paid appliances |
| Acceptance | Creating a subnet without an NSG is denied; no billable network resource exists (resource list reviewed) |
| Cost line | US$0 |
| Rollback | `terraform destroy` of 30 |

**Design constraint (WP4 F-013):** NetworkWatcherRG and the East US 2 Network Watcher are created by Terraform in this stack, with the six ADR-0002 tags, **before** the first VNet. Azure otherwise creates them automatically without tags, and `Enforce-Required-Tags` (Deny, `mg-alz`) refuses that, so the VNet deployment would fail. WP4 deleted the old untagged ones (DP6 A).

**Delivered 2026-12-09 (owner decisions DP1-DP8 A, `docs/validation/wp5/`):** `Deny-Subnet-Without-Nsg` added at `mg-management` (subscription 1 had no subnet-NSG deny); `NetworkWatcherRG` and `NetworkWatcher_eastus2` by Terraform before the VNet (Microsoft default names, ADR-0002 Amendment 2); hub `10.100.0.0/22` with one inline subnet `10.100.0.0/26` carrying its NSG (ADR-0005); flow logs deferred to WP6 (register F-025). Inherited controls moved to `scripts/platform-validate.sh` (P0-P21); gate `scripts/wp5-validate.sh`.

## WP6: Landing zone

| | |
|---|---|
| Objective | Show a workload governed by the landing zone |
| Deliverables | Second PAYG subscription (manual creation, documented), placed in `mg-online`; spoke VNet peered to hub (peering data charges noted); smallest sample workload agreed in this package; deferred policies re-assessed one by one with a cost line each |
| Acceptance | Compliance report for subscription 2; each deferred policy has an include or exclude decision recorded |
| Cost line | Priced at the start of WP6; must keep the month within US$25 |
| Rollback | `terraform destroy` of 40; cancel subscription 2 |

## WP7: Operations and close-out

| | |
|---|---|
| Objective | Prove the platform can be operated and removed |
| Deliverables | Runbooks (deploy, rollback, teardown, break-glass), full destroy in reverse stack order and rebuild, cost actuals vs budget in `docs/cost/`, security review (personal MSA Global Admin, standing roles, break-glass account), lessons learned, README business narrative |
| Acceptance | Rebuild from an empty tenant state succeeds from the pipeline alone; Cost Management shows the month under US$25 |
