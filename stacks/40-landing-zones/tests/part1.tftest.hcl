# Offline unit test: no Azure calls (mocked providers). Run: terraform test
# WP6 Step 6: prevention controls for F-030 (budget), F-036 (no security contact; recipients by role), F-037 (watcher
# first, tagged) and DP8 (activity log to the central workspace).
mock_provider "azurerm" {
  # Step 8: the VM parses the NIC ID and the shutdown schedule parses the VM ID, so the mocks return real ID formats.
  mock_resource "azurerm_network_interface" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg-network-online-prod-eus2-001/providers/Microsoft.Network/networkInterfaces/nic-vm-workload-online-prod-eus2-001"
    }
  }
  mock_resource "azurerm_linux_virtual_machine" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg-network-online-prod-eus2-001/providers/Microsoft.Compute/virtualMachines/vm-workload-online-prod-eus2-001"
    }
  }
  # Step 7a: the flow log parses these IDs, so the mocks must return real Azure ID formats.
  mock_resource "azurerm_virtual_network" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg-network-online-prod-eus2-001/providers/Microsoft.Network/virtualNetworks/vnet-spoke-online-prod-eus2-001"
    }
  }
  mock_resource "azurerm_network_security_group" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg-network-online-prod-eus2-001/providers/Microsoft.Network/networkSecurityGroups/nsg-workload-online-prod-eus2-001"
    }
  }
  mock_resource "azurerm_storage_account" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg-network-online-prod-eus2-001/providers/Microsoft.Storage/storageAccounts/stflowonlineeus2001"
    }
  }
}

mock_provider "azurerm" {
  alias = "platform"

  mock_data "azurerm_log_analytics_workspace" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-mgmt-prod-eus2-001/providers/Microsoft.OperationalInsights/workspaces/law-mgmt-prod-eus2-001"
    }
  }
}


# WP6 Step 8: azapi only tags the VM OS disk; mocked like azurerm.
mock_provider "azapi" {}

variables {
  subscription_id_lz1 = "00000000-0000-0000-0000-000000000002"
  subscription_id     = "00000000-0000-0000-0000-000000000001"
  tag_owner           = "test"
}

run "part1_matches_wp6_step6" {
  command = apply # against the mock providers only

  assert {
    condition     = azurerm_resource_group.network_watcher.name == "NetworkWatcherRG" && azurerm_network_watcher.this.name == "NetworkWatcher_eastus2"
    error_message = "F-037: Microsoft's default watcher names (ADR-0002 Amendment 2)"
  }
  assert {
    condition     = azurerm_resource_group.network_watcher.location == "eastus2" && azurerm_network_watcher.this.location == "eastus2"
    error_message = "East US 2 only"
  }
  assert {
    condition = alltrue([for t in [azurerm_resource_group.network_watcher.tags, azurerm_network_watcher.this.tags] :
    alltrue([for k in ["owner", "environment", "workload", "cost-center", "managed-by", "repository"] : contains(keys(t), k)])])
    error_message = "ADR-0002 required tags"
  }
  assert {
    condition     = azurerm_consumption_budget_subscription.lz_online.name == "budget-lz-online-prod-001" && azurerm_consumption_budget_subscription.lz_online.amount == 10 && azurerm_consumption_budget_subscription.lz_online.time_grain == "Monthly"
    error_message = "F-030 / DP6: budget-lz-online-prod-001, US$10, monthly"
  }
  assert {
    condition     = azurerm_consumption_budget_subscription.lz_online.subscription_id == "/subscriptions/00000000-0000-0000-0000-000000000002"
    error_message = "The budget is on subscription 2"
  }
  assert {
    condition     = length(azurerm_consumption_budget_subscription.lz_online.notification) == 4
    error_message = "DP6: four alerts (50/80/100 % actual, 100 % forecast)"
  }
  assert {
    condition     = sort([for n in azurerm_consumption_budget_subscription.lz_online.notification : "${n.threshold_type}:${n.threshold}"]) == sort(["Actual:50", "Actual:80", "Actual:100", "Forecasted:100"])
    error_message = "DP6: thresholds 50/80/100 actual and 100 forecast"
  }
  assert {
    condition     = alltrue([for n in azurerm_consumption_budget_subscription.lz_online.notification : n.contact_roles == tolist(["Owner"]) && length(coalesce(n.contact_emails, [])) == 0 && length(coalesce(n.contact_groups, [])) == 0])
    error_message = "S6-1 A: recipients by the Owner role only; no email address and no action group"
  }
  assert {
    condition     = azurerm_monitor_diagnostic_setting.activity_log.target_resource_id == "/subscriptions/00000000-0000-0000-0000-000000000002" && azurerm_monitor_diagnostic_setting.activity_log.name == "diag-activitylog-to-law-mgmt"
    error_message = "DP8: the activity-log setting is on subscription 2"
  }
  assert {
    condition     = azurerm_monitor_diagnostic_setting.activity_log.log_analytics_workspace_id == data.azurerm_log_analytics_workspace.central.id
    error_message = "DP8: destination is the central workspace read through the platform alias"
  }
  assert {
    condition     = length(azurerm_monitor_diagnostic_setting.activity_log.enabled_log) == 8
    error_message = "DP8: every activity-log category (8)"
  }
}
