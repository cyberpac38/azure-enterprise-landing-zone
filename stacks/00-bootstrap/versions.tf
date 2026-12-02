terraform {
  required_version = "= 1.17.2"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "= 5.15.0"
    }
  }

  # State for this stack lives in the account it creates (migrated in WP1 Step 4).
  backend "azurerm" {
    resource_group_name  = "rg-tfstate-prod-eus2-001"
    storage_account_name = "stlztfstateprodeus2001"
    container_name       = "tfstate-00-bootstrap"
    key                  = "00-bootstrap.tfstate"
    use_azuread_auth     = true
  }
}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id

  # Shared keys are disabled on the state account: use Entra ID for data-plane calls.
  storage_use_azuread = true

  # Do not auto-register resource providers: the plan identity is Reader and cannot register them,
  # and a plan must not write to the subscription. Required providers are checked in WP1 P4.
  resource_provider_registrations = "none"
}
