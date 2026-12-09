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
  description = "Hub region. WP5 builds East US 2 only (ADR-0002); Central US (the pair) gets its own watcher only when a resource is built there."
  default     = "eastus2"

  validation {
    condition     = var.location == "eastus2"
    error_message = "WP5: the hub and its Network Watcher are East US 2 only (ADR-0002)."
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
