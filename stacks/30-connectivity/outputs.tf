# Read by later steps (hub VNet, WP6 flow logs). No keys or secrets are exported.

output "network_watcher_name" {
  value = azurerm_network_watcher.this.name
}

output "network_watcher_resource_group_name" {
  value = azurerm_resource_group.network_watcher.name
}

output "location" {
  value = azurerm_resource_group.network_watcher.location
}

output "hub_vnet_name" {
  value = azurerm_virtual_network.hub.name
}

output "hub_resource_group_name" {
  value = azurerm_resource_group.connectivity.name
}

output "hub_vnet_id" {
  description = "ARM resource ID of the hub (WP6 peering)."
  value       = azurerm_virtual_network.hub.id
}
