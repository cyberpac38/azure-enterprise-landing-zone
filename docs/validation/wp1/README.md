# WP1 validation evidence: remote state and OIDC

Subscription, tenant, principal and client IDs are redacted (`<guid>`). Raw outputs were reviewed in the project thread before each step was accepted.

## Steps

| Step | Date | What | Result |
|---|---|---|---|
| Prerequisites P1–P6 | 2026-12-01 | Subscription, role-assignment rights, name availability, providers, repo, tools | PASS after P3 rename (`sttfstate…` was taken globally; `stlztfstateprodeus2001` used) |
| 1. Local checks | 2026-12-01 | fmt, validate, `terraform test`, tflint, checkov | PASS; checkov findings decided (below) |
| 2. Plan | 2026-12-01 | Read-only plan | 17 to add, 0 change, 0 destroy; rejected for apply because the owner tag held a placeholder |
| 2b. Amendment + re-plan | 2026-12-01 | Provider RP registration off, local users off, inline checkov reasons, one test assertion | 17 to add, 5 expected role assignments, owner tag correct |
| 3a. GitHub environment | 2026-12-02 | `production` with required reviewer, `main` only, admin bypass off | Verified via API |
| 3b. Apply | 2026-12-02 | Saved 2b plan applied | `Apply complete! Resources: 17 added, 0 changed, 0 destroyed.` |
| 3c. Post-apply | 2026-12-02 | Drift plan, git ignore, validator | drift 0; V3 FAIL and OIDC checks OPEN as expected before migration |
| 4. State migration | 2026-12-02 | Backend enabled, `init -migrate-state` | 17 resources in remote state, drift 0, lease available, local state removed |
| 5. GitHub variables | 2026-12-02 | 4 repository variables, 0 secrets | 4 variables, each matches its source; 0 secrets |
| 6. OIDC smoke tests (first run) | 2026-12-02 | PR run on PR #4 | Failed: GitHub issued an immutable-ID subject the credentials did not match (see defects); V7 result invalid |
| 6e. Subject fix | | Credentials bound to owner and repository IDs; re-plan, local apply, PR re-run | Pending |
| 6d. Dispatch on `main` | | V6 apply identity through the protected environment | Pending |

## Checkov decisions (owner, 2026-12-01)

| Check | Decision | Reason |
|---|---|---|
| CKV_AZURE_59 | Exception | Public endpoint needed for GitHub-hosted runners; Entra-only auth compensates |
| CKV2_AZURE_33 | Exception | Private endpoint needs a VNet, private DNS and a self-hosted runner; outside WP1 and the budget |
| CKV_AZURE_206 | Exception | LRS for cost; versioning and soft delete protect state |
| CKV_AZURE_33 | Exception | Queue service not used |
| CKV2_AZURE_1 | Exception | Microsoft-managed keys; CMK cost and rotation not justified for lab state |
| CKV2_AZURE_21 | Deferred to WP3 | Blob read logging needs the Log Analytics workspace from WP3 |

## Validator output after Step 4 (2026-12-02T14:35:45Z)

```
PASS  V1 allowSharedKeyAccess = false
PASS  V1 minimumTlsVersion = TLS1_2
PASS  V1 allowBlobPublicAccess = false
PASS  V1 httpsOnly = true
PASS  V1 blob versioning on
PASS  V1 blob soft delete 7d
PASS  V1 container soft delete 7d
PASS  V2 CanNotDelete lock on rg-tfstate-prod-eus2-001
PASS  V3 no local state file
PASS  V3 remote state blob exists
PASS  V4 id-github-plan-prod-eus2-001: 1 credential, subject repo:cyberpac38/azure-enterprise-landing-zone:pull_request
PASS  V4 id-github-apply-prod-eus2-001: 1 credential, subject repo:cyberpac38/azure-enterprise-landing-zone:environment:production
PASS  V5 plan identity has exactly its 2 roles
PASS  V5 plan nothing at MG/root scope
PASS  V5 plan no Owner/UAA
PASS  V5 apply identity has exactly its 2 roles
PASS  V5 apply nothing at MG/root scope
PASS  V5 apply no Owner/UAA
OPEN  V5a/V6/V7 no pull_request run of oidc-smoke yet
OPEN  V6 no workflow_dispatch run on main yet
PASS  V8 no GitHub Actions secrets
PASS  V8 no secret patterns in repo
PASS  V9 inventory: Microsoft.ManagedIdentity/userAssignedIdentities=2 Microsoft.Storage/storageAccounts=1
PASS  V10 required tags present
----
RESULT: OPEN (2 open)
```

## Defects found during WP1 (and fixed before merge)

| Found at | Defect | Fix |
|---|---|---|
| Design review | `terraform destroy` could try to delete the storage account while the lock still existed | Lock `depends_on` every other resource |
| Step 2 | azurerm 5.x auto-registers resource providers; the Reader plan identity would fail every CI plan, and a "read-only" plan would write | `resource_provider_registrations = "none"` |
| Step 2 | Storage local users (SFTP/NFS credentials) enabled by default, contradicting Entra-only access | `local_user_enabled = false` plus a test assertion |
| Step 2 | Plan text masking missed the base64 data-source ID | Masking extended; evidence never includes it |
| Step 3 review | GitHub auto-creates an unprotected environment when a job first names it | `production` created with protection before the apply identity existed |
| Step 3 review | Validator V8 matched its own search pattern once committed | Validator excludes its own file from that grep |
| Step 6 PR run | GitHub now issues OIDC subjects with immutable IDs (`repo:<owner>@<owner_id>/<repo>@<repo_id>:...`); both credentials used the classic `repo:<owner>/<repo>:...` form, so the plan login was refused with AADSTS700213 | Subjects built from the owner and repository IDs (also blocks takeover through a renamed or re-created repository); V4 reads the IDs from the GitHub API |
| Step 6 PR run | V7 matched `AADSTS70021` as a substring of `AADSTS700213` and reported PASS although every subject was failing | Exact error-code match, the presented subject must be the PR subject, and V7 runs only after the plan identity logged in successfully in the same run |
| Step 6 PR run | Validator reported `FAIL null\|null` for V6 apply before any dispatch run existed | Treated as OPEN |
| Step 6 PR re-run | V5a expected the raw service code `AuthorizationPermissionMismatch`; Azure CLI rewrites a 403 as "You do not have the required permissions needed to perform this operation", so a correct refusal was reported OPEN. No blob was written (container listed: state file only) | V5a first proves the same identity can read state (positive control), then accepts either form of the 403 |
