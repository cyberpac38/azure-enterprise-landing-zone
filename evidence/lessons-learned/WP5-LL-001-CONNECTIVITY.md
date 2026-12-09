# WP5-LL-001: Connectivity lessons (evidence gaps, first-run gaps, schema reading)

| | |
|---|---|
| **Type** | Lessons learned (6), with register findings F-022, F-024, F-026, F-027 |
| **Raised** | 2026-12-09, WP5 Steps 0-4 |
| **Owner** | Repository owner |
| **Severity** | Low: no credential, personal data or CI log exposure; no unplanned Azure change |
| **Status** | Closed at the WP5 gate when `phase-gate.sh wp5` returns PASS; every lesson below already has its control |

## Summary

WP5 built the hub network in four steps. Every step stopped at least once on its own checks before anything wrong reached Azure. The stops exposed six lessons: two about evidence that looked stronger than it was, one about a gap that only shows on a stack's first run, one about reading provider schemas, and two about the step scripts themselves.

## Lessons

| # | What happened | Why it mattered | Control (register) |
|---|---|---|---|
| L1 | `az policy assignment list --scope <subscription> --disable-scope-strict-match` returned 1 assignment; the subscription inherits 9. The CLI does not return assignments inherited from management groups. Step 0 check S0.5a relied on it | A clean answer from the wrong query proved nothing (the same failure class as WP4 F-015) | Effective assignments are read with REST `$filter=atScope()` and a positive control: the 5 `mg-alz` assignments must appear (P18 is OPEN without them) |
| L2 | That REST read showed 3 policy assignments on the Tenant Root group that no check knew: Microsoft's `sys.mfa-write`, `sys.mfa-delete`, `sys.blockwesteurope`. WP4's "nothing at Tenant Root" checked role assignments only | A scope can be "empty" for one resource type and not another | F-022: pinned as expected state, P18 fails on any change; P10 keeps role assignments at Tenant Root at zero |
| L3 | The first PR plan of a new stack failed (403 lock, 404 blob): the azurerm backend writes an empty state when none exists, and the plan identity is read-only on state | Every new stack hits this once; the fix must not widen the plan identity | F-024: `scripts/state-preflight.sh` before a new stack's first PR; CI names the cause; P20 |
| L4 | Step 0 recorded `azurerm_subnet.network_security_group_id` as settable. The schema shows it computed-only; the only setter is write-only and never stored | A design built on it would have lost drift correction for the subnet's NSG | F-027: schema facts are recorded with their optional, computed and write_only flags; ADR-0005 cites them; the hub test asserts the NSG is on the subnet |
| L5 | A step script printed the Tenant Root group ID (the tenant ID) unmasked into the private project chat | Not a CI log (ADR-0004 not breached), but the same identifier class | F-026: every step script masks all output at the outermost pipe (`sed -u` GUID mask) since Step 2 verify v3; the owner reviews pasted output before accepting |
| L6 | A diagnostic hung: one `jq` lost its input and waited on the keyboard. A step script's buffered mask hid all progress | Looked like a stuck Azure call; cost two re-runs | Step scripts run with `</dev/null` and stream through `sed -u`, so a missing input fails at once and progress is visible |

## What worked

- Stops before change: each `pr` mode proved the plan (exact creates, other stacks "No changes") before anything was merged, and each `merge` mode read Azure back before running the validators.
- Preflight probes (`az deployment ... validate`) proved the policy behaviour (subnet without NSG refused, with NSG accepted) without creating anything.
- The F-013 design constraint was proven in real conditions: creating the hub VNet did not make Azure add an untagged watcher.

## Rules carried forward

1. A check that returns "nothing found" needs a positive control in the same query.
2. "Nothing at scope X" must name the resource types it covers.
3. Schema facts are recorded with their optional, computed and write_only flags, never by attribute name alone.
4. Step scripts: stdin closed, output masked at the outermost pipe, streamed.
5. A new stack gets its state initialised by the owner before its first PR (`scripts/state-preflight.sh`).
