# 20-alz-core

ALZ management groups, tailored policy and subscription placement (ADR-0003 D1-D5, WP4).

- Module `Azure/avm-ptn-alz/azurerm` 0.23.0, sourced from git at the commit of tag v0.23.0 (checkov CKV_TF_1), provider `Azure/alz` `= 0.22.1`, library `platform/alz@2026.04.2` plus `lib/alz/`.
- 11 management groups under Tenant Root: `mg-alz` → `mg-platform` (`mg-management`, `mg-connectivity`, `mg-identity`, `mg-security`), `mg-landingzones` (`mg-corp`, `mg-online`), `mg-sandbox`, `mg-decommissioned`. No `local`.
- 15 policy assignments, listed in `lib/alz/expected-assignments.tsv`; reasons for everything excluded in `lib/alz/README.md`.
- The platform subscription is placed in `mg-management`.
- Subscription 2 (`sub-lz-online-prod-001`, input `subscription_id_lz1` from the secret `AZURE_SUBSCRIPTION_ID_LZ1`) is placed in `mg-online` by CI (WP6 Step 5, DP2 D). The apply identity moves it with Management Group Contributor at `mg-alz` and a temporary RBAC Administrator on subscription 2 (register F-044); Tenant Root rights are not needed because Microsoft waives the current-parent check when the parent is the Tenant Root group.

**First create and rollback are owner-only, under time-boxed elevation** (WP4 DP1/DP2): the pipeline has no rights at Tenant Root, and creating `mg-alz` needs them. (Moving a subscription that sits directly under Tenant Root into a group inside `mg-alz` does not need Tenant Root rights; WP6 Step 5 corrected the earlier wording.) After the first create, CI plans and applies changes inside `mg-alz`.

Rollback: owner `terraform destroy` under elevation, after the 00-bootstrap role assignments at `mg-alz` are removed. The subscription moves back to Tenant Root (`subscription_placement_destroy_behavior = "default"`: the tenant default management group, Tenant Root while hierarchy settings are unset).

Rollback of the subscription 2 placement: remove `online` from `subscription_placement` in a reviewed PR; the CI apply deletes the placement and subscription 2 returns to Tenant Root. That is expected to need the same subscription rights as the move (unproven), so it is planned only while the temporary RBAC Administrator on subscription 2 exists (until WP6 Step 5d); afterwards it needs the grant re-added through 00-bootstrap or the owner under elevation (accepted trade-off, owner 2026-12-14).
