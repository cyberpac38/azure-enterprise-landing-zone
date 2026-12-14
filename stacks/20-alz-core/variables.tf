variable "subscription_id" {
  type        = string
  description = "Platform subscription. Placed in mg-management (ADR-0003 D4)."

  validation {
    condition     = can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.subscription_id))
    error_message = "subscription_id must be a lower-case GUID."
  }
}

variable "subscription_id_lz1" {
  type        = string
  description = "Subscription 2 (sub-lz-online-prod-001). Placed in mg-online (WP6 Step 5, DP2 D). From the secret AZURE_SUBSCRIPTION_ID_LZ1 (ADR-0004 Amendment 1)."

  validation {
    condition     = can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.subscription_id_lz1)) && var.subscription_id_lz1 != var.subscription_id
    error_message = "subscription_id_lz1 must be a lower-case GUID and differ from subscription_id."
  }
}

variable "location" {
  type        = string
  description = "Location of the policy assignments' managed identities (ADR-0002 primary region)."
  default     = "eastus2"
}
