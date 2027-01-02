# WP6 Step 8 (owner decisions 2026-12-29T20:49Z and 21:01Z): one small workload VM in the spoke, so the VNet flow log has a
# NIC to record (a VNet flow log writes one blob per hour per NIC MAC address). No public IP, no default outbound access
# (subnet setting, Step 7a), no extensions, SSH public key only (S8-4), nightly shutdown that also leaves the VM
# deallocated after the flow-log proof (S8-5). Deferred ALZ policies stay unassigned (S8-3, docs/validation/wp6/README.md).

locals {
  # S8-4 A: the owner's dedicated Step 8 key, generated locally with an empty comment; only the PUBLIC key is in Git.
  vm_admin_ssh_public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICpHHfiqiGbvQo70DxwYvw3y/HMczpbcZRF2hGMqGZs3"

  # First-boot traffic for the flow log: 30 outbound HTTPS attempts, one a minute, from the VM's NIC. Without default
  # outbound access they are not expected to complete; the flow log records the NIC's flows either way. No secret.
  vm_cloud_init = <<-CLOUDINIT
    #cloud-config
    runcmd:
      - [ sh, -c, "for i in $(seq 1 30); do curl -s -m 5 -o /dev/null https://stflowonlineeus2001.blob.core.windows.net/ || true; sleep 60; done &" ]
  CLOUDINIT
}

resource "azurerm_network_interface" "workload" {
  name                           = "nic-vm-workload-online-prod-eus2-001"
  resource_group_name            = azurerm_resource_group.network.name
  location                       = azurerm_resource_group.network.location
  ip_forwarding_enabled          = false # Deny-IP-forwarding (mg-landingzones) would refuse true
  accelerated_networking_enabled = false # not needed for the proof traffic; keeps the NIC minimal

  ip_configuration {
    name                          = "ipconfig1"
    subnet_id                     = one([for s in azurerm_virtual_network.spoke.subnet : s.id])
    private_ip_address_allocation = "Dynamic"
    # no public_ip_address_id: no inbound path from the internet
  }

  tags = local.tags
}

# tflint-ignore: azurerm_resources_missing_prevent_destroy # proof workload, deallocated after Step 8; prevent_destroy would block the Step 9 stack 40 rehearsal (destroy + rebuild)
resource "azurerm_linux_virtual_machine" "workload" {
  # Not set: encryption at host (needs the EncryptionAtHost feature on subscription 2; the OS disk is encrypted at rest with
  # platform-managed keys) and backup (a deferred ALZ policy decided out in S8-3). checkov 3.3.30 raises neither.
  name                            = "vm-workload-online-prod-eus2-001"
  resource_group_name             = azurerm_resource_group.network.name
  location                        = azurerm_resource_group.network.location
  size                            = "Standard_B2ts_v2" # BS sizes are NotAvailableForSubscription in eastus2 on subscription 2 (size probe 2026-12-30)
  admin_username                  = "azureuser"
  disable_password_authentication = true
  allow_extension_operations      = false # no VM extensions (no agents, no Run Command)
  provision_vm_agent              = true
  network_interface_ids           = [azurerm_network_interface.workload.id]
  custom_data                     = base64encode(local.vm_cloud_init)

  admin_ssh_key {
    username   = "azureuser"
    public_key = local.vm_admin_ssh_public_key
  }

  os_disk {
    name                 = "osdisk-vm-workload-online-prod-eus2-001"
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  # Pinned: the newest version listed in eastus2 by the owner's preflight (2026-12-30T12:41Z, A3) and validated at ARM
  # preflight with this VM; a pin keeps the reviewed plan and the applied image identical.
  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "24.04.202612220"
  }

  tags = local.tags
}

# S8-5: nightly shutdown (deallocates the VM); no email notification (no address in code, ADR-0004).
resource "azurerm_dev_test_global_vm_shutdown_schedule" "workload" {
  virtual_machine_id    = azurerm_linux_virtual_machine.workload.id
  location              = azurerm_resource_group.network.location
  enabled               = true
  daily_recurrence_time = "2200"
  timezone              = "SA Western Standard Time"

  notification_settings {
    enabled = false
  }

  tags = local.tags
}

# Step 8 proof (revised plan Q1): blob WRITE logs of the flow-log account go to the central workspace. The blob name
# (ObjectKey) carries the NIC MAC address, the status and the authentication type, so the write is attributed to the VM's
# NIC without any data-plane read, firewall exception or new role (S8-8: no). StorageWrite only: reads are not logged.
resource "azurerm_monitor_diagnostic_setting" "flow_log_writes" {
  name                       = "diag-flowlog-writes-to-law-mgmt"
  target_resource_id         = "${azurerm_storage_account.flow_logs.id}/blobServices/default"
  log_analytics_workspace_id = data.azurerm_log_analytics_workspace.central.id

  enabled_log {
    category = "StorageWrite"
  }
}

# The OS disk is created implicitly with the VM and azurerm 5.15.0 cannot tag it (no tags on os_disk), but
# Enforce-Required-Tags and P25 (untagged=[]) need the six ADR-0002 tags on every resource. This sets exactly the stack's
# tags on that one disk, right after the VM exists; nothing else of the disk is changed.
resource "azapi_update_resource" "os_disk_tags" {
  type        = "Microsoft.Compute/disks@2024-03-02"
  resource_id = "/subscriptions/${var.subscription_id_lz1}/resourceGroups/${azurerm_resource_group.network.name}/providers/Microsoft.Compute/disks/${azurerm_linux_virtual_machine.workload.os_disk[0].name}"
  body = {
    tags = local.tags
  }
}
