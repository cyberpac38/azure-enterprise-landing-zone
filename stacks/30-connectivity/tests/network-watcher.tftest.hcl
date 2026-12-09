# Offline unit test: no Azure calls (mocked provider). Run: terraform test
# Prevention control for register F-013: the watcher and its resource group exist in code, tagged, East US 2 only.
mock_provider "azurerm" {}

variables {
  subscription_id = "00000000-0000-0000-0000-000000000000"
  tag_owner       = "test"
}

run "watcher_matches_wp5_design" {
  command = apply # against the mock provider only

  assert {
    condition     = azurerm_resource_group.network_watcher.name == "NetworkWatcherRG" && azurerm_network_watcher.this.name == "NetworkWatcher_eastus2"
    error_message = "DP4: Microsoft default names (ADR-0002 Amendment 2)"
  }
  assert {
    condition     = azurerm_network_watcher.this.resource_group_name == "NetworkWatcherRG"
    error_message = "The watcher lives in NetworkWatcherRG"
  }
  assert {
    condition     = azurerm_resource_group.network_watcher.location == "eastus2" && azurerm_network_watcher.this.location == "eastus2"
    error_message = "East US 2 only (ADR-0002)"
  }
  assert {
    condition = alltrue([for t in [azurerm_resource_group.network_watcher.tags, azurerm_network_watcher.this.tags] :
    alltrue([for k in ["owner", "environment", "workload", "cost-center", "managed-by", "repository"] : contains(keys(t), k)])])
    error_message = "ADR-0002 required tags on the resource group and the watcher (F-013)"
  }
  assert {
    condition     = azurerm_network_watcher.this.tags["managed-by"] == "terraform"
    error_message = "managed-by = terraform"
  }
}

run "other_regions_refused" {
  command = plan
  variables {
    location = "centralus"
  }
  expect_failures = [var.location]
}
