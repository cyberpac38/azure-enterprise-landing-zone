# WP6 Step 7a: the spoke in subscription 2 and its VNet flow log (plan step7a, owner decisions S7a-1 A and S7a-2 A).
# ADR-0005: 10.101.0.0/16 is reserved for landing zone 1; the spoke uses 10.101.0.0/24 with one /26 workload subnet.
# No peering (Step 7b), no public IP, no VM (Step 8), no NSG rule: Azure's default rules deny inbound from the internet.
# VNets, subnets and NSGs are free. The flow log is free up to 5 GB a month per subscription; with no VM it records
# almost nothing, so the storage holds a few MB at most (7-day retention). No traffic analytics (Log Analytics cost).
resource "azurerm_resource_group" "network" {
  name     = "rg-network-online-prod-eus2-001"
  location = var.location
  tags     = local.tags
}

resource "azurerm_network_security_group" "workload" {
  name                = "nsg-workload-online-prod-eus2-001"
  resource_group_name = azurerm_resource_group.network.name
  location            = azurerm_resource_group.network.location
  tags                = local.tags
  # No custom rules (P28 checks 0). Rules arrive with the first workload (Step 8), by reviewed PR.
}

# The subnet is inline, as in the hub (stack 30): the VNet and its subnet are written in one request with the NSG already
# attached, so Deny-Subnet-Without-Nsg (inherited from mg-landingzones) has nothing to refuse, and security_group is an
# ordinary planned, stored and drift-corrected argument (azurerm_subnet.network_security_group_id is computed-only in
# azurerm 5.15.0).
resource "azurerm_virtual_network" "spoke" {
  name                = "vnet-spoke-online-prod-eus2-001"
  resource_group_name = azurerm_resource_group.network.name
  location            = azurerm_resource_group.network.location
  address_space       = [var.spoke_address_space]
  tags                = local.tags

  subnet {
    name                            = "snet-workload-online-prod-eus2-001"
    address_prefixes                = [cidrsubnet(var.spoke_address_space, 2, 0)]
    security_group                  = azurerm_network_security_group.workload.id
    default_outbound_access_enabled = false # no implicit internet egress
  }

  # F-037: the tagged watcher (Step 6) must exist first, or Azure creates an untagged one that Enforce-Required-Tags refuses.
  depends_on = [azurerm_network_watcher.this]
}

# Dedicated to flow logs: nothing else writes here. Settings follow the state account (00-bootstrap) where they apply.
# tflint-ignore: azurerm_resources_missing_prevent_destroy # holds 7 days of reproducible lab telemetry only; prevent_destroy would block the Step 9 stack 40 rehearsal (destroy + rebuild)
resource "azurerm_storage_account" "flow_logs" {
  #checkov:skip=CKV_AZURE_59:public_network_access stays Enabled because Azure's "selected networks" firewall mode needs it; the firewall below denies every network (0 IP, 0 VNet rules) except the trusted Azure services bypass that Network Watcher uses (owner decision 2026-12-29T14:23Z)
  #checkov:skip=CKV2_AZURE_33:Private endpoint needs private DNS and adds cost; flow-log data is lab telemetry (private IPs and ports)
  #checkov:skip=CKV_AZURE_206:LRS chosen for cost; flow-log data is kept 7 days and is reproducible telemetry
  #checkov:skip=CKV_AZURE_33:Queue service is not used by this account
  #checkov:skip=CKV2_AZURE_1:Microsoft-managed keys; a customer-managed key needs Key Vault and cost not justified for 7 days of lab telemetry
  #checkov:skip=CKV2_AZURE_38:Soft delete not needed: flow-log blobs are deleted on purpose after 7 days (S7a-2 A)
  name                     = "stflowonlineeus2001"
  resource_group_name      = azurerm_resource_group.network.name
  location                 = azurerm_resource_group.network.location
  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = "LRS"

  min_tls_version                  = "TLS1_2"
  https_traffic_only_enabled       = true
  shared_access_key_enabled        = false # S7a-1 A: initial setting, not final; Step 8 must prove flow-log writes
  default_to_oauth_authentication  = true
  allow_nested_items_to_be_public  = false
  public_network_access            = "Enabled" # "selected networks" mode: required by the firewall below (CKV_AZURE_59)
  local_user_enabled               = false
  cross_tenant_replication_enabled = false

  # Storage firewall (owner decision 2026-12-29T14:23Z): deny by default, no IP or VNet rule; only Azure services on the
  # trusted services list pass, as Microsoft documents for flow logs to a storage account behind a firewall (Network
  # Watcher FAQ). The bypass is broader than Network Watcher alone: every trusted Azure service can reach the endpoint,
  # and each still needs Entra authorization (shared key is off). azurerm 5.15.0 manages this account through Resource
  # Manager only, so the firewall does not block CI plan or apply. The write itself is proven in Step 8 (S7a-1).
  network_rules {
    default_action             = "Deny"
    bypass                     = ["AzureServices"]
    ip_rules                   = []
    virtual_network_subnet_ids = []
  }

  tags = local.tags
}

# Network Watcher is free; azurerm 5.15.0's flow log has no identity argument (S7a-1). Version 2, retention 7 days
# (S7a-2 A), no traffic_analytics block. The watcher stays in NetworkWatcherRG (Step 6, F-037).
resource "azurerm_network_watcher_flow_log" "spoke" {
  #checkov:skip=CKV_AZURE_12:Retention is 7 days by owner decision S7a-2 A (provisional, lab telemetry, cost); 90 days is not required here
  name                 = "fl-vnet-spoke-online-prod-eus2-001"
  network_watcher_name = azurerm_network_watcher.this.name
  resource_group_name  = azurerm_resource_group.network_watcher.name
  location             = azurerm_resource_group.network_watcher.location
  target_resource_id   = azurerm_virtual_network.spoke.id
  storage_account_id   = azurerm_storage_account.flow_logs.id
  enabled              = true
  version              = 2
  tags                 = local.tags

  retention_policy {
    enabled = true
    days    = var.flow_log_retention_days
  }
}
