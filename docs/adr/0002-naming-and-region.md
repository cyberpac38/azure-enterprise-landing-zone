# 0002: Naming convention and primary region

- **Status:** Accepted
- **Date:** 2026-11-27
- **Amended:** 2026-12-01 by ADR-0003 (management group hierarchy)

## Context

Resource names and management group IDs are hard or impossible to change after creation. They need to be decided before the first deployment.

## Decision

**Primary region:** East US 2 (`eus2`). Reason: East US 2 was selected because it offers broad Azure service availability, Availability Zones support, competitive pricing, and a paired disaster recovery region (Central US). It is also geographically close enough to provide acceptable latency for development and testing from the Caribbean while remaining one of Azure's most commonly supported regions.

**Resource names** follow Microsoft Cloud Adoption Framework abbreviations: `<type>-<workload>-<env>-<region>-<nnn>`, for example `rg-mgmt-prod-eus2-001` and `law-mgmt-prod-eus2-001`. Exceptions: storage accounts (lowercase alphanumeric, max 24, e.g. `sttfstateprodeus2001`), Key Vault (max 24), and subnets with fixed names (`AzureFirewallSubnet`, `GatewaySubnet`, `AzureBastionSubnet`).

**Environments:** `prod`, `nonprod`, `sbx`.

**Management groups** (mirrors the Microsoft ALZ reference hierarchy):

| ID | Parent |
|---|---|
| `mg-alz` | Tenant Root Group |
| `mg-platform` | `mg-alz` |
| `mg-management`, `mg-connectivity`, `mg-identity` | `mg-platform` |
| `mg-landingzones` | `mg-alz` |
| `mg-corp`, `mg-online` | `mg-landingzones` |
| `mg-sandbox`, `mg-decommissioned` | `mg-alz` |

**Required tags:** `owner`, `environment`, `workload`, `cost-center`, `managed-by`, `repository`. To be enforced by Azure Policy.

## Consequences

- Names are predictable and sortable, and policy can validate them.
- The region code is embedded in names: a second region means new resources, not renamed ones.

## Alternatives considered

- **Free-form names:** rejected; can't be validated or reasoned about at scale.
- **No intermediate root (`mg-alz`):** rejected; policy and role assignments would have to sit on the Tenant Root Group, which can't be scoped down later.

## Amendment 1 (2026-12-01, ADR-0003): management group hierarchy

The current ALZ library (`platform/alz@2026.04.2`) has 12 management groups; the table above has 10. Reconciled as follows:

| ID | Parent | Change |
|---|---|---|
| `mg-security` | `mg-platform` | **Added.** Part of current ALZ; empty management groups cost nothing |
| `local` (ALZ ID) | `landingzones` | **Not adopted.** Its only assignment targets Azure Local disconnected operations (on-premises); nothing hybrid is in scope |

Resulting hierarchy: 11 management groups, all with the `mg-` prefix. ALZ archetypes map to our IDs through the architecture definition in `lib/alz/`.

The required tags are enforced by a custom policy in `lib/alz/` (ADR-0003 D5).

## Amendment 2 (2026-12-09, WP5 DP4 A): Network Watcher naming exception

| Resource | Name | Instead of |
|---|---|---|
| Resource group | `NetworkWatcherRG` | `rg-netwatcher-prod-eus2-001` |
| Network Watcher | `NetworkWatcher_eastus2` | `nw-hub-prod-eus2-001` |

**Why:** these are the names Azure itself uses when it enables Network Watcher automatically. Microsoft documentation, portal blades and support procedures assume them, and a reviewer recognises them at once. A CAF-style name would gain nothing: there is one watcher per region per subscription, so the name carries no information the region does not.

**Still required:** the six tags (enforced by `Enforce-Required-Tags`), East US 2 only, created by Terraform in `stacks/30-connectivity` before any VNet (register F-013). Any other region's watcher follows the same pattern (`NetworkWatcher_<region>`) and needs its own decision.
