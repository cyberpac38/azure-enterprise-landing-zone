# Offline unit test: no Azure calls (mocked provider). Run: terraform test
mock_provider "azurerm" {
  mock_resource "azurerm_log_analytics_workspace" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-mgmt-prod-eus2-001/providers/Microsoft.OperationalInsights/workspaces/law-mgmt-prod-eus2-001"
    }
  }
}

variables {
  subscription_id = "00000000-0000-0000-0000-000000000000"
  tag_owner       = "test"
}

run "design_matches_wp3_plan" {
  command = apply # against the mock provider only

  assert {
    condition     = azurerm_log_analytics_workspace.management.daily_quota_gb == 0.05
    error_message = "DP2: daily cap 0.05 GB"
  }
  assert {
    condition     = azurerm_log_analytics_workspace.management.local_authentication_enabled == false
    error_message = "Workspace must be Entra ID only"
  }
  assert {
    condition     = azurerm_log_analytics_workspace.management.sku == "PerGB2018" && azurerm_log_analytics_workspace.management.retention_in_days == 30
    error_message = "PerGB2018, 30-day retention"
  }
  assert {
    condition     = azurerm_log_analytics_workspace.management.location == "eastus2" && azurerm_resource_group.management.name == "rg-mgmt-prod-eus2-001"
    error_message = "Names and region per ADR-0002"
  }
  assert {
    condition     = length(azurerm_monitor_diagnostic_setting.activity_log.enabled_log) == 8
    error_message = "All 8 activity-log categories"
  }
  assert {
    condition     = azurerm_monitor_diagnostic_setting.activity_log.target_resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000"
    error_message = "Activity log setting at subscription scope"
  }
  assert {
    condition     = endswith(azurerm_monitor_diagnostic_setting.state_blob.target_resource_id, "/storageAccounts/stlztfstateprodeus2001/blobServices/default")
    error_message = "DP4 A: blob logging on the state account"
  }
  assert {
    condition     = contains([for l in azurerm_monitor_diagnostic_setting.state_blob.enabled_log : l.category], "StorageRead")
    error_message = "CKV2_AZURE_21: read logging"
  }
  assert {
    condition     = alltrue([for k in ["owner", "environment", "workload", "cost-center", "managed-by", "repository"] : contains(keys(azurerm_log_analytics_workspace.management.tags), k)])
    error_message = "ADR-0002 required tags"
  }
}

run "cap_cannot_be_raised" {
  command = plan
  variables {
    daily_quota_gb = 0.1
  }
  expect_failures = [var.daily_quota_gb]
}
