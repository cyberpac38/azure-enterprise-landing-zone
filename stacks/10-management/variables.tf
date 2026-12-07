variable "subscription_id" {
  type        = string
  description = "Subscription 1 (platform). Supplied via TF_VAR_subscription_id (CI: repository variable AZURE_SUBSCRIPTION_ID), never committed."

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

variable "security_contact_email" {
  type        = string
  description = "Defender for Cloud security contact email (WP4 DP7). CI: repository variable AZURE_SECURITY_CONTACT_EMAIL. Never committed."
  sensitive   = true

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.security_contact_email))
    error_message = "security_contact_email must be one email address."
  }
}

variable "security_contact_phone" {
  type        = string
  description = "Defender for Cloud security contact phone, international format (WP4 DP7). CI: repository variable AZURE_SECURITY_CONTACT_PHONE. Never committed."
  sensitive   = true

  validation {
    condition     = can(regex("^\\+[0-9][0-9 -]{6,19}$", var.security_contact_phone))
    error_message = "security_contact_phone must start with + and the country code, digits, spaces or hyphens only."
  }
}
