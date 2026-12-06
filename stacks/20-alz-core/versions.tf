terraform {
  required_version = "= 1.17.2"

  # ADR-0003 D2: exact pins for 0.x; no azurerm provider in the governance stack.
  # azapi, time, random and modtm versions come from the module's constraints and are fixed by .terraform.lock.hcl.
  required_providers {
    alz = {
      source  = "Azure/alz"
      version = "= 0.22.1"
    }
    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.12"
    }
  }

  backend "azurerm" {
    resource_group_name  = "rg-tfstate-prod-eus2-001"
    storage_account_name = "stlztfstateprodeus2001"
    container_name       = "tfstate-20-alz-core"
    key                  = "20-alz-core.tfstate"
    use_azuread_auth     = true
  }
}

provider "alz" {
  # Upstream library at an exact ref, plus this repository's tailoring (ADR-0003 D1, D2, D5).
  # true for ONE file only: lib/alz/policy_set_definitions/Enforce-EncryptTransit_20241211 replaces the upstream set
  # (ADR-0003 follow-up 1, rule R4). The WP4 checks fail if any other lib/alz file shares a name with an upstream file.
  library_overwrite_enabled = true
  library_references = [
    {
      path = "platform/alz"
      ref  = "2026.04.2"
    },
    {
      custom_url = "${path.root}/../../lib/alz"
    }
  ]
}

provider "azapi" {
  subscription_id = var.subscription_id
}
