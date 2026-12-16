# WP6-LL-001: A validator PASS on a member it never exercised (P15b, F-045)

| | |
|---|---|
| **Type** | Lesson learned, register F-045 |
| **Related** | F-015 (WP4): the positive-control lesson that already existed (P15e for the log scanner, WP5-LL-001 rule 1) but stayed local to one check and was not generalised to P15b |
| **Raised** | 2026-12-14, WP6 Step 4 (PR #35) |
| **Owner** | Repository owner |
| **Severity** | Low: the defect failed closed. No secret or identifier was exposed and Azure did not change. It cost one CI round and hid a gap for two days |
| **Status** | Closed with PR #35: the controls below are in CI and in platform-validate. Amendment 1 (WP6 Step 5, F-047) closed with the F-047 controls PR |

## What happened

In WP6 Step 3 (PR #34), `AZURE_SUBSCRIPTION_ID_LZ1` was added to platform-validate's allowed secret list (`SECRETS`), and P15b passed. P15b checks that every secret a workflow uses is on the list. It extracted names with `secrets\.[A-Z_]+`. No workflow used the new secret yet, so the parser never read it.

In Step 4 (PR #35), the first workflow reference to it was read as `AZURE_SUBSCRIPTION_ID_LZ`, because the pattern has no digits. P15b failed with an "unknown secret". The change was correct; the validator was wrong.

## Why it was not caught in Step 3

1. **Vacuous PASS.** P15b is a subset check ("nothing outside the list"). Adding a member to the allowed list can only make it more permissive, so it passed without ever handling the new name.
2. **Observed names, not the grammar.** The pattern was built from the names that existed since WP1 (letters and underscores). GitHub's documented grammar allows letters, digits and underscores, not starting with a digit.
3. **A known lesson stayed local.** F-015 (WP4) gave the log scanner a positive control (P15e), and WP5-LL-001 rule 1 says a "nothing found" check needs a positive control in the same query. P15b reports "other secrets: none", which is exactly that kind of check, and it had no positive control. The rule was written down but enforced on one check only.
4. **Review overstated the evidence.** The Step 3 tests exercised the new checks (P25, P26) with stubs. They treated the allowed-list change as data, not as new input to an existing parser, and the PR review said RESULT PASS "covered" P15b.

## Lessons

- **L1.** A validator PASS is not evidence about a member the check never exercised. A PASS on a subset or "nothing found" check proves only the inputs it actually read.
- **L2.** When an expected-set constant changes, at least one positive control must exercise the new member. Where possible this happens automatically: the control iterates over the constant itself, so a future member is covered without anyone remembering.
- **L3.** Parsers follow the documented grammar of what they parse, not the examples seen so far.
- **L4.** One implementation per parser. A copy drifts silently. The frozen `wp4-validate.sh` keeps the old pattern and is exempt by name: it is a closed record and never reads the sixth secret.

## Controls (register F-045)

| | Control | Runs |
|---|---|---|
| Prevention | `scripts/lib/ci-names.sh`: the only parser of `secrets.`/`vars.` names, GitHub grammar `[A-Za-z_][A-Za-z0-9_]*` | used by P15b |
| Prevention | `scripts/tests/ci-names.test.sh`: a digit-bearing name, lowercase, end of line, `)`, comments, two references on one line, words that only contain `secrets.`. It also reproduces the old truncation and catches prefix and unknown names | CI selftest, every PR and push |
| Prevention | positive control over the whole expected set: the test reads `SECRETS` from `platform-validate.sh` and round-trips every member, so a future member is exercised automatically | CI selftest |
| Prevention | one-parser lint: the test fails if any other script extracts these names (`wp4-validate.sh` exempt by name) | CI selftest |
| Detection | P15b count check: `secrets.` references = whole-word exact allowed matches, same for `vars.` | every platform-validate run |
| Detection | P15b gate-time positive control: OPEN, not PASS, if any allowed name does not round-trip | every platform-validate run |

## Rule carried forward

When a change adds a member to any expected-set constant (secret names, provider lists, management groups, allow-lists), the PR evidence must show a check that *used* the new member. Where that is cheap and enforceable, the check iterates over the constant. Where it is not, the step's review states which check exercised the member. "RESULT PASS" alone is not that evidence.

Limits: the automated controls cover the secret and variable name sets only; for the other constants this rule is enforced by review, not by a validator. The one-parser lint matches the pattern text `secrets\.[` or `vars\.[`, so a parser written another way (for example in awk) would pass it; the P15b count check would still catch a wrong result, so the lint prevents copy-paste drift, not every drift.

## Amendment 1 (WP6 Step 5, register F-047): one implementation per Azure lookup

L4 said "one implementation per parser" and enforced it for one parser. Step 5 showed the same drift in the Azure lookups that every step script copied from the last one:

| # | Where | Copy that drifted | Effect |
|---|---|---|---|
| 1 | `wp6-step5.sh` pr v1 | subscription-2 parent: two reads, no fallback, value not printed | stopped the first pr run with no evidence |
| 2 | `wp6-step5.sh` merge | refusal detected by searching the whole job log for `AuthorizationFailed` | matched the module's retry list in plan text; the real error was a 400 BadRequest |
| 3 | `wp6-step5f1.sh` rerun and readback | stack 20 re-plan without the subscription variables | "No value for required variable"; owner re-planned by hand |
| 4 | local stack 20 plans | `.alzlib/` provider cache not ignored | untracked directory after every local plan |
| 5 | `wp6-step5d.sh` pr v1 | plan check read a stored empty condition `""` as a value | stopped before commit; plan was correct |
| 6 | `platform-validate.sh` P1 | a failed management-group read printed as `parent=` (wrong parent) | negative control failed on P1 once; re-run passed |
| 7 | every copy of the elevation check | an unreadable permission list counted as "elevation off" | fail-open, never observed |

None changed Azure beyond what the step intended; each failed closed except 7, which was latent.

- **L5.** One implementation per Azure lookup. The subscription by name, its parent, a management group's parent, the elevation state, the Terraform variables and the extraction of Terraform errors live in `scripts/lib/az-lookups.sh`; `scripts/lookup-lint.sh` fails a copy in any script that is not a closed record.
- **L6.** A read that fails is not a value. A lookup retries, then answers `unreadable`; the caller reports OPEN. Comparing an empty read with an expected value turns a transient read error into a wrong FAIL (6) or, worse, a PASS (7).
- **L7.** Search error text only inside the error block. Plan output and module configuration contain the same words.

Controls (F-047): `scripts/lib/az-lookups.sh`; `scripts/tests/az-lookups.test.sh` (26 cases with a stubbed az, including each defect above that a function can repeat; a mutated copy of the old P1 read fails it); `scripts/lookup-lint.sh` and `scripts/tests/lookup-lint.test.sh` (every rule planted in a new script, exemptions, and the 4 real Step 5 copies found when exemptions are lifted), all in CI selftest; platform-validate P1, P2 and P25 use the helpers. Limits: the lint is a text check (a copy spelled another way passes); closed step scripts and frozen validators keep their copies, exempt by name; the plan-check defect (5) is specific to one script and is covered by the rule, not by a helper.

## Amendment 2 (WP6 Step 6, register F-049): one write path for workflow state

Every step script since WP6 Step 1 recorded its progress (PR, head, run IDs, times) by appending `KEY=value` lines to a
state file in `$HOME` and, separately, setting or not setting the same names in the running shell. Later modes source the
file, so a resumed run saw the values; the run that wrote them only saw the ones it had also set by hand.

| # | Where | Divergence | Effect |
|---|---|---|---|
| 1 | `wp6-step6.sh` update (2026-12-15) | `S6_RUN1` appended to the file, never set in the shell | `set -u` stopped the script after `F024_PROVEN` was recorded |
| 2 | `wp6-step6.sh` merge (2026-12-16) | `S6_MERGE` appended to the file, never set in the shell | `set -u` stopped the script after the CI apply (4 added), before the read-back |
| 3 | Step 1 to Step 5 scripts | the same pattern in 10 scripts (`state-lint.sh` with exemptions lifted lists them) | latent: each value happened to be set in the shell too, or read only by a later mode |

Both failures were fail-closed (a stop, no wrong result), but each came after an Azure or GitHub change, so the evidence of
that change had to be completed by a second run.

- **L8.** Workflow state must have a single write path. Persisted state and in-memory state may not be maintained
  separately. `state_set KEY VALUE` (`scripts/lib/step-state.sh`) writes the file atomically, sets and exports the
  variable in the current shell, and re-reads the file to prove both hold the same value; a resumed mode loads the file
  through `state_init FILE resume`, which refuses any line that is not `KEY=value` (the file is data, never executed).

Controls (F-049): `scripts/lib/step-state.sh`; `scripts/tests/step-state.test.sh` (persisted, available at once,
exported, resume, overwrite, values kept as text, refusals, files written by the old printf form, a replay of 1 and 2; a
mutated helper that only writes the file fails 5 cases); `scripts/state-lint.sh` (a step script that names `ENVF`, a
home-directory `.env` path outside `state_init`, or the helper internals fails: no direct write, read or second variable;
the 10 closed records that hold the old pattern are exempt by name, cap 10) and `scripts/tests/state-lint.test.sh` (13
direct-access forms refused, every exempt record shown to hold a real direct access, the cap); both in the CI selftest.
`wp6-step6.sh` v3 is converted and finishes Step 6 with the helper. Limits: a text check; a path assembled at run time
from pieces passes it, so review of new step scripts stays the second line.
