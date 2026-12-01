# lib/alz: local ALZ library (Option B tailoring)

Loaded by `stacks/20-alz-core` alongside `platform/alz@2026.04.2` (ADR-0003 D2). Files are added in WP4:

| File (WP4) | Purpose |
|---|---|
| `alz.alz_architecture_definition.json` | The 11 management groups with `mg-` IDs (ADR-0002 Amendment 1) |
| `*.alz_archetype_override.json` | Archetypes with excluded assignments removed |
| `*.alz_policy_definition.json` | Custom policies: allowed locations, required tags |

## Assignment decisions (ADR-0003 D5)

Every upstream assignment not listed as included is excluded or deferred on purpose. Reasons:

| Decision | Assignments | Reason |
|---|---|---|
| Include | Deny-Classic-Resources, Deny-UnmanagedDisk, Audit-ResourceRGLocation, Deny-Storage-http, Deny-MgmtPorts-Internet, Deny-Subnet-Without-Nsg, Deny-IP-forwarding, Deny-Public-IP-On-NIC, Enforce-ALZ-Sandbox | Core guardrails, no identity, no cost |
| Include (identity) | Enforce-TLS-SSL-Q225, Enforce-ALZ-Decomm | TLS guardrails; auto-shutdown saves cost |
| Modify | Enforce-TLS-SSL-Q225: `MySQLEnableSSLDeployEffect` and `PostgreSQLEnableSSLDeployEffect` = `Disabled`; `MySQLEnableSSLEffect` and `PostgreSQLEnableSSLEffect` = `Deny`; any other Owner/Contributor member → Deny sibling or Disabled | No policy identity gets Owner or Contributor (E4) |
| Replace with Terraform + Audit | Deploy-AzActivity-Log, Deploy-MDFC-Config-H224 | Built-in members need Owner/Contributor (E4); activity-log diagnostic setting and Defender security contact configured directly in `10-management` |
| Exclude | Enable-DDoS-VNET | A DDoS plan exceeds the budget |
| Exclude | Deploy-MCSB2-Monitoring | Needs User Access Administrator for a policy identity |
| Exclude | Enforce-GR-\*0, Enforce-Encrypt-CMK0 (27, `DoNotEnforce`) | Identities and role assignments that enforce nothing |
| Exclude | Enforce-ALDO-Services (`local` archetype) | Azure Local disconnected operations, out of scope |
| Defer | VM/VMSS/Arc monitoring and change tracking, Deploy-VM-Backup, Deploy-Diag-LogsCat, SQL and OSS DB assignments, MDEndpoints\*, Deploy-Private-DNS-Zones, Enable-AUM-CheckUpdates, Enforce-ACSB, and all remaining upstream assignments | Each bills on trigger or needs a resource not yet deployed; re-assessed with a cost line in WP6 |

The WP4 gate checks that the deployed assignment list equals this table.
