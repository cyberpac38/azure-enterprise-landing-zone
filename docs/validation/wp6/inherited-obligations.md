# WP6 inherited obligations, register review and decision points (review draft)

| | |
|---|---|
| **Status** | Accepted by the owner as the WP6 planning baseline (2026-12-10, decisions confirmed 2026-12-11). Not a gate result. |
| **Prepared** | 2026-12-10 |
| **Baseline** | main@2f257d3 (WP5 closed: `phase-gate.sh wp5` exit 0 on main@85310aa; record PR #30) |
| **Intended repo path** | `docs/validation/wp6/inherited-obligations.md` (first WP6 PR) |
| **Rule applied** | Findings Must Become Controls. Prior ADRs, lessons, findings and accepted risks reviewed before any WP6 design. |

## 0. Evidence sources

Read from the public repository at `main` and compared with the same paths at commit `2f257d3`. Identical.

| Source | sha256 |
|---|---|
| `evidence/findings-register.tsv` (28 rows, 17 columns) | `069b33f3291e05a84e79b5cb5915dab1c061280ba10a76ad0c79171b4244b535` |
| `scripts/platform-validate.sh` (P0-P22) | `ca4a2c9ca0723a0b7470cfc73c7615333d0ba46295f1511d1f5d9779ec748464` |
| `scripts/wp5-validate.sh` (W0-W5) | `6d8a82de2908583399276565491a3cae7e3b45fb0fc0816bba38b183071392e0` |
| `docs/validation/gate-record.tsv` (wp1-wp5) | `e0dd8fc087f8fcff795a45ebd14674677f5f2f0a93721874e806a209fe1b19dc` |

Also read: `implementation-work-packages.md` (WP6 row), ADR-0003, ADR-0004, ADR-0005, `lib/alz/README.md`, `lib/alz/expected-assignments.tsv`, WP4-LL-001, WP5-LL-001, `stacks/00-bootstrap`, `stacks/20-alz-core/main.tf`, `scripts/ci-changed-stacks.sh`.

Limitation: this session reads public files only. It has no GitHub API or Azure access. Owner check (WSL, read-only):

```bash
cd ~/src/azure-enterprise-landing-zone && git fetch -q && git rev-parse --short origin/main \
 && sha256sum evidence/findings-register.tsv scripts/platform-validate.sh scripts/wp5-validate.sh docs/validation/gate-record.tsv
```
Expected: `2f257d3` and the four hashes above. Any difference means this review is stale.

## 1. What WP6 is (from the repository) and the frame

`implementation-work-packages.md` WP6: second PAYG subscription (manual creation, documented) placed in `mg-online`; spoke VNet peered to the hub; smallest sample workload agreed in this package; deferred policies re-assessed one by one with a cost line each. Acceptance: compliance report for subscription 2; an include/exclude decision recorded for each deferred policy. Rollback: destroy stack 40, cancel subscription 2.

| | |
|---|---|
| **Business problem** | WP4's landing-zone guardrails (`Deny-Storage-http`, `Deny-MgmtPorts-Internet`, `Deny-IP-forwarding`, TLS, subnet NSG at `mg-landingzones`) have never been proven against a real workload subscription (WP4 DP5 A deferred that proof to WP6). Until they are, the landing zone is a design claim. |
| **Business value** | Shows the thing hiring managers ask about: an application team gets a subscription that is governed from day one (policy, RBAC, network, logging, budget) without the platform team hand-building it. |
| **Budget** | US$25/month across the whole project. The existing budget is scoped to subscription 1 only (see N2). |

## 2. Findings register review (all 28 rows)

Counts at 2f257d3: 20 closed, 8 accepted, 0 planned. "Scope" says which subscription the row's control actually reads today.

| ID | Status | Control today | Scope | WP6 impact |
|---|---|---|---|---|
| F-001 | closed | P15b, P15d | repo, CI | Stack 40 inputs only from secrets. Sub 2's ID is not in the identifier list (N4) |
| F-002 | closed | P15a, P15c, P15d | repo, CI | No contact data for sub 2 enters CI (see N8) |
| F-003 | accepted | P15b, P15d, P15f | 5 identifiers | Sub 2 ID must never be exposed: scans must include it before its first CI run (N4) |
| F-004 | closed | P15f | CI | None |
| F-005 | accepted | P17a-c | sub 1 workspace | A security contact write on sub 2 routed to the workspace breaks the ≤4-row boundary (N8) |
| F-006 | closed | P12d | CI | New jobs keep `shell: bash` |
| F-007 | closed | P3 | lib/alz | Only if WP6 changes `lib/alz` (DP3) |
| F-008 | closed | P6 | lib/alz | Same |
| F-009 | closed | P10b | sub 1, mg- | Subscription creator gets Owner on sub 2 (N3); P10b counts sub 1 only |
| F-010 | accepted | P8 | sub 1, mg- | None new; see DP9 for the general pattern |
| F-011 | accepted | P4b | mg- + sub 1 | Boundary "0 assignments at every mg- scope and the subscription": sub 2 is not read (N10) |
| F-012 | accepted | P13 | sub 1 | Sub 2 gets its own Defender plans and cost; P13 reads sub 1 only, so the boundary is unenforced on sub 2 (N10) |
| F-013 | closed | test + P19 | sub 1 eastus2 | Same constraint repeats on sub 2: one watcher per subscription per region (N9) |
| F-014 | closed | P15e | CI | None |
| F-015 | closed | P15e | CI | Every new WP6 "none found" check needs a positive control |
| F-016 | closed | per-scope reads | mg-, sub 1 | Sub 2 RBAC checks must read sub 2's scope explicitly |
| F-017 | accepted | P15a | tags | Stack 40 tags use TAG_OWNER only |
| F-018 | closed | P0 | constants | WP6 adds no role constants without P0 coverage |
| F-019 | closed | register-check CI + daily | repo | Daily schedule can silently stop (N6) |
| F-020 | closed | P3, P7b | sub 1 | Sub 2 inherits `Deny-Subnet-Without-Nsg` from `mg-landingzones`; prove live on sub 2 |
| F-021 | closed | P15d paging | CI | None |
| F-022 | closed | P10, P18 | Tenant Root | Sub 2 sits under Tenant Root until placed; the `sys.*` set applies to it |
| F-023 | accepted | wp5 W1, P13 | sub 1 | WP6 validator must carry the resource-type baseline for both subscriptions |
| F-024 | closed | state-preflight, P20 | state | **Obligation 1.** Stack 40's first PR is the first live test of the CI `::error::` path |
| F-025 | accepted | P21, hub test | sub 1 hub | **Peering is explicitly NOT accepted.** Must be re-decided before any peering (DP5) |
| F-026 | closed | LL sentence + owner review | step scripts | Control is a document line and manual review (N7) |
| F-027 | closed | hub test + LL sentence | stack 30 | Same pattern as F-026 (N7) |
| F-028 | closed | P22 | repo | WP6 close-out needs its record PR; P22 will expect wp1-wp5 recorded when `wp6-validate.sh` exists (already true) |

## 3. Accepted risks (8): what WP6 does to each boundary

| ID | Boundary today | WP6 pressure on it | Review / expiry | Needed |
|---|---|---|---|---|
| F-003 | 5 identifiers, runs before FIX_AT | A 6th identifier appears | 2027-03-08 / – | N4, DP4 |
| F-005 | ≤4 contact-write rows in sub 1 workspace AzureActivity | Sub 2 activity log + a sub 2 security contact | 2027-03-08 / **2027-03-12** | N8, DP8 |
| F-010 | WP1 V5, WP1 V8, WP2 V9 | None directly | 2027-03-08 / – | DP9 |
| F-011 | 5 definitions, 0 assignments (mg- + sub 1) | Sub 2 not read | 2027-03-08 / – | N10 |
| F-012 | Discovery + FoundationalCspm, Defender cost 0 (sub 1) | Sub 2 has its own plans and cost | 2027-03-08 / – | N10 |
| F-017 | TAG_OWNER only | None if tags unchanged | 2027-03-08 / – | none |
| F-023 | WP4 V13 resource-type line only | WP6 validator inherits the baseline duty | 2027-03-08 / – | DP9 |
| F-025 | Hub: 1 empty subnet, 0 custom rules, **0 peerings**, 0 public IPs | WP6 peers the hub; workload traffic appears | 2027-03-08 / – | DP5 |

Seven of eight reviews fall on **2027-03-08** and F-005 expires **2027-03-12**. That is obligation 3.

## 4. WP5 carry-over obligations: none is a control yet

| # | Obligation | Why it is not a control yet | Proposed control |
|---|---|---|---|
| O1 | F-024 CI `::error::` path never exercised live | The prevention (state-preflight) worked in WP5, so the detection branch never ran. An untested detection is the F-015 failure class | DP7: a deliberate negative test on stack 40's first PR (preflight FAIL, CI FAIL with the named cause), then owner state init and rerun |
| O2 | WP6 breaks the closed wp5 gate | Concrete: wp5 **W4** pins `F-025=accepted` and `F-023=accepted`. Any WP6 status change to F-025 makes `phase-gate wp5` FAIL. W0 also re-runs the current P21, which WP6 changes. Same class as F-010, F-023 | DP9: one register row for the general rule rather than one per package |
| O3 | 7 reviews on 2027-03-08, F-005 expiry 2027-03-12 | register-daily detects only on the day after; and see N6, it may not be running by then | DP10 |
| O4 | wp5 W3 needs GitHub to keep run/job/step data for 3 runs | No evidence on how long GitHub keeps it. ADR-0004 says step conclusions survive log deletion, which is testable now on purged runs | DP11 + Step 0 check |
| O5 | WP5 LinkedIn draft unreviewed, not in the repo | Not a control item. Portfolio deliverable | Outside WP6. Raise separately |

## 5. New findings from this review (proposed register rows; not yet in the register)

Each is a candidate row. None is added until you accept it.

- **N1. WP5 created resources and closed without the destroy-and-rebuild rehearsal.** `implementation-work-packages.md` rule: "Every package that creates resources ends with a destroy-and-rebuild rehearsal before the next package builds on it." WP3 did one. The WP5 README contains no rehearsal record (searched for "rehears" and "destroy": no matches). WP6 is the package that builds on the hub. This does not invalidate the WP5 gate (its validator never checked it), so WP5 is not reopened, but the obligation is unmet. → DP1.
- **N2. The budget does not see subscription 2.** `LandingZone-Lab` (P12) is scoped to subscription 1. Spend in subscription 2 would trigger no alert, and the US$25 rule would be unenforced exactly where WP6 adds the only workload. → DP6.
- **N3. Neither standing identity can place subscription 2 in `mg-online`.** Microsoft Learn (management groups overview, "Moving management groups and subscriptions"): moving a subscription needs management group write and role assignment write on the subscription (example: Owner) **and** management group write on the target parent. The existing-parent requirement is waived only because new subscriptions start under the root group. The apply identity has Contributor (no role-assignment write) on subscriptions; the owner has Owner on a subscription they create but only Reader at `mg-alz`. WP4 placed subscription 1 through the owner's elevated first apply (stack 20 comment). → DP2. Also: the creator's Owner on subscription 2 is new standing access, the F-009 pattern.
- **N4. ADR-0004's exposure controls know exactly five identifiers.** Subscription 2's ID is a sixth. Today it would not be masked (not a secret), and P15c/P15d would not detect it (the scan list `IDF` holds only the five). Needed before stack 40's first CI run. → DP4.
- **N5. Closed gates silently depend on the current register and platform validator.** wp5 W0 runs today's `platform-validate.sh` and W4 pins today's statuses. So every package will break the previous one's re-run (WP5 broke WP4 V13; WP6 will break wp5 W4). → DP9.
- **N6. register-daily may be disabled before the review dates.** GitHub disables scheduled workflows in a public repository after 60 days without repository activity. If the repo is idle after WP6/WP7, the 60 days end before 2027-03-08, so the F-019 control stops without failing. Only P16 at a gate would catch it. → DP10.
- **N7. Two closed rows rest on a document sentence or manual review.** F-026 (prevention = a sentence in WP5-LL-001; detection = owner reads pasted output) and F-027 (detection = a sentence in WP5-LL-001). This is the same weakness WP5 found in F-013 (G3). WP6 will produce many step scripts. → DP12.
- **N8. A Defender security contact on subscription 2 would break F-005's boundary.** F-005 accepts ≤4 `securityContacts/write` rows in the workspace; P17b fails at 5. If subscription 2's activity log goes to the central workspace (DP8) and a contact is set there, the row count rises. Security contacts are per subscription. → DP8.
- **N9. F-013 repeats on subscription 2.** Network Watcher is per subscription and region. A spoke VNet in subscription 2 makes Azure auto-create an untagged `NetworkWatcher_eastus2` there, which `Enforce-Required-Tags` (mg-alz) denies. The watcher must be created by Terraform, tagged, before the spoke VNet, as in WP5 DP5. Design constraint, no decision needed.
- **N10. Several platform checks read subscription 1 only** (`SUB=$(az account show)`): P4b (F-011), P8/P9 (exact roles), P10b (owner), P12 (budget), P13 (F-012 Defender plans and cost), P19, P21. WP6 needs the same controls on subscription 2 or the accepted boundaries are unenforced there. Design constraint: the WP6 package extends them; no decision needed beyond DP9's naming.

## 6. Decision points (owner)

Recommendation in **bold** with the reason. Nothing is built until you choose.

| DP | Question | Options | Recommendation |
|---|---|---|---|
| DP1 (N1) | WP5 rehearsal debt | A: rehearse stack 30 now, before WP6 builds on it: owner `terraform destroy` of 30 (hub, NSG, watcher, RGs), CI rebuild from main, P19/P21 + wp5-validate PASS again. Register row closed by that evidence. B: amend the rule (rehearse only in WP7's full teardown) by ADR amendment + accepted-risk row | **A.** Cost US$0 and nothing depends on the hub yet. After peering, a hub rebuild means destroying the peering and the spoke too. B weakens a rule at the first moment it costs effort |
| DP2 (N3) | Who places subscription 2 in `mg-online` | A: owner, time-boxed: owner gets Management Group Contributor at `mg-online` through a 00-bootstrap PR (local apply), moves the subscription with `az account management-group subscription add` or a stack-20 `subscription_placement` entry, then the grant is removed and P10b proves it gone. B: Global Admin elevation, as WP4 DP1 did. C: give the apply identity role-assignment write on subscriptions | **A.** Narrowest grant, at one MG, removed with evidence. B touches `/` scope. C gives the pipeline the right to grant roles on every subscription it can see. Stack 20 `subscription_placement` should still record the placement so drift is detected (CI plan shows it) |
| DP3 | Policy for `mg-online` | A: none of its own; it inherits `mg-landingzones` + `mg-alz` (today's TSV, 0 rows at mg-online). B: add assignments | **A.** WP6 acceptance is to prove the inherited denies live, not add new ones. No `lib/alz` change, so F-007/F-008 stay untouched |
| DP4 (N4) | Subscription 2's ID in CI | A: sixth identifier secret `AZURE_SUBSCRIPTION_ID_LZ1` via ADR-0004 Amendment 1; P15a exact set becomes 6; the exposure list adds it; F-003 boundary text names 6. B: look the ID up in Terraform by display name (no secret); still add it to the scans | **A.** Only secrets are masked before headers print (the WP4-LL-001 root cause). B leaves the ID unmasked anywhere Terraform or a step echoes it |
| DP5 (F-025) | Flow logs and the "0 peerings" boundary | A: VNet flow logs on the **spoke** only (workload NICs live there), storage account in subscription 2, 7-day lifecycle, no traffic analytics; F-025 re-scoped: hub keeps 0 IP configurations and custom rules, peering limited to exactly one (to the spoke); P21 updated. B: flow logs on hub and spoke. C: keep flow logs deferred and re-accept F-025 with peering | **A.** A VNet flow log records traffic on the VNet's IP configurations; the hub has none, so a hub flow log records nothing and adds a billable type to subscription 1 (breaks P19 and wp5 W1/W2). C peers with no traffic record at all. Free tier is 5 GB/month per subscription; traffic analytics has no free tier and would hit the 0.05 GB/day workspace cap |
| DP6 (N2) | Budget for subscription 2 | A: second budget on subscription 2 (US$10, same 4 notifications) and a platform check that the month-to-date sum of both subscriptions stays under US$25. B: move to one budget at billing-account or management-group scope | **A.** Subscription budgets are the scope already proven (P12). Whether a PAYG (MOSP) account supports a billing-scope budget is unverified; Step 0 checks it, and B stays open if it does |
| DP7 (O1) | F-024 first live test | A: deliberate negative test: Step script runs state-preflight and expects FAIL for stack 40, pushes the stack 40 PR, expects the CI plan to fail with the F-024 message, then owner inits state and reruns. B: preflight then PR, as WP5 | **A.** It turns an untested detection into evidence at the cost of one failed CI run, no Azure change |
| DP8 (N8) | Subscription 2 baseline | A: activity-log diagnostic setting to the central workspace (Terraform, AzureActivity ingestion is free); **no** security contact on subscription 2 (Defender notifies the Owner role by default: confirmed on subscription 1 in Step 0); creator Owner reduced to one direct Owner, checked like P10b. B: no central logging for subscription 2 | **A.** Central activity logs are the ALZ baseline and cost nothing; omitting the contact keeps F-005's boundary as accepted |
| DP9 (O2, N5) | Closed gates breaking by design | A: one register row (accepted) stating that a closed package's gate is a point-in-time record at its gate-record commit, and that `platform-validate.sh` + the newest `wpN-validate.sh` are the live controls; expansion control = P22 + gate-record. Retire F-023-style per-package rows into it at review. B: a new row per break (wp5 W4 now, others later) | **A.** B adds a row every package for the same cause. A states the rule once and still bounds it |
| DP10 (O3, N6) | Reviews due 2027-03-08 / F-005 expiry | A: (1) register-check gains a lead-time mode used only by the daily job: it fails 21 days before any review or expiry date (from 2027-02-15), so the owner is emailed while there is time; PR checks are not blocked. (2) P16 also fails if register-daily's last successful run is older than 2 days or the workflow is disabled, so a dead detector is itself detected. (3) Owner review session fixed for the week of 2027-02-22. B: rely on register-daily as is | **A.** Detection before the deadline, and a check that the detector itself is alive |
| DP11 (O4) | wp5 W3 run-data dependency | A: commit a W3 snapshot (run, job and step names and conclusions; run IDs are public; no identifiers) to `docs/validation/wp5/` in the first WP6 PR, register row accepted with boundary "3 runs, W3 only"; detection = wp5 W3 OPEN falls back to the snapshot. B: accept without snapshot | **A**, after Step 0 shows whether purged runs still return step data |
| DP12 (N7) | Step-script controls | A: put step scripts under `scripts/steps/` in the repo with a CI lint (every Azure-reading script pipes through the GUID mask, stdin closed) and move F-026/F-027 prevention to that test. B: keep manual review | **A.** WP6 will have the most step scripts yet; manual review of pasted output is the control that already failed once (F-026) |
| DP13 | Sample workload | A: one smallest available Linux VM (B-series), no public IP, `default_outbound_access_enabled = false`, auto-shutdown schedule, Standard HDD; deferred VM policies decided one by one. B: no compute; storage account only (HTTPS-only, TLS 1.2) | **A**, if Step 0 prices it under the headroom. It gives flow logs real traffic, proves `Deny-MgmtPorts-Internet` and `Deny-IP-forwarding` on a NIC, and makes the deferred-policy decisions (VM monitoring, backup, AMA/DCRs, guest attestation) real rather than paper. Estimated a few US$/month running continuously [verify in Step 0; the Retail Prices API was not reachable from this session]. B is the fallback if headroom is under ~US$8 |

Spoke address space: ADR-0005 reserves 10.101.0.0/16 upward for spokes. Proposal for the package: `10.101.0.0/24`, one workload subnet `/26` with its NSG inline (ADR-0005 pattern, F-027). Not a decision unless you want one.

## 7. Read-only Step 0 (scripted only after you accept this review and pick DPs)

| # | Check | Proves |
|---|---|---|
| S0.1 | Repo and hashes = this document's baseline; platform-validate PASS on main | Starting state |
| S0.2 | Subscription 1 month-to-date and last-month actual cost (Cost Management, az rest) | Headroom for DP6/DP13 |
| S0.3 | Retail prices for the VM SKU, disk, flow logs, peering in eastus2 (public prices API) | DP13 cost line |
| S0.4 | Owner and apply identity permissions at `mg-online` and on subscription scope (permissions API, no change) | N3 / DP2 basis |
| S0.5 | Whether a billing-account budget is possible on this account (GET only) | DP6 option B |
| S0.6 | Jobs API on one purged-log run and on the 3 W3 runs: steps and conclusions still returned | O4 / DP11 |
| S0.7 | register-daily: last runs and state, last repo activity date | N6 |
| S0.8 | Effective policy at `mg-online` via REST `atScope()` on an MG-level read, with the `mg-alz` 5 as positive control | DP3; WP5-LL-001 L1 |
| S0.9 | azurerm 5.15.0 schema for `azurerm_virtual_network_peering`, `azurerm_network_watcher_flow_log` (optional / computed / write_only flags) | WP5-LL-001 rule 3 |
| S0.10 | `az resource list` returns peerings or not (child resource) on a read of an existing VNet's children | Whether peering changes wp5 W1 |
| S0.11 | Stack 40 state container exists, blob absent (state-preflight FAIL for stack 40 = expected) | O1 / DP7 |

Creating subscription 2 is **not** in Step 0. It is an owner action outside Terraform that cannot be quietly undone (cancellation then deletion after Microsoft's retention period), so it gets its own step with change control and your explicit go.

## 8. What this document does not do

It defines no package, file changes, Azure changes or commands beyond the read-only hash check in §0. The register is unchanged until you accept rows N1-N10 and the DPs.
