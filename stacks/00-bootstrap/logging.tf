# State-account blob logging (WP2 B1, WP3 DP4 B). Owned here because the setting is inside the CanNotDelete lock on
# rg-tfstate-prod-eus2-001, and only this stack manages that lock (WP3 R3). Destination: the workspace created by
# stacks/10-management, referenced by name (no remote-state read: this stack stores the other stacks' state).
# Set state_blob_logging_enabled = false only to rebuild this stack before 10-management exists.

locals {
  management_workspace_id = "/subscriptions/${var.subscription_id}/resourceGroups/rg-mgmt-prod-eus2-001/providers/Microsoft.OperationalInsights/workspaces/law-mgmt-prod-eus2-001"
}

resource "azurerm_monitor_diagnostic_setting" "state_blob" {
  count = var.state_blob_logging_enabled ? 1 : 0

  name                       = "diag-stateblob-to-law-mgmt"
  target_resource_id         = "${azurerm_storage_account.tfstate.id}/blobServices/default"
  log_analytics_workspace_id = local.management_workspace_id

  dynamic "enabled_log" {
    for_each = ["StorageRead", "StorageWrite", "StorageDelete"]
    content {
      category = enabled_log.value
    }
  }
}
