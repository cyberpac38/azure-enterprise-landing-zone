variable "subscription_id" {
  type        = string
  description = "Subscription 1 (platform). Supplied via TF_VAR_subscription_id or a gitignored *.tfvars, never committed."

  validation {
    condition     = can(regex("^[0-9a-fA-F-]{36}$", var.subscription_id))
    error_message = "subscription_id must be a GUID."
  }
}

variable "location" {
  type        = string
  description = "Primary region (ADR-0002)."
  default     = "eastus2"
}

variable "storage_account_name" {
  type        = string
  description = "Terraform state storage account (WP1 P3: sttfstateprodeus2001 was taken)."
  default     = "stlztfstateprodeus2001"

  validation {
    condition     = can(regex("^[a-z0-9]{3,24}$", var.storage_account_name))
    error_message = "Storage account names are 3-24 lowercase letters and digits."
  }
}

variable "state_containers" {
  type        = set(string)
  description = "One state container per stack (ADR-0001 Amendment 1)."
  default = [
    "tfstate-00-bootstrap",
    "tfstate-10-management",
    "tfstate-20-alz-core",
    "tfstate-30-connectivity",
    "tfstate-40-landing-zones",
  ]
}

variable "github_repository" {
  type        = string
  description = "owner/name of the GitHub repository allowed to use the identities."
  default     = "cyberpac38/azure-enterprise-landing-zone"
}

variable "github_owner_id" {
  type        = string
  description = "Immutable numeric ID of the repository owner (GitHub API .owner.id). GitHub embeds it in the OIDC subject claim."
  default     = "174574251"

  validation {
    condition     = can(regex("^[0-9]+$", var.github_owner_id))
    error_message = "github_owner_id must be numeric."
  }
}

variable "github_repository_id" {
  type        = string
  description = "Immutable numeric ID of the repository (GitHub API .id). GitHub embeds it in the OIDC subject claim."
  default     = "1473622565"

  validation {
    condition     = can(regex("^[0-9]+$", var.github_repository_id))
    error_message = "github_repository_id must be numeric."
  }
}

variable "github_environment" {
  type        = string
  description = "GitHub environment that gates the apply identity."
  default     = "production"
}

variable "tag_owner" {
  type        = string
  description = "Value for the required 'owner' tag."
}

variable "tag_cost_center" {
  type        = string
  description = "Value for the required 'cost-center' tag."
  default     = "lab"
}

variable "state_owner_object_id" {
  type        = string
  description = "Entra object ID of the owner who keeps break-glass Storage Blob Data Contributor on the state account. Supplied via TF_VAR_state_owner_object_id (CI: repository variable AZURE_STATE_OWNER_OBJECT_ID), never committed."

  validation {
    condition     = can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.state_owner_object_id))
    error_message = "state_owner_object_id must be a GUID."
  }
}

variable "state_blob_logging_enabled" {
  type        = bool
  description = "Send state-account blob logs to law-mgmt-prod-eus2-001 (WP3). false only when rebuilding before 10-management exists."
  default     = true
}
