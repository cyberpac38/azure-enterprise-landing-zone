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

Result (2026-12-09, accepted by the owner): PR #26 merged as `d5734ed`; push run 48329367325 applied one assignment (20-alz-core), 10-management compared clean with no apply. Read-back at `mg-management`: enforcement Default, no parameters, no identity. Probes: no-NSG subnet refused by `Deny-Subnet-Without-Nsg`, subnet with NSG accepted, VNet without subnets accepted, 0 network resources. `platform-validate.sh` PASS (33) and `wp4-validate.sh` PASS (37) on `main`.

Two lessons from the read-back, both now controls:

- `az policy assignment list --scope <subscription> --disable-scope-strict-match` does **not** return assignments inherited from management groups (it returned only the subscription's own `SecurityCenterBuiltIn`). Step 0 check S0.5a used it, so S0.5a was weak evidence; G7 still stood on `expected-assignments.tsv` and WP4 V3. Effective assignments are read with REST `$filter=atScope()` and a positive control (the 5 `mg-alz` assignments must appear).
- That REST read showed 3 policy assignments on the Tenant Root group that no check knew about: `sys.mfa-write` (Deny), `sys.mfa-delete` (DenyAction) and `sys.blockwesteurope`. All are built-in, created by a Microsoft application (2026-06-05 and 2026-10-16, before this project), with no identity, no notScopes and 0 exemptions. WP4 V10 checked only *role* assignments at Tenant Root. Owner decision (A): a platform dependency, pinned as expected state (register F-022, check P18). The first verify run also printed the Tenant Root group ID unmasked in the private project chat (not a CI log); the step scripts now mask all output at the outermost pipe.

## Step 3: Network Watcher first (DP4 A, DP5 A, F-013)

`stacks/30-connectivity` gets its first code: `NetworkWatcherRG` and `NetworkWatcher_eastus2`, East US 2 only (a variable validation refuses any other region), the six ADR-0002 tags, Microsoft default names (ADR-0002 Amendment 2). Network Watcher is free; flow logs, connection monitors and packet capture are not created. Offline test `stacks/30-connectivity/tests/network-watcher.tftest.hcl` (mocked provider). Expected CI plan: only `30-connectivity`, exactly 2 creates.

`scripts/platform-validate.sh` gains P7b (subnet-NSG preflight probe, F-020), P18 (Tenant Root policy pin, F-022) and P19 (watcher: names, region, tags, no flow logs or connection monitors, F-013). Register: F-013 and F-020 closed; F-022 added (closed); F-023 added (accepted): WP4 V13's resource-type baseline fails by design from this step on (DP8 A), so `wp4-validate.sh` is expected to FAIL on that one line only.

Result (2026-12-09, accepted by the owner): the first PR plan failed at `init` (run 48366276382: 403 on the state lock, 404 blob missing). A new stack has no state blob, the azurerm backend tries to write an empty one, and the plan identity is read-only on state by design. Fixed without a role change: the owner ran `terraform init` once (181-byte empty state), the failed jobs were re-run on the same commit, and only `30-connectivity` was planned, 2 creates. Recorded as F-024. PR #27 merged as `81b2afa`; push run 48378733039 compared and applied `30-connectivity` only. Read-back: both resources in eastus2 with the six tags, the only watcher in the subscription; resource types = WP4 baseline + `Microsoft.Network/networkWatchers`. `platform-validate.sh` PASS (36, including P7b, P18, P19); `wp4-validate.sh` FAIL on V13 resource types only (F-023, accepted by the owner).

## Step 4: hub network (DP6 A, ADR-0005)

`rg-connectivity-prod-eus2-001`, `nsg-shared-prod-eus2-001` (no custom rules) and `vnet-hub-prod-eus2-001` (`10.100.0.0/22`) with one inline subnet, `snet-shared-prod-eus2-001` (`10.100.0.0/26`), carrying the NSG in the same request and no default outbound access. Inline because, in the azurerm 5.15.0 schema, `azurerm_subnet.network_security_group_id` is computed-only and the NSG can be set only through the write-only `network_security_group_id_wo` (never stored, so drift is not corrected unless `_wo_version` is bumped). Step 0 S0.7 listed both attribute names; reading the plain one as settable was wrong (it is computed-only). Offline test `tests/hub.tftest.hcl`. Reserved ranges are not created.

Controls: F-024 (state preflight before a new stack's first PR: `scripts/state-preflight.sh`; CI plan `init` names the cause; P20 detection), F-025 (flow logs deferred, DP7 A; boundary = empty hub, checked by P21). The CI workflow change makes this PR plan every stack: `00`, `10` and `20` must show no changes; `30` exactly 3 creates.

Result (2026-12-09, accepted by the owner): PR #28 merged as `89b04fd`; push run 48387895158 compared `10-management` and `20-alz-core` clean (no apply) and applied `30-connectivity`. Read-back: hub `10.100.0.0/22`, one subnet `10.100.0.0/26` carrying `nsg-shared-prod-eus2-001`, no default outbound access, 0 custom NSG rules, six tags. `NetworkWatcher_eastus2` is still the only watcher: creating the VNet did not make Azure add an untagged one, so F-013 is proven in real conditions. Resource types = WP4 baseline + watcher, NSG, VNet. `platform-validate.sh` PASS (38, including P19, P20, P21); `wp4-validate.sh` FAIL on V13 resource types only (F-023).

## Step 5: close-out

`scripts/wp5-validate.sh` is the WP5 gate (W0-W5): every platform control (P0-P21), the WP5 resource-type baseline (successor of WP4 V13, F-023), no billable network resource, the three Azure changes applied only through compared CI runs, the register rows WP5 resolved, and the documents below. `docs/validation/wp5/runs.env` holds its inputs (public run IDs, resource types; no identifiers). Lessons: [WP5-LL-001](../../evidence/lessons-learned/WP5-LL-001-CONNECTIVITY.md) (register F-026, F-027 added). WP5 closes only when `phase-gate.sh wp5` returns PASS.

After the gate (register F-028): a record PR adds the `wp5` row to [`gate-record.tsv`](../gate-record.tsv) and changes `README.md` to "WP0-WP5 closed". `platform-validate.sh` P22 fails any later gate while a gate before the newest validator is unrecorded or the README range disagrees, so status text cannot lag silently again (WP4's README did).

### Acceptance

| Work-package acceptance | Evidence | Check |
|---|---|---|
| Creating a subnet without an NSG is denied | Preflight on subscription 1: refused by `Deny-Subnet-Without-Nsg`; with an NSG accepted | P7b (every gate), Step 2 verify |
| No billable network resource exists (resource list reviewed) | Resource types = WP5 baseline; none of 15 paid network types present | W1, W2, P21 (0 public IPs) |
| Network Watcher by Terraform, tagged, before the first VNet (F-013) | Step 3 apply before Step 4; one watcher after the VNet | P19 |
| Hub per ADR-0005 | Address space, one subnet with its NSG, no peering, 0 custom rules | P21, `tests/hub.tftest.hcl` |
| Inherited controls keep running | P0-P17 carried from WP4; register check in CI and daily | W0, P16 |

### Cost

| Item | Monthly cost | Evidence |
|---|---|---|
| VNet, subnet, NSG, Network Watcher | US$0 (no charge for these resources) | W1 baseline; W2 no paid type |
| Flow logs, connection monitor, packet capture | Not used (DP7: deferred to WP6, F-025) | P19 (0 flow logs, 0 connection monitors) |
| Gateways, firewall, Bastion, DDoS plan, public IPs | Not deployed (ADR-0003 D6) | W2 |
| Defender | Built-in Discovery and FoundationalCspm only; Defender cost month-to-date 0 | P13 (F-012) |

WP5 adds nothing to the bill. The budget (US$25, alerts 50/80/100% and forecast) is unchanged (P12).

### Security review

| Area | Position | Control |
|---|---|---|
| Network exposure | No public IP; NSG with Azure defaults (inbound from the internet denied); no default outbound access on the subnet; no peering | P21 |
| Guardrails | Subnet-NSG deny now reaches subscription 1 (`mg-management`); tags and locations enforced from `mg-alz` | P3, P7, P7b |
| Tenant Root | No role assignments (P10); 3 Microsoft-managed policy assignments pinned (MFA for resource writes and deletes, West Europe block) | P10, P18 (F-022) |
| Pipeline identities | Unchanged: plan identity read-only on state (F-024 solved without widening it); apply identity Contributor on the subscription only | P8, P9 |
| Public CI logs (ADR-0004) | Plan summaries ID-free; every run since the fix scanned for identifiers, emails and phones, with a positive control | P15b-P15e |
| Visibility gap | No flow logs until WP6, bounded to an empty hub | F-025, P21 |
| Step-script output | Tenant ID printed once into the private chat (not CI, not the repository); scripts now mask at the outermost pipe | F-026 |
