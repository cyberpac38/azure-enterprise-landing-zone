# Offline unit test: no Azure calls (mocked providers). Run: terraform test
# WP6 Step 7a: the spoke (ADR-0005), its NSG, the flow-log storage account (S7a-1 A) and the VNet flow log (S7a-2 A).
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

run "spoke_matches_wp6_step7a" {
  command = apply # against the mock providers only

  assert {
    condition     = azurerm_resource_group.network.name == "rg-network-online-prod-eus2-001" && azurerm_resource_group.network.location == "eastus2"
    error_message = "Step 7a: the spoke resource group, East US 2"
  }
  assert {
    condition     = azurerm_virtual_network.spoke.name == "vnet-spoke-online-prod-eus2-001" && azurerm_virtual_network.spoke.address_space == toset(["10.101.0.0/24"])
    error_message = "ADR-0005: vnet-spoke-online-prod-eus2-001 is 10.101.0.0/24"
  }
  assert {
    condition     = length(azurerm_virtual_network.spoke.subnet) == 1
    error_message = "Exactly one subnet"
  }
  assert {
    condition = alltrue([for s in azurerm_virtual_network.spoke.subnet :
      s.name == "snet-workload-online-prod-eus2-001" && s.address_prefixes == tolist(["10.101.0.0/26"]) &&
    s.security_group == azurerm_network_security_group.workload.id && s.default_outbound_access_enabled == false])
    error_message = "The /26 workload subnet has the NSG attached at create and no default outbound access"
  }
  assert {
    condition     = azurerm_network_security_group.workload.name == "nsg-workload-online-prod-eus2-001" && length(coalesce(azurerm_network_security_group.workload.security_rule, [])) == 0
    error_message = "The NSG has no custom rules"
  }
  assert {
    condition = (azurerm_storage_account.flow_logs.name == "stflowonlineeus2001" && azurerm_storage_account.flow_logs.account_kind == "StorageV2" &&
    azurerm_storage_account.flow_logs.account_tier == "Standard" && azurerm_storage_account.flow_logs.account_replication_type == "LRS")
    error_message = "Flow-log storage: stflowonlineeus2001, StorageV2, Standard_LRS"
  }
  assert {
    condition     = azurerm_storage_account.flow_logs.shared_access_key_enabled == false && azurerm_storage_account.flow_logs.default_to_oauth_authentication == true && azurerm_storage_account.flow_logs.local_user_enabled == false
    error_message = "S7a-1 A: shared key disabled, Entra ID by default, no local users"
  }
  assert {
    condition     = azurerm_storage_account.flow_logs.https_traffic_only_enabled == true && azurerm_storage_account.flow_logs.min_tls_version == "TLS1_2" && azurerm_storage_account.flow_logs.allow_nested_items_to_be_public == false && azurerm_storage_account.flow_logs.cross_tenant_replication_enabled == false
    error_message = "Storage: HTTPS only, TLS 1.2, no anonymous blob access, no cross-tenant replication"
  }
  assert {
    condition = (length(azurerm_storage_account.flow_logs.network_rules) == 1 && azurerm_storage_account.flow_logs.network_rules[0].default_action == "Deny" &&
      azurerm_storage_account.flow_logs.network_rules[0].bypass == toset(["AzureServices"]) && length(azurerm_storage_account.flow_logs.network_rules[0].ip_rules) == 0 &&
    length(azurerm_storage_account.flow_logs.network_rules[0].virtual_network_subnet_ids) == 0 && azurerm_storage_account.flow_logs.public_network_access == "Enabled")
    error_message = "Flow-log storage firewall: default Deny, bypass AzureServices only, 0 IP rules, 0 VNet rules (selected-networks mode)"
  }
  assert {
    condition = (azurerm_network_watcher_flow_log.spoke.name == "fl-vnet-spoke-online-prod-eus2-001" &&
      azurerm_network_watcher_flow_log.spoke.network_watcher_name == "NetworkWatcher_eastus2" &&
    azurerm_network_watcher_flow_log.spoke.resource_group_name == "NetworkWatcherRG")
    error_message = "The flow log lives on the existing watcher (F-037)"
  }
  assert {
    condition     = azurerm_network_watcher_flow_log.spoke.target_resource_id == azurerm_virtual_network.spoke.id && azurerm_network_watcher_flow_log.spoke.storage_account_id == azurerm_storage_account.flow_logs.id
    error_message = "VNet flow log: target is the spoke VNet, destination is the dedicated account"
  }
  assert {
    condition     = azurerm_network_watcher_flow_log.spoke.enabled == true && azurerm_network_watcher_flow_log.spoke.version == 2
    error_message = "Flow log enabled, version 2"
  }
  assert {
    condition     = alltrue([for r in azurerm_network_watcher_flow_log.spoke.retention_policy : r.enabled == true && r.days == 7]) && length(azurerm_network_watcher_flow_log.spoke.retention_policy) == 1
    error_message = "S7a-2 A: retention 7 days"
  }
  assert {
    condition     = length(azurerm_network_watcher_flow_log.spoke.traffic_analytics) == 0
    error_message = "No traffic analytics (no Log Analytics ingestion cost)"
  }
  assert {
    condition = alltrue([for t in [azurerm_resource_group.network.tags, azurerm_network_security_group.workload.tags, azurerm_virtual_network.spoke.tags, azurerm_storage_account.flow_logs.tags, azurerm_network_watcher_flow_log.spoke.tags] :
    alltrue([for k in ["owner", "environment", "workload", "cost-center", "managed-by", "repository"] : contains(keys(t), k)])])
    error_message = "ADR-0002 required tags on all five new resources (resource group included)"
  }
}

# Negative controls: the variable validations refuse what ADR-0005 and S7a-2 do not allow.
run "spoke_outside_lz1_refused" {
  command = plan
  variables {
    spoke_address_space = "10.100.0.0/24" # the hub's /16
  }
  expect_failures = [var.spoke_address_space]
}

run "spoke_unaligned_refused" {
  command = plan
  variables {
    spoke_address_space = "10.101.0.5/24"
  }
  expect_failures = [var.spoke_address_space]
}

run "spoke_wrong_size_refused" {
  command = plan
  variables {
    spoke_address_space = "10.101.0.0/23"
  }
  expect_failures = [var.spoke_address_space]
}

run "retention_zero_refused" {
  command = plan
  variables {
    flow_log_retention_days = 0
  }
  expect_failures = [var.flow_log_retention_days]
}
