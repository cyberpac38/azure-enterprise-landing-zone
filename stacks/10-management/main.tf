locals {
  # ADR-0002 required tags
  tags = {
    owner       = var.tag_owner
    environment = "prod"
    workload    = "platform"
    cost-center = var.tag_cost_center
    managed-by  = "terraform"
    repository  = var.github_repository
  }

  # The state account belongs to 00-bootstrap. Its ID is built from known names rather than read with a data
  # source: the azurerm storage account data source also lists keys, which the Reader plan identity cannot do.
  state_storage_account_id = "/subscriptions/${var.subscription_id}/resourceGroups/rg-tfstate-prod-eus2-001/providers/Microsoft.Storage/storageAccounts/stlztfstateprodeus2001"

  # Every subscription activity-log category. Activity log ingestion into Log Analytics is not charged.
  activity_log_categories = [
    "Administrative", "Security", "ServiceHealth", "Alert",
    "Recommendation", "Policy", "Autoscale", "ResourceHealth",
  ]
}

resource "azurerm_resource_group" "management" {
  name     = "rg-mgmt-prod-eus2-001"
  location = var.location
  tags     = local.tags
}

resource "azurerm_log_analytics_workspace" "management" {
  name                = "law-mgmt-prod-eus2-001"
  resource_group_name = azurerm_resource_group.management.name
  location            = azurerm_resource_group.management.location

  sku               = "PerGB2018"
  retention_in_days = 30                 # included in the ingestion price
  daily_quota_gb    = var.daily_quota_gb # WP3 DP2: logging cannot overspend

  local_authentication_enabled   = false     # Entra ID only: no shared-key ingestion or queries
  internet_ingestion_access_type = "Enabled" # no private link (no VNet until WP5)
  internet_query_access_type     = "Enabled" # queries from the owner's shell and the WP3 validator

  tags = local.tags
}

# Replaces the ALZ Deploy-AzActivity-Log policy (ADR-0003): managed here, audited by policy in WP4.
resource "azurerm_monitor_diagnostic_setting" "activity_log" {
  name                       = "diag-activitylog-to-law-mgmt"
  target_resource_id         = "/subscriptions/${var.subscription_id}"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.management.id

  dynamic "enabled_log" {
    for_each = local.activity_log_categories
    content {
      category = enabled_log.value
    }
  }
}

# WP3 DP4 A: blob read/write/delete logging for the Terraform state account (CKV2_AZURE_21, WP2 B1).
# The check is skipped in 00-bootstrap with a reason pointing here, because checkov scans one stack at a time.
resource "azurerm_monitor_diagnostic_setting" "state_blob" {
  name                       = "diag-stateblob-to-law-mgmt"
  target_resource_id         = "${local.state_storage_account_id}/blobServices/default"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.management.id

  dynamic "enabled_log" {
    for_each = ["StorageRead", "StorageWrite", "StorageDelete"]
    content {
      category = enabled_log.value
    }
  }
}
