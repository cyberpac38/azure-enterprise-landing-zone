# 00-bootstrap

**Status:** not started (WP1).

## Purpose

Remote state storage account and the GitHub Actions OIDC identity with its role assignments (ADR-0003 D7). Applied locally once, then its state is migrated into the storage account.

## Inputs

Subscription 1, region `eastus2`, GitHub repository and branch names for federated credentials.

## Outputs

Storage account and container names; pipeline identity client ID.

## Dependencies

None.

## Deploy / destroy

See the work package and `docs/runbooks/` (written in WP7).
