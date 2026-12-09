# 30-connectivity

**Status:** WP5 in progress. Step 3: Network Watcher. Step 4: hub VNet (not yet built).

## Purpose

Minimal hub network in subscription 1. No firewall, gateway, Bastion or DDoS plan (ADR-0003 D6; US$25 budget).

| Resource | Name | Why |
|---|---|---|
| Resource group | `NetworkWatcherRG` | Holds the watcher. Microsoft's default name (ADR-0002 Amendment 2) |
| Network Watcher | `NetworkWatcher_eastus2` | Must exist, tagged, before the first VNet: Azure would otherwise create it untagged and `Enforce-Required-Tags` refuses that (register F-013) |

Network Watcher is free. Its billable features (flow logs, connection monitor, packet capture) are not used; flow logs are deferred to WP6 (DP7).

## Inputs

`subscription_id` (secret, never committed), `tag_owner`, `location` (must be `eastus2`).

## Outputs

Watcher name, its resource group, location.

## Checks

`tests/network-watcher.tftest.hcl` (offline, mocked provider): names, region, the six tags; any other region is refused. `scripts/platform-validate.sh` P19 checks the live watcher on every gate.

## Dependencies

`20-alz-core` (policies), `00-bootstrap` (state container `tfstate-30-connectivity`).

## Deploy / destroy

Through CI only: PR plan, merge, `production` approval. Destroy only after every VNet in East US 2 is gone. See the work package and `docs/runbooks/` (written in WP7).
