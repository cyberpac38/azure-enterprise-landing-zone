# 0005: Hub network address plan

- **Status:** Accepted
- **Date:** 2026-12-09 (owner decision DP6 A, WP5 plan)
- **Implements:** ADR-0003 D6 (minimal hub, no paid appliances); WP5 in `docs/architecture/implementation-work-packages.md`

## Context

WP5 builds the hub network in subscription 1 (`mg-management`). The budget is US$25 a month, so Azure Firewall, VPN or ExpressRoute gateways, Bastion and DDoS Network Protection are out of scope. Address ranges are hard to change once workloads and peerings depend on them, so the plan must leave room for those appliances and for spokes even though none is built now.

## Decision

| Range | Use | State in WP5 |
|---|---|---|
| `10.100.0.0/22` | Hub VNet `vnet-hub-prod-eus2-001` (East US 2) | Created |
| `10.100.0.0/26` | `snet-shared-prod-eus2-001` with `nsg-shared-prod-eus2-001` | Created, empty |
| `10.100.1.0/27` | `GatewaySubnet` | Reserved, not created |
| `10.100.2.0/26` | `AzureFirewallSubnet` | Reserved, not created |
| `10.100.3.0/26` | `AzureBastionSubnet` | Reserved, not created |
| `10.101.0.0/16` and up | Spokes, one `/16` per landing zone (WP6 onward) | Not created |

Rules:

- Every subnet carries an NSG when it is created. `Deny-Subnet-Without-Nsg` (assigned at `mg-management` in WP5 Step 2) refuses anything else. `GatewaySubnet` and `AzureFirewallSubnet` are on that policy's exclusion list (Azure does not support NSGs there); `AzureBastionSubnet` is not, so a future Bastion needs an NSG with Bastion's required rules.
- The subnet is declared inline on the VNet so the VNet, the subnet and its NSG link are written in one request. Provider schema evidence (azurerm 5.15.0, `terraform providers schema -json`): on `azurerm_subnet`, `network_security_group_id` is computed-only (Terraform reads it back but cannot set it), and the NSG can be set only through `network_security_group_id_wo`, a write-only argument that is never stored. A changed NSG would show as drift but not be corrected unless `network_security_group_id_wo_version` is bumped. The inline `subnet` block's `security_group` is an ordinary argument: planned, stored and corrected.
- No default outbound internet access on the subnet.
- The NSG has no custom rules until a workload needs one (WP6); Azure's default rules deny inbound traffic from the internet.
- Flow logs are deferred to WP6 (DP7 A), recorded as register F-025 with its boundary checked by `platform-validate.sh` P21.

## Consequences

- Cost: US$0. VNets, subnets and NSGs are free; nothing billable is created.
- A gateway, firewall or Bastion can be added later without re-addressing the hub; each needs its own cost decision first.
- A `/22` hub with `/26` subnets is small by enterprise standards. It is enough for the reserved appliances plus four more `/26` subnets; growing beyond that means adding an address range to the VNet, which Azure supports without downtime.
- Central US (the pair) gets its own hub range when a second region is built (`10.110.0.0/22` suggested, not decided).

## Alternatives considered

- **A `/16` hub:** wastes address space that spokes and on-premises ranges may need; rejected.
- **Create the reserved subnets empty now:** they cost nothing, but they would be exceptions to the subnet-NSG rule with no workload to justify them; rejected.
- **Separate `azurerm_subnet` with `network_security_group_id_wo`:** works with the policy (the NSG is sent in the create request) and the NSG is visible through the computed `network_security_group_id`, but drift is only corrected by bumping a version number by hand. **Separate subnet + `azurerm_subnet_network_security_group_association`:** the subnet would be created without an NSG first and be refused by the policy. Both rejected in favour of the inline subnet.

## Amendment 1 (WP6 Step 7a, owner decisions S7a-1 A and S7a-2 A): first spoke

Landing zone 1 (subscription 2, `mg-online`) takes `10.101.0.0/24` of its reserved `10.101.0.0/16`: `vnet-spoke-online-prod-eus2-001` with one subnet, `snet-workload-online-prod-eus2-001` `10.101.0.0/26`, NSG `nsg-workload-online-prod-eus2-001` attached inline at creation, no custom rules, no default outbound access, no peering (Step 7b). The rest of the `/16` stays reserved. Stack 40 validates the range (`spoke_address_space`: an aligned `/24` inside `10.101.0.0/16`); `platform-validate.sh` P28 checks the deployed spoke. The spoke's VNet flow log (version 2, 7-day retention, no traffic analytics) writes to `stflowonlineeus2001`, which has shared key access disabled; that the flow log actually writes there is proven in Step 8, not here (VNet flow logs record VM/VMSS NIC traffic only).
