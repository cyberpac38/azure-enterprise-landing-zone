locals {
  # ADR-0002 required tags (Enforce-Required-Tags denies resources and resource groups without them; inherited from
  # mg-landingzones by subscription 2)
  tags = {
    owner       = var.tag_owner
    environment = "prod"
    workload    = "lz-online"
    cost-center = var.tag_cost_center
    managed-by  = "terraform"
    repository  = var.github_repository
  }

  # Every subscription activity-log category, as stack 10 sends subscription 1's (WP6 DP8 A). Activity log ingestion into
  # Log Analytics is not charged.
  activity_log_categories = [
    "Administrative", "Security", "ServiceHealth", "Alert",
    "Recommendation", "Policy", "Autoscale", "ResourceHealth",
  ]

  # WP6 DP6 A: the same four alerts as subscription 1's LandingZone-Lab budget. Recipients by role only (S6-1 A): the
  # subscription's Owner, so no email address is in code, state, plan output or CI logs (ADR-0004, register F-017).
  budget_alerts = {
    actual_50    = { threshold = 50, type = "Actual" }
    actual_80    = { threshold = 80, type = "Actual" }
    actual_100   = { threshold = 100, type = "Actual" }
    forecast_100 = { threshold = 100, type = "Forecasted" }
  }
}

# Register F-037 (WP6 N9): Azure creates NetworkWatcherRG and an untagged watcher when the first VNet of a region is created
# in a subscription, and Enforce-Required-Tags refuses that. Terraform creates both first, tagged, in Microsoft's default
# names (ADR-0002 Amendment 2), before the spoke (Step 7a). Network Watcher itself is free.
resource "azurerm_resource_group" "network_watcher" {
  name     = "NetworkWatcherRG"
  location = var.location
  tags     = local.tags
}

resource "azurerm_network_watcher" "this" {
  name                = "NetworkWatcher_${var.location}"
  resource_group_name = azurerm_resource_group.network_watcher.name
  location            = azurerm_resource_group.network_watcher.location
  tags                = local.tags
}

# Register F-030 (WP6 N2, DP6 A): subscription 1's budget cannot see subscription 2. Budgets carry no charge.
resource "azurerm_consumption_budget_subscription" "lz_online" {
  name            = "budget-lz-online-prod-001"
  subscription_id = "/subscriptions/${var.subscription_id_lz1}"
  amount          = var.budget_amount
  time_grain      = "Monthly"

  time_period {
    start_date = var.budget_start_date
  }

  dynamic "notification" {
    for_each = local.budget_alerts
    content {
      enabled        = true
      threshold      = notification.value.threshold
      threshold_type = notification.value.type
      operator       = "GreaterThanOrEqualTo"
      contact_roles  = ["Owner"]
    }
  }
}

# WP6 DP8 A: subscription 2's activity log goes to the central workspace (stack 10) through the read-only alias
# (S6-3 A). Register F-036: no Defender security contact is ever set on subscription 2 (its write would add rows past
# the F-005 boundary); P25f checks there is none and that this stack declares none.
data "azurerm_log_analytics_workspace" "central" {
  provider            = azurerm.platform
  name                = "law-mgmt-prod-eus2-001"
  resource_group_name = "rg-mgmt-prod-eus2-001"
}

resource "azurerm_monitor_diagnostic_setting" "activity_log" {
  name                       = "diag-activitylog-to-law-mgmt"
  target_resource_id         = "/subscriptions/${var.subscription_id_lz1}"
  log_analytics_workspace_id = data.azurerm_log_analytics_workspace.central.id

  dynamic "enabled_log" {
    for_each = local.activity_log_categories
    content {
      category = enabled_log.value
    }
  }
}
