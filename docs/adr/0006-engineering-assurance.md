# 0006: Engineering assurance: gates, evidence contracts and control integrity

- **Status:** Proposed. The owner accepted the architecture on 2026-12-16 (conditions C-1 to C-6) and approved the Stage A design for build on 2026-12-18. This ADR becomes Accepted only on the owner's acceptance of Stage A; each later stage needs its own acceptance
- **Date:** 2026-12-18
- **Record:** [WP6-LL-002](../../evidence/lessons-learned/WP6-LL-002-ENGINEERING-ASSURANCE.md), register F-051, F-052, F-053

## Context

The project rule is that a step, phase or decision closes only on a validator or gate PASS, never on reasoning. Until WP6 the step scripts printed their own `*_DONE` tokens, each with checks chosen by its author, and CI job success stood in for proof. The 2026-12-16 review found 17 recurring defect classes (WP6-LL-002). Each earlier fix covered one check or one copy, so the classes came back.

## Decision

### Layers (each layer is code, not an instruction)

| Layer | What | Stage |
|---|---|---|
| L0 | Authoring gate before any execution: `bash -n`, ShellCheck (pinned), lints, Terraform checks, sensitive scan | B |
| L1 | Outgoing-change gate before push: the only push path, scans outgoing commits | B |
| L2 | CI gate on every PR and push: the same selftest list as L0, plus control-diff | A (selftest step), C (control-diff) |
| L3 | Completion gate at the end of every step mode: `scripts/lib/evidence.sh` `ev_done` against a reviewed contract in `docs/validation/contracts/` | **A** |
| L4 | Validators and phase gates (platform-validate, wpN-validate, phase-gate): unchanged | existing |
| L5 | Governance: register-check, lint exemptions with justification rows, control manifest, lessons | A (justifications), C |

### Outcome semantics (Stage A, `scripts/lib/evidence.sh`)

| Outcome | Meaning | Token |
|---|---|---|
| PASS | the criterion was evaluated on retrieved evidence and held | counts toward `<NAME>_DONE` (exit 0) only if every row of the mode is PASS |
| FAIL | the evidence was read and contradicts the criterion | `<NAME>_FAILED` (exit 1). FAIL is never re-labelled OPEN or PASS |
| OPEN | evidence missing, unreadable, ambiguous (more than one record), stale, or a command that could not decide | `<NAME>_OPEN` (exit 2) when no row failed |
| NOT_APPLICABLE | only through a rule in `docs/validation/applicability.tsv`, only on a row declared `if:<rule>`, and only when the rule holds | never satisfies a `mandatory` row (that is OPEN) |

Rules that follow from these:

1. `ev_done` re-evaluates every row of the mode from the stored artifacts. It does not trust an outcome written earlier, and it checks the artifact's checksum, its age and the head it was bound to.
2. A comparison control emits an `EVIDENCE` record with its full identity (base, head, counts). Base = head is FAIL. No record is OPEN. Two records are OPEN.
3. A mandatory row whose only check is a CI job conclusion is refused by the contract lint: CI success is not proof.
4. Matchers read the rendered job log, in the region of the named step only (`scripts/lib/gh-lookups.sh`).
5. Per-run evidence is immutable. Each run writes a new run directory, its artifacts are read-only, and the ledger is append-only.
6. Weakening a control (removing a check, raising an exemption count, deleting a contract row, reverting the Stage A controls) needs a new register finding and the owner's approval (F-050 model, generalised).

### Stages

A: evidence contracts and the completion gate. B: authoring and outgoing gates. C: control-diff and governed fixtures. R: retrospective conversion of earlier scripts. E: WP7 reuse, validator records shared between validators (F-053). The order is fixed: A and B before WP6 Step 7a, C before 7b.

## Consequences

- Every new step script must declare `ev_contract` and end in `ev_done`. evidence-lint E1-E7 enforces this in CI. The 21 earlier step scripts are exempt by name under F-052 until Stage R, each with a justification row.
- A step can now end OPEN for reasons outside the code, such as a throttled read or a log GitHub no longer serves. That is intended: OPEN means re-run `revalidate`, not "probably fine".
- Stage A certifies itself only provisionally (bootstrap). The owner's independent verification V1-V5 uses different procedures from the Stage A tests, and F-051 stays planned until Stage R.
- The libraries are repository-agnostic (`docs/validation/assurance.conf`) for reuse in WP7.

## Alternatives considered

- **Keep per-script checks and review them harder:** rejected. That is what produced DC2; it depends on memory and prompts.
- **Use CI job success as the completion signal:** rejected. Run 49862058579 was green while its comparison was vacuous.
- **Treat OPEN as a soft PASS with a warning:** rejected. It turns unreadable security state into a PASS (DC4).
