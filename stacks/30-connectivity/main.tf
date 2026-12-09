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
