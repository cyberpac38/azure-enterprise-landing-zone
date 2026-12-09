# Offline unit test: no Azure calls (mocked provider). Run: terraform test
# ADR-0005 address plan; prevention control for register F-025 (the hub stays empty until WP6 adds flow logs).
mock_provider "azurerm" {}

variables {
  subscription_id = "00000000-0000-0000-0000-000000000000"
  tag_owner       = "test"
}

run "hub_matches_adr_0005" {
  command = apply # against the mock provider only

  assert {
    condition     = azurerm_virtual_network.hub.name == "vnet-hub-prod-eus2-001" && azurerm_resource_group.connectivity.name == "rg-connectivity-prod-eus2-001"
    error_message = "ADR-0002 names"
  }
  assert {
    condition     = length(azurerm_virtual_network.hub.address_space) == 1 && one(azurerm_virtual_network.hub.address_space) == "10.100.0.0/22"
    error_message = "ADR-0005: hub 10.100.0.0/22"
  }
  assert {
    condition     = length(azurerm_virtual_network.hub.subnet) == 1
    error_message = "ADR-0005: exactly one subnet; reserved ranges are not created"
  }
  assert {
    condition     = one(azurerm_virtual_network.hub.subnet).name == "snet-shared-prod-eus2-001" && one(one(azurerm_virtual_network.hub.subnet).address_prefixes) == "10.100.0.0/26"
    error_message = "ADR-0005: snet-shared-prod-eus2-001 10.100.0.0/26"
  }
  assert {
    condition     = one(azurerm_virtual_network.hub.subnet).security_group == azurerm_network_security_group.shared.id
    error_message = "The subnet carries its NSG in the same request (Deny-Subnet-Without-Nsg)"
  }
  assert {
    condition     = one(azurerm_virtual_network.hub.subnet).default_outbound_access_enabled == false
    error_message = "No default outbound internet access"
  }
  assert {
    condition     = length(azurerm_network_security_group.shared.security_rule) == 0
    error_message = "F-025: no custom NSG rules until WP6"
  }
  assert {
    condition     = azurerm_virtual_network.hub.location == "eastus2" && azurerm_network_security_group.shared.location == "eastus2"
    error_message = "East US 2 only"
  }
  assert {
    condition = alltrue([for t in [azurerm_resource_group.connectivity.tags, azurerm_network_security_group.shared.tags, azurerm_virtual_network.hub.tags] :
    alltrue([for k in ["owner", "environment", "workload", "cost-center", "managed-by", "repository"] : contains(keys(t), k)])])
    error_message = "ADR-0002 required tags"
  }
}
