# WP6 evidence: Landing zone

WP6 delivers subscription 2 in `mg-online`, a spoke network peered to the hub, one small workload and a decision on every deferred policy ([plan](plan.md)). Like every package, it closes only on `phase-gate.sh wp6`.

## Inheritance

[`inherited-obligations.md`](inherited-obligations.md): all 28 register rows and 8 accepted risks reviewed before any design, WP5 carry-overs O1-O5, new findings N1-N11. Accepted by the owner 2026-12-10 as the planning baseline.

## Owner decisions (2026-12-10, confirmed 2026-12-11)

| DP | Decision |
|---|---|
| DP1 (N1) | A: rehearse stack 30 (owner destroy, CI rebuild) before WP6 builds on the hub |
| DP2 (N3) | **D** (revised after Step 0, [analysis](dp2-analysis.md)): the owner grants the apply identity Contributor and a temporary conditioned RBAC Administrator on subscription 2; CI places it in `mg-online` through stack 20; the temporary grant is removed. The first choice, A, needed tenant-wide elevation |
| DP3 | A: no `mg-online` assignments of its own; it inherits `mg-landingzones` and `mg-alz` |
| DP4 (N4) | A: sixth identifier secret `AZURE_SUBSCRIPTION_ID_LZ1` ([ADR-0004 Amendment 1](../../adr/0004-ci-logs-are-public-artifacts.md)) |
| DP5 (F-025) | A: VNet flow logs on the spoke only; F-025 re-scoped to exactly one peering |
| DP6 (N2) | A: a US$10 budget on subscription 2 and a combined cost check under US$25 at billing-account scope |
| DP7 (O1) | A: deliberate F-024 negative test on stack 40's first PR |
| DP8 (N8) | A: subscription 2 activity log to the central workspace; no security contact on subscription 2 |
| DP9 (O2, N5) | A: one register row (F-033): closed gates are point-in-time records |
| DP10 (O3, N6) | A: 21-day lead-time warning in the daily register run; P16b liveness; owner register review session in the week of 2027-02-22 |
| DP11 (O4) | A: committed W3 snapshot, P23 |
| DP12 (N7) | A: step scripts in `scripts/steps/`, linted in CI |
| DP13 | A: a small B-series VM (cost and quota proven in Step 0); size chosen in Step 8 |

## Step 0: read-only verification (2026-12-10 to 2026-12-11)

[`step0-evidence.md`](step0-evidence.md). Scripts: `scripts/steps/wp6-step0.sh`, `wp6-step0b.sh`, `wp6-step0c.sh`. Headroom US$18.86; billing account is MCA Individual; DP2 A not executable without elevation; mg-online effective policy = 13; step data survives log deletion; register-daily's first scheduled run came about 17 h late (F-039). Four defects in my own checks were found and re-run.

## Step 1: governance carry-forward (no Azure change)

| Change | Control |
|---|---|
| Register rows F-029 to F-040 (N1-N11, DP9, DP11); F-019 wording "within about 2 days" | register-check (CI, daily, P16) |
| `platform-validate.sh` P16b: register-daily active and a successful **scheduled** run within 72 h | F-034, F-039 |
| `register-check.sh` lead time (`REGISTER_LEADTIME_DAYS`), used only by `register-daily.yml`: an accepted risk due within 21 days fails the daily run, never a PR; self-test cases added | DP10 A |
| `scripts/step-lint.sh` + self-test in CI selftest; `scripts/steps/` | F-035 |
| `scripts/w3-snapshot.sh`, `docs/validation/wp5/w3-snapshot.tsv`, P23 | F-040 |
| ADR-0004 Amendment 1 (decision only: the secret is created in Step 3) | F-032 |
| P14 GUID hygiene now covers `docs/validation/wp6/` | P14 |

Planned rows point at the [plan](plan.md) step that will close them, so they resolve today. A planned row is not a control: its review date makes the register check fail if the step slips.

## Step 2: stack 30 destroy-and-rebuild rehearsal (DP1 A, F-029)

Plan correction (owner decision 2026-12-11): the plan said "CI rebuild via `workflow_dispatch`", but `terraform-ci` applies only on a push to `main`, taking the reviewed plan from the merged PR. The rebuild therefore went through a reviewed PR. No manual apply path was added to CI (owner: not for a rehearsal). Script: `scripts/steps/wp6-step2.sh`.

| Mode | When (UTC) | Evidence |
|---|---|---|
| `preflight` | 2026-12-11 15:32 | state = 5 addresses in the signed-in subscription; local plan "No changes"; both resource groups hold only Terraform's 3 resources; 0 locks, 0 peerings, 0 NICs; platform-validate PASS (41) |
| `destroy` | 15:49:38-15:51:05 | saved `plan -destroy` = exactly the 5 deletes, applied; both resource groups gone; 0 watchers, 0 VNets; state empty, state blob kept (F-024); a second run refused by the one-shot guard |
| `pr` | 17:18 | PR #32 (head `cd356db`), run 48818982842: only `plan (30-connectivity)`, 5 to add; the uploaded plan summary = the 5 deleted addresses as creates. **Negative control:** platform-validate on the branch failed exactly P19 and P21 (39 PASS) while the hub was absent |
| `merge` | 18:32 | `main@8a236b5`, push run 48835292325: "Plan on main matches the reviewed PR plan (5 change(s))", "5 added"; local re-plan "No changes"; every resource created after the destroy; watcher 17:23:33Z before the VNet 17:23:37Z, exactly one watcher (F-013 holds under a rebuild); hub `resourceGuid` changed; platform-validate PASS (41), wp5-validate PASS (49, W1 types unchanged) |

Defect (mine): the first package's local `terraform init` added hashes to the committed `.terraform.lock.hcl`, and the destroy precondition stopped on the dirty tree. Nothing was deleted. Version 2 runs `init -lockfile=readonly`; the owner restored the file after checking that only hash lines had been added.

Control (owner decision 2026-12-11, F-029): the rehearsal rule is now checked, not only written down. [`../rehearsals.tsv`](../rehearsals.tsv) records every stack CI applies (10 rehearsed in WP3; 20 by the WP4 DP10 A substitute, a reviewed `plan -destroy`; 30 here). `scripts/rehearsal-check.sh` fails when a CI-applied stack has no row or a row's evidence does not resolve; it runs in CI selftest (with a self-test of 2 pass and 11 failure cases) and as platform-validate P24. Stack 40 must add a `planned` row in its first PR (Step 6) or CI fails; the WP6 gate runs the check with `REHEARSAL_NO_PLANNED=1`, so Step 9 must turn it into `rehearsed`. Limit: the check proves a record with resolvable evidence exists, not that the rehearsal was done well; the owner's review of the step output covers that.

## Step 3: subscription 2 and its identifier controls (S3-1 A, S3-2 A, S3-3 A; F-032)

Owner decisions (2026-12-11): name `sub-lz-online-prod-001` (S3-1 A); created by a script through the subscription alias API, its ID only ever in variables and in the secret (S3-2 A); the owner registers the 13 providers every stack needs, because the providers run with `resource_provider_registrations = "none"` (S3-3 A). Explicit go for the creation given 2026-12-11 20:13Z.

| Part | When (UTC) | Evidence |
|---|---|---|
| 3a preflight (`scripts/steps/wp6-step3a.sh`, read-only) | 2026-12-11 20:02 | G1 the owner holds Billing account, Billing profile and Invoice section owner (1 account, 1 profile, 1 invoice section; the create-action name match found nothing, so G1 stands on the role names); G2 a new subscription lands under the Tenant Root group (no default management group); the tenant subscription policy blocks subscriptions leaving and entering the directory; G3 the 13 providers are Registered on subscription 1; G4 the name is unused |
| 3b create (`scripts/steps/wp6-step3b.sh`) | 2026-12-11 20:18 to 2026-12-12 20:13 | Three refusals at the alias PUT, `NotAllowed/NoAzurePlanFound`; nothing created. See Billing standing. Fourth attempt: alias `Succeeded` |
| 3b resume (v2 to v4) | 2026-12-12 21:40 to 22:33 | v4 `STEP3B_DONE`, V1 to V11 PASS: Enabled; exactly one subscription with the name; parent Tenant Root group; one role assignment (the creator's Owner); 0 resources; 13 providers Registered; Defender Free 16 plus the built-in Discovery and FoundationalCspm (the P13 baseline); no security contact; inherited policy = the 3 Tenant Root `sys.*`, plus `SecurityCenterBuiltIn` on the subscription itself (added when Microsoft.Security is registered); BS-family quota 0 of 10 in eastus2; repository secrets = the 6 names. Offer `PayAsYouGo_2014-09-01`, spending limit Off |

### Billing standing

The refusals were caused by billing, not by permissions. The read-only diagnostic (`scripts/steps/wp6-step3b-diag.sh`) showed the billing account and profile Active and the Azure plan enabled, but one invoice OverDue (dated and due 2026-12-09) and subscription 1's billing status PastDue. The owner paid on 2026-12-12; the invoice turned Paid at once, the billing subscription turned Active about 4 hours later, and the next create succeeded. Nothing watched payment status before this, and Step 3a checked roles only. An unpaid subscription can be disabled, which would have stopped subscription 1 as well.

Control (F-042): platform-validate P26 fails on any OverDue invoice in the last 400 days or any billing subscription that is not Active, and stops OPEN if it cannot read them. It prints counts only; billing account, profile and invoice-section IDs are not GUIDs, so the output mask would not catch them, and the check discards az errors for that reason. Limit: it runs when the owner runs platform-validate. CI holds no billing credential (ADR-0004), so between runs the invoice notices to the billing account owner are the only signal.

### Step 3b assumptions

Four assumptions in my script were wrong, found in turn as the owner ran it (F-043). Each stopped the script or reported OPEN or FAIL; none changed Azure beyond the intended subscription.

- A new subscription was not visible within 5 minutes of the alias succeeding (v1 stopped before the secret and providers; v2 added `resume` and a 15-minute wait).
- `az rest` resolves a `/subscriptions/<id>` URL through the local az profile, so it reported the subscription "not found" until the profile was refreshed (v3 runs `az account list --all --refresh`; platform-validate does the same).
- `Microsoft.Management`, `Microsoft.Authorization` and `Microsoft.Resources` were assumed registered on a new subscription; `Microsoft.Management` was not (v4 registers all 13; P25 checks them).
- V7 treated every Standard Defender plan as paid. Discovery and FoundationalCspm are Standard on every subscription by default and free; the rule is now the P13 rule.

### Controls added by the Step 3 PR

- ADR-0004 Amendment 1 is in force: six identifier secrets. P15a checks the exact set; P15c and P15d scan subscription 2's ID, which platform-validate finds by its display name and stops OPEN unless exactly one subscription has it (F-032 closed). The secret existed from 2026-12-12 22:33Z; no workflow uses it yet, and P15d scans every job log since the WP4 fix, so the scan covers that interval too.
- P25 (F-041): while subscription 2 is under the Tenant Root group it must hold 0 resources, only the creator's Owner, no policy assignment of its own except `SecurityCenterBuiltIn`, and the 13 providers; once in `mg-online`, the providers. P25b pins the tenant subscription policy (no subscription leaves or enters the directory). F-041 closes at Step 5.
- P26 (F-042): billing standing, as above.
- The Step 3 scripts are committed under `scripts/steps/` (step-lint covers them).

## Step 4: pipeline grants on subscription 2 (DP2 D part 1; S4-1 A, S4-2 A, S4-3 A)

Owner decisions (2026-12-13): the plan identity gets Reader on subscription 2 now, so CI plans of 00-bootstrap can refresh the new assignments before placement (S4-1 A). The temporary grant's register row is `planned` with an expiry date, because register-daily fails any *accepted* row within 21 days of its dates (S4-2 A). CI gets subscription 2's ID from the secret `AZURE_SUBSCRIPTION_ID_LZ1` as `TF_VAR_subscription_id_lz1` (S4-3 A; ADR-0004 Amendment 1).

Preflight `scripts/steps/wp6-step4a.sh` (read-only, 2026-12-14 12:45Z, `STEP4A_DONE`):

- G1: the owner's effective actions on subscription 2 are `*` with no Authorization notActions. The list also shows `Microsoft.Authorization/elevateAccess/action`, which comes from the owner's Global Administrator directory role (the known WP7 security-review item), not from Azure RBAC.
- G2: only the creator's Owner; no pipeline identity role.
- G3: the apply identity's RBAC Administrator at `mg-alz` has a version 2.0 condition (893 characters) naming the 5 allow-listed roles; allow-list = the variable default = `lib/alz/policy-identity-allow-list.tsv`.
- G4: 00-bootstrap (23 resources) plans "No changes" on `main@87bfb22` (Terraform 1.17.2, azurerm 5.15.0).

Change: `stacks/00-bootstrap` adds `subscription_id_lz1` and `azurerm_role_assignment.lz1` (plan Reader, apply Contributor, apply RBAC Administrator with the mg-alz condition, temporary: register F-044, expiry 2026-12-23). `tests/lz1-roles.tftest.hcl` asserts the three roles, the scope, and that the condition equals the mg-alz one. `terraform-ci.yml` passes `TF_VAR_subscription_id_lz1` to the plan and apply jobs (stacks that do not declare it ignore it). platform-validate P25 now accepts two states while subscription 2 is at root (Owner alone, or Owner plus the Step 4 grants); P25c checks the grants exactly, the condition against mg-alz, and fails the temporary grant after the F-044 expiry.

Not proven by this step: whether a conditioned RBAC Administrator satisfies the move (D-2). The Step 5 CI apply is the first proof; fallbacks are recorded in F-044.

Defect found by the validator on the Step 4 PR (PR #35, first run): P15b extracted secret names with `[A-Z_]+`, so `secrets.AZURE_SUBSCRIPTION_ID_LZ1` read as `AZURE_SUBSCRIPTION_ID_LZ` and failed as an unknown secret. It went unseen in Step 3 because P15b is a subset check and no workflow used the sixth secret yet, so its PASS was vacuous for the new name. The check failed closed. At the owner's request (2026-12-14) the correction prevents the class, not only this regex: one shared parser with GitHub's grammar (`scripts/lib/ci-names.sh`), its self-test in CI (digit-bearing name, round-trip of every allowed secret, one-parser lint), and in P15b a count check and a positive control. Register F-045; lesson [WP6-LL-001](../../../evidence/lessons-learned/WP6-LL-001-VACUOUS-PASS.md).

Step 4 result (2026-12-14 15:51Z, `STEP4_DONE`): PR #35 merged (`main@1aebdef`, push run compare-only for 10, 20, 30); the owner's local 00-bootstrap apply added exactly the 3 grants; re-plan "No changes"; platform-validate 46 PASS on main, P25 in the Step 4 state and P25c with the temporary grant (expires 2026-12-23). Owner accepted 15:54Z; D-2 stays an open risk with the fallbacks below.

## Step 5: subscription 2 into mg-online (DP2 D part 2; S5-1 A, S5-2 A, S5-3 A, S5-4 A)

Owner decisions (2026-12-14): landing-zone denies on the empty subscription are probed with a nested-template subscription-scope preflight, if a calibration on subscription 1 proves the method (S5-1 A, fallback: a short-lived empty probe resource group); each validator check is tightened in the same PR that changes the state it guards, with a negative control on the branch (S5-2 A); if the conditioned grant does not satisfy the move, first an unconditioned RBAC Administrator on subscription 2 only with the same expiry, then the owner's move under elevation plus an `import` (S5-3 A); register closures go into the grant-removal PR (S5-4 A).

Preflight `scripts/steps/wp6-step5a.sh` (read-only, 2026-12-14 17:50Z, `STEP5A_DONE`, A1-A8 PASS):

- A1 subscription 2 directly under the Tenant Root group. A2 its own-scope roles are exactly the Step 4 state (temporary grant conditioned, version 2.0). A3 the apply identity holds Management Group Contributor, Resource Policy Contributor and RBAC Administrator at `mg-alz`. A4 `mg-online` sits under `mg-landingzones` with no subscription and no assignment of its own.
- A5 the effective set at `mg-online` is 13 by name (Tenant Root 3 `sys.*`, `mg-alz` 5, `mg-landingzones` 5). On subscription 2 it becomes 14 with SecurityCenterBuiltIn (the plan's "13" was the group count, corrected).
- A6 calibration on subscription 1: a subscription-scope template that creates a resource group and deploys a nested VNet into it was refused by `Deny-Subnet-Without-Nsg` with a subnet without NSG and accepted with an NSG; the probe group did not exist afterwards. Method A is usable. It proves the mechanism with one policy; each Step 5c probe still names its own assignment and has a positive control.
- A7 `Enforce-TLS-SSL-Q225` has two storage members: `Deny-Storage-Tls` (Deny, so a TLS 1.0 storage probe is meaningful) and `StorageDeployHttpsEnabledEffect` (DeployIfNotExists; it acts on the Step 7a flow-log storage account, carried into the 7a plan).
- A8 subscription 2 holds 0 resources and 0 resource groups; platform-validate 46 PASS.

Change (Step 5b PR): stack 20 adds `subscription_id_lz1` and `subscription_placement["online"]` (subscription 2 → `mg-online`) and corrects the comment that said a move needs Tenant Root rights. platform-validate P25 accepts only the `mg-online` state: the 14 named assignments, the creator's Owner plus the P25c grants on the subscription, 13 providers, 0 resource groups and 0 resources (Step 6 extends it). Its earlier `mg-online` branch checked providers only, a vacuous pass of the F-045 class. Expected: the PR plans only 20-alz-core, exactly 1 create; platform-validate on the branch fails exactly P25 (negative control) until the apply.

Not proven by the PR: D-2 (whether the conditioned RBAC Administrator satisfies the move). The push-run apply is the first proof. The module retries AuthorizationFailed on placement, so a refusal appears as a slow failure (up to the azapi timeout).

### D-2 result

Step 5b PR (PR #36, run 49356590658, `STEP5_PR_DONE` 2026-12-14 18:24Z): only `20-alz-core` planned, exactly `create module.alz.azapi_resource.subscription_placement["online"]`, so the plan identity can plan the placement while subscription 2 is at root (D-3 proven). platform-validate on the branch failed exactly P25 (`parent=root`), the negative control.

Merge (`main@bb78aae`, push run 49360257497, 18:31Z): the compare passed (1 change); the apply was refused at once with **400 BadRequest**: "Permission to write and delete on resources of type 'Microsoft.Authorization/roleAssignments' is required on the subscription or its ancestors." The apply identity had held the conditioned RBAC Administrator on subscription 2 since 15:51Z. The move's permission check does not count a role assignment that carries an ABAC condition. **D-2 is disproven** (register F-046). Subscription 2 stayed under the Tenant Root group; main fails P25 until the move succeeds.

Fallback 1 (owner decision S5-3 A): the temporary RBAC Administrator on subscription 2 loses its condition, same expiry (F-044 re-scoped). `tests/lz1-roles.tftest.hcl` asserts no condition; P25c fails a conditioned grant. Then the failed apply job of run 49360257497 is re-run: same reviewed commit, same compared plan, production approval again; no new apply path.

Two step-script defects in this step, recorded for the duplicated-lookup controls (F-047, next governance PR): the first pr run stopped because its subscription-parent lookup was a weaker copy of the one in 5a and P25 and printed no value; the merge run printed `D2_FAILED` because it searched the whole job log for "AuthorizationFailed" and matched the module's retry setting in the plan output, not the error (the real error was 400 BadRequest; the conclusion happened to be right, the evidence was not).

### Step 5 result

- Fallback 1 (PR #37, `main@669d04e`): the owner's local apply updated the temporary grant in place to no condition (re-plan "No changes"; read-back Contributor and RBAC Administrator, both unconditioned).
- Move: the failed `apply (20-alz-core)` job of run 49360257497 was re-run on the same reviewed commit (production approval): compare 1 change, `Apply complete! Resources: 1 added`. Subscription 2's parent is `mg-online` (2026-12-14 about 20:20Z). Fallback 1 is what moved it; the conditioned design (D-2) was disproven (F-046).
- Inheritance lag: 30 seconds after the move subscription 2 showed only 4 effective assignments (Tenant Root 3 `sys.*` + SecurityCenterBuiltIn); a few minutes later all 14. A read-back right after a management-group move must poll, not read once.
- Read-back (2026-12-14 20:23-20:45Z, `main@669d04e`): mg-online 13, subscription 2 exactly the 14, 0 resource groups, 0 resources; platform-validate PASS (46, P25 mg-online state, P25c with the unconditioned temporary grant); wp5-validate PASS (54). Stack 20 owner re-plan 2026-12-15 12:17Z "No changes".
- Step 5c (`wp6-step5.sh verify`, 2026-12-15 12:22Z, `STEP5C_DONE`): on subscription 2 seven validate-only probes were refused, each naming its assignment (Enforce-Allowed-Locs, Enforce-Required-Tags, Deny-Storage-http, Enforce-TLS-SSL-Q225 via its Deny-Storage-Tls member, Deny-MgmtPorts-Internet, Deny-IP-forwarding, Deny-Subnet-Without-Nsg); the positive control was accepted; nothing was created. This is preflight evidence: Azure Policy refuses these requests today. Real resources are first tested in Steps 7-8.
- Step 5d (this PR): 00-bootstrap removes the temporary RBAC Administrator (owner local apply); P25c accepts Contributor only; P7c repeats the 5c probes on every platform-validate run from one template copy (`scripts/lib/lz-probes.sh`). F-031, F-041, F-044 closed.

### Step 5 script defects

Four step-script defects in Step 5, none of which changed Azure beyond what the step intended, all caught because the scripts failed closed or the owner's review read the output:

1. `wp6-step5.sh` v1 looked up subscription 2's parent with a weaker copy of the lookup in 5a and P25 (two reads, no fallback, no value printed) and stopped the first pr run with no evidence.
2. `wp6-step5.sh` merge printed `D2_FAILED` because it searched the whole job log for "AuthorizationFailed" and matched the module's retry setting in the plan output; the real error was a 400 BadRequest.
3. `wp6-step5f1.sh` rerun/readback re-planned stack 20 without exporting its two subscription variables ("No value for required variable").
4. A local stack-20 plan left an untracked `.alzlib/` (the alz provider's library cache), which is not in `.gitignore`.

Root cause (owner, 2026-12-14): the same logic is implemented in several scripts and the copies drift. Register F-047 (planned): shared helpers (`scripts/lib/`) for the subscription-2 lookup, its parent, the elevation check and Terraform variables; a lint with a self-test that fails a copy outside the helper; error extraction from the error block only; `.alzlib/` in `.gitignore`. `scripts/lib/lz-probes.sh` (this PR) is the first such helper.

### WP7 carry-forward

Owner recommendation (2026-12-14, Step 4a G1): the WP7 security review decides whether Global Administrator is still needed after the project, whether `elevateAccess` is needed for normal operation, and whether the role can be removed while the project keeps working. It is not proven yet and not a control (register F-048, planned).

### Step 5e: F-047 controls (owner decision 2026-12-15: before stack 40)

The Step 5 script defects above, plus two found while closing them (P1 printed a failed read as a wrong parent in the Step 5d negative control; every copy of the elevation check read an unreadable permission list as "off"), are closed by one set of shared lookups and a lint, recorded in [WP6-LL-001 Amendment 1](../../../evidence/lessons-learned/WP6-LL-001-VACUOUS-PASS.md):

| Control | What it does |
|---|---|
| `scripts/lib/az-lookups.sh` | subscription by name, subscription parent, management-group parent and list, elevation state, Terraform variables, Terraform error blocks; reads retried; an unreadable value is `unreadable`, reported OPEN |
| `scripts/tests/az-lookups.test.sh` | 26 cases with a stubbed az; replays the Step 5 defects a function can repeat |
| `scripts/lookup-lint.sh` + `scripts/tests/lookup-lint.test.sh` | fails a copy of any of 8 lookup texts outside the helper; closed records exempt by name; self-test plants every rule and finds the 4 real Step 5 copies with exemptions lifted |
| `platform-validate.sh` | preconditions, P1, P2, P25 use the helpers; P1 and P2 report an unreadable read OPEN |
| CI selftest | runs the lint, its self-test and the helper test on every PR and push |
| `.gitignore` | `**/.alzlib/` |

`scripts/steps/wp6-step5f1.sh` is replaced by the v2 that ran (adds `readback`), so the record matches what ran. After a management-group move, effective policy assignments appeared after a few minutes (4 of 14 at 30 seconds): a read-back must poll; this stays a rule for later moves, not a helper.

## Step 6: stack 40 part 1 (S6-1 A .. S6-6 A; F-024 live, F-030, F-036, F-037)

Plan: owner-accepted Step 6 plan (2026-12-15 20:00Z). Step 6a (read-only preflight, `scripts/steps/wp6-step6a.sh`, v2 that ran)
passed A1-A6 on 2026-12-15: elevation off; subscription 2 in mg-online and empty; the stack-40 state blob absent (state-preflight
fails "initialise state first", container present); Contributor allows the four writes; the central workspace is the one
subscription 1 sends to; billing-account month-to-date cost readable (run 1 was OPEN with the cause discarded: the helper now
reports the cause and backs off on throttling).

| Object in subscription 2 | Terraform address | Decision |
|---|---|---|
| `NetworkWatcherRG` + `NetworkWatcher_eastus2`, six tags | `azurerm_resource_group.network_watcher`, `azurerm_network_watcher.this` | F-037 (before any spoke VNet, Step 7a) |
| `budget-lz-online-prod-001`: US$10 monthly, actual 50/80/100 % + forecast 100 %, Owner role only, no email address | `azurerm_consumption_budget_subscription.lz_online` | S6-1 A, DP6 A, F-030 |
| `diag-activitylog-to-law-mgmt`: 8 activity-log categories to `law-mgmt-prod-eus2-001` | `azurerm_monitor_diagnostic_setting.activity_log` | DP8 A |
| no Defender security contact | (none declared) | F-036 |

Expected inventory: `docs/validation/wp6/sub2-inventory.tsv` (S6-2 A). Later steps add their rows in the same PR as the code.

| Check | Proves |
|---|---|
| P25 | resource groups and resources in subscription 2 = the inventory's rg/res rows, both ways, each with the six tags (was: 0 and 0) |
| P25d | exactly the inventory's budget: 10, Monthly, 4 alerts, Owner role, 0 email addresses |
| P25e | exactly the inventory's diagnostic setting: 8 categories to the central workspace |
| P25f | 0 security contacts on subscription 2; stack 40 declares none |
| P19b | the only watcher in subscription 2 is `NetworkWatcher_eastus2` in `NetworkWatcherRG`, eastus2, six tags, managed by Terraform |
| P27 | billing-account month-to-date cost (all subscriptions) < US$25 (S6-4 A); OPEN with the cause if unreadable |

The new reads are helpers in `scripts/lib/az-lookups.sh` (`lz_get`, `lz_inventory`, `lz_untagged`, `lz_budgets`, `lz_sub_diag`,
`lz_sec_contacts`, `lz_billing_mtd`; 45-case unit test). `lookup-lint.sh` has 13 rules (the budget, diagnostic-setting and
security-contact URLs, `group list --subscription`, `resource list --subscription`) and its self-test fails if the exempt list
ever holds more than 21 names.

F-024 live test (S6-3 A, S6-5 A): the PR's first stack-40 plan must FAIL at `terraform init` with
`F-024: 40-landing-zones has no state yet`. Outcome table: message present -> owner `init` then rerun (6c); init succeeds -> STOP
(the read-only plan identity created state: security finding); any other failure -> STOP and show the error blocks; message
missing -> STOP and fix the CI message in the same PR. The run ID is recorded in F-024's closure text by the Step 6 record PR.

Stack 40 rehearsal: `docs/validation/rehearsals.tsv` carries `40-landing-zones` as `planned` (WP6 Step 9, S6-6 A); the WP6 gate
refuses a planned row (`REHEARSAL_NO_PLANNED=1`).

Branch negative control (before apply): platform-validate FAILS exactly P19b, P25 (missing exactly the 2 inventory rows), P25d,
P25e; P25f and P27 PASS. F-030 and F-036 stay planned until the apply evidence is accepted (Step 6 record PR).

### Step 6 control: one write path for workflow state (owner decision 2026-12-16, F-049)

The Step 6 script stopped twice under `set -u` after its work was done (`S6_RUN1` after the second F-024 run,
`S6_MERGE` after the CI apply): both values had been written to the state file but never set in the running shell. The
owner required the class removed, not the two variables patched (WP6-LL-001 L8: "Workflow state must have a single write
path. Persisted state and in-memory state may not be maintained separately.").

| Control | What it does |
|---|---|
| `scripts/lib/step-state.sh` | `state_init FILE absent/new/resume`, `state_set KEY VALUE` (atomic write, set + export in the shell, re-read check), `state_load`, `state_has` |
| `scripts/tests/step-state.test.sh` | persisted, available at once, exported, resume, overwrite, values as text, refusals, old-format files, replay of both Step 6 stops |
| `scripts/state-lint.sh` + `scripts/tests/state-lint.test.sh` | no step script names `ENVF`, a home `.env` path outside `state_init`, or the helper internals; 10 closed records exempt by name (cap 10); 13 direct-access forms planted and refused |
| CI selftest | runs the lint, its self-test and the helper test on every PR and push |
| `scripts/steps/wp6-step6.sh` v3 | converted to the helper; finishes the Step 6 read-back (merge mode resumes after this PR) |

### Lint exemptions are a governed exception (owner rule 2026-12-16, F-050)

A cap in a self-test stops casual growth of an exemption list, but a PR could add a name and raise the cap together. The
exemptions of both lints now live in one data file, `docs/validation/lint-exemptions.tsv` (`lint`, `path`, `finding`), and
growth needs a new findings-register row:

| Control | Fails when |
|---|---|
| `register-check.sh` (CI, daily, P16) | a row cites a finding that is not `accepted` (so has no review date, closure criteria, boundary, expansion control); a row's file does not exist; the rows per finding and lint differ from the `lint-exemptions: <lint>=<n>` counts in that finding's boundary, either way |
| `exemption-diff.sh` (CI, against the PR base or previous push) | a row is added under a finding that already existed at the base; an existing finding raises a count or declares a new lint; an exempt file is edited while it stays exempt |
| self-tests | `register-check.test.sh` 6 exemption cases; `exemption-diff.test.sh` 10 cases in a throwaway repository (a mutated check that lets a row join an existing finding fails it) |

F-050 (accepted, review 2027-03-08) covers today's 21 lookup-lint and 10 state-lint exemptions: frozen validators and step
scripts that already ran. Removing an exemption only needs its row deleted and the count lowered. Limit: exemption-diff
compares with the base commit, so a change pushed straight to main would compare with the previous push; the main ruleset
allows no direct push.

### F-039 closure: register-daily scheduled runs (owner review 2026-12-17, WP6 B-0)

F-039 stayed open until 7 days of scheduled runs were observed with their delays recorded (owner decision 2026-12-11).
The owner fixed the window and the matching rule before the data was read (2026-12-16):

- Window: the 7 daily slots at 11:17Z from 2026-12-11 to 2026-12-17. The run created 2026-12-11T04:28:37Z (48713503246)
  belongs to the 2026-12-10 slot and is the finding's source evidence, not part of the window. 2026-12-18 is the reading
  day, not an eighth slot.
- Match: a scheduled run belongs to slot S if its `created_at` is in [S, S + 24 h). GitHub never starts a schedule early,
  but it does not label runs with their slot; a run more than 24 h late is therefore counted as a missing slot (fail-closed).
- Scheduling delay = `created_at` - slot (GitHub). Runner delay = `run_started_at` - `created_at` (GitHub). Completion =
  `updated_at`. A run that started and did not succeed is a failure of this workflow; a missing slot is a GitHub failure.

Result (`docs/validation/wp6/f039-slots.tsv`; `scripts/steps/wp6-f039.sh` re-fetches the runs from the GitHub API and
stops unless its recomputed table equals the committed file): every slot has exactly one run, all completed/success,
none missing, none duplicated. Scheduling delay 5h57m to 21h27m; runner delay 0 s; each run took 8-14 s. All delay is
GitHub scheduling, none is a failure of the workflow. The observed delay (up to about 21.5 h) is larger than the 17 h
recorded in Step 0; it is still inside "within about 2 days" and the 72 h P16b limit.

P16b (register-daily active and a successful scheduled run in the last 72 h) must PASS live on the PR branch and on main;
the slot table does not stand in for it.

Bootstrap note (engineering-assurance design, Stage A bootstrap contract): `scripts/steps/wp6-f039.sh` runs before the
evidence-contract framework exists. It is assured by the existing checks, two negative controls (the old register fails on
2026-12-19 for F-039's lapsed review; the new register fails when the slot file is missing) and owner review. It is not
equivalent to full framework assurance. It is one of the 21 approved evidence-lint exemptions (F-052, added in Stage A),
and Stage B's gate and Stage C's control-diff are run on it retrospectively (BS6); a failure reopens this closure. Stage R
replaces the dated `scripts/steps/wp6-step0c.sh` C2 check with `scripts/diag/schedule-slots.sh` and re-points F-039's
detection method to it.

## Engineering assurance Stage A: evidence contracts and the completion gate (ADR-0006, F-051, F-052, F-053)

The owner approved the Stage A design for build on 2026-12-18 (43 files: 26 created, 17 modified). Stage A puts L3 of
ADR-0006 in place: a step is done only when every row of its reviewed contract (`docs/validation/contracts/`) is verified
from evidence the step retrieved itself; `scripts/lib/evidence.sh` `ev_done` re-evaluates every row and alone prints the
token. Reference: [`docs/validation/evidence-contracts.md`](../evidence-contracts.md). Lessons and defect classes:
[WP6-LL-002](../../../evidence/lessons-learned/WP6-LL-002-ENGINEERING-ASSURANCE.md).

| Control | Where | Proves |
|---|---|---|
| `ev_done` over `wp6-assure-a.tsv` | `scripts/steps/wp6-assure-a.sh` | the stage's own delivery (P1-P12, NC1-NC3; M1-M7, NC4) |
| EVIDENCE records | exemption-diff, plan-compare, step/lookup/state/evidence-lint, register-check (`REGISTER_RECORD=1`) | what each control compared or scanned; 0 scanned is FAIL; base = head is FAIL; dispatch is NOT_APPLICABLE |
| evidence-lint E1-E7 | CI selftest | new step scripts finish only through `ev_done` and read CI evidence only through `scripts/lib/gh-lookups.sh` |
| exemption justifications | register-check (CI, daily) | each of the 52 exemption rows has its 8 fields; the 21 evidence-lint rows are the approved list (P9, M7) |
| independent verification V1-V6 | `scripts/steps/wp6-assure-a-verify.sh` | real-data OPEN and FAIL cases, a live dispatch, generated scripts, ledger deletions (owner-run, after merge) |

Run 49862058579 (2026-12-16) predates the records; its verified facts are kept in
[`evidence/49862058579.tsv`](evidence/49862058579.tsv). The new gate answers OPEN for that run, by design.

### Item 8: the plan jobs are read-only and the production approvals cannot authorise a resource change

Stage A changes `.github/workflows/terraform-ci.yml`, so `ci-changed-stacks.sh` selects all 5 stacks: the PR runs 5 plan
jobs and the merge's push run 4 apply jobs (00-bootstrap is never applied by CI), each behind a `production` approval.
These are the barriers, from the workflow as merged and from the live identity checks:

| # | Barrier | Evidence (machine-checked) |
|---|---|---|
| 1 | Plan jobs run only on `pull_request` from this repository; never on push or dispatch | `if:` text, P12 B2 (pr and merge), V3-pre a (pinned text, before the live dispatch) |
| 2 | Plan jobs have no environment and only `contents: read`, `id-token: write`; workflow default `permissions: {}` | P12 B1, B3 |
| 3 | Plan jobs sign in as the plan identity, which holds exactly Reader at mg-alz and subscription 1, Reader on subscription 2 and Storage Blob Data Reader on the state account: Azure refuses any write | P12 B4; platform-validate P9 and P25c (exact role sets, live) in rows P7 and M6 |
| 4 | Its federated credential accepts only the `:pull_request` subject; the apply identity's only `:environment:production` | V3-pre b (live, suffix only printed) |
| 5 | `terraform plan -lock=false` (no state lock write); no `terraform apply` in the plan job; the plan file is deleted and only the ID-free summary is uploaded | P12 B5, B6 |
| 6 | Apply jobs run only on a push to main after selftest and static succeed, in environment `production` (required reviewer) | P12 B7; V3-pre a |
| 7 | The apply job re-plans on main and `plan-compare.sh` compares that plan's summary with the summary reviewed on the merged PR; a difference stops the job before the apply step | P12 B8, B9; plan-tools self-test; the plan-compare EVIDENCE record |
| 8 | The apply step runs only when the compared plan has changes (`rc == '2'`) and applies exactly that saved plan | P12 B8 |
| 9 | P5 requires "No changes." exactly once and no "Plan:" line in each of the 5 PR plans, so every reviewed summary is empty | row P5 (live log regions of the 5 plan steps) |

What an approval can therefore do in this merge: start a job that plans on main and compares. If main's plan has any
resource change (`create`, `update`, `delete`, replace, `forget`), the summary is not empty and differs from the empty
reviewed one: the job stops before the apply step. If main's plan has no change, `rc` is 0 and the apply step is
skipped. Row M3 checks afterwards, from the jobs API, that all 4 apply jobs ran the compare and **skipped** the apply step.

Residual, stated precisely: `plan-summary.sh` lists resource changes only (`no-op` and `read` are dropped). A plan whose
only differences are output values, or state-only operations that show as `no-op` (an `import` or `moved` block), has an
empty summary and `rc` 2, so the apply step would run and write state. No Azure resource can change that way, Stage A
adds no `.tf` change, and P5 would already have failed on the PR for such a plan ("No changes." absent). Row M3 fails
if the apply step ran. Approve the 4 deployments only during the `merge` mode of `wp6-assure-a.sh`; reject any other
"Review deployments" request (V3).

### Owner steps (each needs the owner's own command; nothing runs automatically)

1. `pr` (about 55 min): `bash ~/wp6-stage-a/wp6-assure-a.sh pr` from the repository root, then paste the output.
2. Owner review of the pr evidence. An OPEN validator: `revalidate` (no commit).
3. `merge` with the owner's authorization: `WP6_SB_GO=merge-<PR> bash ~/wp6-stage-b/wp6-assure-b.sh merge`. For each of
   the 4 production deployment requests, one at a time, the script checks that it belongs to the merge push run and to
   one of the 4 expected apply jobs, prints the request and its safety evidence, and pauses. The owner approves only
   that deployment in GitHub (environment protection unchanged; the script never approves, rejects or cancels). The
   script then requires that job's compare to succeed and its apply step to be skipped before it presents the next
   request. A failed compare, an apply that ran, a changed request or an apply job started without being presented
   stops at once with the evidence kept; the owner then rejects or cancels in GitHub.
4. Independent verification on a fresh clone of main: `v1`, `v2`, `v4`, `v5`, `v3` (live dispatch, only with
   `WP6_SV_V3_GO=dispatch` after V3-pre passes), optional `v6`, then `report`.
5. Stage A acceptance request with the evidence list of the bootstrap contract (section 12). F-051 stays planned until
   Stage R.

## Engineering assurance Stage B: the pre-execution gate and the one self-test list (F-051, F-054; Stage A obligations O1-O5)

Stage B is bootstrap assurance (BS1-BS6), not full framework assurance: Stage C control-diff and Stage R are still open,
and F-051 stays planned until Stage R. Owner decisions 2026-12-20: D1 = A (no `assure.sh`, receipts, Assured-By trailer,
pre-push hook, actionlint or `tf.sh`), D2 (only an evidenced Cat 1 reopens accepted work), D3 (15 explicit ShellCheck
exemptions under F-054), D4 (ShellCheck 0.11.0 installed by the owner with pins).

| Item | What it does | Proved by |
|---|---|---|
| `scripts/ci-selftest.sh all` | The only list of CI self-tests (22 checks since Stage B r4), then sh-lint (`bash -n`, ShellCheck at the `assurance.conf` pin, `-S warning`) on every tracked `.sh` file except the 15 F-054 exemptions, the email scan on every tracked file, and L-ATT on step scripts added or modified since the fixed baseline `LZ_LATT_BASE` (92497db). The CI selftest job installs the pinned ShellCheck (sha256 checked) and runs only this. One `ci-selftest` EVIDENCE record. | `ci-selftest.test.sh` (seeded defects C0, S1-S6, OPEN cases, stale and untracked exemptions, L-ATT baseline cases, mutants CS1, CS2, LATT2, LATT3); contract rows P1, P3, P8, P11 |
| Self-gate | `ev_contract` and the first precondition run `ci-selftest.sh file "$0"` once; FAIL or OPEN stops the script before anything is recorded | `evidence.test.sh` self-gate cases, mutant M12; row P4 |
| Attempt pin | `gh_jobs` and `gh_job_id` without an attempt read the run's attempt once, pin it and print `attempt=N`; lookup-lint `--att` refuses an attempt-less call in step scripts | `gh-lookups.test.sh` (GL1), `lookup-lint.test.sh` (LATT1); row P18 |
| Active-run list | `gh_active_runs` lists every run it counts (id, status, time, event, head), each once | `gh-lookups.test.sh` (GL5); verify BV4 |
| V5 self-derivation | the Stage A verify V5 derives the merge commit, its parent and the scope count from git and checks exactly the 8 merge rows | `evidence.test.sh` synthetic repositories; verify BV3 (real ledger, no SA_* in the environment) |
| Retrospective | `docs/validation/bootstrap-retro.tsv`: B-0 and the 20 `.sh` files of the Stage A commit at 92497db; one Cat 3 row (2 SC2034 in `wp6-assure-a-verify.sh`, fixed in Stage B), no Cat 1 | row P5 re-measures every row |

L-ATT applies to every step script added or modified since the fixed baseline commit `LZ_LATT_BASE` of
`docs/validation/assurance.conf` (92497db, the accepted Stage A merge; verified to exist and to be an ancestor of HEAD,
else OPEN). A script whose content still equals its blob at that commit is not checked, so the accepted Stage A record
`wp6-assure-a.sh` (5 attempt-less calls) is kept unchanged; any edit or rename of it brings it under the rule. The residual risks of the dropped mechanisms are rows 1, 2, 3, 6 and 7 of `assurance-bypasses.tsv`.

### Owner steps (each needs the owner's own command; nothing runs automatically)

1. `pr`: `bash ~/wp6-stage-b/wp6-assure-b.sh pr` from the repository root (ShellCheck 0.11.0 on PATH), then paste the output.
2. Owner review of the pr evidence. An OPEN validator: `revalidate` (no commit).
3. `merge` with the owner's authorization. The script never approves, rejects or cancels (owner decision 4, S-25): it
   checks and presents each production deployment request, the owner approves it in GitHub, and the script verifies the
   job afterwards (compare success, apply skipped).
4. Independent verification on a fresh clone of main: `bv1`, `bv2`, `bv3`, `bv4`, `bv5` (your planted defect), `report`.
5. Stage B acceptance request.

### Stage B merge result (2026-12-22) and r4 (F-055, F-056)

PR #44 was merged as `cbca6ce` (tree = the reviewed head). Push run 51073092619: all 4 compares success, all 4 applies
skipped, no Azure change, platform-validate PASS on main; but **M3 FAILED and the merge ended STAGEB_MERGE_FAILED**. The
runner stopped on GitHub's post-approval state `queued` (F-055), C1 was not run, and requests 2-4 were approved after the
stop (F-056; all 4 approvals by the owner's account, confirmed). That result stays FAILED and its evidence is kept; the r3
runner `scripts/steps/wp6-assure-b.sh` and its contract are unchanged (it cannot run again: PR #44 is merged).

r4 (owner decision 2026-12-22 14:33Z, Option B): `scripts/lib/deploy-approval.sh` decides each request from one snapshot
and accepts `queued` only with a proven approval (request left pending, exactly one new review, every review approved for
production by the one allowed reviewer, type User, deployment queued after the presentation in GitHub time, nothing else
moving). `scripts/steps/wp6-assure-b-r4.sh` runs the C1 probe itself before OWNER ACTION and watches read-only after any
stop. Order: `pr` (its first rows, RP0-RP4, read the real run 51073092619 again and replay the new decision on it before
anything is pushed) -> owner review -> `merge` (the independent AC11 demonstration on the r4 push run) -> Stage B verify
`bv1`-`bv5`, `report` -> owner acceptance. Contract
`docs/validation/contracts/wp6-assure-b-r4.tsv`; tests `scripts/tests/deploy-approval.test.sh` (in `ci-selftest.sh all`).

### r4 merge result (2026-12-22) and the AC11 demonstration (F-055, F-056, F-057; owner approval 2026-12-23 15:58Z)

PR #45 was merged as `e45a3be`. Push run 51146457494: requests 1 and 2 were verified live (C1 confirmed, one approval
after presentation, compare success, apply skipped), so the corrected `queued` decision worked on real data. Request 3 was
approved before the runner presented it (SECURITY STOP) and request 4 after the stop (UNAUTHORIZED-AFTER-STOP). The owner
stated that they clicked both before their OWNER ACTION line because the guidance did not say which line authorizes a click
(F-056, usability and guidance contributing cause). **M3 FAILED** and is kept; no Azure change. M6 of that run was OPEN
(P27 billing read throttled, F-053 class) and stays OPEN until the owner accepts a disposition; no later PASS replaces it.

The AC11 demonstration repeats AC11 unchanged on a new merge: `scripts/steps/wp6-assure-b-ac11.sh` (the r4 runner rebound
to base `e45a3be`, replay rows dropped, merge logic unchanged), contract `docs/validation/contracts/wp6-assure-b-ac11.tsv`
(its M3 and M4 rows are character-identical to r4: P14), and the owner run sheet
`docs/validation/wp6/owner-approval-runsheet.md` (one click per OWNER ACTION line, STOP rule). The owner's offline drill
(DRILL_PASS, 2026-12-23) rehearsed that sheet; it is training evidence only.

**Declared AC11 test stimulus.** The PR adds one comment line to `scripts/ci-selftest.sh`. It is artificial: no function,
not an improvement, not a control. It is there only because a `scripts/ci-*` path makes all 5 stacks plan, so the merge push
run raises the 4 compare-only production requests AC11 needs; a tests-only PR plans no stack, a re-run of run 51146457494
fails its selftest job (F-057) before any apply job, and `workflow_dispatch` never plans or applies. P15 proves the file is
the base file plus exactly that line and that no workflow, stack, library or Terraform path changed. A later reviewed change
to that file may remove it.

F-057: `scripts/tests/deploy-approval.test.sh` built a presentation time from a bare time of day, so the suite failed on
every day after 2026-12-22 and blocked CI. It now uses the fixed UTC date; regression case D0 asserts the value.

Order: `pr` -> owner review -> `merge` (owner approves each request only after its OWNER ACTION line) -> Stage B verify
`bv1`-`bv5` -> owner acceptance -> WP6 Step 7a. Nothing here closes a finding; closure needs the evidence named in each row.

### r4 M6: subsequent-evidence disposition (owner acceptance 2026-12-23 18:43Z)

This is a separately accepted disposition, **not a retroactive M6 PASS**. The r4 merge run's M6 (platform-validate on
`e45a3be`, push run 51146457494) stays **OPEN** in its historical record: P27 (F-030 billing-account cost) was throttled
(F-053 class) while 51 other checks passed. Both M3 FAILED results (runs 51073092619 and 51146457494) are unchanged.

Subsequent read-only evidence on clean `main` = `origin/main` = `e45a3beda5613372f50abda906571fb6742f7529`:
`~/lz-evidence/wp6-assure-b-r4/m6-recheck-20261223T182146Z-1379847.out` (owner's machine): exit 0, RESULT PASS, 52 PASS
lines, 0 FAIL or OPEN lines, P9, P15c, P16 and P25c PASS (`M6_RECHECK_PASS`). An earlier attempt,
`m6-recheck-20261223T180053Z-1365926.out`, was interrupted by the owner (Ctrl-C) and is kept as OPEN (incomplete). The
owner accepted the subsequent evidence as satisfying the M6 question for Stage B; it closes nothing else.

### AC11 merge result and Stage B acceptance (2026-12-28)

PR #47 (head `15faa9c`, CI run 52294278697, `STAGEB_AC11_PR_DONE`) was merged as `78a2827`. Push run 52303632488: AC11 M3
**PASS** live (owner acceptance 2026-12-28T14:18Z): 4 of 4 requests C1-confirmed, each approved by `cyberpac38` after its
OWNER ACTION line, compare success, apply skipped; M1, M2, M4, M5 and NC2 PASS. M6 was OPEN (P27 throttled, F-053 class),
so the token is **`STAGEB_AC11_MERGE_OPEN`** and stays so. The owner accepted (2026-12-28T15:39Z) a subsequent-evidence
disposition, **not a retroactive M6 PASS**: read-only platform-validate on clean `main` = `78a2827`, exit 0, 52 PASS
(`~/lz-evidence/wp6-assure-b-ac11/m6-recheck-20261228T142512Z-1608449.out`), recorded in the read-only file
`m6-disposition-20261228.txt` (sha256 `9dbdfe69349525c769a1a70840f31309f6f01b1094d2ffbd7b05cf3a730edd24`; its line
"Owner decision: accepted 2026-12-28T15:39:09Z" is a literal the assistant copied from the message time, not a machine
capture). `STAGEB_VERIFY_DONE` (BV1-BV5, fresh clone at `78a2827`, 2026-12-28T16:14Z). The owner accepted Stage B
complete on 2026-12-28T17:44Z. The M3 FAILED results of runs 51073092619 and 51146457494 and the r4 M6 OPEN are unchanged.

## Step 7a: the spoke and its VNet flow log (S7a-1 A, S7a-2 A; ADR-0005 Amendment 1)

Stack 40 adds 5 Terraform resources in subscription 2 (the subnet is inline on the VNet, so the plan's 6 objects are 5
creates): `rg-network-online-prod-eus2-001`, `nsg-workload-online-prod-eus2-001` (no custom rules),
`vnet-spoke-online-prod-eus2-001` `10.101.0.0/24` with `snet-workload-online-prod-eus2-001` `10.101.0.0/26` (NSG at
creation, no default outbound access, no peering), `stflowonlineeus2001` (shared key **disabled**, S7a-1 A: initial
setting, not final; storage firewall default Deny with only the trusted Azure services bypass, 0 IP and 0 VNet rules,
owner decision 2026-12-29T14:23Z) and `fl-vnet-spoke-online-prod-eus2-001` on `NetworkWatcher_eastus2` (version 2, 7 days, no traffic
analytics, S7a-2 A provisional). `platform-validate.sh` P28 checks the deployed spoke; the inventory gains 4 rg/res rows
and one `flowlog` row (P25 leaves flow logs to P28, which reads the watcher's flow-log list, so P25 does not depend on
whether ARM lists the child resource). Limit: VNet flow logs record VM/VMSS NIC traffic; the proof that the flow log
writes to the shared-key-disabled account is a **Step 8** acceptance requirement.

**Storage firewall.** Microsoft documents flow logs to a storage account behind its firewall when "Allow Azure services
on the trusted services list" is set (Network Watcher FAQ). The bypass is broader than Network Watcher alone: every
service on the trusted list can reach the account's endpoint, and each still needs Entra ID authorization because shared
key is disabled. No IP or VNet rule is set; `public_network_access` stays "Enabled" only because the "selected networks"
mode needs it. azurerm 5.15.0 manages the account through Resource Manager only (no data-plane call), so the firewall
does not affect the CI plan or apply. Step 8 must still show flow-log writes succeeding without shared key; if they fail,
the firewall and the authentication path are the two candidate causes and must be told apart before any change.

**Real apply approval.** The merge raises one production request, `apply (40-landing-zones)`, which applies (not
compare-only). `scripts/steps/wp6-step7a.sh` runs the unchanged Stage B sequence through `scripts/lib/deploy-approval.sh`
with `DA_APPLY_JOBS='["apply (40-landing-zones)"]'` and `DA_EXPECT=apply`: the run's actual CI selection is checked first
(any other apply job stops before anything is shown), C1 confirms the job, OWNER ACTION names a REAL APPLY, the owner
approves in GitHub (the script approves nothing), then compare success and apply success, then a final read of the
completed run. Before any push and again before the merge, `scripts/ci-changed-stacks.sh` must select exactly
`["40-landing-zones"]`.

**After an apply, nothing is rolled back automatically.** Once the apply job has been approved, any stop is reported as
"Azure may have changed": a git revert is not a rollback, merge mode is never re-run, and recovery needs (1) the stack 40
Terraform state inspected, (2) the deployed resources in subscription 2 inspected, and (3) a recovery plan reviewed and
separately approved by the owner.

### F-060: an early approval can start the one real apply (owner acceptance 2026-12-29T14:23Z)

The F-056 residual (the environment's reviewer can click Approve before OWNER ACTION; detected, never prevented) was
carried by the Stage B acceptance of 2026-12-28T17:44Z in a compare-only context, where every apply step was skipped.
That acceptance did not address a real apply. On 2026-12-29T14:23Z the owner explicitly accepted, for the bounded Step 7a
implementation, that an approval clicked before OWNER ACTION may start the one reviewed production apply before the
SECURITY STOP detects it: acceptance of a known limitation, not proof that early approval is prevented. Boundary: one
authorized apply job, `apply (40-landing-zones)`; the reviewed five-create plan (the job's compare step applies nothing
else); no additional apply jobs (CI selection checked before push and before merge). M3 is a **detection** control
(SECURITY STOP, UNAUTHORIZED-AFTER-STOP, the "Azure may have changed" notice), not prevention. F-060 stays open as an
accepted risk after F-056 closes: review 2027-02-22; WP7 evaluates stronger prevention. Any other step or stack that
applies needs its own acceptance.

### F-058: single Owner on subscription 2 (Step 7a-0 B9, owner decision 2026-12-28)

Subscription 2 has exactly one Owner, the owner's account (Defender assessment "There should be more than one owner
assigned to subscriptions" Unhealthy since 2026-12-18). OPEN governed risk, not accepted: P25 keeps the Owner set exact
(no silent growth); WP7 must show a second Owner or break-glass account, or a tested recovery procedure. Global
Administrator elevation (F-048) is a candidate recovery path only, not assumed to work. The 5 guest and blocked-account
audit findings stay non-compliant audit findings: no matching assignment was found and Defender returned no assessment
(absent, not healthy).

## Step 8: workload VM and the flow-log write proof (S8-1 .. S8-8, owner decisions 2026-12-29T20:49Z and 21:01Z)

Stack 40 adds 5 Terraform resources in subscription 2, all in `rg-network-online-prod-eus2-001`:
`nic-vm-workload-online-prod-eus2-001` (one dynamic private IP in the spoke subnet, no public IP, no IP forwarding),
`vm-workload-online-prod-eus2-001` (Standard_B2ts_v2, Ubuntu 24.04 LTS image 24.04.202612220, SSH public key only, password authentication
disabled, no extensions; S8-4: the owner's dedicated public key, the private key never leaves the owner's machine),
`shutdown-computevm-vm-workload-online-prod-eus2-001` (daily 22:00 local, no notification; S8-5: the VM stays
deallocated after the proof), `diag-flowlog-writes-to-law-mgmt` on the flow-log account's blob service (category
`StorageWrite` only, to the central workspace) and a tag-only update of the OS disk
`osdisk-vm-workload-online-prod-eus2-001` (`azapi_update_resource`, azapi 2.14.0, the pin stack 20 already uses):
azurerm 5.15.0 cannot tag the disk Azure creates with the VM, and P25 requires the six tags on every resource. A
cloud-init loop makes outbound HTTPS attempts for 30 minutes after the first boot so the NIC has flows to log. No
peering (Step 7b), no firewall or role change, no policy assignment change.

**Owner action before the PR: register `Microsoft.DevTestLab` on subscription 2.** The shutdown schedule is a
`Microsoft.DevTestLab/schedules` resource. The 13 providers of Step 3b do not include it, and stack 40 registers no
provider (`resource_provider_registrations = "none"`; the plan identity is Reader), so without it the apply would stop
after the NIC and VM with a registration error. Registering is free and creates nothing. P25 now requires it (14
providers), and `wp6-step8.sh` refuses `pr` and `merge` until it reads Registered.

**The proof (S8-AC4, S8-AC5) and its limit.** `scripts/steps/wp6-step8.sh prove` is read-only. It reads the
diagnostic setting, the NIC's MAC address from Resource Manager, and `StorageBlobLogs` in the central workspace: the
account's `StorageWrite` rows since the merge, with operation, status, authentication type and whether the `macAddress`
segment of the blob name equals the NIC's MAC (helpers `lz_res_diag` and `lz_blob_writes` in `scripts/lib/az-lookups.sh`). It prints only counts, the hour, operation, status, authentication type
and whether the MAC matches; it never prints the blob name, URI, caller object ID, the MAC or any subscription ID. It
also checks, after the nightly shutdown, that the VM is deallocated and that platform-validate passes (cost, S8-AC7). PASS needs at
least one 2xx write into `insights-logs-flowlogflowevent` whose MAC equals the workload NIC's MAC, authenticated other
than by account key, and 0 account-key writes. This proves that Network Watcher writes flow-log data for the VM's NIC
into the firewalled, shared-key-disabled account. It does **not** prove what the blobs contain: the owner refused a
content read (S8-8 = NO: no temporary firewall exception, no data-reader role). Any 4xx is reported with its status
for the owner to classify (firewall versus authorization); nothing is changed until the owner decides.

### F-061: an early approval can start the one Step 8 apply (accepted for Step 8 only)

F-060's boundary is the Step 7a apply only. Step 8 applies through the same production approval, so the same limit
needs its own acceptance (S8-7). F-061 carries it for the bounded Step 8 implementation only: one apply job,
`apply (40-landing-zones)`, the reviewed plan of 5 changes (4 creates and the disk tag update). Detection, not
prevention (M3: SECURITY STOP, UNAUTHORIZED-AFTER-STOP, the "Azure may have changed" notice); no extra jobs, no
unreviewed plan, no automatic recovery. The owner accepts the exact register text in writing before the PR run; until
then the register says `ACCEPTANCE-PENDING` and `scripts/steps/wp6-step8.sh` refuses `pr` and `merge`.

### S8-3: policies still deferred after the first VM (owner decision 2026-12-29T20:49Z, provisional)

ADR-0003 D6 and Amendment 1 defer these assignments to the phase that creates the first VM. Step 8 creates that VM and
keeps them unassigned; the assignment baseline is unchanged (P25: exactly the 14 effective assignments). Each row is
reviewed at the WP6 close-out (Step 10) and again in WP7.

| Deferred | Why not now | Security consequence | Cost if assigned | Review |
|---|---|---|---|---|
| VM/VMSS/Arc monitoring and change tracking (AMA, DCRs) | proof VM, deallocated after the proof | no guest OS logs, metrics or change tracking for the VM | AMA ingestion into the capped workspace, a DCR, a policy identity | Step 10; WP7 |
| Deploy-VM-Backup | nothing to restore: the VM holds no data and is rebuilt by Terraform | the VM is not backed up | Backup vault, protected instance and snapshot storage | Step 10 |
| Deploy-Diag-LogsCat | Step 8 sets the one diagnostic setting it needs (`StorageWrite`) by Terraform | other resources' resource logs are not collected automatically | workspace ingestion per resource | Step 10; WP7 |
| SQL and OSS DB assignments | no database exists | none today | none today | when a database is planned |
| MDEndpoints\* (Defender for Endpoint) | Defender for Servers stays Free (F-012, P13 and P13b) | no EDR on the VM | Defender for Servers plan per VM | WP7 |
| Deploy-Private-DNS-Zones | no private endpoint exists | none today | none today | when a private endpoint is planned |
| Enable-AUM-CheckUpdates | the VM has no outbound internet access and stays deallocated | missing OS updates are not assessed | Azure Update Manager assessment (free), identity | Step 10 |
| Enforce-ACSB | guest configuration needs an extension; Step 8 disables extensions | the OS baseline is not audited | guest configuration per VM | WP7 |

Accepted consequences of the proof VM: it cannot patch (no outbound internet access), has no guest monitoring and no
backup. It is acceptable only because it holds no data, has no public IP, and stays deallocated after the proof.

### F-037 and F-038 closures

F-037 closes on the Step 7a merge evidence (one tagged watcher in subscription 2 after the spoke VNet, P19b PASS on
main). F-038 closes when P13b (the P13 Defender plan rule for subscription 2) passes on the Step 8 branch and on main;
the other subscription-1-only checks already have subscription-2 counterparts (P25, P25c, P25d-f, P19b, P27). The
Defender cost line stays subscription 1 only (F-053), stated in the register row.
