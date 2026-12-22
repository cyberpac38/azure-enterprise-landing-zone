# WP6-LL-002: A step was called done on evidence nobody verified (engineering assurance, F-051)

| | |
|---|---|
| **Type** | Lesson learned, register F-051 (planned) and F-052 (accepted, exemption boundary), F-053 (planned, Stage E), F-055 and F-056 (planned, Stage B r4) |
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

## Defects found in the Stage A independent verification and after it (2026-12-19 to 2026-12-20, corrected in Stage B)

| # | Defect | Class | Correction |
|---|---|---|---|
| S-18 | The verify script's V5 replayed the Stage A merge gate with its 8 contract rows deleted one at a time, but never loaded `SA_MERGE`, `SA_PARENT` and `SA_N_EVID`. M2, M4 and M5 stayed unresolved, so the positive control was OPEN and V5 failed on its first live run (run `20261219T161647Z-794990`, kept). V5 passed only through an owner-approved recovery with values derived from main (run `20261219T164823Z-795944`) | DC2, DC11 | `sa_merge_facts` derives the three values from git itself: the newest commit touching `scripts/lib/evidence.sh`, its parent, and the `.sh` count in the merge commit's own tree minus its evidence-lint rows. An `SA_MERGE` in the environment is ignored; unreadable history is OPEN. V5 refuses unless the merge rows are exactly `M1 M2 M3 M4 M5 M6 M7 NC4` and reports success only when all 8 deletions gave OPEN. Tests on synthetic repositories in `evidence.test.sh`; replayed by the Stage B verify (BV3) |
| S-19 | V3C (no other run active before the dispatch) recorded only a bare count. The first V3-pre run failed on a filtered count of 1 while no run was active; with no run id in the record, the cause could not be shown. The run was kept | DC1, DC4 | `gh_active_runs` lists every counted run (id, status, created, event, head) into the artifact, deduplicates a run that GitHub returns under two statuses, and is OPEN when a status has more than 100 runs or a read fails. Tests in `gh-lookups.test.sh` with mutant GL5 (dedupe removed) killed |
| S-20 | The V5 path had never been run end to end before delivery; its unit pieces passed alone (same class as S-13, S-14) | DC2 | The Stage B package is rehearsed through every mode with a fake origin and stub `gh`/`az`, including a synthetic Stage A ledger for the V5 replay (L8 applied to verification scripts too) |
| S-21 | Two delivered-command defects: a pasted command used a here-document, whose terminator breaks under copy, indent or CRLF; and an owner-written supplementary `grep` expected one space where the real output `PASS  exemption-diff` has two, giving a false STOP | DC3, DC10 | Delivered-command practice (L9). No new control file: commands longer than a short chain go into committed step scripts, which the self-gate, ShellCheck and step-lint already check |

## Defects found while building Stage B itself (2026-12-20, corrected before delivery)

| # | Defect | Class | Correction |
|---|---|---|---|
| S-22 | The first L-ATT tokenizer used a nested `[[ =~ ]]` that overwrote `BASH_REMATCH`; on a redirection the scan died on an unbound variable and the caller reported PASS (fail-open) | DC1, DC10 | The match is copied before the nested test; the scan result is captured with `\|\| unread`, so a failed scan is OPEN; redirection and empty-attempt cases plus mutant LATT1 in `lookup-lint.test.sh` |
| S-23 | An email literal in a new test file (`evidence.test.sh`), the third occurrence after two fixture cases | DC7 | Caught by the new email scan before commit; the test uses `user.email=test`. The scan now runs in CI on every tracked file (`ci-selftest.sh scan`) and in the self-gate |
| S-24 | Moving the CI self-test commands from the workflow into `scripts/ci-selftest.sh` left two register prevention references (F-019, F-035) pointing at workflow text that no longer exists | DC16 | Found by register-check itself (it runs in `ci-selftest.sh all`) before delivery; both references now name `scripts/ci-selftest.sh` and the workflow's single call |

## Defects found in the owner's review of the Stage B package (2026-12-20, corrected before any execution)

| # | Defect | Class | Correction |
|---|---|---|---|
| S-25 | Merge mode approved the 4 production deployments itself through the API with the owner's credentials, crossing the human approval boundary of the production environment; it also rejected and cancelled on a stop. Rejected by the owner (decision 4) | DC12 (a control weakened: the human approval of production deployments) | The owner approves each deployment in GitHub; the script verifies, presents, pauses and verifies the job afterwards, and never approves, rejects or cancels. Contract row P19 refuses any such write in the runner; the rehearsal counts zero review writes |
| S-26 | The delivered extract command ended with `; echo "exit $?"`, so the pasted line itself ended with exit 0 after a failed precondition; it did not check the runner's own checksum or the exact inventory | DC2 (success shown after a failed step) | Rebuilt: package, manifest, runner and inventory checks chained, one success token, nonzero exit on any failure; tested on the success path and on each failure path |
| S-27 | L-ATT took its scope from the CI base (`BASE_SHA`). On a `workflow_dispatch` run the base is the run's own commit, so the scope was empty and L-ATT passed vacuously (the F-051 class) | DC1, DC10 | Fixed, verified baseline `LZ_LATT_BASE` (92497db) in `assurance.conf`; scope = step scripts whose content differs from their blob there; missing, short, absent or non-ancestor baseline is OPEN; mutants LATT2, LATT3 |

## Defect found in the owner's first PR-mode run of r2 (2026-12-21, stopped before push; corrected in r3)

| # | Defect | Class | Correction |
|---|---|---|---|
| S-28 | The ci-selftest self-test helper ran `env ${3:+PATH=$3}` unquoted. On the owner's WSL machine PATH holds Windows directories with spaces (`/mnt/c/Program Files/...`), so the override split and `env` exited 127: cases tool 0.10 and scan 0.10 failed, P1 and P3 failed, and PR mode stopped before any push. The r1/r2 rehearsals ran only in a sandbox whose PATH had no spaces, so the defect was never exercised; on the owner's machine mutant CS1 was also counted "killed" on that exit 127 (the S-1 class) | DC10 (shell robustness), DC1 (a mutant killed by a helper failure), DC9 (rehearsal environment differed from the owner's) | The expansion is quoted (`env ${3:+"PATH=$3"}`). Every self-test case runs with WSL-style spaced directories on PATH, here and in CI, with a case that fails if the PATH holds no space and a case that a spaced override reaches the gate. Mutants CS1, CS2, LATT2 and LATT3 count as killed only on a gate verdict (exit 0-2 with its EVIDENCE record); anything else is INCONCLUSIVE and fails the self-test. The rehearsal harness runs every mode with a spaced PATH. Verified: the old line fails tool 0.10, scan 0.10 and the override case, and CS1 is reported INCONCLUSIVE |

## Defects found in the Stage B merge (2026-12-22, run 51073092619, M3 FAILED; corrected in r4)

| ID | Defect | Class | Prevention (r4) |
|---|---|---|---|
| S-29 | Merge mode accepted only `waiting`, `in_progress` or `completed` for a presented job. GitHub moves an approved job and its deployment `waiting -> queued -> in_progress`; the runner read `queued` six seconds after the owner's approval and gave a false SECURITY STOP. The rehearsal stub moved an approved job straight to `in_progress`, so no rehearsal produced `queued` (the S-28 class: the test environment differed from the real one), and the C1 probe checked only the `waiting` half of the assumption | DC8, DC9 | `scripts/lib/deploy-approval.sh`: one decision per snapshot. `queued` is accepted only with a proven approval: the request left pending, the review history grew by exactly one and every entry is approved, production, the one allowed reviewer, type User, the bound deployment was queued after the presentation (GitHub time), no other job or deployment moved. `scripts/tests/deploy-approval.test.sh` replays the recorded timeline (positive and negative, 13 mutants, one restoring the r3 rule). The first pr rows (RP0-RP4) read the real run again and checks the binding and state order on real data before any merge |
| S-30 | C1 was a manual step in a second terminal and was not run; after the SECURITY STOP the remaining 3 requests were approved anyway (all by the owner's own account, confirmed). A written procedure is not a control, and GitHub cannot block the environment's own reviewer | DC2, DC12 | The runner runs the C1 probe (pinned sha256) itself and shows OWNER ACTION only after it confirms that job; an approval before presentation, without one, or after a stop fails M3; a read-only watch after any stop records each later approval as `UNAUTHORIZED-AFTER-STOP`. Residual risk (a click cannot be prevented without a script acting on the owner's behalf, which decision 4 forbids): detected and failed, never accepted as PASS |
| S-31 | Found while building r4, before delivery: the new regression test took the C1 probe path and checksum from the caller's environment when set. Run through the r4 runner's own P1 row (which exports the real values) its loop cases used the real probe and failed; run alone they passed | DC9, DC10 | The test unsets every input it uses and sets its own; the cases pass with a polluted environment. Found by rehearsing the real entry point (L8), not by running the test alone. The merge rehearsal found a second build defect of the same kind: two merge preconditions read evidence.sh from the package, which does not hold it; they now read it from the repository root. Both stopped the runner before any change. Review before delivery also found that the after-stop watch counted a rejection (what the stop asks for) as an approval; approvals and rejections are now counted apart (case L14) |

## Lessons

- **L1.** A step is done only when every criterion in its reviewed evidence contract has been verified from retrieved evidence. A successful job is not evidence that a control proved anything; a comparison that compared nothing is not a PASS.
- **L2.** A control that compares must say what it compared (base, head, counts) in a machine-readable record. No record is OPEN. Base = head is FAIL.
- **L3.** Unreadable, missing, ambiguous or stale evidence is OPEN, never PASS and never silently FAIL. NOT_APPLICABLE exists only through a reviewed applicability rule and never satisfies a mandatory row.
- **L4.** Matchers read the rendered artifact in the region of the step that produced it, and their fixtures are real rendered lines with their source run id and run attempt (a re-run replaces the latest attempt's logs, S-16).
- **L5.** A test of a control is evidence only if a mutant that removes the control is killed by it, and the mutation itself is checked to have happened (S-1, S-15).
- **L6.** Exempting a file from a control is a governed decision with a finding, a justification row and a review date. The list is closed; a count is never raised to make a test pass (F-050, F-052).
- **L7.** None of this depends on a prompt, a memory or a reviewer remembering: it lives in the library, the lints, the contracts and CI.
- **L8.** A delivery script is tested end to end before delivery, in the environment it creates for its own children: a unit suite that passes alone can fail inside the script that runs it (S-13, S-14).
- **L9.** A command handed to the owner is saved to a file first, checked with `bash -n` and ShellCheck, and rehearsed with its exact text, including as a paste (`bash -i < file`). It is labelled tested or inspected only. No here-documents; preconditions are chained with `&&`; the exit is reported with `PIPESTATUS` (S-21).
- **L10.** A matcher does not depend on spacing that carries no meaning, and missing or unreadable input is never a match. Structured evidence or a tested pattern (`grep -E ' +'`) is used, checked positive and negative against real output (S-21, DC3).

### Preserved evidence (Stage A obligation O5)

The failed and recovered runs stay in the owner's ledger and are not deleted or rewritten:

| Run | What it shows |
|---|---|
| `20261219T161647Z-794990` | V5 first run, FAILED (S-18) |
| `20261219T164823Z-795944` | V5 owner-approved recovery, DONE |
| first V3-pre run of 2026-12-19 | V3C filtered count 1 with no active run (S-19); its run id is listed from the Stage A verify ledger by `wp6-assure-b-verify.sh` |
| `20261220T004647Z-801369` | Stage A verify report, STAGEA_VERIFY_DONE |

Their artifact checksums are recorded as evidence by the Stage B `pr` contract (row O5), from the owner's ledger.
