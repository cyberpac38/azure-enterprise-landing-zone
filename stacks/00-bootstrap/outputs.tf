output "state_resource_group_name" {
  value = azurerm_resource_group.tfstate.name
}

output "state_storage_account_name" {
  value = azurerm_storage_account.tfstate.name
}

output "state_containers" {
  value = sort([for c in azurerm_storage_container.state : c.name])
}

output "plan_identity_client_id" {
  description = "GitHub Actions variable AZURE_CLIENT_ID_PLAN"
  value       = azurerm_user_assigned_identity.github["plan"].client_id
}

output "apply_identity_client_id" {
  description = "GitHub Actions variable AZURE_CLIENT_ID_APPLY"
  value       = azurerm_user_assigned_identity.github["apply"].client_id
}

output "plan_identity_principal_id" {
  value = azurerm_user_assigned_identity.github["plan"].principal_id
}

output "apply_identity_principal_id" {
  value = azurerm_user_assigned_identity.github["apply"].principal_id
}
