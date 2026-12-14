# 00-bootstrap

**Status:** deployed (WP1, 2026-12-02). State migrated into the account it creates.

## Purpose

Remote Terraform state for every stack, and the two GitHub Actions OIDC identities the pipeline uses (ADR-0003 D7). This is the only stack applied from a workstation; everything after it runs from the pipeline.

## What it creates (18 resources)

| Resource | Name | Notes |
|---|---|---|
| Resource group | `rg-tfstate-prod-eus2-001` | CanNotDelete lock, created last and destroyed first |
| Storage account | `stlztfstateprodeus2001` | Standard LRS, TLS 1.2, shared keys and local users disabled, no anonymous access, blob versioning, 7-day blob and container soft delete |
| Containers | `tfstate-00-bootstrap` … `tfstate-40-landing-zones` | One per stack, private |
| Identity | `id-github-plan-prod-eus2-001` | Federated to `repo:…:pull_request`. Reader on the subscription, Storage Blob Data Reader on the account |
| Identity | `id-github-apply-prod-eus2-001` | Federated to `repo:…:environment:production` only. Contributor on the subscription, Storage Blob Data Contributor on the account |
| Role assignment | repository owner | Storage Blob Data Contributor on the account (state migration, break-glass) |
| Diagnostic setting | `diag-stateblob-to-law-mgmt` | Blob read/write/delete logs to `law-mgmt-prod-eus2-001` (WP3). Inside the lock, so owned here. `state_blob_logging_enabled = false` to rebuild before 10-management exists |

Nothing is assigned at Tenant Root scope. At `mg-alz` this stack grants five roles (WP4 Step 3, below); nothing else at management-group scope.

## Inputs

| Variable | Source |
|---|---|
| `subscription_id` | `TF_VAR_subscription_id` (never committed) |
| `subscription_id_lz1` | `TF_VAR_subscription_id_lz1`: subscription 2 (WP6 Step 4; CI: secret `AZURE_SUBSCRIPTION_ID_LZ1`), never committed |
| `tag_owner` | `TF_VAR_tag_owner` |
| Others | Defaults in `variables.tf` |

## Outputs

State resource group, account and container names; client and principal IDs of both identities. The client IDs are stored as GitHub Actions **variables** (`AZURE_CLIENT_ID_PLAN`, `AZURE_CLIENT_ID_APPLY`, plus `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`). There are no secrets.

## Checks

- `terraform test` (mocked provider, 13 assertions on the design).
- Checkov: 5 approved exceptions with inline reasons; `CKV2_AZURE_21` (blob read logging) deferred to WP3.
- `scripts/wp1-validate.sh`: acceptance checks V1–V10, V5a, V7 against the live environment.

## Deploy / destroy

Initial deploy and migration: WP1 steps in `docs/validation/wp1/README.md`. Destroy: migrate state back to local (comment the backend block, `terraform init -migrate-state`), then `terraform destroy`.

## Local plan (owner only)

The stack needs three values that are never committed:

```bash
export TF_VAR_subscription_id=$(az account show --query id -o tsv)
export TF_VAR_subscription_id_lz1=$(az account list --all --refresh --query "[?name=='sub-lz-online-prod-001'].id | [0]" -o tsv)
export TF_VAR_tag_owner=cyber38
export TF_VAR_state_owner_object_id=$(az ad signed-in-user show --query id -o tsv)
terraform plan -lock=false
```

`state_owner_object_id` is explicit (WP2) so that a plan run by anyone else, including CI, never proposes moving the owner's state access to the caller. CI reads it from the repository variable `AZURE_STATE_OWNER_OBJECT_ID`.

## Management group roles (WP4 Step 3)

`azurerm_role_assignment.mg` grants five roles at `mg-alz` (ADR-0003 D7), never at Tenant Root:

| Key | Principal | Role |
|---|---|---|
| `plan_alz_reader` | plan identity | Reader |
| `apply_alz_mg_contributor` | apply identity | Management Group Contributor |
| `apply_alz_policy_contributor` | apply identity | Resource Policy Contributor |
| `apply_alz_rbac_admin` | apply identity | Role Based Access Control Administrator, **conditioned**: may write or delete only assignments of the roles in `rbac_admin_allowed_role_ids` (= `lib/alz/policy-identity-allow-list.tsv`), and write them only for service principals |
| `owner_alz_reader` | owner (`state_owner_object_id`) | Reader (WP4 DP3 A: writes need time-boxed elevation) |

Applying this needs User Access Administrator at `mg-alz`, so the owner applies it under GA elevation. `tests/mg-roles.tftest.hcl` asserts the scope, the roles and the condition.

## Subscription 2 roles (WP6 Step 4, DP2 D)

`azurerm_role_assignment.lz1` grants three roles on subscription 2 itself, which sits under the Tenant Root group until WP6 Step 5 places it in `mg-online`:

| Key | Principal | Role |
|---|---|---|
| `plan_lz1_reader` | plan identity | Reader (S4-1 A: CI plans of this stack refresh these assignments before placement) |
| `apply_lz1_contributor` | apply identity | Contributor (ADR-0003 D7, as on subscription 1) |
| `apply_lz1_rbac_admin_temporary` | apply identity | Role Based Access Control Administrator **without a condition**. **Temporary** (register F-044): moving a subscription needs role-assignment write and delete on it, and the move's permission check does not count a conditioned grant (WP6 Step 5, F-046; the Step 4 version carried the mg-alz condition and was refused). Removed by a 00-bootstrap change after the Step 5 move; platform-validate P25c fails it after the F-044 expiry or if it carries a condition |

The owner holds Owner on subscription 2 (WP6 Step 3b), so this part needs no elevation. `tests/lz1-roles.tftest.hcl` asserts the scope, the roles, that no subscription-2 role carries a condition, and that the RBAC Administrator is marked temporary.
