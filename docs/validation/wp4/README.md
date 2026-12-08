# WP4 validation evidence: ALZ core

Raw outputs were reviewed in the project thread before each step was accepted. No tenant, subscription, client or object IDs appear here (ADR-0004; validator V14/V15c). The gate result is recorded by the engineering-standards gate (`phase-gate.sh wp4`). Run IDs and timestamps used by the validator are in [`runs.env`](runs.env). Findings are tracked as controls in [`evidence/findings-register.tsv`](../../../evidence/findings-register.tsv), checked by V16.

## What WP4 delivered

| Item | Owner | Notes |
|---|---|---|
| 11 management groups under `mg-alz` | 20-alz-core (avm-ptn-alz 0.23.0) | ADR-0002 Amendment 1 IDs; no `local`; platform subscription in `mg-management` |
| 15 policy assignments, 149 definitions, 44 sets | 20-alz-core | `lib/alz/expected-assignments.tsv`; identities only on Decomm and TLS; their 5 roles = allow-list |
| Pipeline roles at `mg-alz` | 00-bootstrap | Apply: MG Contributor, Resource Policy Contributor, RBAC Administrator conditioned to the 5 allow-list roles and service principals. Plan and owner: Reader |
| Defender security contact | Owner action (Step 6c) | Set outside CI (ADR-0004, DP7 A); verified without printing its values |
| ADR-0004 | Repository | CI logs are public artifacts; identifiers as secrets only; no personal data in CI |

Cost: US$0. Defender plans: only the built-in Discovery and FoundationalCspm are Standard (F-012; V13 checks Defender cost is 0).

## Steps

| Step | Date | What | Result |
|---|---|---|---|
| 0a/0b | 2026-12-05 | Read-only discovery; owner plan of the tailored library | 236 creates; no Owner/Contributor/UAA for policy identities |
| 1 | 2026-12-06 | PR #17: 20-alz-core, `lib/alz/`, generator | CI plan = owner plan; module pinned by commit (CKV_TF_1) |
| 2/2b | 2026-12-06 | Merge; production apply rejected; owner elevated apply | Stopped at the TLS set copy (UnusedPolicyParameters, F-008) |
| 3 | 2026-12-07 | PR #18: pipeline and owner roles at `mg-alz` (owner apply) | 5 assignments; creator Owner on every MG found (F-009) |
| 2c/2d/2e | 2026-12-07 | PR #19 TLS fix; PR #20 pipefail fail-open (F-006) and copied definitionVersion (F-007); remainder applied **by CI** (owner decision) | 236 in state, no drift; conditioned RBAC Administrator wrote the 5 policy roles |
| 4 | 2026-12-07 | Owner cleanup under elevation: 11 MG Owner rows, 2 Tenant Root roles, duplicate subscription Owner, 2 legacy app registrations, NetworkWatcherRG | Verified with elevation off |
| 5 | 2026-12-07 | PR #21: takeover proof | 3 empty plans by the plan identity; approved applies were no-ops |
| 6a | 2026-12-07 | DP10 `plan -destroy` (236 deletes only), DP5 probes | Accepted |
| 6b-6d | 2026-12-07/08 | Security contact PR #22 exposed contact data in logs (WP4-LL-001); closed; contact set by owner; PR #23 moves identifiers to secrets (ADR-0004) | All PR, smoke and push logs scanned clean |
| 7 | 2026-12-08 | Pre-fix log purge (C6); findings register; `scripts/wp4-validate.sh`; gate | See gate log |

## Decisions (owner)

| # | Decision |
|---|---|
| DP1 A, amended 2026-12-07 | First apply by the owner under elevation; remainder applied by CI with production approval |
| DP3 A | Owner holds Reader at `mg-alz`; writes need time-boxed elevation |
| DP4 A | Duplicate subscription Owner removed |
| DP5 A | Denies proven by preflight `validate` probes (V7) |
| DP6 A | NetworkWatcherRG deleted; WP5 must create it in Terraform with tags first (F-013) |
| DP7 A, amended 2026-12-08 | Security contact set by a recorded owner action, not Terraform in CI (ADR-0004) |
| DP8 B | Activity log by Terraform (10-management), no audit-only policy exists |
| DP10 A | Rollback proof by `plan -destroy`, reviewed |
| ADR-0004 | Logs are public; identifiers as the 5 named secrets; no credentials as secrets; no personal data in CI. Supersedes WP2 B2 |

## Rollback

Under elevation: revert and owner-apply the 00-bootstrap `mg-alz` roles first (management groups with role assignments cannot be deleted), then owner `terraform destroy` of 20-alz-core (moves the subscription back to Tenant Root; 236 deletes, Step 6a). The security contact: `az rest --method delete` on `securityContacts/default`.
