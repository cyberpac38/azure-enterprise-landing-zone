> **Accepted by the owner on 2026-12-09 as the WP5 baseline.** Kept as accepted. Later corrections are recorded in `evidence/findings-register.tsv` and `README.md` in this folder: F-005 was re-dated in Step 0 (AzureActivity keeps 90 days; new expiry 2027-03-12), and the gaps G1, G6 and G7 became F-019 and F-020.

# WP5 inherited obligations from WP4 (review draft)

| | |
|---|---|
| **Status** | DRAFT for owner review. Not a gate result. Nothing here is certified. |
| **Prepared** | 2026-12-08 |
| **Baseline** | main@9f46ced (WP4 closed: `phase-gate.sh wp4` exit 0, 37/37, PR #24) |

## 0. Evidence sources

Each source was fetched from the repository at `main` and compared byte-for-byte with the same path at commit `9f46ced`. All three are identical.

| Source | sha256 |
|---|---|
| `evidence/findings-register.tsv` (18 data rows, 17 columns) | `1956e9c0dc9d52b5b89540dde365b03e37d0417847a3c84e0d4114a5a5976c0b` |
| `evidence/lessons-learned/WP4-LL-001-CI-LOG-EXPOSURE.md` | `115590efa06c1d044144e631335cd46d04da7d78f1104ccd2fe2bc92538581c4` |
| `docs/adr/0004-ci-logs-are-public-artifacts.md` | `bf3709c06755fe9e28cbedd3302ff13bebceba6d3f2fe9a361b6f1ecfaaef101` |

The project-files copy `wp4-alz-core/step7/pkg/files/evidence/findings-register.tsv` is identical to the repository copy.

Limitation: this session read the public files only. It could not query GitHub's API for this repository or Azure. Owner validation command (WSL, read-only):

```bash
cd ~/src/azure-enterprise-landing-zone && git fetch -q && git rev-parse --short origin/main \
 && sha256sum evidence/findings-register.tsv evidence/lessons-learned/WP4-LL-001-CI-LOG-EXPOSURE.md docs/adr/0004-ci-logs-are-public-artifacts.md
```
Expected result: `9f46ced` and the three hashes above. Any difference means this review is stale.

## 1. All 18 findings register rows

Key: P = prevention_control, D = detection_method. Both columns are copied verbatim (shortened only where marked …).

| ID | Finding | Status | P (prevention) | D (detection) | Review | Expiry | WP5 obligation |
|---|---|---|---|---|---|---|---|
| F-001 | Identifiers printed in CI step headers before masking | closed | workflows take identifiers from `secrets.AZURE_TENANT_ID` (terraform-ci, oidc-smoke) | wp4 V15d, V15b | – | – | New workflow inputs for stack 30 come only from the 5 secrets; V15b/V15d coverage must include WP5 runs |
| F-002 | Personal contact data exposed in public CI logs (LL-001) | closed | wp4 V15a; ADR-0004 "No personal data enters CI/CD" | wp4 V15d, V15c | – | – | No personal data in any WP5 variable, tag or workflow |
| F-003 | Past exposure of non-rotatable identifiers | **accepted** | wp4 V15b | wp4 V15d | 2027-03-08 | – | See §2 |
| F-004 | Pre-fix CI run logs still downloadable | closed | wp4 V15f | V15f samples oldest/newest pre-fix runs | 2026-12-31 (closed row, not enforced) | – | None, unless V15f fails |
| F-005 | Security contact values in the activity-log copy in Log Analytics | **accepted** | `stacks/10-management/main.tf` `retention_in_days = 30` | Owner review of the workspace at the review date | **2027-01-08** | **2027-01-08** | See §2. **Expires in 31 days. V16 FAILS from 2027-01-09 until re-decided** |
| F-006 | CI apply green on failure (no pipefail) | closed | terraform-ci.yml `shell: bash` | wp4 V12d | – | – | Any new WP5 job keeps explicit `shell: bash` |
| F-007 | Copied definitionVersion 2.*.* | closed | `scripts/wp4-gen-lib.sh` pins definitionVersion | wp4 V3 | – | – | Applies only if WP5 changes `lib/alz` |
| F-008 | TLS set copy declared unused parameters | closed | `scripts/wp4-gen-lib.sh` stops on unused parameters | wp4 V6 | – | – | Same as F-007 |
| F-009 | Creator auto-granted Owner on new MGs | closed | 00-bootstrap `owner_alz_reader` | wp4 V10b | – | – | WP5 creates no MGs; owner stays Reader at mg-alz |
| F-010 | WP1 V5, WP1 V8, WP2 V9 fail by design after WP4 | **accepted** | wp4 V8 | Re-run of closed WP1/WP2 validators at review | 2027-03-08 | – | See §2 |
| F-011 | 5 upstream ALZ custom role definitions at mg-alz | **accepted** | 00-bootstrap condition `ForAnyOfAnyValues:GuidEquals` | wp4 V4b | 2027-03-08 | – | See §2 |
| F-012 | Defender Discovery + FoundationalCspm Standard, assumed free | **accepted** | wp4 V13 | Cost Management month-to-date (V13) | 2027-03-08 | – | See §2 and gap G2 |
| F-013 | Network Watcher + RG in Terraform with tags before first VNet | **planned** | `implementation-work-packages.md#WP4 F-013` | "WP5 validator" | **2027-01-31** | – | **WP5 deliverable.** See gap G3 |
| F-014 | gh refuses logs with escapes; validators could pass reading nothing | closed | wp4-validate.sh `--allow-escape-sequences` | wp4 V15e | – | – | Any WP5 log reader reuses this; unreadable log = OPEN |
| F-015 | Clean scan proves nothing without a positive control | closed | wp4 V15e | V15e fails the run | – | – | Every WP5 scan carries a positive control |
| F-016 | Role queries by assignee miss non-ancestor MG scopes | closed | per-scope `az role assignment list --scope` | V4/V8/V9 read every mg- scope; OPEN if <5 readable | – | – | Any WP5 RBAC check queries per scope |
| F-017 | TAG_OWNER printed in headers and set as a tag everywhere | **accepted** | wp4 V15a | Owner review at the review date | 2027-03-08 | – | See §2 |
| F-018 | Mistyped built-in role ID constant in validator | closed | wp4 V0 | V0 compares constants with live definitions | – | – | WP5 validator keeps a V0-style constant check |

Counts: 11 closed, 6 accepted, 1 planned. Total 18.

## 2. Accepted risks (6): boundary and what keeps them inside it

| ID | Accepted | NOT accepted | Boundary | Expansion control | Review / expiry | Stays accepted only while |
|---|---|---|---|---|---|---|
| F-003 | Identifiers that appeared in CI logs before the fix and may have been copied | Any credential; any personal data; any identifier in a log or tracked file after the fix | Runs before `FIX_AT=2026-12-08T14:45:20Z`; identifiers only | wp4 V15d, V15c, V15f | 2027-03-08 / none | V15b, V15d, V15f pass |
| F-005 | One activity-log record of the contact write, readable only by the owner | Any copy in the repo, CI, a public log, or a workspace readable by others | `law-mgmt-prod-eus2-001`, 30-day retention, owner-only access | wp4 V15c, V15d | **2027-01-08 / 2027-01-08** | Rows age out within retention |
| F-010 | WP1 V5, WP1 V8, WP2 V9 fail if re-run | Any other WP1-WP3 check failing; any secret beyond the 5 identifiers; any role outside WP4 V8/V9 | Exactly WP1 V5, WP1 V8, WP2 V9 | wp4 V15a, V8, V9 | 2027-03-08 / none | WP4 V8, V9, V10, V15a pass |
| F-011 | 5 custom role definitions created by avm-ptn-alz | Any assignment of them | 5 definitions, 0 assignments at every mg- scope and the subscription | wp4 V4b | 2027-03-08 / none | V4b passes |
| F-012 | Discovery and FoundationalCspm at default tier | Any other Defender plan above Free; any Defender cost | Those 2 plans only | wp4 V13 | 2027-03-08 / none | V13 shows Defender cost 0 monthly |
| F-017 | Public handle `cyber38` as owner tag value | An email, phone number or legal name | The TAG_OWNER variable only | wp4 V15a, V15b | 2027-03-08 / none | V15a passes |

Dates the WP5 validator inherits (V16 logic: any non-closed row with a review date before today fails; any expiry before today fails):

| Date | Row | Effect |
|---|---|---|
| **2027-01-08** | F-005 review **and expiry** | Owner must re-decide (close with evidence the rows aged out, or extend with a new expiry) on or before this date |
| **2027-01-31** | F-013 review | F-013 must be closed by WP5 evidence, or re-dated by the owner |
| 2027-03-08 | F-003, F-010, F-011, F-012, F-017 | Quarterly review of all five |

## 3. ADR-0004 controls (CI/CD logs are public artifacts)

| # | Decision | Enforced by (WP4) | WP5 consequence |
|---|---|---|---|
| 1 | Logs are public; runtime masking is not a control | V15d (scan of every job log since `FIX_AT`), V15e positive control | Every WP5 CI run is in V15d's population. The scan must keep running after WP4 |
| 2 | No personal data enters CI/CD; set outside the pipeline as a recorded owner action | V15a, V15c | No contact data, names or emails in stack 30 variables, tags or outputs |
| 3 | No credentials as secrets; OIDC only | V15a (exact secret set), V15b (no `client_secret`, `ARM_CLIENT_SECRET`, certificates, `AccountKey=`) | Stack 30 adds no secret |
| 4 | Exactly 5 identifier secrets; any other secret is a violation | V15a | Unchanged |
| 5 | Exposure is validated, not assumed: logs since fix + all tracked files, exact identifier match, emails, phones | V15c, V15d, V15e | Must be carried forward (see §5) |

## 4. WP4-LL-001 lessons and controls

- Root cause 1, GitHub prints step `env:`/`with:` before the step runs: control = ADR-0004 #1 and #4, V15b.
- Root cause 2, identifiers forced into variables by an over-broad "no secrets" rule: control = ADR-0004 #3/#4, V15a.
- Root cause 3, an accepted risk was not treated as a design constraint: control = findings register + V16, plus the process rule below.
- Root cause 4, no validator read logs: control = V15d with positive control V15e and the F-014 log-reading fix.
- Process rule carried into WP5: when a package routes new data through an existing channel, check it against every accepted risk on that channel. **WP5 does this: stack 30's plan output contains new resource IDs (VNet, NSG, Network Watcher), and Azure resource IDs embed the subscription ID.** See G4.
- Corrective actions C1-C6 are done per the register (F-001, F-002, F-004 closed).
- **Known defect:** the document's header still says "Corrective actions in progress; closes with the WP4 gate" and *Final disposition* still says "Open until the WP4 gate". WP4 closed at 9f46ced. Fix in the first WP5 PR with a pointer to the gate result.

## 5. Governance obligations carried forward

**Findings Must Become Controls** (owner rule, 2026-12-08, all projects): every finding, risk, accepted risk and lesson ends in an enforceable control. Noting it, discussing it or writing an LL document never closes it. An accepted risk is not a control: it needs accepted / not-accepted / boundary / owner / review / expiry / detection / expansion control, or it stays open. Design work reviews prior ADRs, LLs, findings and accepted risks first (this document is that review for WP5).

What the WP5 validator must keep enforcing, mapped to the WP4 check that does it today:

| Owner requirement | WP4 check today | Carried as |
|---|---|---|
| Register integrity (header, required fields, status, control_type) | V16 | To be decided in WP5 design |
| prevention_control resolution (`validator:`, `adr:`, `file:`, `test:` must resolve) | V16 `resolve()` | " |
| Detection / prevention separation | V16 (`prev != det`) | " |
| Accepted-risk boundaries (accepted, not_accepted, boundary, resolvable expansion_control) | V16 | " |
| Review and expiry dates | V16 | " |
| ADR-0004 controls | V15a-V15f | " |
| WP4-LL-001 controls | V15a-V15f, V16 | " |

## 6. Gaps found in the inheritance (review, not new work)

These are weaknesses in what WP4 hands over. None reopens WP4: no passed WP4 result is invalidated. Each needs a decision in WP5 design.

- **G1. Controls only run when someone runs a validator.** V15d and V16 are gate-time checks. After WP4 closed, nothing re-runs them, so a WP5 CI run that leaks data, or the F-005 expiry passing, is detected only at the WP5 gate. The register calls these controls; today they are point-in-time checks.
- **G2. F-012's control breaks when WP5 deploys anything.** F-012's prevention and expansion control is `validator:wp4:V13`, and V13 also requires the subscription's resource types to equal the WP4 baseline (`RESOURCE_TYPES` in `docs/validation/wp4/runs.env`). The first VNet, NSG or Network Watcher makes WP4 V13 fail by design. F-012 then points at a failing check, which is the same pattern as F-010. WP5 needs a successor Defender-cost check and a register update before its first apply, not after.
- **G3. F-013's prevention_control is a document line, not a control.** It resolves (V16 only checks that the text exists in the file), but a sentence in `implementation-work-packages.md` prevents nothing. Detection is free text ("WP5 validator"). Under the owner's rule F-013 cannot close on that; it needs a Terraform ordering control plus a WP5 validator check. Scope note: the constraint covers East US 2 only. Any VNet in another region (for example the Central US pair) triggers Azure's auto-created, untagged watcher there, which `Enforce-Required-Tags` denies.
- **G4. New data through the CI log channel.** Stack 30's plan and apply logs will contain resource IDs that embed the subscription ID. WP4 V15d passed for stack 20 runs, but stack 30 is new output. The LL-001 process rule says to check this before the first PR run, not after.
- **G5. F-005 detection is a manual owner review, and expiry equals review.** There is no automated proof the record aged out. Log Analytics deletes data after retention but not at an exact moment, so the owner needs a read-only query (via `az rest`, not the preview extension) showing zero rows before closing F-005 on 2027-01-08.
- **G6. Validator references are package-scoped.** Every `validator:wp4:Vn` reference resolves against `scripts/wp4-validate.sh`. If WP5 adds `wp5-validate.sh` and copies checks, the register must not end up pointing at two diverging copies of the same control.
- **G7. WP5's acceptance criterion cannot be met as written (checked against the repo).** WP5 acceptance says "creating a subnet without an NSG is denied". `lib/alz/expected-assignments.tsv` (the WP4 intent that V-checks compared with Azure) assigns `Deny-Subnet-Without-Nsg` only at `mg-identity` and `mg-landingzones`. Subscription 1, where the hub goes, sits in `mg-management`. Nothing would deny a subnet without an NSG there. This needs an owner decision at the start of WP5 design (for example: change the criterion, add an assignment at the right scope, or prove it in WP6). It is a conflict between two WP4-era documents, not a WP4 defect.

## 7. What this document does not do

It defines no WP5 work, steps, Azure changes or commands beyond the read-only hash check in §0. WP5 design starts only after the owner accepts this inheritance baseline.
