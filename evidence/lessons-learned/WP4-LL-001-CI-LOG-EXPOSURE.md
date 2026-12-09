# WP4-LL-001: CI/CD log exposure control gap

| | |
|---|---|
| **Type** | Lesson learned and security finding |
| **Raised** | 2026-12-07, WP4 Step 6b; recorded 2026-12-08 |
| **Owner** | Repository owner |
| **Severity** | Low for identifiers (not credentials); moderate for personal contact data |
| **Decision record** | [ADR-0004](../../docs/adr/0004-ci-logs-are-public-artifacts.md) |
| **Status** | Closed 2026-12-08 at the WP4 gate (`phase-gate.sh wp4` exit 0, main@9f46ced, 37/37). Controls carried into `scripts/platform-validate.sh` from WP5 (see Final disposition) |

## Summary

Public GitHub Actions logs exposed operational identifiers from WP1 onward and, in WP4 Step 6b, personal contact information. The identifier exposure had been found and accepted in WP2 (decision B2) as "identifiers, not credentials". That acceptance was not carried forward as a design constraint, so when personal data was later routed through the same channel it was exposed in the same way.

No passwords, secrets, certificates, access tokens or other credentials were exposed. Azure access uses OIDC federated credentials only.

## Information exposed

| Data | Where | Window |
|---|---|---|
| Tenant ID, subscription ID | Header of the first step of every Azure job (`terraform-ci` plan and apply, `oidc-smoke`) | First `oidc-smoke` run (WP1) until the ADR-0004 fix merged |
| Plan and apply client (application) IDs | Same | Same |
| State owner object ID | Same, `terraform-ci` only | WP2 until the fix |
| Defender security contact email and phone | Header of the first step of the 3 plan jobs of run 47916877356 (PR #22) | 2026-12-07 about 20:57 UTC until the run's logs were deleted |

The contact email is also the repository owner's public commit-author address, so its new exposure is limited to its link with Defender. The phone number was not public before.

## Root cause

1. **GitHub renders step metadata before the step runs.** Every step header lists the step's `env:` (including job-level env) and `with:` values. The workflow's first step ran `::add-mask::` on values it received through job-level env, so the header of that same step printed them in clear before masking began. Masking only protects output produced after it runs.
2. **Identifiers were kept as variables to satisfy "no secrets".** The WP1 control did not distinguish credentials from identifiers. Secrets are the only values GitHub masks before printing, so the control forced identifiers into a channel that prints them.
3. **Contributing: an accepted risk was not treated as a design constraint.** WP2 B2 accepted the identifier exposure, but the design of WP4 Step 6b (by the AI reviewer) passed the contact email and phone as repository variables into the same jobs, protected only by `sensitive = true` in Terraform and `::add-mask::`, neither of which acts on the step header.
4. **Contributing: no validator read the logs.** WP1-WP3 validators checked repository files and run conclusions, never log content, so nothing would have caught a regression.

## Impact

- Azure resources, state, RBAC, policy and the management group design were not affected. No credential was exposed, so no access was possible from the leaked data.
- Identifiers: tenant and subscription IDs cannot be rotated. Exposure enables reconnaissance and convincing phishing pretexts, not access. A client ID alone cannot obtain a token: the federated credentials accept only this repository's exact immutable-ID subjects (verified in WP1).
- Personal data: the owner's contact email and phone were readable by any signed-in GitHub user for about 15 hours. Expect phishing that imitates Microsoft Defender alerts.

## Detection method

- **Identifiers:** found in WP2 Step 2f by searching the public log for every `AZURE_*` value (5 lines, all in a first-step header) and accepted as B2.
- **Personal data:** found in WP4 Step 6b by a leak check built into the step script: after the PR run, it downloaded every job log and searched for the contact values. Three plan jobs matched, the merge was blocked, and a read-only diagnostic (`wp4-leakdiag.sh`, runs 47916877356 and 47906167032) located every hit and its step, which also re-confirmed the identifier exposure in a run without contact data.
- Two tool faults delayed reading the logs (a timestamp-anchored match, and `gh` refusing logs with ANSI escape sequences without `--allow-escape-sequences`). Both are fixed in the WP4 scripts and noted for the validator.

## Corrective actions

| # | Action | Status |
|---|---|---|
| C1 | PR #22 closed unmerged; branch deleted | Done, Step 6c (2026-12-08) |
| C2 | Repository variables `AZURE_SECURITY_CONTACT_EMAIL` and `_PHONE` deleted | Done, Step 6c |
| C3 | Logs of run 47916877356 deleted (owner approval 2026-12-08) | Done, Step 6d |
| C4 | Defender security contact set by a recorded owner action (`az rest`, values typed at a hidden prompt), outside CI (DP7 A) | Done, Step 6c |
| C5 | Five identifiers moved to GitHub secrets; masking steps removed; `oidc-smoke` uses secrets (ADR-0004) | Done, PR #23 (be1c292); PR, smoke and push run logs scanned clean |
| C6 | Logs of earlier runs that contain identifiers, emails or phone numbers deleted (scan, owner confirmation, verified) | Done, Step 7: 34 runs (`PURGE_DONE_AT` in `docs/validation/wp4/runs.env`; validator V15f) |

## Preventive controls

- **Design rule (ADR-0004):** CI/CD logs are public artifacts; runtime masking is not a control; no personal data enters CI; no credentials as secrets; identifiers only as the five named secrets.
- **Validator (WP4, repeatable):** fails if any job log of a CI run since the fix, or any tracked file, contains a tenant ID, subscription ID, client (application) ID or the owner object ID (exact value match), an email address or a phone number; checks the secret set is exactly the five identifiers and the variable set contains no personal data.
- **Process:** an accepted risk is recorded with the constraint it imposes on later work, and that constraint is checked when a package routes new data through the same channel.

## Final disposition

Closed on 2026-12-08: C1-C6 were done and `scripts/wp4-validate.sh` passed on `main@9f46ced` (37/37), in particular V15a-V15f (exposure controls and the scanner's positive control) and V16 (findings register); `phase-gate.sh wp4` returned exit 0. From WP5 the same controls run as P15a-P15f and P16 in `scripts/platform-validate.sh`, which every later gate runs, and the register check also runs on every pull request and daily (F-019). The findings it produced are tracked as controls, not prose, in [`evidence/findings-register.tsv`](../findings-register.tsv): F-001 (identifier exposure, closed by secrets), F-002 (personal data in CI, closed by ADR-0004 and V15), F-003 (past exposure of non-rotatable identifiers: accepted residual risk with boundary, owner, quarterly review, detection V15d and expansion control V15b/V15c/V15f), F-004 (log purge) and F-005 (the contact write's activity-log copy; re-dated in WP5 Step 0 to expire 2027-03-12, because the AzureActivity table keeps 90 days, not the workspace's 30).
