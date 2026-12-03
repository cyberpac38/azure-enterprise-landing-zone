# Read by 20-alz-core (WP4) through terraform_remote_state. No keys or secrets are exported.

output "resource_group_name" {
  value = azurerm_resource_group.management.name
}

output "log_analytics_workspace_name" {
  value = azurerm_log_analytics_workspace.management.name
}

output "log_analytics_workspace_id" {
  description = "ARM resource ID of the workspace (policy parameters in WP4)."
  value       = azurerm_log_analytics_workspace.management.id
}

output "location" {
  value = azurerm_resource_group.management.location
}
