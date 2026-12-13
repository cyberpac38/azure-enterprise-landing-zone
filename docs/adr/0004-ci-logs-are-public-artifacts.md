# 0004: CI/CD logs are public artifacts

- **Status:** Accepted
- **Date:** 2026-12-08 (accepted by the owner 2026-12-08)
- **Supersedes:** WP2 decision B2 (accepted identifier exposure in step headers, `docs/validation/wp2/README.md`)
- **Narrows:** the WP1 "no secrets" control (WP1 V8, WP2 V9)
- **Record:** [WP4-LL-001](../../evidence/lessons-learned/WP4-LL-001-CI-LOG-EXPOSURE.md)

## Context

This repository is public, so every GitHub Actions log is readable by anyone signed in to GitHub. GitHub prints each step's `env:` and `with:` values in the step header **before** the step runs. A masking step (`::add-mask::`) therefore cannot hide the values it receives, and in this repository it never did: from WP1 onward, the tenant, subscription and client IDs and the state owner's object ID were printed in clear once per Azure job. WP2 recorded this and accepted it as B2, on the grounds that identifiers are not credentials and that secrets would contradict the WP1 "no secrets" control.

In WP4 Step 6 the same channel carried personal data: the Defender security contact's email and phone, passed as repository variables, appeared in clear in three plan-job logs (run 47916877356). Only values held as GitHub **secrets** are masked before a header is printed.

## Decision

1. **Logs are public artifacts.** Anything a workflow receives may be printed. Runtime masking is not a control.
2. **No personal data enters CI/CD.** Data about a person (contact details, names that are not public handles) is set outside the pipeline, as a recorded owner action, and validated without being printed. The Defender security contact is set this way (WP4 DP7 A, Step 6c).
3. **No credentials as secrets.** Azure access stays OIDC-only (federated credentials, no client secrets or certificates). This part of the WP1 control is unchanged.
4. **Identifiers may be secrets, solely to keep them out of logs.** Exactly five: `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `AZURE_CLIENT_ID_PLAN`, `AZURE_CLIENT_ID_APPLY`, `AZURE_STATE_OWNER_OBJECT_ID`. Any other secret is a violation. They remain identifiers: their exposure is not a credential incident, and they are not rotated.
5. **Exposure is validated, not assumed.** The WP4 validator scans the job logs of every CI run after the fix and every tracked file for the five identifier values (exact match), email addresses and phone numbers, and fails on any hit.

## Consequences

- WP1 V8 and WP2 V9 ("no GitHub Actions secrets") fail by design if re-run. Those packages are closed and their validators are not changed; the WP4 validator checks the exact secret set instead. The same applies to WP1 V5 (exact role sets), which changed by design in WP4.
- The masking steps are removed from `terraform-ci.yml`; `scripts/ci-mask.sh` stays for Terraform output.
- Logs of earlier runs that contain the identifiers are deleted after the WP4 evidence quotes what it needs (the run, job and step conclusions survive log deletion). Run 47916877356 (personal data) is deleted immediately.
- Tenant and subscription IDs cannot be rotated; their past exposure is accepted residual risk (reconnaissance and phishing pretext, not access), recorded with its boundary, owner, review date, detection and expansion control as F-003 in [`evidence/findings-register.tsv`](../../evidence/findings-register.tsv). A client ID alone cannot obtain a token: the federated credentials accept only this repository's exact immutable-ID subjects (WP1).
- `TAG_OWNER` stays a variable: it is a tag value that is visible on every resource anyway, and it must not be personal data (WP4 validator).

## Amendment 1 (2026-12-11, WP6 DP4 A, register F-032)

WP6 adds subscription 2 (landing zone, `mg-online`). Its ID is an identifier of the same class as `AZURE_SUBSCRIPTION_ID`.

- Decision 4 becomes: exactly **six** identifier secrets once subscription 2 exists, the five above plus `AZURE_SUBSCRIPTION_ID_LZ1`. It is created in WP6 Step 3, together with subscription 2, and before any workflow run uses it. Until then the set stays five.
- Decision 5 applies to it: the exposure scans (`platform-validate.sh` P15c, P15d) include its value from the same PR that adds the secret, and P15a checks the exact set of six.
- Looking the ID up in Terraform by display name instead (no secret) was rejected: only secrets are masked before a step header is printed, which is the WP4-LL-001 root cause.

Status (2026-12-12, WP6 Step 3): in force. Subscription 2 (`sub-lz-online-prod-001`) and `AZURE_SUBSCRIPTION_ID_LZ1` were created on 2026-12-12; the Step 3 PR moved P15a to the set of six and added the ID to the P15c and P15d scans (register F-032 closed). No workflow used the secret before that PR, and P15d scans every job log since the WP4 fix, so the interval is covered.
