# Azure Enterprise Landing Zone

> Status: Phase 5 in progress. WP1 deployed remote state and the OIDC pipeline identities ([evidence](docs/validation/wp1/README.md)); the management group and policy layers are not deployed yet.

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
| 5. Implementation (WP0–WP7) | WP0 closed; WP1 in validation |
