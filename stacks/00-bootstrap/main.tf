locals {
  subscription_scope = "/subscriptions/${var.subscription_id}"
  oidc_issuer        = "https://token.actions.githubusercontent.com"
  oidc_audience      = ["api://AzureADTokenExchange"]

  # GitHub issues subjects with immutable IDs: repo:<owner>@<owner_id>/<repo>@<repo_id>:<context>.
  # Binding to the IDs means a renamed or re-created repository with the same name cannot use these identities.
  oidc_subject_prefix = format("repo:%s@%s/%s@%s",
    split("/", var.github_repository)[0], var.github_owner_id,
  split("/", var.github_repository)[1], var.github_repository_id)

  # ADR-0002 required tags
  tags = {
    owner       = var.tag_owner
    environment = "prod"
    workload    = "platform"
    cost-center = var.tag_cost_center
    managed-by  = "terraform"
    repository  = var.github_repository
  }
}

# ---------------------------------------------------------------- state storage

resource "azurerm_resource_group" "tfstate" {
  name     = "rg-tfstate-prod-eus2-001"
  location = var.location
  tags     = local.tags
}

resource "azurerm_management_lock" "tfstate" {
  name       = "lock-tfstate-cannotdelete"
  scope      = azurerm_resource_group.tfstate.id
  lock_level = "CanNotDelete"
  notes      = "Terraform state for all stacks. Remove only via the WP1 rollback procedure."

  # Created last and destroyed first, so a planned `terraform destroy` removes the lock
  # before it tries to delete anything inside the resource group.
  depends_on = [
    azurerm_storage_account.tfstate,
    azurerm_storage_container.state,
    azurerm_user_assigned_identity.github,
    azurerm_federated_identity_credential.plan_pull_request,
    azurerm_federated_identity_credential.apply_environment,
    azurerm_role_assignment.this,
    azurerm_monitor_diagnostic_setting.state_blob, # inside the locked scope: must be deleted after the lock (WP3 R3)
  ]
}

# tflint-ignore: azurerm_resources_missing_prevent_destroy # CanNotDelete lock on the RG already blocks deletion (WP1 V2); prevent_destroy would block the documented bootstrap rollback
resource "azurerm_storage_account" "tfstate" {
  # Checkov exceptions approved by the owner 2026-12-01 (WP1 Step 1). CKV2_AZURE_21: see the containers below.
  #checkov:skip=CKV_AZURE_59:Public endpoint needed for GitHub-hosted runners (no fixed IPs, no VNet until WP5); compensated by Entra-only auth, no shared keys, no anonymous access
  #checkov:skip=CKV2_AZURE_33:Private endpoint needs a VNet, private DNS and a self-hosted runner; not available in WP1 and outside the US$25 budget
  #checkov:skip=CKV_AZURE_206:LRS chosen for cost; state is protected by blob versioning and 7-day soft delete
  #checkov:skip=CKV_AZURE_33:Queue service is not used by this account
  #checkov:skip=CKV2_AZURE_1:Microsoft-managed keys; a customer-managed key needs Key Vault, key rotation and cost not justified for Terraform state in a lab
  name                     = var.storage_account_name
  resource_group_name      = azurerm_resource_group.tfstate.name
  location                 = azurerm_resource_group.tfstate.location
  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = "LRS" # state is versioned and soft-deleted; GRS not justified in a US$25 lab

  min_tls_version                 = "TLS1_2"
  https_traffic_only_enabled      = true
  shared_access_key_enabled       = false # Entra ID only (WP1 W3)
  default_to_oauth_authentication = true
  allow_nested_items_to_be_public = false
  public_network_access           = "Enabled" # GitHub-hosted runners (WP1 W4); compensated by Entra-only auth
  local_user_enabled              = false     # no SFTP/NFS local-user credentials: Entra ID is the only access path

  blob_properties {
    versioning_enabled = true

    delete_retention_policy {
      days = 7
    }

    container_delete_retention_policy {
      days = 7
    }
  }

  tags = local.tags
}

# tflint-ignore: azurerm_resources_missing_prevent_destroy # CanNotDelete lock on the RG already blocks deletion (WP1 V2); prevent_destroy would block the documented bootstrap rollback
resource "azurerm_storage_container" "state" {
  # WP3 DP4 B (owner, 2026-12-03): blob logging is azurerm_monitor_diagnostic_setting.state_blob (logging.tf). checkov's CKV2_AZURE_21
  # only accepts azurerm_log_analytics_storage_insights, which requires a storage account key; shared keys are disabled (W3).
  #checkov:skip=CKV2_AZURE_21:Blob read/write/delete logging is a diagnostic setting (logging.tf); the check only accepts storage insights, which needs a shared key (disabled)
  for_each = var.state_containers

  name                  = each.value
  storage_account_id    = azurerm_storage_account.tfstate.id # management plane: no data-plane role needed to create
  container_access_type = "private"
}

# ---------------------------------------------------------------- OIDC identities (WP1 W1, W2)

resource "azurerm_user_assigned_identity" "github" {
  for_each = toset(["plan", "apply"])

  name                = "id-github-${each.key}-prod-eus2-001"
  resource_group_name = azurerm_resource_group.tfstate.name
  location            = azurerm_resource_group.tfstate.location
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "plan_pull_request" {
  name                      = "github-pull-request"
  user_assigned_identity_id = azurerm_user_assigned_identity.github["plan"].id
  audience                  = local.oidc_audience
  issuer                    = local.oidc_issuer
  subject                   = "${local.oidc_subject_prefix}:pull_request"
}

resource "azurerm_federated_identity_credential" "apply_environment" {
  name                      = "github-environment-${var.github_environment}"
  user_assigned_identity_id = azurerm_user_assigned_identity.github["apply"].id
  audience                  = local.oidc_audience
  issuer                    = local.oidc_issuer
  subject                   = "${local.oidc_subject_prefix}:environment:${var.github_environment}"
}

# ---------------------------------------------------------------- role assignments (WP1 section 5)
# Nothing here is scoped to a management group or Tenant Root (ADR-0003 D7; MG roles come in WP4).

locals {
  role_assignments = {
    plan_reader = {
      principal_id = azurerm_user_assigned_identity.github["plan"].principal_id
      principal    = "ServicePrincipal"
      role         = "Reader"
      scope        = local.subscription_scope
    }
    plan_state_reader = {
      principal_id = azurerm_user_assigned_identity.github["plan"].principal_id
      principal    = "ServicePrincipal"
      role         = "Storage Blob Data Reader"
      scope        = azurerm_storage_account.tfstate.id
    }
    apply_contributor = {
      principal_id = azurerm_user_assigned_identity.github["apply"].principal_id
      principal    = "ServicePrincipal"
      role         = "Contributor"
      scope        = local.subscription_scope
    }
    apply_state = {
      principal_id = azurerm_user_assigned_identity.github["apply"].principal_id
      principal    = "ServicePrincipal"
      role         = "Storage Blob Data Contributor"
      scope        = azurerm_storage_account.tfstate.id
    }
    owner_state = {
      principal_id = var.state_owner_object_id # explicit, never the caller: CI plans run as the plan identity
      principal    = "User"
      role         = "Storage Blob Data Contributor"
      scope        = azurerm_storage_account.tfstate.id
    }
  }
}

resource "azurerm_role_assignment" "this" {
  for_each = local.role_assignments

  scope                = each.value.scope
  role_definition_name = each.value.role
  principal_id         = each.value.principal_id
  principal_type       = each.value.principal
  description          = "WP1 ${each.key} (ADR-0003 D7)"
}

# ---------------------------------------------------------------- management group roles (WP4 Step 3, ADR-0003 D7)
# Scoped to the ALZ intermediate root `mg-alz` only. Nothing is assigned at Tenant Root. This stack is applied by the
# owner locally (WP2 D4) under time-boxed GA elevation, because role assignments at a management group need
# User Access Administrator there.

locals {
  alz_root_scope     = "/providers/Microsoft.Management/managementGroups/${var.alz_root_management_group}"
  rbac_admin_allowed = join(", ", var.rbac_admin_allowed_role_ids)

  # The apply identity may create or delete role assignments only for the roles the ALZ policy identities need
  # (lib/alz/policy-identity-allow-list.tsv), and may grant them only to service principals.
  # It can never grant Owner, Contributor or User Access Administrator (ADR-0003 follow-up 1).
  rbac_admin_condition = <<-EOT
    (
     (
      !(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})
     )
     OR
     (
      @Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.rbac_admin_allowed}}
      AND
      @Request[Microsoft.Authorization/roleAssignments:PrincipalType] ForAnyOfAnyValues:StringEqualsIgnoreCase {'ServicePrincipal'}
     )
    )
    AND
    (
     (
      !(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})
     )
     OR
     (
      @Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.rbac_admin_allowed}}
     )
    )
  EOT

  mg_role_assignments = {
    plan_alz_reader = {
      principal_id = azurerm_user_assigned_identity.github["plan"].principal_id
      principal    = "ServicePrincipal"
      role         = "Reader"
      condition    = null
    }
    apply_alz_mg_contributor = {
      principal_id = azurerm_user_assigned_identity.github["apply"].principal_id
      principal    = "ServicePrincipal"
      role         = "Management Group Contributor"
      condition    = null
    }
    apply_alz_policy_contributor = {
      principal_id = azurerm_user_assigned_identity.github["apply"].principal_id
      principal    = "ServicePrincipal"
      role         = "Resource Policy Contributor"
      condition    = null
    }
    apply_alz_rbac_admin = {
      principal_id = azurerm_user_assigned_identity.github["apply"].principal_id
      principal    = "ServicePrincipal"
      role         = "Role Based Access Control Administrator"
      condition    = local.rbac_admin_condition
    }
    owner_alz_reader = {
      principal_id = var.state_owner_object_id
      principal    = "User"
      role         = "Reader" # WP4 DP3 A: standing read only; writes need time-boxed elevation
      condition    = null
    }
  }
}

resource "azurerm_role_assignment" "mg" {
  for_each = local.mg_role_assignments

  scope                = local.alz_root_scope
  role_definition_name = each.value.role
  principal_id         = each.value.principal_id
  principal_type       = each.value.principal
  condition            = each.value.condition
  condition_version    = each.value.condition == null ? null : "2.0"
  description          = "WP4 ${each.key} (ADR-0003 D7)"
}

# ---------------------------------------------------------------- subscription 2 roles (WP6 Step 4, DP2 D, S4-1 A)
# Subscription 2 (sub-lz-online-prod-001) is created by the owner (WP6 Step 3) under the Tenant Root group, outside mg-alz,
# so no mg-alz role reaches it until Step 5 places it in mg-online. The same two standing roles as on subscription 1
# (ADR-0003 D7): plan identity Reader (so CI plans of this stack can refresh these assignments before placement), apply
# identity Contributor. TEMPORARY (register F-044, expiry in the register): the apply identity's RBAC Administrator on
# subscription 2, because moving a subscription needs role-assignment write and delete on it. It carries NO condition:
# WP6 Step 5 showed that the move's permission check does not count a conditioned grant (register F-046; fallback 1,
# owner decision S5-3 A). Step 5 removes this entry after the move; platform-validate P25c fails it after the expiry date.
locals {
  lz1_scope = "/subscriptions/${var.subscription_id_lz1}"
  lz1_role_assignments = {
    plan_lz1_reader = {
      principal_id = azurerm_user_assigned_identity.github["plan"].principal_id
      role         = "Reader"
      condition    = null
      temporary    = false
    }
    apply_lz1_contributor = {
      principal_id = azurerm_user_assigned_identity.github["apply"].principal_id
      role         = "Contributor"
      condition    = null
      temporary    = false
    }
    apply_lz1_rbac_admin_temporary = {
      principal_id = azurerm_user_assigned_identity.github["apply"].principal_id
      role         = "Role Based Access Control Administrator"
      condition    = null # F-046: a conditioned grant does not satisfy the subscription move; bounded by F-044 instead
      temporary    = true
    }
  }
}

resource "azurerm_role_assignment" "lz1" {
  for_each = local.lz1_role_assignments

  scope                = local.lz1_scope
  role_definition_name = each.value.role
  principal_id         = each.value.principal_id
  principal_type       = "ServicePrincipal"
  condition            = each.value.condition
  condition_version    = each.value.condition == null ? null : "2.0"
  description          = "WP6 Step 4 ${each.key} (DP2 D${each.value.temporary ? "; temporary, register F-044" : ""})"
}
