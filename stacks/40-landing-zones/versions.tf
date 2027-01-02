terraform {
  required_version = "= 1.17.2"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "= 5.15.0"
    }
    # WP6 Step 8: only to tag the VM's implicitly created OS disk (azurerm 5.15.0 has no tags on os_disk); the version
    # stack 20 already pins (lock file hashes identical to stacks/20-alz-core).
    azapi = {
      source  = "Azure/azapi"
      version = "= 2.14.0"
    }
  }

  backend "azurerm" {
    resource_group_name  = "rg-tfstate-prod-eus2-001"
    storage_account_name = "stlztfstateprodeus2001"
    container_name       = "tfstate-40-landing-zones"
    key                  = "40-landing-zones.tfstate"
    use_azuread_auth     = true
  }
}

# Default provider: subscription 2 (sub-lz-online-prod-001, mg-online). Every resource of this stack lives there.
provider "azurerm" {
  features {}
  subscription_id = var.subscription_id_lz1

  # Shared keys are disabled on the state account: use Entra ID for data-plane calls.
  storage_use_azuread = true

  # The plan identity is Reader and cannot register resource providers; a plan must not write (13 providers were
  # registered on subscription 2 by the owner in WP6 Step 3b; P25 checks them).
  resource_provider_registrations = "none"
}

# Read-only alias for subscription 1 (WP6 S6-3 A): data sources only in part 1 (the central workspace); the hub-side
# peering in Step 7b will use it to write.
provider "azurerm" {
  alias = "platform"
  features {}
  subscription_id                 = var.subscription_id
  storage_use_azuread             = true
  resource_provider_registrations = "none"
}

# WP6 Step 8: subscription 2, the same identity as the default azurerm provider. The 13 providers are registered by the
# owner (Step 3b); a plan must not register anything.
provider "azapi" {
  subscription_id            = var.subscription_id_lz1
  skip_provider_registration = true
}
