# lib/alz: local ALZ library (Option B tailoring)

Loaded by `stacks/20-alz-core` after `platform/alz@2026.04.2` (ADR-0003 D1, D2). The JSON files are **generated** from the upstream library by `scripts/wp4-gen-lib.sh`, so each one keeps Microsoft's schema. Only names, membership and the two custom initiatives are ours. Regenerate rather than hand-edit.

| File | Purpose |
|---|---|
| `architecture_definitions/lz.alz_architecture_definition.json` | The 11 management groups with `mg-` IDs (ADR-0002 Amendment 1); no `local` (ADR-0003 D3) |
| `archetype_definitions/lz_*.alz_archetype_definition.json` | Upstream archetypes with only the included assignments (root, platform, landing_zones, corp, identity, connectivity), plus `management` with one added assignment (WP5). `security`, `online`, `sandbox` and `decommissioned` use the upstream archetypes unchanged |
| `policy_set_definitions/Enforce-Allowed-Locs…`, `Enforce-Required-Tags…` | Custom initiatives built only from built-in definitions: allowed locations (eastus2, centralus) and the six ADR-0002 tags, each on resources and resource groups |
| `policy_assignments/Enforce-Allowed-Locs…`, `Enforce-Required-Tags…` | Their assignments at `mg-alz`, effect Deny |
| `policy_set_definitions/Enforce-EncryptTransit_20241211…` | **The only file that replaces an upstream file** (`library_overwrite_enabled = true`). Upstream set minus `MySQLEnableSSLDeployEffect` and `PostgreSQLEnableSSLDeployEffect`, whose identity needs Contributor. Rule R4, ADR-0003 follow-up 1 |
| `expected-assignments.tsv` | The 16 assignments per management group; the WP4 validator compares Azure with it |
| `policy-identity-allow-list.tsv` | The 5 roles policy identities may hold; the conditioned RBAC Administrator role (WP4 Step 3) allows only these |

## Assignment decisions (ADR-0003 D5)

Every upstream assignment not listed as included is excluded or deferred on purpose.

| Decision | Assignments | Reason |
|---|---|---|
| Include (`mg-alz`) | Audit-ResourceRGLocation, Deny-Classic-Resources, Deny-UnmanagedDisk | Core guardrails, no identity, no cost |
| Add (`mg-alz`) | Enforce-Allowed-Locs, Enforce-Required-Tags | ADR-0002 regions and tags, Deny everywhere (WP4 DP6 A) |
| Include (`mg-landingzones`) | Deny-IP-forwarding, Deny-MgmtPorts-Internet, Deny-Storage-http, Deny-Subnet-Without-Nsg | Network and storage guardrails, no identity |
| Include, identity (`mg-landingzones`) | Enforce-TLS-SSL-Q225 | TLS in transit. MySQL/PostgreSQL deploy members removed (R4); their SSL effects set to Deny, deploy effects Disabled |
| Include (`mg-corp`) | Deny-Public-IP-On-NIC | No public IPs on NICs in corp |
| Include (`mg-identity`) | Deny-MgmtPorts-Internet, Deny-Subnet-Without-Nsg | Same guardrails as landing zones for the identity platform group |
| Add (`mg-management`) | Deny-Subnet-Without-Nsg | WP5 DP1 A (register F-020): the hub VNet is in subscription 1, which sits in `mg-management`, so every subnet there must have an NSG. The definition excludes GatewaySubnet, AzureFirewallSubnet, AzureFirewallManagementSubnet and RouteServerSubnet by default |
| Include (`mg-sandbox`) | Enforce-ALZ-Sandbox | Blocks network-connecting resource types in sandbox, no identity |
| Include, identity (`mg-decommissioned`) | Enforce-ALZ-Decomm | Blocks new resources and shuts down VMs in decommissioned subscriptions; saves cost |
| Replace with Terraform | Deploy-AzActivity-Log | Built-in effects are DeployIfNotExists/Disabled only, so no audit-only assignment exists (WP4 DP8 B). The setting is in `10-management`; the WP3 validator (V2) is the control |
| Replace with Terraform | Deploy-MDFC-Config-H224 | Members need Owner/Contributor/Security Admin (E4). The Defender security contact is set in `10-management` (WP4 DP7 A); Defender plans stay as they are (foundational CSPM is free) |
| Exclude | Enable-DDoS-VNET | A DDoS plan exceeds the budget |
| Exclude | Deploy-MCSB2-Monitoring | Needs User Access Administrator for a policy identity |
| Exclude | Enforce-GR-\*0, Enforce-Encrypt-CMK0, Enforce-GR-KeyVault | Identities and role assignments for guardrails we don't run in this lab |
| Exclude | Enforce-ALDO-Services (`local` archetype) | Azure Local disconnected operations, out of scope |
| Exclude | Audit-TrustedLaunch, Audit-UnusedResources, Audit-ZoneResiliency, Deploy-ASC-Monitoring, Deploy-SvcHealth-BuiltIn, DenyAction-DeleteUAMIAMA, Deny-Public-Endpoints, Deny-Public-IP, Deny-HybridNetworking, Audit-PeDnsZones, Audit-AppGW-WAF, Deny-Priv-Esc-AKS, Deny-Privileged-AKS, Enforce-AKS-HTTPS, Enforce-Subnet-Private, Enforce-ASR | No resource of their kind exists yet, or they conflict with the public state endpoint; re-assessed with the workload in WP6 |
| Defer | VM/VMSS/Arc monitoring and change tracking, Deploy-VM-Backup, Deploy-Diag-LogsCat, Deploy-AzSqlDb-Auditing, Deploy-SQL-TDE, Deploy-SQL-Threat, Deploy-MDFC-DefSQL-AMA, Deploy-MDFC-OssDb, Deploy-MDFC-SqlAtp, Deploy-GuestAttest, MDEndpoints\*, Deploy-Private-DNS-Zones, Enable-AUM-CheckUpdates, Enforce-ACSB | Each bills on trigger or needs a resource not yet deployed; re-assessed with a cost line in WP6 |

## How a change reaches Azure

The pipeline owns this stack (WP4 Step 5 proved the takeover: empty plan by the plan identity, no-op approved apply).

1. Change `scripts/wp4-gen-lib.sh` or `stacks/20-alz-core`, then regenerate: `bash scripts/wp4-gen-lib.sh <platform/alz@2026.04.2 library dir> lib/alz`. The alz provider caches that library under `.alzlib/` when it plans. Never hand-edit the JSON.
2. Open a PR. Any change under `lib/alz/` makes CI check and plan **every** stack, with the plan identity (Reader at `mg-alz` and on the subscription).
3. After review and merge, the push run plans again on main with the apply identity. It applies only after `production` approval, and only if that plan equals the plan reviewed on the PR.
4. The apply identity can write management groups and policy at `mg-alz`. It can grant only the roles in `policy-identity-allow-list.tsv` (conditioned RBAC Administrator, `00-bootstrap`). An assignment whose identity needs another role fails at apply. Widening the allow-list is a `00-bootstrap` change that the owner applies under elevation, and it needs a recorded decision, because the list excludes Owner, Contributor and User Access Administrator on purpose.
5. The owner holds Reader at `mg-alz`. An owner apply of this stack needs time-boxed GA elevation and is break-glass only.
