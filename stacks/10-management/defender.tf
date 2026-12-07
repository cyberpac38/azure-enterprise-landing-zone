# WP4 DP7 A (ADR-0003 D5): the Defender for Cloud security contact, set directly instead of the
# Deploy-MDFC-Config policy, whose members need Owner/Contributor/Security Admin identities.
# Free; Defender plans are not changed. Email and phone come from repository variables and are
# `sensitive`, so they never appear in a public plan log or in this repository.
resource "azurerm_security_center_contact" "default" {
  name                = "default"
  email               = var.security_contact_email
  phone               = var.security_contact_phone
  alert_notifications = true # high-severity alerts by email
  alerts_to_admins    = true # also to subscription owners
}
