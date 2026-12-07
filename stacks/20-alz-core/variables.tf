variable "subscription_id" {
  type        = string
  description = "Platform subscription. Placed in mg-management (ADR-0003 D4)."

  validation {
    condition     = can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.subscription_id))
    error_message = "subscription_id must be a lower-case GUID."
  }
}

variable "location" {
  type        = string
  description = "Location of the policy assignments' managed identities (ADR-0002 primary region)."
  default     = "eastus2"
}
