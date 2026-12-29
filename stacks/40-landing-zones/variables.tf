variable "subscription_id_lz1" {
  type        = string
  description = "Subscription 2 (sub-lz-online-prod-001). Supplied via TF_VAR_subscription_id_lz1 (CI: GitHub secret AZURE_SUBSCRIPTION_ID_LZ1, ADR-0004 Amendment 1), never committed."

  validation {
    condition     = can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.subscription_id_lz1))
    error_message = "subscription_id_lz1 must be a lower-case GUID."
  }
}

variable "subscription_id" {
  type        = string
  description = "Subscription 1 (platform), for the read-only alias. Supplied via TF_VAR_subscription_id (CI: GitHub secret AZURE_SUBSCRIPTION_ID, ADR-0004), never committed."

  validation {
    condition     = can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.subscription_id))
    error_message = "subscription_id must be a GUID."
  }
}

variable "location" {
  type        = string
  description = "Region. WP6 builds East US 2 only (ADR-0002); Enforce-Allowed-Locs refuses others."
  default     = "eastus2"

  validation {
    condition     = var.location == "eastus2"
    error_message = "WP6: East US 2 only (ADR-0002)."
  }
}

variable "budget_amount" {
  type        = number
  description = "Monthly budget for subscription 2 in USD (WP6 DP6 A). The billing-account total stays under US$25 (P27)."
  default     = 10

  validation {
    condition     = var.budget_amount > 0 && var.budget_amount <= 25
    error_message = "The subscription 2 budget must be between 0 and the US$25 project ceiling."
  }
}

variable "budget_start_date" {
  type        = string
  description = "First month of the budget (the first day of a month, RFC 3339). Fixed so the plan stays stable."
  default     = "2026-12-01T00:00:00Z"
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

variable "spoke_address_space" {
  type        = string
  description = "Spoke VNet address space (WP6 Step 7a). ADR-0005 reserves 10.101.0.0/16 for landing zone 1; the hub is 10.100.0.0/22."
  default     = "10.101.0.0/24"

  validation {
    condition     = can(cidrhost(var.spoke_address_space, 0)) && try(cidrsubnet(var.spoke_address_space, 0, 0) == var.spoke_address_space && endswith(var.spoke_address_space, "/24") && startswith(var.spoke_address_space, "10.101."), false)
    error_message = "ADR-0005: the spoke must be an aligned /24 inside 10.101.0.0/16 (landing zone 1); its workload subnet is the first /26."
  }
}

variable "flow_log_retention_days" {
  type        = number
  description = "VNet flow log retention in days (S7a-2 A: 7, provisional)."
  default     = 7

  validation {
    condition     = var.flow_log_retention_days >= 1 && var.flow_log_retention_days <= 30 && floor(var.flow_log_retention_days) == var.flow_log_retention_days
    error_message = "Flow log retention must be a whole number of days from 1 to 30 (lab ceiling)."
  }
}
