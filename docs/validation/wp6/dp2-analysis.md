# WP6 DP2 revised analysis (placement of subscription 2) and finding N11

Status: **DP2 = D accepted by the owner 2026-12-10/11.** Based on Step 0 evidence (S0.4, B5) and Microsoft Learn.

## 1. What a move needs (Microsoft Learn, management groups overview, "Moving management groups and subscriptions")

| Where | Permission needed |
|---|---|
| The subscription being moved | `Microsoft.Management/managementGroups/write`, `.../managementGroups/subscriptions/write`, `Microsoft.Authorization/roleAssignments/write`, `.../roleAssignments/delete`, `Microsoft.Management/register/action` |
| Target parent (`mg-online`) | `Microsoft.Management/managementGroups/write` |
| Current parent | `managementGroups/write`, **waived when the current parent is the root group**. New subscriptions land in the root group (hierarchy settings unreadable to the owner; WP4 Step 0a recorded them unset) |

Side finding: the comment in `stacks/20-alz-core/main.tf` says moving a subscription "needs management group rights on Tenant Root". The root-exemption sentence contradicts it. That comment gets corrected in the WP6 PR that touches stack 20 (documentation defect, no control impact).

## 2. What each principal holds (Step 0 evidence)

| Principal | On the subscription (child) | At `mg-online` (target) | Can move? |
|---|---|---|---|
| Owner (creator) | Owner: roleAssignments/write = yes, managementGroups/write = yes (S0.4, read on subscription 1 as the stand-in) | `*/read` plus role-assignment read only (S0.4) | **No**: target write missing. Cannot grant itself (no roleAssignments/write at mg-online) |
| Apply identity | Contributor (to be granted, ADR-0003 D7): `*` minus `Microsoft.Authorization/*/Write` and `*/Delete` (S0.4 role definition), so MG write, subscriptions/write and register = yes; roleAssignments write/delete = **no** | Management Group Contributor at mg-alz, inherited: managementGroups/write = yes | **No** today: role-assignment write/delete on the child missing |
| Plan identity | none until placed (Reader at mg-alz only) | Reader | No (not needed: plan only reads) |

The single gap for each:
- **Owner:** target-parent write, which only an elevated Global Administrator can grant (`/` scope).
- **Apply identity:** role-assignment write/delete on the child subscription, which the owner **can** grant without elevation, because the owner is Owner of the subscription it creates.

## 3. Options

| | D: CI moves it (temporary grant on subscription 2) | B: owner moves it under elevation | Rejected |
|---|---|---|---|
| How | Owner's local 00-bootstrap apply grants the apply identity Contributor (permanent, D7) and **RBAC Administrator on subscription 2 only, with the mg-alz allow-list condition**. A stack 20 PR adds `subscription_placement` for subscription 2 to `mg-online`; CI applies after your production approval. A follow-up 00-bootstrap apply removes the temporary grant | Owner elevates (User Access Administrator at `/`, whole tenant), grants itself MG Contributor at mg-online, moves the subscription, removes the grant, turns elevation off | C (apply identity role-assignment write on every subscription); hierarchy default MG = mg-online (root write, affects every future subscription); create directly into an MG via the alias API (not evidenced in Microsoft's MCA page; still needs MG write) |
| Privilege added | One role, one empty subscription, one workload identity usable only from `main` + `production` approval | Tenant-wide UAA on a personal MSA Global Admin (already a WP7 security-review item) | – |
| Elevation | none | yes | – |
| Placement in Terraform | yes, and every later CI plan shows drift | manual move; stack 20 entry can still be added afterwards to detect drift | – |
| Unproven | (1) creator gets Owner on subscription 2; (2) the move permission check accepts a **conditioned** RBAC Admin; (3) the azurerm/azapi association plans with the plan identity while the subscription is still at root | creator Owner (same as D-1) | – |
| If it fails | CI apply fails with AuthorizationFailed; nothing moves. Fallback 1: same grant without the condition, same time box. Fallback 2: option B | elevation remains the fallback of last resort | – |
| Expected after move | Subscription 2 inherits the conditioned RBAC Admin from mg-alz, so the subscription-level grant is redundant and is removed | – | – |

## 4. Revised recommendation

**D.** It closes the only gap that the owner is allowed to close without elevation, keeps the move in Terraform (reviewed plan, compared apply, drift visible), and the extra privilege is one role on one empty subscription for one apply. It also keeps the WP4 rule that elevation is the exception, not the method. B remains the documented fallback.

Controls if D is chosen (become register row + validator checks in the WP6 package):
- Exception row: "temporary RBAC Administrator for the apply identity on subscription 2", boundary = that scope and the allow-list condition, expiry = 1 day after the placement apply.
- Detection: a platform check that the apply identity has **no** role at subscription 2 scope other than Contributor (P8 equivalent for subscription 2), and that subscription 2's parent is `mg-online` (P2 equivalent).
- Order: subscription 2 ID secret (DP4) exists before the stack 20 PR, so the plan never prints it.

Evidence gaps D-1 to D-3 can only be tested once subscription 2 exists. Each is checked read-only in the step that needs it, before anything is merged.

## 5. Finding N11 (register F-039, added in WP6 Step 1)

| Field | Value |
|---|---|
| title | register-daily's scheduled path was unproven: F-019's detection proved the cron line exists, not that it fires; first scheduled run came about 17 h late |
| source | WP6 Step 0 S0.7, 0b B3, 0c C2 (2026-12-10: 0 scheduled runs); 0c re-run 2026-12-11 11:39Z: 1 scheduled run, 2026-12-11T04:28:37Z, success (the 2026-12-10 11:17Z slot, about 17 h 11 min late) |
| type | validation gap; monitoring gap |
| status | planned |
| control_type | 2 |
| prevention_control | `validator:platform:P16` extended (fails if the workflow is not active or its last successful **schedule-event** run is older than 72 h: one interval + one observed delay + one dropped run) |
| detection_method | `validator:platform:P16` (same check, every gate) |
| owner | Repository owner |
| review_date | 2026-12-18 (one week of schedule evidence) |
| closure_criteria | Scheduled path observed operating (done: 1 run). Closes when 7 days of schedule-event runs (to 2026-12-18) show the delay distribution, P16 liveness (72 h) is in place and PASS, and F-019 and the WP5 DP3 text say "within about 2 days", not "within a day" |
| expansion_control | – (not an accepted risk) |

F-019 itself stays closed: its gate-time half (P16 in every gate, register-check on every PR and push) is proven. N11 covers only the daily path.
