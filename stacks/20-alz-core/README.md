# 20-alz-core

ALZ management groups, tailored policy and subscription placement (ADR-0003 D1-D5, WP4).

- Module `Azure/avm-ptn-alz/azurerm` 0.23.0, sourced from git at the commit of tag v0.23.0 (checkov CKV_TF_1), provider `Azure/alz` `= 0.22.1`, library `platform/alz@2026.04.2` plus `lib/alz/`.
- 11 management groups under Tenant Root: `mg-alz` → `mg-platform` (`mg-management`, `mg-connectivity`, `mg-identity`, `mg-security`), `mg-landingzones` (`mg-corp`, `mg-online`), `mg-sandbox`, `mg-decommissioned`. No `local`.
- 15 policy assignments, listed in `lib/alz/expected-assignments.tsv`; reasons for everything excluded in `lib/alz/README.md`.
- The platform subscription is placed in `mg-management`.

**First create and rollback are owner-only, under time-boxed elevation** (WP4 DP1/DP2): the pipeline has no rights at Tenant Root, and creating `mg-alz` or moving the subscription needs them. After the first create, CI plans and applies changes inside `mg-alz`.

Rollback: owner `terraform destroy` under elevation, after the 00-bootstrap role assignments at `mg-alz` are removed. The subscription moves back to Tenant Root (`subscription_placement_destroy_behavior = "default"`: the tenant default management group, Tenant Root while hierarchy settings are unset).
