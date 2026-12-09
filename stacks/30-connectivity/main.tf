locals {
  # ADR-0002 required tags (Enforce-Required-Tags denies resources and resource groups without them)
  tags = {
    owner       = var.tag_owner
    environment = "prod"
    workload    = "connectivity"
    cost-center = var.tag_cost_center
    managed-by  = "terraform"
    repository  = var.github_repository
  }

  # ADR-0005 address plan. Reserved, not created: GatewaySubnet 10.100.1.0/27, AzureFirewallSubnet 10.100.2.0/26,
  # AzureBastionSubnet 10.100.3.0/26. Spokes start at 10.101.0.0/16.
  hub_address_space    = "10.100.0.0/22"
  shared_subnet_prefix = "10.100.0.0/26"
}

# WP4 F-013, WP5 DP4/DP5: Azure creates NetworkWatcherRG and a watcher, untagged, when the first VNet in a region is
# created, and Enforce-Required-Tags refuses that. Terraform creates both first, tagged, under Microsoft's default
# names (ADR-0002 Amendment 2). Network Watcher itself is free; flow logs, connection monitors and packet capture are
# the billable features, and none is created (DP7: flow logs deferred to WP6).
resource "azurerm_resource_group" "network_watcher" {
  name     = "NetworkWatcherRG"
  location = var.location
  tags     = local.tags
}

resource "azurerm_network_watcher" "this" {
  name                = "NetworkWatcher_${var.location}"
  resource_group_name = azurerm_resource_group.network_watcher.name
  location            = azurerm_resource_group.network_watcher.location
  tags                = local.tags
}

# WP5 DP6 A, ADR-0005: the hub. One subnet with its NSG; the gateway, firewall and Bastion ranges are reserved in the
# address plan but not created (no paid appliances, ADR-0003 D6). The subnet is inline so the VNet and its subnet are
# written in one request with the NSG already attached: Deny-Subnet-Without-Nsg (mg-management, WP5 Step 2) refuses a
# subnet without one. In azurerm 5.15.0, azurerm_subnet.network_security_group_id is computed-only (read back, not
# settable); the NSG can be set only through the write-only network_security_group_id_wo, which is never stored, so
# Terraform would see a changed NSG but not put it back unless _wo_version is bumped. Inline, security_group is an
# ordinary argument: planned, stored and corrected. VNets, subnets and NSGs are free; flow logs are deferred to WP6
# (DP7, register F-025).
resource "azurerm_resource_group" "connectivity" {
  name     = "rg-connectivity-prod-eus2-001"
  location = var.location
  tags     = local.tags
}

resource "azurerm_network_security_group" "shared" {
  name                = "nsg-shared-prod-eus2-001"
  resource_group_name = azurerm_resource_group.connectivity.name
  location            = azurerm_resource_group.connectivity.location
  tags                = local.tags
  # No custom rules: Azure's defaults deny inbound from the internet. Rules arrive with the first workload (WP6).
}

resource "azurerm_virtual_network" "hub" {
  name                = "vnet-hub-prod-eus2-001"
  resource_group_name = azurerm_resource_group.connectivity.name
  location            = azurerm_resource_group.connectivity.location
  address_space       = [local.hub_address_space]
  tags                = local.tags

  subnet {
    name                            = "snet-shared-prod-eus2-001"
    address_prefixes                = [local.shared_subnet_prefix]
    security_group                  = azurerm_network_security_group.shared.id
    default_outbound_access_enabled = false # no implicit internet egress
  }

  # F-013: the tagged watcher must exist first, or Azure creates an untagged one that Enforce-Required-Tags refuses.
  depends_on = [azurerm_network_watcher.this]
}
