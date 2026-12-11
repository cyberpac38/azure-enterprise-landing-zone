# WP6 plan: Landing zone (`stacks/40-landing-zones`, subscription 2)

Status: **Accepted by the owner 2026-12-11.** Each step still closes only on its own validation output.
Baseline: main@2f257d3. Inputs: [`inherited-obligations.md`](inherited-obligations.md) (accepted 2026-12-10), Step 0 evidence ([`step0-evidence.md`](step0-evidence.md), 0c re-run exit 0 on 2026-12-11), [`dp2-analysis.md`](dp2-analysis.md).
Decisions in force (owner): DP1 A, **DP2 D**, DP3 A, DP4 A, DP5 A, DP6 A, DP7 A, DP8 A, DP9 A, DP10 A, DP11 A, DP12 A, DP13 A. N1-N11 accepted; N11 a formal finding (72 h liveness, open until a longer observation period, "within about 2 days").

---

## 1. Project frame

| | |
|---|---|
| **Business problem** | WP4's landing-zone guardrails have never been proven against a workload subscription (WP4 DP5 A deferred that proof here). |
| **Business value** | A second subscription that is governed from the moment it exists: placed by code, policy inherited and proven live, least-privilege pipeline access, central activity logs, its own budget, a spoke network peered to the hub with traffic recorded. This is the "subscription vending" capability platform teams are hired to build. |
| **Objective** | Subscription 2 in `mg-online`; spoke VNet with flow logs, peered to the hub; one small VM; every deferred policy decided with a cost line; compliance report for subscription 2. |
| **Azure services** | Subscriptions (MCA), Management Groups, Azure Policy, RBAC, Cost Management budgets, Monitor diagnostic settings, Network Watcher (+ VNet flow logs), Virtual Network + peering, NSG, Storage (flow-log target), Virtual Machines (B-series). |
| **Out of scope** | Firewall, VPN/ExpressRoute gateway, Bastion, NAT gateway, public IPs, private DNS zones, traffic analytics, Defender plans above Free, a second region. |

### Assumptions (each tested where marked)
1. The owner can create subscription 2 under the MCA Individual billing account (billing permissions in B5 were inconclusive). **[tested in Step 3: creation is the test]**
2. The creator is Owner of subscription 2 (DP2 D-1). **[Step 3 read-back]**
3. The move accepts a conditioned RBAC Administrator (D-2), and the association plans while the subscription is at root (D-3). **[Step 5 CI run; failure is safe]**
4. Subscription 2 gets BS-family quota like subscription 1 (10 vCPU). **[Step 3 read-back]**
5. Peerings are VNet child resources and do not appear in `az resource list` (S0.10 inference). **[Step 7b read-back]**

### Risks
| # | Risk | Mitigation |
|---|---|---|
| R1 | Subscription creation is outward and slow to undo (cancel, then deletion after Microsoft's retention period) | Own step, explicit owner go, rollback = cancel; no resources until placed |
| R2 | Subscription 2 sits under Tenant Root before placement: only `sys.*` policies apply there | Steps 3-5 back to back; nothing deployed until Step 5 read-back shows mg-online and the 13 effective assignments |
| R3 | Sub 2 identifier printed in CI before it is masked | ADR-0004 Amendment 1 + secret + scan list before the first CI run that uses it (Step 3 before Step 5) |
| R4 | Temporary RBAC Admin grant outlives its purpose | Exception row with 1-day expiry after placement; register-check fails the day after; platform check fails while it exists |
| R5 | Flow logs or VM push cost or ingestion past the caps | No traffic analytics (0.05 GB/day workspace cap); 7-day blob lifecycle; VM auto-shutdown; sub 2 budget US$10 + combined billing-account check under US$25 |
| R6 | wp5 gate turns FAIL by design when F-025 changes (W4) | DP9 row first (Step 1), before F-025 is touched (Step 7b) |

---

## 2. Steps

One step at a time. Each step gets its own package (script with sha256, change control) only after the previous step's evidence is accepted. A step closes only on its validation output.

| Step | What | Repo files | Azure | Closes / creates | Validation (proves) |
|---|---|---|---|---|---|
| **1** | Governance carry-forward PR (no Azure change) | register +12 rows (§3); `platform-validate.sh` P16 liveness (72 h, schedule-event only, workflow active); `register-check.sh` lead-time mode (21 days) used only by `register-daily.yml`; `scripts/steps/` + step-script lint in CI (DP12) with a planted unmasked script as positive control; `docs/validation/wp5/w3-snapshot.tsv` (DP11); ADR-0004 Amendment 1 (DP4, decision only); `docs/validation/wp6/` README + inherited obligations; F-019 and WP5 README wording "within about 2 days" | none | rows added; F-035 (N7) closed; N11 detection live | CI green; register-check PASS incl. lead-time selftest; lint fails the planted script; platform-validate PASS incl. P16 liveness |
| **2** | Stack 30 rehearsal (DP1, F-029) | evidence only (README record) | owner `terraform destroy` of 30 (hub, NSG, watcher, 2 RGs); CI rebuild through a reviewed PR (production approval). Corrected 2026-12-11: CI applies only on a push to `main`; owner decision: no manual apply path | F-029 closed | `depends_on` keeps watcher before VNet; re-plan clean; P19/P21 + wp5-validate PASS on rebuilt resources; no auto-created watcher |
| **3** | Subscription 2 (owner, outside Terraform; **explicit go required**) + identifier controls PR | P15a exact set = 6; exposure scan list adds sub 2 ID; README record | 1 subscription (MCA), at root | F-032 (N4) closed | read-back: creator Owner (D-1), parent = root, quota, Defender plans default, notificationsByRole default; secret set; P15a/P15c/P15d PASS |
| **4** | 00-bootstrap PR (owner local apply) | 00-bootstrap: apply identity Contributor on sub 2 (permanent, ADR-0003 D7) + **temporary** conditioned RBAC Admin on sub 2; register exception row (expiry = placement + 1 day) | 2 role assignments on sub 2 | exception row opened | re-plan clean; roles read back exactly |
| **5** | Placement PR (stack 20, CI) + grant removal (00-bootstrap, owner) + live policy proof | stack 20 `subscription_placement` for sub 2 → `mg-online`; corrected stack 20 comment; 00-bootstrap removes the temporary grant | subscription moved; 1 role assignment deleted | F-031 (N3) closed; exception row closed | CI plan = 1 change in 20-alz-core; sub 2 parent = mg-online; effective set on sub 2 = 13; **landing-zone denies proven by validate-only probes on sub 2** (http storage, mgmt port from Internet, IP forwarding, subnet without NSG, location, tags; positive control accepted; nothing created); apply identity on sub 2 = Contributor only |
| **6** | Stack 40 part 1, with the **F-024 negative test first** (DP7) | stack 40: provider for sub 2; NetworkWatcherRG + NetworkWatcher_eastus2 (N9); sub 2 budget US$10, 4 notifications (DP6); sub 2 activity-log setting to the central workspace (DP8); tests; `docs/validation/rehearsals.tsv` row `planned` for 40 (else CI fails, P24); platform-validate subscription-2 checks (N10: placement, roles, owner, budget, Defender plans/cost, watcher, no security contact) + combined billing-account cost < US$25 | 1 RG, 1 watcher, 1 budget, 1 diagnostic setting (sub 2) | F-030 (N2), F-036 (N8) closed; F-024 CI path proven live | preflight FAIL for 40 → PR plan fails with the F-024 `::error::` → owner init → rerun green; apply; all new P-checks PASS; P17b row count unchanged |
| **7a** | Stack 40 part 2: spoke + flow log (before any peering, F-025 order) | spoke `10.101.0.0/24`, `snet-workload` /26 with NSG inline (ADR-0005 pattern, ADR-0006 spoke); storage account (HTTPS-only, TLS 1.2, no shared key, 7-day lifecycle); VNet flow log on the spoke, no traffic analytics | VNet, NSG, storage account, flow log (sub 2) | F-037 (N9) closed | no auto watcher; flow log enabled; storage settings; no paid network types |
| **7b** | Peering (both sides from stack 40, DP5 A) | peering hub↔spoke via provider alias; F-025 re-scoped (exactly 1 peering, hub 0 IP configs / 0 custom rules); P21 updated; DP9 row already covers wp5 W4 | 2 peerings | F-025 re-accepted with new boundary | peering Connected both sides; wp5 W1 unchanged (assumption 5); P21 PASS on new boundary |
| **8** | Workload VM + deferred policy decisions | VM (BS family, no public IP, no default outbound, auto-shutdown), NIC; decision record for each deferred policy (include/exclude + cost line) | VM, NIC, disk, shutdown schedule | F-038 (N10) closed when sub 2 checks cover all inherited controls | live denies on a real NIC (IP forwarding, mgmt port rule); flow log records VM traffic; compliance report for sub 2; cost read |
| **9** | Stack 40 rehearsal (work-package rule) | evidence only; `rehearsals.tsv` row for 40 becomes `rehearsed` | owner destroy 40, CI rebuild through a reviewed PR | – | same as Step 2 for stack 40 |
| **10** | Close-out | `wp6-validate.sh` + adapter (runs `rehearsal-check.sh` with `REHEARSAL_NO_PLANNED=1`); architecture diagram; README; cost estimate vs actuals; security review; WP6-LL-001; LinkedIn draft; gate-record row after the gate | none | – | **`phase-gate.sh wp6` exit 0** is the only closure, then the record PR |

Expected `git status` after each PR merges: clean, `main == origin/main`. Rollback per step is part of its package; summary: Steps 1, 3 (PR part), 6-8 revert PR; Step 2/9 re-run CI apply; Step 3 subscription = cancel; Steps 4-5 reverse the role/placement change through the same stack.

Decisions still to take inside later steps (not now): VM size and shutdown schedule (Step 8; B1s recommended over B1ls because 0.5 GiB is too small for the monitoring agent if VM monitoring is included); each deferred policy's include/exclude (Step 8).

---

## 3. Register rows added in Step 1 (IDs proposed)

Planned rows point at the WP6 README step that will close them, so they resolve today; their review dates make register-check fail if a step slips. A planned row is **not** a control and is not treated as closed.

| ID | From | Status after Step 1 | Closed by |
|---|---|---|---|
| F-029 | N1 WP5 rehearsal debt | planned (review 2026-12-31) | Step 2 |
| F-030 | N2 budget blind to sub 2 | planned | Step 6 |
| F-031 | N3 placement permissions (DP2 D) | planned | Step 5 |
| F-032 | N4 sub 2 identifier (ADR-0004 Amendment 1) | planned | Step 3 |
| F-033 | N5/DP9 closed gates are point-in-time records | accepted (boundary: gates recorded in gate-record.tsv; expansion control P22) | – |
| F-034 | N6 schedule disabled after 60 days idle | closed (P16 checks workflow state; register review session week of 2027-02-22) | Step 1 |
| F-035 | N7 step-script controls were sentences | closed (lint) | Step 1 |
| F-036 | N8 sub 2 security contact vs F-005 | planned | Step 6 |
| F-037 | N9 watcher before spoke on sub 2 | planned | Step 7a |
| F-038 | N10 sub-1-only platform checks | planned | Steps 6-8 |
| F-039 | N11 scheduled-path liveness | planned (review 2026-12-18; 72 h) | after 7 days of runs |
| F-040 | DP11 wp5 W3 depends on GitHub run data | accepted (boundary: 3 runs, W3 only; snapshot committed; steps survive log deletion per Step 0) | – |

## 4. Cost

| Item | Monthly (eastus2, Step 0 prices) |
|---|---|
| Steps 1-6 (roles, placement, watcher, budget, activity log) | US$0 |
| Storage for flow logs (MB, 7-day lifecycle) | < US$0.05 |
| VNet flow logs (5 GB/month free per subscription) | US$0 expected |
| Peering (intra-region, ~US$0.01/GB each way; peering meter not read in Step 0) | < US$0.05 at lab volume |
| VM B1s + S4 disk, 24x7 / with nightly shutdown | US$9.13 / about US$5 |
| **WP6 total** | **about US$5-9.5** |

Headroom from Step 0: US$18.86 (25 − November's US$6.14). Projected month: about US$11.5-15.6, under US$25. Sub 2 budget US$10 alerts before the VM alone could overrun it at 24x7.

## 5. Security

No new secrets except the sixth identifier (ADR-0004 Amendment 1). No personal data in CI. Pipeline gains Contributor on one more subscription (ADR-0003 D7) and one temporary role on that subscription for one apply. No public IP, no inbound internet, no management ports open. Owner's standing access on sub 2 = creator Owner (one direct Owner, checked like P10b).
