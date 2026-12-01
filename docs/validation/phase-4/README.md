# Phase 4 evidence: architecture design

Summary of evidence behind [ADR-0003](../../adr/0003-landing-zone-architecture.md). Raw outputs stayed outside the repo because they contain tenant, subscription and principal IDs.

| ID | Evidence | Result |
|---|---|---|
| E1 | Module and provider versions on the Terraform Registry | `avm-ptn-alz` 0.23.0, `-management` 0.10.0, hub-and-spoke 0.18.4, AMBA 0.5.0, `Azure/alz` 0.22.1. `avm-ptn-alz` 0.23.0 requires `azure/alz ~> 0.21`, `Azure/azapi ~> 2.12`, `hashicorp/time ~> 0.9`, no azurerm |
| E2 | Plan-only run of the default ALZ library (`v0.23.0`, commit `7a958bf`, `platform/alz@2026.04.2`), no apply | 537 creates: 12 MGs, 123 assignment placements (80 unique), 149 definitions, 42 initiatives, 198 role assignments, 5 custom roles. 55 assignments carry an identity (27 of them `DoNotEnforce`). `Deploy-MCSB2-Monitoring` needs Contributor + User Access Administrator outside the module. Tenant policy assignments unchanged before/after |
| E3 | Cost classification of the 55 identity-bearing assignments | 35 free, 20 billable on trigger, 0 billable standing. Policy-layer cost with no workload: US$0. Risk sits in modules supplying real IDs (DDoS plan, Log Analytics) |
| E4 | Roles required by included policy identities | Owner/Contributor members found in `Deploy-MDFC-Config-H224`, `Deploy-AzActivity-Log` and `Enforce-TLS-SSL-Q225`; resolved by disabling, replacing with Deny, or replacing with Terraform + Audit. No exceptions. Proof carried to the WP4 gate |
| E5 | Mapping to the 8 ALZ design areas | 4 in scope, 4 partial (3 for budget reasons). `local` archetype = Azure Local disconnected operations, excluded |

Decision: Option B (ALZ architecture, tailored implementation). Option A failed least privilege (C3).
