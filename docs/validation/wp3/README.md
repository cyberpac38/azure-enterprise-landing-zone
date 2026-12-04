# WP3 validation evidence: management stack

Raw outputs were reviewed in the project thread before each step was accepted. No subscription, tenant, client, object or workspace IDs appear here. The gate result is recorded by the engineering-standards gate (`phase-gate.sh wp3`), not in this file. Run IDs and timestamps used by the validator are in [`runs.env`](runs.env).

## What WP3 delivered

| Resource | Owner stack | Notes |
|---|---|---|
| `rg-mgmt-prod-eus2-001` | 10-management | `prevent_destroy` |
| `law-mgmt-prod-eus2-001` | 10-management | PerGB2018, daily cap 0.05 GB, 30-day retention, local auth disabled, `prevent_destroy` |
| `diag-activitylog-to-law-mgmt` | 10-management | Subscription activity log, 8 categories (replaces ALZ `Deploy-AzActivity-Log`) |
| `diag-stateblob-to-law-mgmt` | 00-bootstrap | State-account blob read/write/delete logs; inside the state RG's CanNotDelete lock, so owned by the stack that owns the lock |

Cost: US$0 standing. Worst case at the cap is about 1.5 GB/month; East US 2 retail is US$2.76/GB after a 5 GB/month free tier (Azure retail price API, 2026-12-03), so US$0 inside the free tier and US$4.14 without it.

## Steps

| Step | Date | What | Result |
|---|---|---|---|
| 0 | 2026-12-03 | Read-only checks: static checks, price, provider registration, names, diagnostic setting slots, baselines, owner plan | 4 creates; role assignments at subscription scope: 6 (baseline) |
| 1 | 2026-12-03 | PR #11: stack 10, ADR-0003 Amendment 1, bootstrap skip text | CI plan matched the owner plan; bootstrap plan empty |
| 2 | 2026-12-03 | Merge #11, first live CI apply (approved, compared) | A1, A2, A4, A5 passed; script stopped at A3 (D-7) |
| 2b | 2026-12-03 | A3, A9, A10 re-run | Passed (4 activity rows, inventory and controls unchanged) |
| 3 | 2026-12-03 | PR #12: Reader plan identity refreshes the live workspace (R1); no-op compared apply | R1 resolved: empty plan; apply step skipped on no changes |
| 4a | 2026-12-03 | Rehearsal destroy (owner) | Activity-log setting deleted; blob setting refused with `ScopeLocked` (R3) |
| 4b/4c | 2026-12-03 | PR #13: blob setting moves to 00-bootstrap (`removed { destroy = false }` in stack 10, owner import into bootstrap) | Forget + import, no Azure delete; bootstrap plan clean; activity log restored |
| 4d | 2026-12-03 | Rehearsal destroy completed (owner) | Stack 10 empty; blob setting and state RG untouched; no soft-deleted workspace |
| 4e | after the destroy (V8) | Rebuild through CI with `prevent_destroy`; owner plan matched the CI plan | New workspace created after the destroy; bootstrap plan clean |
| 5 | 2026-12-04 | Close-out PR; `scripts/wp3-validate.sh` on the branch and on `main`, then `phase-gate.sh wp3` | See gate log |

## Decisions (owner)

| # | Decision |
|---|---|
| DP1 A | Native azurerm resources, not `avm-ptn-alz-management` 0.10.0 (requires azurerm 4.x). ADR-0003 Amendment 1 |
| DP2 | Daily cap 0.05 GB/day, enforced by variable validation |
| DP3 | DCRs and AMA identity deferred with the VM policies (ADR-0003 D6) |
| DP4 B | (revised from A after R3) State blob logging owned by 00-bootstrap. No temporary lock removal as a standard process; blob logging kept |
| DP5 C | `prevent_destroy` on the resource group and workspace after the rehearsal |
| DP6 A | Rehearsal = owner destroy, then CI rebuild; CI has no destroy path |

CKV2_AZURE_21 remains skipped in 00-bootstrap: checkov only accepts `azurerm_log_analytics_storage_insights`, which requires a storage account key, and shared keys are disabled (WP1 W3). The control is the diagnostic setting, asserted by the bootstrap tests and V4. WP2 B1 ("remove in WP3") cannot be met without re-enabling shared keys.

## Defects and risks found during WP3

| # | Found at | Issue | Fix |
|---|---|---|---|
| R1 | Step 3 | Could the Reader plan identity refresh a workspace (shared keys are read)? | Resolved: refresh succeeds |
| R3 | Step 4a | A CanNotDelete lock covers extension resources: stack 10 could create the blob setting but never delete it | DP4 B |
| D-7 | Step 2 | `a=$(az ... 2>/dev/null \| jq)` under `set -e` ended the script silently | Validator has no `set -e`; every check tests its own result |
| D-7b | Step 2/2b | `az monitor log-analytics query` needs a preview extension; az waited on a hidden install prompt. The diagnostic auto-installed it on the owner's machine | Queries use `az rest` with stdin closed and a time limit |
| D-8 | Step 4e build | `set -e` does not apply inside `( ... ) \|\| stop`; local static checks in Steps 1 and 4b would not have stopped on failure (CI static jobs passed independently) | `&&` chains |
| D-9 | Step 4e | `WS_CREATED_BEFORE` was only written on a successful 4a and dropped from 4d | Value restored from the 4a/4d output |
| D-10 | Step 5 gate | V6 and V7 failed for two runs although every condition was true when checked by hand. The first validator read job and step results with `gh run view`, discarded gh errors, and did not print the conditions that failed | Validator reads every run and its jobs once through the REST API (`gh api`, the same path that returned the printed values), retries 3 times, prints gh errors and every condition |
| Note | Step 4c | 00-bootstrap state holds a stale `data.azurerm_client_config.current` (removed from code in WP2 O1); clears on the next owner apply | None needed |
