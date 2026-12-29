# Read by later steps (spoke, flow log, peering). No keys or secrets are exported; IDs are not printed by CI (plan
# summaries carry addresses and actions only).

output "network_watcher_name" {
  value = azurerm_network_watcher.this.name
}

output "network_watcher_resource_group_name" {
  value = azurerm_resource_group.network_watcher.name
}

output "budget_name" {
  value = azurerm_consumption_budget_subscription.lz_online.name
}

output "spoke_vnet_name" {
  value = azurerm_virtual_network.spoke.name
}

output "spoke_resource_group_name" {
  value = azurerm_resource_group.network.name
}

output "flow_log_name" {
  value = azurerm_network_watcher_flow_log.spoke.name
}
