# WP6-LL-002: A step was called done on evidence nobody verified (engineering assurance, F-051)

| | |
|---|---|
| **Type** | Lesson learned, register F-051 (planned) and F-052 (accepted, exemption boundary), F-053 (planned, Stage E) |
| **Related** | WP6-LL-001 (vacuous PASS on P15b, F-045), WP4-LL-001 (CI logs are public), F-014, F-015, F-021, F-024, F-047, F-049, F-050 |
| **Raised** | 2026-12-16, WP6 Step 6 (STEP6S_DONE was printed without the exemption-diff result being read) |
| **Owner** | Repository owner |
| **Severity** | Medium: no Azure change and no exposure, but the project rule "only a validator or gate PASS closes a step" was broken by the delivery scripts themselves |
| **Status** | Open until Stage R. Stage A adds the controls in [ADR-0006](../../docs/adr/0006-engineering-assurance.md). F-051 closes only after the independent verification V1-V5 and the owner's acceptance of Stages A, B, C and R |

## What happened

On 2026-12-16 a step script printed its success token after the CI run was green. The CI run's exemption-diff step had compared nothing useful: on a manual dispatch it had no base commit and compared the head with itself. The log of run 49862058579 shows that the step passed and that no record of what it compared exists. Nothing in the script read that result. The token was correct by accident.

The owner asked for this class of problem to be addressed for good, not for one script. The review of every WP4-WP6 finding found 17 recurring defect classes (DC1-DC17). Most of them are not new. Each earlier fix covered one check, one script or one copy.

## Defect classes (inventory 2026-12-16, DC17 added 2026-12-17)

| DC | Class | Typical evidence |
|---|---|---|
| DC1 | Vacuous PASS: a check passes without exercising what it claims | F-014, F-015, F-021, F-045, exemption-diff base = head on dispatch |
| DC2 | Completion without verified evidence | STEP6S_DONE without the exemption-diff result; 5b D2_FAILED from a grep |
| DC3 | Matcher on the wrong text form or region | F-024 `::error::` vs rendered `##[error]`; D2_FAILED matched retry-regex text |
| DC4 | A failed read treated as a value | empty `parent=`, unreadable elevation state read as off, F-043 |
| DC5 | Duplicated logic drift | F-047: 7 copies of lookups; run, watch and log logic copied per script |
| DC6 | Workflow state divergence | F-049 |
| DC7 | Sensitive data exposure | F-001-F-004, F-017, F-026; email literal in a fixture twice |
| DC8 | Untested platform assumption used as fact | F-027, F-043, F-046, F-012, F-022 |
| DC9 | Local environment side effects | lock-file `zh:` hashes, `.alzlib/`, TF_VAR not exported |
| DC10 | Shell robustness | F-006, `set -u` unbound, jq on stdin, PIPESTATUS |
| DC11 | Recovery and idempotency | merge crash after apply (6b), branch left behind (5d v1) |
| DC12 | Weakening of controls | F-050: exemption cap raised together with its test |
| DC13 | Date- and lifecycle-driven breakage | F-033, F-005, F-034, F-039 |
| DC14 | Changed expected set without a positive control | F-018, F-045, F-023 |
| DC15 | Identity and permission assumptions | F-009, F-031, F-044, F-046, F-048 |
| DC16 | Status and documentation lag | F-028 (covered by P22) |
| DC17 | Transient read throttling plus duplicate validator runs | P27 billing read throttled 3 times; billing read twice per merge (F-053) |

## Defects found while building the B-0 control (2026-12-17)

| B-0 | Defect | Stage A control |
|---|---|---|
| D1 | `apply candidates: []` was matched, the real line is `apply candidates: [ ]` (run 50130578570) | `ev_list_empty` parses the bracketed list; an absent line is OPEN, not empty. Mutant M9 |
| D2 | One stop message for three different preconditions | `ev_pre NAME -- test` names each failing condition with its observed value. evidence-lint E6. Mutant M11 |
| D3 | A refused later run overwrote the transcript of the earlier good run | `ev_transcript` writes a new file per run; ledger is append-only. evidence-lint E7. Mutant M10 |
| D4 | A script edit bug (`$F039_PRl`) was caught only by a local ShellCheck run | Stage B (ShellCheck gate in L0 and CI). Recorded here as the Stage B seeded defect |
| D5 | P27 throttled; the billing API is read twice per merge | F-053, Stage E. Stage A only keeps OPEN as OPEN (contract kind `validator`) and gives every script a `revalidate` mode |

## Defects found while building Stage A itself (2026-12-18, corrected before delivery)

| # | Defect | Class | Correction |
|---|---|---|---|
| S-1 | The mutation harness counted a mutant as killed when its `sed` expression was invalid: `sed` wrote an empty file, every case failed against it, and "M2 killed" was printed | DC1 | The harness requires `sed` to succeed and exactly one changed line; two harness self-cases plant an invalid expression and a many-line change and must be refused. exemption-diff mutants have the same guard |
| S-2 | Two `ev_contract` calls in one script shared a run directory (`$$` is the parent's pid in a subshell) | DC11 | Run id uses `${BASHPID:-$$}`; the run directory must not exist |
| S-3 | A validator whose required check id was absent gave FAIL; the approved semantics say OPEN | DC4 | Absent id gives OPEN; test case added |
| S-4 | A dispatch NOT_APPLICABLE record on a conditional row was compared on every key and failed | DC1 | NOT_APPLICABLE records are compared on base and head only; the event belongs to the applicability rule |
| S-5 | A command row that exited 2 ("could not decide") was reported FAIL | DC4 | Exit 2 gives OPEN; test case added |
| S-6 | The `register` EVIDENCE line would have broken platform-validate P16, which reads register-check output as one line | DC3 | The record is printed only with `REGISTER_RECORD=1` (the CI selftest step) |
| S-7 | Tab-separated readers (`IFS=$'\t'`) merge consecutive empty fields: in register-check an empty closure field plus an extra column PASSED (reproduced) | DC10, DC1 | Every reader splits on `\037`; `ev_contract` and evidence-lint E4 refuse an empty field (`-` for an empty spec); regression cases in register-check, exemption-diff and evidence tests |
| S-8 | plan-compare `grep -c ... \|\| echo unset` printed "0" and "unset" on an empty plan file, an invalid record | DC10 | `nl()` counts with `grep -c . ... \|\| true`; plan-tools test case for an empty file |
| S-9 | A step script could build a throwaway contract and print a completion token from it | DC2 | One-row judgments go through `ev_judge`, whose token line is suffixed "(one-row judgment, not a completion)"; E2 requires every `ev_contract` argument to be a literal reviewed `docs/validation/contracts/*.tsv`; negative-control rows match `^TOKEN( \|$)`; tests added |
| S-10 | The 6 real-log fixtures end in `.log`, which `.gitignore` ignores: `git add -A` would have left them out silently | DC9 | The step script stages exactly the 43 listed paths with `git add -f` and stops on any other change; P1 checks the branch diff equals the list |
| S-11 | evidence-lint E2 filtered per line (two calls on one line passed) and used only the first contract a script named | DC1 | Per-call check; modes need a row in any reviewed contract the script names (tested both ways) |
| S-12 | ShellCheck SC2034 on fields read through `${!fld}` was taken at face value; renaming them to `_` broke register-check (every case failed with "unbound variable") | DC10 | Caught by register-check.test.sh before delivery; reverted, annotated with its reason |
| S-13 | Both step-script wrappers read `$EV_RUN` after `TR=$(ev_transcript ...)`; the assignment inside `$( )` never reaches the caller, so every mode died of "unbound variable" before any work. Found only by the offline end-to-end run | DC10 | The wrapper sets the run id itself; evidence.test.sh runs each wrapper under `set -u` (the case fails with the defect restored) |
| S-14 | evidence.test.sh inherited the step script's exported run id and wrapper flag when P1 ran it, so 3 cases failed inside the real `pr` run while passing alone: Stage A could never have passed P1 | DC9, DC11 | The suite unsets the inherited variables; every suite was re-run with those variables set (all PASS); found by the offline end-to-end run |
| S-15 | Safety barrier B6 looked for `rm -f tfplan plan.log` anywhere in the plan job; the line also exists on the error path, so deleting the success-path removal passed | DC1, DC3 | B6 requires the unconditional line; 14 barrier mutants (one or more per barrier) all killed |
| S-16 | P11 compared fixtures from runs that were later re-run (49360257497, 49645213751) with the LATEST attempt's log; their failure lines exist only in attempt 1, so the live `pr` run (PR #43, run 50354343508) gave STAGEA_PR_FAILED. Found by the control itself in its first live run (fail-closed, not vacuous); owner check 2026-12-18: 1 match in attempt 1, 0 in attempt 2, for each | DC3 | Evidence identity = run + attempt + job + commit: `gh_job_bound` returns a job only when the API reports exactly that attempt and commit (missing, ambiguous or different = exit 2, OPEN); every fixture row and fixture header pins run, attempt and commit as read from GitHub by the owner; gh-lookups cases + in-test mutants GL1 (attempt ignored), GL2 (attempt check removed), GL3 (commit check removed) killed; offline P11 run reproduces the live failure when the attempt is dropped |
| S-17 | P11 counted a bound job whose log was empty or unreadable as "pasted-source", i.e. as checked: with one empty log it reported "6 of 6 checked" after comparing 5. Found by the S-16 negative controls before delivery (no live effect: all 6 logs were served) | DC4 | An unreadable or empty log of a bound job is OPEN; the automatic pasted-source path is removed (every fixture is compared line by line); offline negative control |

## Lessons

- **L1.** A step is done only when every criterion in its reviewed evidence contract has been verified from retrieved evidence. A successful job is not evidence that a control proved anything; a comparison that compared nothing is not a PASS.
- **L2.** A control that compares must say what it compared (base, head, counts) in a machine-readable record. No record is OPEN. Base = head is FAIL.
- **L3.** Unreadable, missing, ambiguous or stale evidence is OPEN, never PASS and never silently FAIL. NOT_APPLICABLE exists only through a reviewed applicability rule and never satisfies a mandatory row.
- **L4.** Matchers read the rendered artifact in the region of the step that produced it, and their fixtures are real rendered lines with their source run id and run attempt (a re-run replaces the latest attempt's logs, S-16).
- **L5.** A test of a control is evidence only if a mutant that removes the control is killed by it, and the mutation itself is checked to have happened (S-1, S-15).
- **L6.** Exempting a file from a control is a governed decision with a finding, a justification row and a review date. The list is closed; a count is never raised to make a test pass (F-050, F-052).
- **L7.** None of this depends on a prompt, a memory or a reviewer remembering: it lives in the library, the lints, the contracts and CI.
- **L8.** A delivery script is tested end to end before delivery, in the environment it creates for its own children: a unit suite that passes alone can fail inside the script that runs it (S-13, S-14).
