variable "subscription_id" {
  type        = string
  description = "Subscription 1 (platform). Supplied via TF_VAR_subscription_id or a gitignored *.tfvars, never committed."

  validation {
    condition     = can(regex("^[0-9a-fA-F-]{36}$", var.subscription_id))
    error_message = "subscription_id must be a GUID."
  }
}

variable "subscription_id_lz1" {
  type        = string
  description = "Subscription 2 (landing zone, sub-lz-online-prod-001; WP6 Step 3). Supplied via TF_VAR_subscription_id_lz1 (CI: GitHub secret AZURE_SUBSCRIPTION_ID_LZ1, ADR-0004 Amendment 1), never committed."

  validation {
    condition     = can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.subscription_id_lz1)) && lower(var.subscription_id_lz1) != lower(var.subscription_id)
    error_message = "subscription_id_lz1 must be a GUID and must differ from subscription_id."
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
  description = "Entra object ID of the owner who keeps break-glass Storage Blob Data Contributor on the state account. Supplied via TF_VAR_state_owner_object_id (CI: GitHub secret AZURE_STATE_OWNER_OBJECT_ID, ADR-0004), never committed."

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

variable "alz_root_management_group" {
  type        = string
  description = "Name of the ALZ intermediate root management group created by stacks/20-alz-core (ADR-0002 Amendment 1)."
  default     = "mg-alz"
}

variable "rbac_admin_allowed_role_ids" {
  type        = list(string)
  description = "Built-in role IDs the apply identity may assign (to service principals only) at mg-alz. Must equal lib/alz/policy-identity-allow-list.tsv."
  default = [
    "17d1049b-9a84-46fb-8f53-869881c3d3ab", # Storage Account Contributor
    "4939a1f6-9ae0-4e48-a1e0-f2cbe897382d", # SQL Managed Instance Contributor
    "6d8ee4ec-f05a-4a1d-8b00-a9b17e38b437", # SQL Server Contributor
    "de139f84-1756-47ae-9be6-808fbbe84772", # Website Contributor
    "9980e02c-c2be-4d73-94e8-173b1dc7cf3c", # Virtual Machine Contributor
  ]

  validation {
    condition = alltrue([for id in var.rbac_admin_allowed_role_ids : can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", id))]) && length(setintersection(var.rbac_admin_allowed_role_ids, [
      "8e3af657-a8ff-443c-a75c-2fe8c4bcb635", # Owner
      "b24988ac-6180-42a0-ab88-20f7382dd24c", # Contributor
      "18d7d88d-d35e-4fb5-a5c3-7773c20a72d9", # User Access Administrator
      "f58310d9-a9f6-439a-9e8d-f62e7b41a168", # Role Based Access Control Administrator
    ])) == 0
    error_message = "Role IDs must be lower-case GUIDs and must not include Owner, Contributor, User Access Administrator or RBAC Administrator."
  }
}
