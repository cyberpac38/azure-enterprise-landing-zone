# Azure Enterprise Landing Zone

> Status: Phase 5 in progress. Deployed so far: remote state and OIDC pipeline identities (WP1), CI pipeline (WP2), central logging (WP3), management groups and policy (WP4), hub network (WP5). Gate results: [docs/validation/gate-record.tsv](docs/validation/gate-record.tsv); evidence per work package in [docs/validation/](docs/validation/).

## Business problem

<!-- What goes wrong for an organisation without a landing zone. 3-5 sentences. -->

## What this delivers

<!-- Management group hierarchy, policy guardrails, central logging/monitoring, hub networking, OIDC CI/CD. -->

## Architecture

Azure Landing Zone architecture (Microsoft ALZ) with a tailored policy set, implemented with the `avm-ptn-alz` Terraform module. Diagrams and design-area coverage: [docs/architecture/landing-zone-architecture.md](docs/architecture/landing-zone-architecture.md). Decision record: [ADR-0003](docs/adr/0003-landing-zone-architecture.md). Delivery plan: [work packages](docs/architecture/implementation-work-packages.md).

## Repository map

| Path | Contents |
|---|---|
| `stacks/` | One Terraform root module per layer, each with its own state, deployed in numeric order |
| `modules/` | Reusable child modules |
| `lib/alz/` | Local ALZ library: architecture definition, archetype overrides, custom policies, and the record of every included and excluded assignment |
| `docs/adr/` | Architecture decision records |
| `docs/runbooks/` | Deploy, rollback, teardown procedures |
| `docs/validation/` | Phase validation evidence (IDs redacted) |

## Cost

<!-- Estimate and guardrails (budget alerts). See docs/cost/. -->

## Security

<!-- Least privilege, OIDC (no secrets), policy enforcement. See docs/security/. -->

## Project phases

| Phase | Status |
|---|---|
| 1. Environment validation | Closed |
| 2. Azure subscription validation | Closed |
| 3. Repository initialisation | Closed |
| 4. Architecture design | Closed: [ADR-0003](docs/adr/0003-landing-zone-architecture.md) |
| 5. Implementation (WP0–WP7) | WP0-WP5 closed (phase gates PASS, [gate record](docs/validation/gate-record.tsv)); WP6-WP7 not started |
