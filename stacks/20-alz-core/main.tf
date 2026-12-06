data "azapi_client_config" "current" {}

# ADR-0003: ALZ hierarchy and tailored policy (Option B). The architecture, archetypes and custom policies are in
# lib/alz/ (lz.alz_architecture_definition.json). Every upstream assignment that is not kept is recorded, with its
# reason, in lib/alz/README.md; the deployed list must equal lib/alz/expected-assignments.tsv (WP4 validator V3).
module "alz" {
  # Registry module Azure/avm-ptn-alz/azurerm 0.23.0, pinned to the commit of its v0.23.0 tag (checkov CKV_TF_1; same
  # rule as the SHA-pinned GitHub Actions in WP2). A registry version maps to a tag, and a tag can be moved; a commit cannot.
  source = "git::https://github.com/Azure/terraform-azurerm-avm-ptn-alz.git?ref=7a958bfded6e3cce6c0b09ede8b9a2575d629353"

  architecture_name  = "lz"
  parent_resource_id = data.azapi_client_config.current.tenant_id
  location           = var.location
  enable_telemetry   = false

  # ADR-0003 D4 / WP4 DP2: the platform subscription goes in mg-management. Moving it needs management group rights
  # on Tenant Root, so only the owner's elevated first apply (DP1 A) and a rollback ever move it.
  subscription_placement = {
    platform = {
      subscription_id       = var.subscription_id
      management_group_name = "mg-management"
    }
  }
  # On destroy the module moves the subscription out before deleting mg-management. Accepted values in 0.23.0:
  # parent | intermediate_root | custom | default. parent (mg-platform) and intermediate_root (mg-alz) are deleted in the
  # same destroy; "default" uses the tenant's default management group, which is Tenant Root while hierarchy settings
  # are unset (WP4 Step 0a). Confirmed against the module description in Step 0b and by the DP10 plan -destroy review.
  subscription_placement_destroy_behavior = "default"

  # ADR-0003 D5 "Modify": non-TLS MySQL/PostgreSQL is denied instead of remediated, so the set's policy identity
  # needs no Contributor (E4).
  policy_assignments_to_modify = {
    "mg-landingzones" = {
      policy_assignments = {
        "Enforce-TLS-SSL-Q225" = {
          parameters = {
            MySQLEnableSSLDeployEffect      = jsonencode({ value = "Disabled" })
            PostgreSQLEnableSSLDeployEffect = jsonencode({ value = "Disabled" })
            MySQLEnableSSLEffect            = jsonencode({ value = "Deny" })
            PostgreSQLEnableSSLEffect       = jsonencode({ value = "Deny" })
          }
        }
      }
    }
  }
}
