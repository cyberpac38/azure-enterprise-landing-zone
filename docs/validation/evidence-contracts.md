# Evidence contracts and the completion gate

Engineering assurance Stage A ([ADR-0006](../adr/0006-engineering-assurance.md), register F-051). This page is the
reference for writing a step script that finishes through the shared gate. It is repository-agnostic; the
repository-specific values are in [`assurance.conf`](assurance.conf).

## Rule

A step is done only when every criterion in its reviewed evidence contract has been verified from evidence the step
retrieved itself. A successful CI job is not evidence that a control proved anything. A comparison that compared
nothing is not a PASS. (WP6-LL-002 L1.)

## Outcomes

| Outcome | When | Effect on the mode |
|---|---|---|
| PASS | the artifact shows the criterion holds | all rows PASS: `<NAME>_DONE`, exit 0 |
| FAIL | the artifact shows it does not | any FAIL: `<NAME>_FAILED`, exit 1. FAIL stays FAIL |
| OPEN | artifact missing or unreadable; 0 or more than 1 record; stale; an `@KEY` not set; a validator OPEN or exit 2; a command exit 2 | no FAIL and any OPEN: `<NAME>_OPEN`, exit 2. Re-run `revalidate` |
| NOT_APPLICABLE | a record says so **and** the row is `if:<rule>` **and** the rule in `applicability.tsv` holds | counts as satisfied for that row only. On a `mandatory` row it is OPEN |

## Contract file

`docs/validation/contracts/<script>.tsv`, tab-separated, exactly 6 non-empty columns, header
`id mode kind need spec criterion`. Write `-` for a spec with no parameters (an empty field is refused: S-7).

| Column | Values |
|---|---|
| id | unique per file (P1, NC1, M3, V2A ...) |
| mode | comma list of script modes (`pr,update,revalidate`) |
| kind | see below; `obligation` only in `bootstrap.tsv` (lint-only, never run by `ev_done`) |
| need | `mandatory`, or `if:<rule>` for a rule in `applicability.tsv` |
| spec | `key=value` pairs joined by `;`. `@KEY` reads the shell variable KEY (the step state). A value may not contain `;` |
| criterion | the human-readable claim the row proves |

| kind | Artifact | spec keys | PASS when |
|---|---|---|---|
| cmd | command output + exit code | `rc` (default 0), `has` (repeatable), `not` (repeatable) | exit = rc, every `has` text present, no `not` text. Exit 2 is OPEN |
| validator | validator output | `ids` (comma list) | exit 0, a `RESULT: PASS` line, no line starting `FAIL ` or `OPEN `, a `PASS  <id> ` line for each id. Exit 1 is FAIL; exit 2 or a missing id is OPEN |
| negative_control | output of a run that must not finish | `token`, `expect` (FAILED or OPEN) | `<token>_FAILED` with exit 1, or `<token>_OPEN` with exit 2. `<token>_DONE` is FAIL |
| run_bind | JSON array of runs for the head | `event`, `head`, `workflow` | exactly 1 run, its event, head_sha and path as given. 0 or 2+ runs is OPEN |
| evidence | text holding `EVIDENCE <control> k=v ...` lines | `control` (comma list), then `k=v` or `<control>.k=v`; `>0` means a positive integer | exactly 1 record per control, `result=PASS`, base and head 40-hex and different, every key equal |
| log_region | `::ev-section NAME` sections | `prefix`, `count` (default 1), `absent`, `sections` | each section has `prefix` exactly `count` times and no line starting with `absent`; the number of sections as given. `::ev-unreadable` is OPEN |
| list_empty | log text | `label` | exactly one `label: [ ]` line with nothing inside the brackets. An absent line is OPEN, not empty (B-0 D1) |
| job_steps | jobs JSON | `job` (regex), `jobs`, `conclusion`, `step:<name>=<conclusion>` | the regex matches `jobs` jobs, all completed, with the given conclusions; each named step exactly once |
| job_conclusion | jobs JSON | as job_steps | allowed only on an `if:` row: a job conclusion alone is never evidence (E4 refuses it on a mandatory row) |

## Script skeleton

```bash
. scripts/lib/evidence.sh; . scripts/lib/gh-lookups.sh
case "${1:-}" in
pr)
  ev_contract docs/validation/contracts/<script>.tsv pr
  TR=$(ev_transcript <script> pr) || exit 1       # a new file per run, never overwritten
  exec > >(tee -a "$TR") 2>&1                     # (step scripts also mask at the outermost pipe: step-lint)
  ev_pre clean-tree -- test -z "$(git status --porcelain)"
  ev_require_state BRANCH BASE; ev_pre_end || exit 1   # every failing precondition is printed by name first
  ev_bind "$HEAD"                                 # 40-character commit
  ev_verify P1 -- bash scripts/tests/x.test.sh    # artifact kept, masked, made read-only
  ev_done STEPX_PR;;                              # re-evaluates every row; the only place a token is printed
esac
```

## Where evidence lives

`$HOME/lz-evidence/<script>/ledger.tsv` (append-only: ts run head mode id outcome artifact sha256 detail) and
`runs/<run>/<id>.<n>.out|.rc` (read-only after `ev_done`). A run directory is never reused. `ev_done` takes, per row,
the latest ledger entry for the bound head in one of the row's modes, checks its age (`LZ_MAX_AGE_SECONDS`) and the
artifact checksum, and evaluates the artifact again.

## Enforcement and limits

- `scripts/evidence-lint.sh` (CI selftest) enforces E1-E7 on new step scripts and E4 on every contract. The 21
  earlier step scripts are exempt under F-052 until Stage R, each with a row in `exemption-justifications.tsv`.
- It is a text lint, not a parser. A token assembled at run time, a log fetch spelled differently, a multi-line
  `{ ...; } || stop` or a path held in a variable pass it. Those are listed in `assurance-bypasses.tsv`; the gate and
  review are the second line, Stage B the third.
- The gate judges what the contract asks for. A weak contract is caught by review and E4, not by the gate.
- A command row trusts the command's own exit code. A test suite that wrongly exits 0 is caught by its mutants, not
  here.
