# Offline unit test for the WP4 management group roles: no Azure calls (mocked provider). Run: terraform test
mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      object_id = "00000000-0000-0000-0000-000000000001"
      tenant_id = "00000000-0000-0000-0000-000000000002"
    }
  }
  mock_resource "azurerm_storage_account" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-tfstate-prod-eus2-001/providers/Microsoft.Storage/storageAccounts/stlztfstateprodeus2001"
    }
  }
  mock_resource "azurerm_user_assigned_identity" {
    defaults = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-tfstate-prod-eus2-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-mock"
      principal_id = "00000000-0000-0000-0000-000000000003"
    }
  }
}

variables {
  subscription_id       = "00000000-0000-0000-0000-000000000000"
  subscription_id_lz1   = "00000000-0000-0000-0000-00000000000a"
  tag_owner             = "test"
  state_owner_object_id = "00000000-0000-0000-0000-000000000004"
}

run "mg_roles_match_wp4_step3" {
  command = apply # against the mock provider only

  assert {
    condition     = length(azurerm_role_assignment.mg) == 5
    error_message = "exactly 5 role assignments at mg-alz"
  }
  assert {
    condition     = alltrue([for k, v in azurerm_role_assignment.mg : v.scope == "/providers/Microsoft.Management/managementGroups/mg-alz"])
    error_message = "every WP4 role assignment is scoped to mg-alz, never Tenant Root"
  }
  assert {
    condition     = alltrue([for k, v in azurerm_role_assignment.mg : !contains(["Owner", "Contributor", "User Access Administrator"], v.role_definition_name)])
    error_message = "no Owner, Contributor or User Access Administrator"
  }
  assert {
    condition     = [for k, v in azurerm_role_assignment.mg : k if v.condition != null] == ["apply_alz_rbac_admin"]
    error_message = "only the RBAC Administrator assignment carries a condition"
  }
  assert {
    condition     = azurerm_role_assignment.mg["apply_alz_rbac_admin"].condition_version == "2.0" && alltrue([for id in var.rbac_admin_allowed_role_ids : strcontains(azurerm_role_assignment.mg["apply_alz_rbac_admin"].condition, id)])
    error_message = "the RBAC Administrator condition (v2.0) names every allow-listed role"
  }
  assert {
    condition     = !strcontains(azurerm_role_assignment.mg["apply_alz_rbac_admin"].condition, "8e3af657") && !strcontains(azurerm_role_assignment.mg["apply_alz_rbac_admin"].condition, "b24988ac") && !strcontains(azurerm_role_assignment.mg["apply_alz_rbac_admin"].condition, "18d7d88d")
    error_message = "the condition never allows Owner, Contributor or User Access Administrator"
  }
  assert {
    condition     = azurerm_role_assignment.mg["owner_alz_reader"].principal_id == var.state_owner_object_id && azurerm_role_assignment.mg["owner_alz_reader"].role_definition_name == "Reader"
    error_message = "owner holds Reader only at mg-alz (WP4 DP3 A)"
  }
  assert {
    condition     = azurerm_role_assignment.mg["plan_alz_reader"].role_definition_name == "Reader" && azurerm_role_assignment.mg["plan_alz_reader"].principal_id == azurerm_user_assigned_identity.github["plan"].principal_id
    error_message = "plan identity holds Reader only at mg-alz"
  }
}
