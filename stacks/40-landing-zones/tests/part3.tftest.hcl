# Offline unit test: no Azure calls (mocked providers). Run: terraform test
# WP6 Step 8: the workload VM, its NIC, the nightly shutdown and the flow-log write logs (revised plan v2, S8-1..S8-8).
mock_provider "azurerm" {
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

run "workload_matches_wp6_step8" {
  command = apply # against the mock providers only

  assert {
    condition     = azurerm_linux_virtual_machine.workload.name == "vm-workload-online-prod-eus2-001" && azurerm_linux_virtual_machine.workload.size == "Standard_B2ts_v2" && azurerm_linux_virtual_machine.workload.location == "eastus2"
    error_message = "Step 8: vm-workload-online-prod-eus2-001, Standard_B2ts_v2 (Bsv2 family), East US 2"
  }
  assert {
    condition     = one(azurerm_linux_virtual_machine.workload.source_image_reference).version == "24.04.202612220" && one(azurerm_linux_virtual_machine.workload.source_image_reference).offer == "ubuntu-24_04-lts" && one(azurerm_linux_virtual_machine.workload.source_image_reference).sku == "server"
    error_message = "Step 8: pinned image Canonical:ubuntu-24_04-lts:server:24.04.202612220 (not latest)"
  }
  assert {
    condition     = azurerm_linux_virtual_machine.workload.disable_password_authentication == true && length(azurerm_linux_virtual_machine.workload.admin_ssh_key) == 1 && alltrue([for k in azurerm_linux_virtual_machine.workload.admin_ssh_key : startswith(k.public_key, "ssh-ed25519 ") && length(split(" ", trimspace(k.public_key))) == 2])
    error_message = "S8-4: SSH public key only (ed25519, no comment), password authentication disabled"
  }
  assert {
    condition     = azurerm_linux_virtual_machine.workload.allow_extension_operations == false
    error_message = "No VM extensions"
  }
  assert {
    condition     = azurerm_network_interface.workload.ip_forwarding_enabled == false && length(azurerm_network_interface.workload.ip_configuration) == 1 && alltrue([for c in azurerm_network_interface.workload.ip_configuration : c.public_ip_address_id == null && c.private_ip_address_allocation == "Dynamic"])
    error_message = "NIC: no IP forwarding, one private dynamic IP configuration, no public IP"
  }
  assert {
    condition     = azurerm_linux_virtual_machine.workload.os_disk[0].storage_account_type == "Standard_LRS" && azurerm_linux_virtual_machine.workload.os_disk[0].name == "osdisk-vm-workload-online-prod-eus2-001"
    error_message = "Smallest standard OS disk, named for the P25 inventory"
  }
  assert {
    condition     = azurerm_dev_test_global_vm_shutdown_schedule.workload.enabled == true && azurerm_dev_test_global_vm_shutdown_schedule.workload.notification_settings[0].enabled == false
    error_message = "S8-5: nightly shutdown on, no email notification"
  }
  assert {
    condition     = azurerm_monitor_diagnostic_setting.flow_log_writes.target_resource_id == "${azurerm_storage_account.flow_logs.id}/blobServices/default" && length(azurerm_monitor_diagnostic_setting.flow_log_writes.enabled_log) == 1 && alltrue([for l in azurerm_monitor_diagnostic_setting.flow_log_writes.enabled_log : l.category == "StorageWrite"]) && length(coalesce(azurerm_monitor_diagnostic_setting.flow_log_writes.enabled_metric, [])) == 0
    error_message = "Q1: blob StorageWrite logs only (no reads, no metrics) of the flow-log account to the central workspace"
  }
  assert {
    condition     = azurerm_storage_account.flow_logs.shared_access_key_enabled == false && azurerm_storage_account.flow_logs.network_rules[0].default_action == "Deny" && length(azurerm_storage_account.flow_logs.network_rules[0].ip_rules) == 0
    error_message = "S8-8 no: the flow-log account keeps shared key off and the firewall with no IP rule"
  }
  assert {
    condition = alltrue([for t in [azurerm_network_interface.workload.tags, azurerm_linux_virtual_machine.workload.tags, azurerm_dev_test_global_vm_shutdown_schedule.workload.tags] :
    alltrue([for k in ["owner", "environment", "workload", "cost-center", "managed-by", "repository"] : contains(keys(t), k)])])
    error_message = "ADR-0002 required tags on the VM, NIC and shutdown schedule"
  }
  assert {
    condition     = azapi_update_resource.os_disk_tags.type == "Microsoft.Compute/disks@2024-03-02" && endswith(azapi_update_resource.os_disk_tags.resource_id, "/resourceGroups/rg-network-online-prod-eus2-001/providers/Microsoft.Compute/disks/osdisk-vm-workload-online-prod-eus2-001") && azapi_update_resource.os_disk_tags.body == { tags = local.tags } && keys(azapi_update_resource.os_disk_tags.body) == ["tags"]
    error_message = "The implicit OS disk gets exactly the stack's six tags and nothing else (Enforce-Required-Tags, P25 untagged=[])"
  }
}
