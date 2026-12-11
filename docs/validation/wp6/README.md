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
