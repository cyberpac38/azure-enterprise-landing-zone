# WP6 Step 0 evidence summary (review draft)

Status: all Step 0 OPEN items resolved by script output (0c re-run 2026-12-11 exit 0); evidence accepted by the owner 2026-12-11; DP2 re-decided: D. The scripts are in `scripts/steps/`. Nothing here is certified. 

Runs (all read-only, masked output, owner's WSL, baseline main@2f257d3):

| Script | sha256 | Run (UTC) | Result |
|---|---|---|---|
| wp6-step0.sh | 0251fa62… | 2026-12-10 13:41 | exit 2: 13 PASS, 1 OPEN |
| wp6-step0b.sh | 70b5c71c… | 2026-12-10 14:06 | exit 2: 3 PASS, 2 OPEN |
| wp6-step0c.sh | feab4a0a… | 2026-12-10 14:50 | exit 2: 2 PASS, 1 OPEN |
| wp6-step0c.sh (re-run) | feab4a0a… | 2026-12-11 11:39 | exit 0: 3 PASS |

## Evidence by area

| Area | Evidence | Status | DP effect |
|---|---|---|---|
| Baseline | main = origin/main = 2f257d3, 4 review hashes match, platform-validate PASS (39) | PASS | – |
| Cost headroom | Sub 1: Nov actual US$6.14, Dec MTD US$0.0067, budget forecast US$3.56. Headroom = 25 − 6.14 = **US$18.86**. Billing-account MTD query works and equals sub 1 MTD | PASS | DP13 price fits; DP6 combined check can use the billing-account query |
| Retail prices (eastus2) | B1ls US$0.0052/h (~3.80/mo), B1s 0.0104/h (~7.59/mo), B2pts_v2 ~6.13/mo; S4 HDD US$1.536/mo; VNet flow logs 5 GB free then US$0.50/GB; traffic analytics US$2.30/GB (no free tier); blob Hot LRS US$0.0184/GB. Peering meter not read | PASS (peering price open, negligible at lab volume) | DP13, DP5 |
| VM availability (sub 1) | All 9 B-series candidates regionally deployable; only zone 3 restricted (NotAvailableForSubscription). Quota: BS family 10, Basv2/Bsv2/Bpsv2 0 | PASS for sub 1; sub 2 re-checked when it exists | DP13 A feasible with BS family (B1s/B1ls), non-zonal or zone 1/2 |
| Placement permissions | Owner at mg-online: read only (no managementGroups/write). Owner at a subscription it owns: roleAssignments/write + managementGroups/write. Apply identity: Contributor (sub), MG Contributor, Resource Policy Contributor, conditioned RBAC Admin (mg-alz). Contributor excludes Authorization writes. Hierarchy settings unreadable (no role at root) | PASS (read) | **DP2 A not executable without elevation** (owner cannot grant itself MG Contributor at mg-online). Re-decision card open |
| Billing/budget capability | Agreement: Microsoft Customer Agreement, Individual. Billing-account budgets readable (0). mg-alz budget and cost: 404 (not usable). azurerm 5.15.0 has no billing-account budget resource. Billing permissions: 43 actions, none matched budget or subscription patterns (grep may miss names: inconclusive) | PASS (read) | DP6 A stands; DP6 B via MG ruled out |
| Run-data retention | W3 runs and 2 purged-log runs: all steps and conclusions returned; purged runs' logs 404. Log retention 90 days | PASS | DP11 A stands at lower risk: W3 does not depend on logs |
| register-daily | Workflow active, Actions enabled, cron `17 11 * * *` on main, created 2026-12-09 14:13Z. 2026-12-10: 0 scheduled runs. 2026-12-11 re-run: 1 scheduled run at 04:28:37Z, success (the 12-10 11:17Z slot, ~17 h late); the 12-11 slot had not run by 11:40Z | PASS (operates; latency up to ~17 h observed) | N11 formal finding (owner accepted); P16 liveness 72 h; "fails within a day" claim must become "within about 2 days" |
| Policy inheritance | mg-online effective set = 13 (mg-alz 5 + mg-landingzones 5 + Tenant Root pin 3), positive control present, 0 exemptions. Defender notificationsByRole On, role Owner (sub 1) | PASS | DP3 A proven; DP8 A basis |
| Stack 40 state | Container exists, 0 blobs; control blob for stack 30 present. F-024 CI pattern present in WP5's real first-run failure log | PASS | DP7 A will hit F-024 as designed |
| Schema (azurerm 5.15.0) | No write_only attributes on peering, flow log, watcher, VM, NIC, shutdown schedule, budgets, diagnostic setting, MG association, storage account. VNet `subnet` = optional+computed set of objects with `security_group` (string, not write-only). Flow log `retention_policy` block required. Storage `public_network_access_enabled` deprecated | PASS | Spoke follows ADR-0005 inline-subnet pattern |
| Peering vs wp5 W1 | `az resource list` omits VNet children (subnet exists, not listed) | PASS by inference; re-check live at peering | – |

## New finding proposed

**N11.** register-daily has never run on its schedule since it was created (2026-12-09). F-019's detection (`file:register-daily.yml#cron`) proves the cron line exists, not that it fires, so the "controls run between gates" claim is unproven. Proposed control: DP10 A liveness check in P16 (fails when no successful scheduled run in the last 2 days, or the workflow is not active), plus a register row. Root cause unknown until the 2026-12-11 data point.

## Step 0 defects (mine, all re-run)

S0.2 used an unsupported timeframe (and blamed throttling); S0.3 counted zone-only restrictions as unavailable; S0.7 counted a manual dispatch as schedule proof; S0.9/B4 read the VNet subnet as a block and then as a nested type. Each was re-checked in 0b/0c.
