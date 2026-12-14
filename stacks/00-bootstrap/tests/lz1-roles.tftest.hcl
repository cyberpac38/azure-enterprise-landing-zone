# Offline unit test for the WP6 Step 4 subscription-2 roles: no Azure calls (mocked provider). Run: terraform test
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

run "lz1_roles_match_wp6_step5_fallback1" {
  command = apply # against the mock provider only

  assert {
    condition     = length(azurerm_role_assignment.lz1) == 3
    error_message = "exactly 3 role assignments on subscription 2"
  }
  assert {
    condition     = alltrue([for k, v in azurerm_role_assignment.lz1 : v.scope == "/subscriptions/${var.subscription_id_lz1}"])
    error_message = "every subscription-2 role assignment is scoped to subscription 2 itself"
  }
  assert {
    condition     = join(",", sort([for k, v in azurerm_role_assignment.lz1 : "${k}=${v.role_definition_name}"])) == "apply_lz1_contributor=Contributor,apply_lz1_rbac_admin_temporary=Role Based Access Control Administrator,plan_lz1_reader=Reader"
    error_message = "plan identity Reader, apply identity Contributor and the temporary RBAC Administrator, nothing else"
  }
  assert {
    condition     = alltrue([for k, v in azurerm_role_assignment.lz1 : !contains(["Owner", "User Access Administrator"], v.role_definition_name)])
    error_message = "no Owner or User Access Administrator on subscription 2"
  }
  assert {
    condition     = alltrue([for k, v in azurerm_role_assignment.lz1 : v.condition == null])
    error_message = "no subscription-2 role carries a condition (condition_version is computed, so only condition is asserted): the move's permission check does not count a conditioned RBAC Administrator (F-046)"
  }
  assert {
    condition     = azurerm_role_assignment.lz1["apply_lz1_rbac_admin_temporary"].description == "WP6 Step 4 apply_lz1_rbac_admin_temporary (DP2 D; temporary, register F-044)"
    error_message = "the RBAC Administrator on subscription 2 is marked temporary (F-044)"
  }
  assert {
    condition     = alltrue([for k, v in azurerm_role_assignment.lz1 : v.principal_type == "ServicePrincipal"])
    error_message = "subscription-2 roles go to the pipeline identities only"
  }
}

run "lz1_must_differ_from_subscription_1" {
  command = plan
  variables {
    subscription_id_lz1 = "00000000-0000-0000-0000-000000000000"
  }
  expect_failures = [var.subscription_id_lz1]
}
