terraform {
  required_version = "= 1.17.2"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "= 5.15.0"
    }
  }

  backend "azurerm" {
    resource_group_name  = "rg-tfstate-prod-eus2-001"
    storage_account_name = "stlztfstateprodeus2001"
    container_name       = "tfstate-10-management"
    key                  = "10-management.tfstate"
    use_azuread_auth     = true
  }
}

provider "azurerm" {
  features {
    log_analytics_workspace {
      # WP3 DP6: a destroy must really delete the workspace. Otherwise a rebuild with the same name
      # recovers the soft-deleted one (14 days) and the rehearsal proves nothing.
      permanently_delete_on_destroy = true
    }
  }
  subscription_id = var.subscription_id

  # Shared keys are disabled on the state account: use Entra ID for data-plane calls.
  storage_use_azuread = true

  # The plan identity is Reader and cannot register resource providers; a plan must not write.
  resource_provider_registrations = "none"
}
