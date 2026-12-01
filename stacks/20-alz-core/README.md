# 20-alz-core

**Status:** not started (WP4).

## Purpose

`Azure/avm-ptn-alz` `= 0.23.0` with `platform/alz@2026.04.2` plus `lib/alz/`: 11 management groups, tailored policy assignments, custom policies, subscription placement.

## Inputs

`10-management` outputs via remote state; subscription IDs (CI variables, never committed).

## Outputs

Management group IDs.

## Dependencies

`10-management`.

## Deploy / destroy

See the work package and `docs/runbooks/` (written in WP7).
