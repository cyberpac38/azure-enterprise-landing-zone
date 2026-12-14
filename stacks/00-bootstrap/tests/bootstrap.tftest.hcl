# Offline unit test: no Azure calls (mocked provider). Run: terraform test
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
  state_owner_object_id = "00000000-0000-0000-0000-0000000000aa"
}

run "design_matches_wp1_plan" {
  command = apply # against the mock provider only

  assert {
    condition     = azurerm_storage_account.tfstate.shared_access_key_enabled == false
    error_message = "W3: shared keys must be disabled"
  }
  assert {
    condition     = azurerm_storage_account.tfstate.min_tls_version == "TLS1_2"
    error_message = "W3: TLS 1.2 minimum"
  }
  assert {
    condition     = azurerm_storage_account.tfstate.allow_nested_items_to_be_public == false
    error_message = "W3: no anonymous blob access"
  }
  assert {
    condition     = length(azurerm_storage_container.state) == 5
    error_message = "W5: one container per stack"
  }
  assert {
    condition     = azurerm_management_lock.tfstate.lock_level == "CanNotDelete"
    error_message = "W3: delete lock"
  }
  assert {
    condition     = azurerm_federated_identity_credential.plan_pull_request.subject == "repo:cyberpac38@174574251/azure-enterprise-landing-zone@1473622565:pull_request"
    error_message = "W2: plan identity only for pull requests"
  }
  assert {
    condition     = azurerm_federated_identity_credential.apply_environment.subject == "repo:cyberpac38@174574251/azure-enterprise-landing-zone@1473622565:environment:production"
    error_message = "W2: apply identity only for the production environment"
  }
  assert {
    condition     = length(azurerm_role_assignment.this) == 5
    error_message = "Section 5: exactly 5 role assignments"
  }
  assert {
    condition     = alltrue([for k, v in azurerm_role_assignment.this : !contains(["Owner", "User Access Administrator"], v.role_definition_name)])
    error_message = "No Owner or User Access Administrator"
  }
  assert {
    condition     = alltrue([for k, v in azurerm_role_assignment.this : !startswith(v.scope, "/providers/Microsoft.Management")])
    error_message = "No management-group or root scope in WP1"
  }
  assert {
    condition     = [for k, v in azurerm_role_assignment.this : k if v.role_definition_name == "Contributor"] == ["apply_contributor"]
    error_message = "Only the apply identity gets Contributor"
  }
  assert {
    condition     = azurerm_role_assignment.this["owner_state"].principal_id == var.state_owner_object_id
    error_message = "Owner state access must come from state_owner_object_id, not from the caller."
  }

  assert {
    condition     = azurerm_storage_account.tfstate.local_user_enabled == false
    error_message = "W3: no storage local users (Entra ID only)"
  }
  assert {
    condition     = azurerm_role_assignment.this["plan_state_reader"].role_definition_name == "Storage Blob Data Reader"
    error_message = "Plan identity must have read-only state access"
  }
}

run "state_blob_logging_owned_here" {
  command = apply # against the mock provider only

  assert {
    condition     = length(azurerm_monitor_diagnostic_setting.state_blob) == 1
    error_message = "WP3 DP4 B: state blob logging is owned by 00-bootstrap"
  }
  assert {
    condition     = contains([for l in azurerm_monitor_diagnostic_setting.state_blob[0].enabled_log : l.category], "StorageRead")
    error_message = "Blob read logging (CKV2_AZURE_21 intent)"
  }
  assert {
    condition     = endswith(azurerm_monitor_diagnostic_setting.state_blob[0].log_analytics_workspace_id, "/workspaces/law-mgmt-prod-eus2-001")
    error_message = "Destination is the WP3 workspace"
  }
}

run "state_blob_logging_can_be_disabled_for_rebuild" {
  command = plan
  variables {
    state_blob_logging_enabled = false
  }
  assert {
    condition     = length(azurerm_monitor_diagnostic_setting.state_blob) == 0
    error_message = "Toggle must disable the setting"
  }
}
