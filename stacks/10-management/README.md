# 10-management

**Status:** not started (WP3).

## Purpose

Log Analytics workspace with a daily cap, DCRs and AMA identity for deferred policies, the subscription activity-log diagnostic setting and the Defender for Cloud security contact (replace the `Deploy-AzActivity-Log` and `Deploy-MDFC-Config-H224` policies, ADR-0003 D5).

## Inputs

Subscription 1, daily cap (GB).

## Outputs

Workspace, DCR and identity resource IDs, consumed by `20-alz-core`.

## Dependencies

`00-bootstrap`.

## Deploy / destroy

See the work package and `docs/runbooks/` (written in WP7).
