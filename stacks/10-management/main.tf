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

# WP3 R3 (owner decision 2026-12-03, DP4 B): the state-account blob diagnostic setting sits inside the state RG's
# CanNotDelete lock, so this stack could create it but never delete it. It now belongs to 00-bootstrap, which owns
# the lock. Removed from this state WITHOUT deleting it in Azure; 00-bootstrap imports it.
removed {
  from = azurerm_monitor_diagnostic_setting.state_blob

  lifecycle {
    destroy = false
  }
}
