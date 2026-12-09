# 30-connectivity

**Status:** WP5 in progress. Step 3: Network Watcher (applied 2026-12-09). Step 4: hub VNet.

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

Through CI only: PR plan, merge, `production` approval. Destroy only after every VNet in East US 2 is gone. See the work package and `docs/runbooks/` (written in WP7).
