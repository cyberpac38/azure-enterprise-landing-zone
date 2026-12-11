# 30-connectivity

**Status:** built in WP5 (closed 2026-12-09). WP6 Step 2 rehearses a destroy and a CI rebuild before WP6 builds on the hub (register F-029).

## Purpose

Minimal hub network in subscription 1. No firewall, gateway, Bastion or DDoS plan (ADR-0003 D6; US$25 budget).

| Resource | Name | Why |
|---|---|---|
| Resource group | `NetworkWatcherRG` | Holds the watcher. Microsoft's default name (ADR-0002 Amendment 2) |
| Network Watcher | `NetworkWatcher_eastus2` | Must exist, tagged, before the first VNet: Azure would otherwise create it untagged and `Enforce-Required-Tags` refuses that (register F-013) |
| Resource group | `rg-connectivity-prod-eus2-001` | Holds the hub |
| NSG | `nsg-shared-prod-eus2-001` | No custom rules (Azure defaults deny inbound from the internet) |
| VNet | `vnet-hub-prod-eus2-001`, `10.100.0.0/22` | Hub (ADR-0005). One inline subnet `snet-shared-prod-eus2-001` `10.100.0.0/26` with the NSG, no default outbound access. Gateway, firewall and Bastion ranges reserved, not created |

Everything here is free. The billable features (flow logs, connection monitor, packet capture, gateways, firewall, Bastion, DDoS plan) are not used; flow logs are deferred to WP6 (DP7, register F-025).

## Inputs

`subscription_id` (secret, never committed), `tag_owner`, `location` (must be `eastus2`).

## Outputs

Watcher name and resource group, location, hub VNet name, resource group and ID.

## Checks

`tests/network-watcher.tftest.hcl` and `tests/hub.tftest.hcl` (offline, mocked provider): names, region, tags, address plan, the subnet's NSG, no custom NSG rules; any other region is refused. `scripts/platform-validate.sh` P19 (watcher) and P21 (hub) check the live resources on every gate.

## Dependencies

`20-alz-core` (policies), `00-bootstrap` (state container `tfstate-30-connectivity`). The state was initialised once by the owner (register F-024; `scripts/state-preflight.sh`).

## Deploy / destroy

Deploy through CI only: PR plan, merge, `production` approval, and the apply job re-plans on main and applies only if that plan matches the one reviewed on the PR. CI has no destroy path and no manual apply path.

Destroy is an owner action, local, from a saved plan, and only when no VNet in East US 2 depends on the watcher and the hub has no peerings. After WP6 Step 7b the hub has a peering: destroy the spoke side first.

### Destroy-and-rebuild rehearsal (WP6 Step 2, `scripts/steps/wp6-step2.sh`)

| Mode | Who | What must hold |
|---|---|---|
| `preflight` | owner, read-only | state = the 5 addresses; both resource groups hold only those resources; no locks or peerings; local plan "No changes"; `platform-validate.sh` PASS |
| `destroy` | owner, local | saved `plan -destroy` = exactly 5 deletes, then applied; both resource groups and the watcher gone; state empty, state blob kept (F-024) |
| `pr` | owner opens, CI plans | only this stack plans; the reviewed plan = exactly 5 creates; `platform-validate.sh` fails exactly P19 and P21 while the hub is absent |
| `merge` | owner approves `production` | compared apply creates 5; re-plan "No changes"; every resource newer than the destroy; watcher created before the VNet (F-013); `platform-validate.sh` and `wp5-validate.sh` PASS |

The rebuild PR changes this README, so it is the stack's own change that the plan reviews: CI selects stacks from the files a PR touches.
