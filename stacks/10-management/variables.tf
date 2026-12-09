variable "subscription_id" {
  type        = string
  description = "Subscription 1 (platform). Supplied via TF_VAR_subscription_id (CI: GitHub secret AZURE_SUBSCRIPTION_ID, ADR-0004), never committed."

  validation {
    condition     = can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.subscription_id))
    error_message = "subscription_id must be a GUID."
  }
}

variable "location" {
  type        = string
  description = "Primary region (ADR-0002)."
  default     = "eastus2"
}

variable "daily_quota_gb" {
  type        = number
  description = "Log Analytics daily ingestion cap in GB (WP3 DP2). Worst case about 30 x this value GB per month."
  default     = 0.05

  validation {
    condition     = var.daily_quota_gb > 0 && var.daily_quota_gb <= 0.05
    error_message = "WP3 DP2: the cap must be set and must not exceed 0.05 GB/day (US$25 budget)."
  }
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

variable "github_repository" {
  type        = string
  description = "Value for the required 'repository' tag."
  default     = "cyberpac38/azure-enterprise-landing-zone"
}
