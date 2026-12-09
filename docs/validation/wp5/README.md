# WP5 evidence: Connectivity

Plan: hub VNet in subscription 1 with NSGs, Network Watcher by Terraform first (F-013), no paid appliances. WP5 closes only when `phase-gate.sh wp5` returns PASS. This file records steps and owner decisions; the validators hold the checks.

## Inheritance

[`inherited-obligations.md`](inherited-obligations.md): all 18 WP4 findings, ADR-0004, WP4-LL-001 and the Findings Must Become Controls rule, accepted by the owner on 2026-12-09 together with gaps G1-G7.

## Owner decisions (2026-12-09)

| DP | Decision |
|---|---|
| DP1 (G7) | A: assign `Deny-Subnet-Without-Nsg` at `mg-management` through `lib/alz` (Step 2) |
| DP2 (G6) | A: `scripts/platform-validate.sh` holds the inherited controls (P0-P17, WP4 numbering); `scripts/wp4-validate.sh` stays as the WP4 record |
| DP3 (G1) | A: `scripts/register-check.sh` in CI selftest (required through `ci-result`) and daily (`register-daily.yml`) |
| DP4 (G3) | A: Microsoft default names `NetworkWatcherRG` and `NetworkWatcher_eastus2`, recorded as an ADR-0002 naming exception |
| DP5 (G3) | A: watcher in its own PR and CI apply before any VNet |
| DP6 | A: hub `10.100.0.0/22`, one subnet `/26` with its NSG, reserved ranges not created; ADR-0005 |
| DP7 | A: flow logs deferred to WP6, recorded in the register when the hub exists |
| DP8 (G2) | A: Defender plan and cost checks stay in P13; resource-type baseline per package; the WP4 V13 baseline break is recorded in the register in the step that creates the first network resource |
| F-005 | A: AzureActivity stays at 90 days; F-005 re-dated (review 2027-03-08, expiry 2027-03-12), with prevention P17a, detection P17b, readers P17c. No retention cut, no Data Purger role |

## Step 0: read-only verification (2026-12-09)

| Check | Result |
|---|---|
| Repository at main@9f46ced, clean | PASS |
| Subscription 1 in `mg-management`; `Microsoft.Network` registered; no network resources, no `NetworkWatcherRG` | PASS |
| No `Deny-Subnet-Without-Nsg` reaches subscription 1 (G7 confirmed live); definition at `mg-alz`: mode All, effect Deny by default, excludes Gateway, AzureFirewall, AzureFirewallManagement and RouteServer subnets | PASS; facts for Step 2 |
| Preflight: untagged `NetworkWatcher_eastus2` and untagged `NetworkWatcherRG` refused by `Enforce-Required-Tags`; tagged versions accepted; nothing created | PASS (F-013 premise proven) |
| azurerm 5.15.0: no inline subnet block on `azurerm_virtual_network`; `azurerm_subnet.network_security_group_id` exists, so the NSG is set when the subnet is created | PASS; facts for Step 4 |
| AzureActivity table: retention 90 days, total 90 (workspace 30) | Finding: F-005 premise was false |
| Contact-write rows: 4 (2 Start, 1 Failure, 1 Success) on 2026-12-08 14:05-14:39 UTC; caller email in all 4; the word "phone" only in the Failure row | F-005 boundary rewritten (worst case) |

Lesson from Step 0c: a phone-number regex without a leading `+` also matches dates, so those counts were discarded. The validators' phone pattern requires the `+`.

## Step 1: carry the controls forward (no Azure change)

`scripts/platform-validate.sh`, `scripts/register-check.sh` with its self-test (`scripts/tests/register-check.test.sh`: one pass case, nine failure cases), the register check in CI selftest and daily, register references moved from `validator:wp4:` to `validator:platform:`, F-005 rewritten, F-019 to F-021 added, WP4-LL-001 status closed, two stale "repository variable" comments corrected (identifiers are secrets since ADR-0004).

## Register `control_type` codes

Inferred from the WP4 rows and the owner's rule (not written down in WP4): 1 design constraint, 2 validator, 3 test, 4 monitoring, 5 accepted residual risk, 6 remediation plan, 7 ADR, 8 runbook or lessons learned, 9 exception with expiry.

Result (2026-12-09, accepted by the owner): PR #25 merged as `f10baa0`; push run 48321270169 compared clean with no apply; `register-daily` dispatch run 48321987774 passed; `platform-validate.sh` PASS on `main` (33 checks); `wp4-validate.sh` PASS on the branch (37).

## Step 2: subnet-NSG deny at `mg-management` (DP1 A, F-020)

`scripts/wp4-gen-lib.sh` maps `management` to a new `lz_management` archetype that adds the existing ALZ `Deny-Subnet-Without-Nsg` assignment; `lib/alz` regenerated from `platform/alz@2026.04.2`; `expected-assignments.tsv` 16 rows. Before the change, the unchanged generator must reproduce the committed `lib/alz` exactly (proves the right upstream library). CI plan of `20-alz-core`: exactly one create. After the CI apply: assignment read back (enforcement Default, no parameters, no identity) and preflight probes on subscription 1, nothing created: a VNet whose subnet has no NSG is refused; a VNet whose subnet has an NSG, and a VNet with no subnets (the Step 4 pattern), are accepted. F-020 closes in the Step 3 PR with a platform validator check for the probe.
