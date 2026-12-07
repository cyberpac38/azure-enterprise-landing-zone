# 10-management

**Status:** deployed by CI (WP3 Step 2, 2026-12-03, run 47154024649). Destroy-and-rebuild rehearsal done (owner destroy 2026-12-03, CI rebuild in WP3 Step 4e); `prevent_destroy` on the resource group and workspace.

## Purpose

Central logging that cannot overspend (WP3), and the workspace ID that `20-alz-core` (WP4) passes to policy. First stack applied by CI: PR plan as the Reader identity, then a re-plan, comparison and apply as the Contributor identity on `main` after approval in the `production` environment (WP2 D3).

## What it creates (4 resources)

| Resource | Name | Notes |
|---|---|---|
| Resource group | `rg-mgmt-prod-eus2-001` | East US 2, ADR-0002 tags |
| Log Analytics workspace | `law-mgmt-prod-eus2-001` | PerGB2018, **daily cap 0.05 GB** (DP2), 30-day retention (included), local authentication disabled (Entra ID only) |
| Diagnostic setting | `diag-activitylog-to-law-mgmt` | Subscription activity log, all 8 categories. Replaces the ALZ `Deploy-AzActivity-Log` policy (ADR-0003). Activity log ingestion is not charged |
| Defender security contact | `default` | WP4 DP7 A (ADR-0003 D5): high-severity alert emails to the contact and to subscription owners. Free; Defender plans unchanged. Email and phone are `sensitive` repository variables, never committed |

State-account blob logging is owned by `00-bootstrap` (WP3 R3, DP4 B): it sits inside the state resource group's CanNotDelete lock, which only `00-bootstrap` can lift. It sends to this workspace by name.

Not created, by decision: Automation Account, Sentinel, Log Analytics solutions, data collection rules and the AMA identity (DP3: deferred with their policies, ADR-0003 D6), and any role assignment.

## Why native resources, not `avm-ptn-alz-management`

The module version in ADR-0003 (0.10.0) requires azurerm `~> 4.35`; this repository pins 5.15.0. Its defaults also create solutions, DCRs, an identity and usage telemetry that WP3 does not want (DP1 A, ADR-0003 amendment).

## Inputs

`subscription_id` (CI: `AZURE_SUBSCRIPTION_ID`), `tag_owner` (CI: `TAG_OWNER`), and since WP4 `security_contact_email` and `security_contact_phone` (CI: `AZURE_SECURITY_CONTACT_EMAIL`, `AZURE_SECURITY_CONTACT_PHONE`; sensitive, masked in CI logs). Variables, not secrets: the repository holds no secrets (WP1). `daily_quota_gb` defaults to 0.05 and validation refuses anything larger.

## Cost

US$0 standing. Worst case is the cap: about 1.5 GB a month. See `docs/validation/wp3/README.md` for the verified price.

## Rollback

Owner runs `terraform destroy` locally (CI has no destroy path, WP2), then reverts the PR. The workspace is deleted permanently (`permanently_delete_on_destroy`), so its logs are lost. `prevent_destroy` is set on the resource group and workspace, so a PR removing it comes first.
