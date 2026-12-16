# 40-landing-zones

**Status:** WP6 Step 6 (part 1). Spoke, flow log, peering and the workload VM follow in Steps 7a, 7b and 8.

## Purpose

The workload landing zone in subscription 2 (`sub-lz-online-prod-001`, management group `mg-online`). Part 1 gives the
subscription its governance before any network exists:

| Object | Why | Register |
|---|---|---|
| `NetworkWatcherRG` + `NetworkWatcher_eastus2` (6 tags) | Azure would create an untagged watcher with the first VNet; Enforce-Required-Tags refuses it | F-037 |
| `budget-lz-online-prod-001`, US$10/month, alerts 50/80/100 % actual and 100 % forecast to the **Owner role** | subscription 1's budget cannot see subscription 2; no email address in code or state (S6-1 A) | F-030 |
| `diag-activitylog-to-law-mgmt` | subscription 2's activity log (8 categories) to the central workspace `law-mgmt-prod-eus2-001` (DP8 A) | – |
| no Defender security contact | a contact write would add rows past the F-005 boundary | F-036 |

## Inputs

`subscription_id_lz1` (default provider, subscription 2) and `subscription_id` (read-only alias `platform`, subscription
1), both from GitHub secrets in CI and `scripts/lib/az-lookups.sh` `lz_tfvars` locally. Never committed (ADR-0004).

## State

`tfstate-40-landing-zones/40-landing-zones.tfstate`. The first PR plan failed by design (WP6 Step 6, F-024 negative
test); the owner initialised the empty state once, then the job was re-run.

## Checks

`docs/validation/wp6/sub2-inventory.tsv` lists every object expected in subscription 2. `scripts/platform-validate.sh`
P25 (inventory exact both ways, 6 tags), P25d (budget), P25e (activity-log setting), P25f (no security contact), P19b
(watcher), P27 (billing-account month-to-date < US$25). `tests/part1.tftest.hcl` runs offline.

## Deploy / destroy

CI only, through a reviewed PR (production approval). Destroy only in the WP6 Step 9 rehearsal (owner, saved plan).
