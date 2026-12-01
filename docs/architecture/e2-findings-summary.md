E2 Findings Summary
Date: 2026-11-27

ALZ Reference Architecture Analysis
Evidence Source:

avm-ptn-alz v0.23.0
commit 7a958bf
ALZ Library 2026.04.2
Findings
537 total planned resources
123 policy assignment placements
80 unique policy assignments
149 policy definitions
42 initiatives
198 role assignments
93 system-assigned identities
12 management groups
Key Observations
ALZ management groups and policy stack do not require the azurerm provider.
Deploy-MCSB2-Monitoring has a known authorization warning.
Current ALZ includes security and local management groups.
Option A (ALZ as-is) introduces significant policy, identity, and role-assignment complexity.
No Azure resources were created during the analysis.
No repository files were modified during the analysis.
Status
E2 Complete
