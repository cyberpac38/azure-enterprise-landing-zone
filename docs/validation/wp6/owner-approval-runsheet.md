# Owner approval run sheet: production deployment requests (AC11)

Status: owner run sheet for the Stage B AC11 demonstration (`scripts/steps/wp6-assure-b-ac11.sh merge`), 2026-12-23; register F-056. It applies to any live approval sequence that uses the Stage B approval library (`scripts/lib/deploy-approval.sh`). The exact terminal lines below come from that library. They are copied from the rehearsal transcript, with the run and job numbers changed.

Why this merge raises 4 requests: the PR adds one declared comment line to `scripts/ci-selftest.sh`. That line is an artificial AC11 test stimulus, not a functional change or a control. A `scripts/ci-*` path makes all 5 stacks plan, so the merge push run has 4 apply jobs, and each can only compare (every plan shows "No changes"). Contract row P15 proves the line is the only change to that file.

## The one rule

**You may click Approve only for the job named in the newest `OWNER ACTION:` line, and only once for each `OWNER ACTION:` line.**

- GitHub showing "Review deployments", a yellow "Waiting" badge, an e-mail or a phone notification is **never** a reason to click. GitHub shows each request about 20 to 60 seconds **before** the terminal authorizes it. Requests 3 and 4 of run 51146457494 failed in exactly that gap.
- Count your clicks. After your click number *k*, the terminal must show `OWNER ACTION:` lines for requests 1 to *k*. If it doesn't, you clicked too early.

## Before the run starts

1. Have only two windows open: the terminal and **one** GitHub tab. Close every other GitHub tab and the GitHub mobile app.
2. Keep the GitHub tab on any page **except** the run page. You open the run page only from the link in an `OWNER ACTION:` line.

## What you will see for each request, and what to do

Each request prints this block, in this order. Only line D allows a click.

| | Terminal line begins with | What it means | Your action |
|---|---|---|---|
| A | `DEPLOYMENT REQUEST k of 4: apply (NN-name) (job …, deployment …)` | GitHub has created the request. The script is still checking it. | **Do not click.** Note the job name. |
| B | `  run …, event push, head = merge commit …` and `  review history: …` | The script's checks of the run and of earlier approvals. | Do not click. |
| C1 | `  C1: running the independent read-only probe for job …` | The second, independent check is running. | Do not click. |
| C2 | `  C1_WAITING_CONFIRMED for job …` | The independent check agrees. **This is still not permission.** | Do not click. |
| **D** | `  OWNER ACTION: in GitHub (https://…/actions/runs/RUN) approve ONLY "apply (NN-name)". Reject anything else.` | **The only line that authorizes a click.** | Follow steps D1 to D5 below. |
| E | `  presented at GitHub time …; waiting up to 3600 s for your decision; this script approves nothing.` | The script is now waiting for you. | Steps D1 to D5, if not done yet. |
| F | `  apply (NN-name) approved by cyberpac38 (type User) after presentation …` | The script saw your approval. | Close the GitHub tab. Do nothing more. |
| G | `verified k of 4: apply (NN-name) approved by the owner after C1 and presentation, compare success, apply step skipped` | Request *k* is finished and verified. **It does not authorize request k+1.** | Wait for the next block to reach line D. |

**D1.** Check that *k* in line D matches the request number in line A, and that the quoted job name in line D is the same as in line A.

**D2.** Open the run link from line D in your one GitHub tab. Check that the run number in the URL is the same as in line D.

**D3.** Click "Review deployments". Exactly **one** pending job must be listed, and its name must be the one in line D. If you see a different name, or more than one job, apply the STOP rule.

**D4.** Tick only `production` for that job, then click **Approve and deploy** once.

**D5.** Close the GitHub tab. Go back to the terminal, and wait for line F and then line G.

The run ends with `AC11: 4 of 4 deployment requests observed by C1 …`, and later with the run's final DONE, FAILED or OPEN token.

## STOP rule

Stop clicking at once, and approve nothing more for this run, if **any** of these happens:

- any line contains `SECURITY STOP`, `FAIL`, `OPEN`, `UNAUTHORIZED`, `C1 inconclusive` or `Do not approve`;
- the job name or run number differs between line A, line D and GitHub's review dialog;
- GitHub lists more than one pending job, or a job that has no `OWNER ACTION:` line;
- you are unsure which line you are on.

After a STOP:

1. Do not approve. The script's own STOP text tells you to reject the pending request in GitHub yourself and to cancel the run if it is still active. Do only that.
2. Leave the terminal running until the read-only watch ends.
3. Paste the whole output to the thread. Do not re-run anything.

## Practice before a real merge

Rehearse this sheet outside production before a real merge. The offline owner drill (two rounds, DRILL_PASS on 2026-12-23) was this rehearsal; it is training evidence only, not AC11 evidence. In a rehearsal a wrong click costs nothing and is reported to you.
