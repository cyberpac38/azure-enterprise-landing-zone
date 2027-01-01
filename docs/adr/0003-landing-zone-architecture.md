# 0003: Landing zone architecture and implementation approach

- **Status:** Accepted
- **Date:** 2026-12-01 (accepted 2026-12-01)
- **Amends:** ADR-0001 (stack layout), ADR-0002 (management group hierarchy)
- **Evidence:** Phase 4 E1–E5 (`docs/validation/phase-4/`). Accepted by the owner on E1–E5 evidence. Two E4 proofs are carried into the Phase 7 gate (see Follow-up checks).

## Context

This repository is a portfolio landing zone with hard limits: a US$25/month budget (`LandingZone-Lab`), one Pay-As-You-Go subscription today, a least-privilege deployer (Management Group Contributor and Resource Policy Contributor, with no Owner), and the requirement that every component can be explained in an interview.

Three options were assessed against constraints C1–C5 and eight weighted criteria (`docs/architecture/alz-vs-custom-decision-criteria.md`):

| Option | Architecture | Implementation |
|---|---|---|
| A | ALZ | `avm-ptn-alz` with the default ALZ library, as-is |
| B | ALZ | `avm-ptn-alz` with our own architecture definition and archetypes, i.e. a chosen policy subset |
| C | Custom | Hand-written Terraform and our own policy set |

Evidence that drove the decision:

- **E1:** `Azure/avm-ptn-alz/azurerm` 0.23.0 (tag `v0.23.0`, commit `7a958bf`) needs `Azure/alz ~> 0.21`, `Azure/azapi ~> 2.12` and `hashicorp/time ~> 0.9`, and **no azurerm**. All ALZ pattern modules are still 0.x.
- **E2:** plan-only run of the default library `platform/alz@2026.04.2`. 537 resources: 12 management groups, 123 assignment placements (80 unique assignments), 149 policy definitions, 42 initiatives, 198 role assignments and 5 custom roles. **55 assignments carry a managed identity.** `Deploy-MCSB2-Monitoring` cannot be deployed without Contributor and User Access Administrator being granted outside the module (PolicyRoleAssignmentError, alzlib #189).
- **E3:** of the 55 identity-bearing assignments, 35 are free, 20 bill only when a matching resource exists, and **0 bill standing**. All Defender plans default to `Disabled`, and DDoS plan, workspace, DCR and identity IDs are placeholders. Policy-layer cost with no workload is US$0. The cost risk sits in the management and connectivity modules that supply real IDs, above all a DDoS Network Protection plan.

## Decision

### D1. Option B: ALZ architecture, tailored implementation

Option A is rejected because it **fails C3**: the default library needs User Access Administrator for a policy identity, and it creates 198 standing role assignments that nobody chose. Making it compliant means disabling or modifying assignments, which is Option B. Of the remaining options, B scores 3.95 and C scores 3.20 (scoring sheet below). The 0.75 gap is above the 0.3 tie-break margin.

### D2. Implementation components and version policy

| Component | Pin | Role |
|---|---|---|
| `Azure/avm-ptn-alz/azurerm` | `= 0.23.0` | Management groups, policy definitions, assignments, role assignments, subscription placement |
| `Azure/alz` provider | `= 0.22.1` | Reads the ALZ library |
| `Azure/azapi` provider | exact version recorded in `.terraform.lock.hcl` at first init | Used by the pattern modules |
| ALZ library | `platform/alz@2026.04.2` | Upstream policy definitions and initiatives |
| Local library | `lib/alz/` in this repo | Our architecture definition and archetype overrides (this is what makes it Option B) |
| `Azure/avm-ptn-alz-management/azurerm` | `= 0.10.0`, adopted in the management phase | Log Analytics workspace, DCRs and the AMA identity |

- **Exact pins only.** Every 0.x minor release may contain breaking changes.
- **Upgrades happen in their own PR** containing the version bump, a `terraform plan` diff summary and a CHANGELOG entry. The module and the `Azure/alz` provider are upgraded together.
- **No `azurerm` in the governance stack** unless a resource needs it.

### D3. Management group hierarchy (amends ADR-0002)

We adopt the ALZ 2026.04.2 hierarchy **minus `local`**, named with the `mg-` prefix from ADR-0002. That is 11 groups:

```
Tenant Root
└── mg-alz
    ├── mg-platform
    │   ├── mg-management
    │   ├── mg-connectivity
    │   ├── mg-identity
    │   └── mg-security        (new: in current ALZ, costs nothing)
    ├── mg-landingzones
    │   ├── mg-corp
    │   └── mg-online
    ├── mg-sandbox
    └── mg-decommissioned
```

- **`security` is adopted.** It's part of current ALZ, empty groups are free, and leaving it out would need a justification we don't have.
- **`local` is excluded.** Its only assignment is `Enforce-ALDO-Services`, which appears to target on-premises Azure Local deployments. There is no hybrid infrastructure in scope. Confirm the archetype's purpose in E5.

### D4. Subscription placement: one subscription now, ready for more

- **The single existing subscription goes in `mg-management`.** It holds the platform's own resources: Terraform state and Log Analytics. Platform policy applies to it.
- **The sample workload gets a second subscription**, created in the landing zone phase and placed in `mg-online`. Pay-As-You-Go subscriptions have no standing cost, so this costs nothing. It lets landing zone guardrails (for example `Deny-Public-Endpoints` in corp) be demonstrated without breaking the state backend, which GitHub-hosted runners reach over a public endpoint.
- **If a second subscription can't be created,** the single subscription moves to `mg-online` and the conflicting assignments are listed as accepted exceptions (`not_scopes`), each with a reason.

### D5. Policy selection rules

An assignment is included only if it meets all four rules:
1. It addresses a stated risk.
2. Its cost is classified (E3).
3. The roles its identity needs are on the E4 allow-list.
4. It can be explained in two sentences.

Everything else is disabled through `policy_assignments_to_modify`, with a reason recorded in `lib/alz/README.md`.

Initial working set, to be finalised after E4:

| Decision | Assignments | Reason |
|---|---|---|
| **Include** (Deny/Audit, no identity) | Deny-Classic-Resources, Deny-UnmanagedDisk, Audit-ResourceRGLocation, Deny-Storage-http, Deny-MgmtPorts-Internet, Deny-Subnet-Without-Nsg, Deny-IP-forwarding, Deny-Public-IP-On-NIC (corp), Enforce-ALZ-Sandbox | Free, core guardrails, easy to explain |
| **Include** (identity, free) | Enforce-TLS-SSL-Q225, Enforce-ALZ-Decomm | Decommissioned auto-shutdown saves money; TLS guardrails with Owner/Contributor members replaced by Deny (E4) |
| **Replace with Terraform + Audit** | Deploy-AzActivity-Log, Deploy-MDFC-Config-H224 | Their built-in members need Owner/Contributor (E4). The activity-log diagnostic setting and the Defender security contact are created directly by Terraform; Defender plans stay off; foundational CSPM is free by default |
| **Add** (custom, in `lib/alz/`) | Allowed locations (eastus2, centralus); required tags from ADR-0002 | Not in the ALZ defaults, and directly tied to our own ADRs |
| **Modify** | Enforce-TLS-SSL-Q225: `MySQLEnableSSLDeployEffect` and `PostgreSQLEnableSSLDeployEffect` = `Disabled`; `MySQLEnableSSLEffect` and `PostgreSQLEnableSSLEffect` = `Deny` | Removes the only reason its identity needs Contributor (E4); non-TLS MySQL/PostgreSQL is still refused |
| **Exclude** | Enable-DDoS-VNET | A DDoS plan alone exceeds the budget |
| **Exclude** | Deploy-MCSB2-Monitoring | Needs User Access Administrator for a policy identity (fails C3) |
| **Exclude** | All 27 `DoNotEnforce` guardrail sets (Enforce-GR-\*0, Enforce-Encrypt-CMK0) | They create identities and role assignments that enforce nothing |
| **Defer** to the phase that creates the resource | VM/VMSS/Arc monitoring and change tracking, Deploy-VM-Backup, Deploy-Diag-LogsCat, the SQL and OSS DB assignments, MDEndpoints\*, Deploy-Private-DNS-Zones, Enable-AUM-CheckUpdates, Enforce-ACSB | Each one bills on trigger or needs IDs from a module we haven't deployed yet. Each is re-assessed with its own cost line when its trigger appears |

### D6. Out of scope (cost-gated)

The following are not deployed:
- Azure Firewall
- Bastion
- VPN and ExpressRoute gateways
- a DDoS Network Protection plan
- Virtual WAN
- AMBA alerting

Connectivity is limited to a hub VNet with NSGs and no billable network appliances. Each item can be reconsidered in a later ADR, with a cost line.

### D7. Deployment identity (closes the RBAC item deferred from Phase 2)

One GitHub Actions OIDC identity, no client secret. Roles by scope:

| Role | Scope | Purpose |
|---|---|---|
| Management Group Contributor | `mg-alz` | Management groups and subscription placement |
| Resource Policy Contributor | `mg-alz` | Policy definitions, initiatives and assignments |
| Role Based Access Control Administrator, **conditioned** to the E4 allow-list | `mg-alz` | Role assignments for the policy identities only |
| Contributor | **each subscription in the design only** (platform and workload) | Creating resources (Log Analytics, VNets, workload) |
| Storage Blob Data Contributor | Terraform state container | State access with Entra ID authentication |

- **No Contributor at any management group scope or at Tenant Root.** No Owner or User Access Administrator anywhere.
- **The E4 allow-list never includes Owner, Contributor or User Access Administrator.** The pipeline's own subscription Contributor is a different thing: it doesn't let the pipeline grant Contributor to anything, because Contributor can't create role assignments and the conditioned RBAC Administrator role excludes it.
- **The Tenant Root role assignments made in Phase 2** are removed in WP4, once `mg-alz` exists and the pipeline identity is verified.

## Consequences

**Positive**
- The design is recognisably ALZ, and every assignment is a recorded choice. Both are what the portfolio is judged on.
- Policy-layer cost is US$0 with no workload. Every trigger cost is deliberate and documented.
- Upstream policy fixes arrive through a version bump, and we don't maintain the policy JSON ourselves.

**Negative and risks**
- **ADR-0001's stack layout must change.** `avm-ptn-alz` creates management groups and policy in one module call, so `10-management-groups` and `20-policy` can't be separate stacks. And the policies that need workspace, DCR or identity IDs need the management resources to exist first. New order: `00-bootstrap` → `10-management` → `20-alz-core` (management groups, policy and subscription placement) → `30-connectivity` → `40-landing-zones`. This is recorded in the implementation plan and needs an ADR-0001 amendment.
- Tailoring is more work than Option A, and each upstream upgrade needs a check that the overrides still apply.
- The module is still 0.x, so breaking changes are expected during the life of the project.
- Some included assignments create resources outside Terraform state (`rg-mdfc-export-prod` from MDFC-Config). The teardown runbook must list and remove them.

## Alternatives considered

| | A | B | C |
|---|---|---|---|
| Constraint result | **Fails C3** | Passes all | Passes all |
| Weighted score (provisional) | 2.70 | **3.95** | 3.20 |
| Main reason not chosen | UAA for a policy identity; 198 role assignments and 20 trigger-billed policies nobody chose | Chosen | Weak Microsoft alignment ("why not ALZ?"), and we would hand-maintain policy JSON |

Scoring is provisional: the reviewer authored the criteria, predicted B, and scored it. The owner's independent scores are recorded here before this ADR is accepted:

| # | Criterion | Weight | A | B | C |
|---|---|---|---|---|---|
| 1–8 | _owner's independent scores_ | | | | |

## Follow-up checks (carried into implementation gates)

1. **Phase 7 gate:** a plan of the tailored `20-alz-core` configuration shows **no Owner, Contributor or User Access Administrator** role assignment for any policy identity. If one appears for a member whose effect is `Disabled`, that member is removed from our own copy of the set in `lib/alz/` (E4 rule R4).
2. **Phase 7 gate:** every Owner/Contributor row from E4.2 (`e4-builtin-roles.tsv`) maps to a classified member in E4.5.
3. The owner's independent A/B/C scores, if recorded, are added to the table above. They do not reopen the decision.

## Amendment 1 (WP3, 2026-12-03, owner decisions DP1 and DP3)

- **Management module (E1 table).** `Azure/avm-ptn-alz-management = 0.10.0` is not used. It requires azurerm `~> 4.35`, while this repository pins azurerm 5.15.0, and its defaults create Log Analytics solutions, data collection rules, an identity and usage telemetry that WP3 does not want. `stacks/10-management` uses native azurerm resources instead: a resource group, the Log Analytics workspace with a daily cap, and two diagnostic settings. `Azure/avm-ptn-alz = 0.23.0` is unaffected (it does not use the azurerm provider).
- **DCRs and AMA identity (D6).** They are not created in WP3. They are created with the VM, AMA and change-tracking assignments that D6 already defers, in the phase that creates the first VM, with their own cost line.

## Amendment 2 (WP6 Step 8, 2026-12-29, owner decision S8-3)

- **DCRs, AMA and the VM assignments (D6, Amendment 1).** The first VM (WP6 Step 8, a deallocated flow-log proof VM) does not bring them. They stay deferred, provisionally, with a per-assignment record of justification, security consequence, cost and review in `docs/validation/wp6/README.md` (S8-3); the assignment baseline is unchanged.
