# shellcheck shell=bash
# AC11 for a merge push run: each production deployment request is checked, observed by C1, presented, approved by the
# OWNER in GitHub and verified afterwards (Stage B r4; register F-055 runner defect, F-056 procedure failure).
# This library never approves, rejects, cancels or re-runs anything: every GitHub call is a read through
# scripts/lib/gh-lookups.sh. Sourced after scripts/lib/evidence.sh and scripts/lib/gh-lookups.sh.
#
# The decision is one pure function, da_decide, so that the real GitHub timeline can be replayed against it in CI
# (scripts/tests/deploy-approval.test.sh): JSON snapshot + context in, one verdict line out. The loop (da_approvals)
# only reads, decides, says and waits.
#
# Observed platform behaviour this is built on (run 51073092619, 2026-12-22; register F-055):
#   a job awaiting review has REST status "waiting"; after the approval GitHub moves the job and its deployment
#   waiting -> queued (about 6 s) -> in_progress -> completed / success. r1-r3 accepted only in_progress or completed
#   and stopped on queued. Here queued is accepted ONLY when an approval is proven:
#     (a) the request has left pending_deployments;
#     (b) the run's review history holds exactly one more entry than the requests already verified, and EVERY entry is
#         state approved, environments [production], user DA_REVIEWER, type User (the review API gives no time and no
#         order, so the whole history is checked, never "the newest" entry);
#     (c) the bound deployment's first queued status is at or after the presentation time, read from GitHub's own
#         clock (Date header) after the OWNER ACTION line was printed;
#     (d) no other apply job ran and no other deployment of the merge commit moved.
#   Binding: the request's deployment is the one production deployment of the merge commit not yet verified, and its
#   waiting status's log_url names this run and job (/actions/runs/RUN/job/JOB). The r4 runner checks
#   that binding on the real run 51073092619 before the push (pr rows RP0-RP4: the assumption tested on real data).
#
# Verdicts of da_decide (first word):
#   wait phase:     NONE (no request yet) | REQUEST <job> <deployment> <name...> | LAG <reason> | STOP <reason>
#   decision phase: WAIT | APPROVED <deployment> <queued-epoch> | LAG <reason> | STOP <reason>
#   LAG is a short read lag between endpoints; the loop accepts DA_LAG_MAX of them in a row, then stops.
#
# Env: DA_REVIEWER (required: the one login allowed to approve), DA_C1 and DA_C1_SHA (the C1 probe and its sha256),
#   WP6_SB_POLL, WP6_SB_APPROVAL_WAIT, WP6_SB_DECISION_WAIT, WP6_SB_JOB_WAIT, DA_LAG_MAX, DA_AFTER_STOP_WAIT.
# Optional (WP6 Step 7a, owner decision 2026-12-28T20:39Z); unset = the AC11 behaviour above, unchanged:
#   DA_APPLY_JOBS  JSON list of the expected apply jobs, 1-4 distinct names of the 4 below (default: all 4)
#   DA_EXPECT      compare-only (default: job/compare/apply = success success skipped) | apply (exactly 1 job;
#                  success success success, then a final read of the completed run: da_final)
#   A bad value is OPEN before anything is read or presented.
DA_APPLY_ALL='["apply (10-management)","apply (20-alz-core)","apply (30-connectivity)","apply (40-landing-zones)"]'
DA_APPLY=$DA_APPLY_ALL; DA_MODE=compare-only; DA_COUNT=4
da_params(){ # validate DA_APPLY_JOBS and DA_EXPECT; sets DA_APPLY, DA_MODE, DA_COUNT; exit 2 (OPEN) on a bad value
  local j=${DA_APPLY_JOBS:-$DA_APPLY_ALL} m=${DA_EXPECT:-compare-only}
  case "$m" in compare-only|apply) ;; *) echo "DA_EXPECT [$m] is not compare-only or apply: nothing presented (OPEN)"; return 2;; esac
  jq -e --argjson all "$DA_APPLY_ALL" 'type == "array" and length >= 1 and length <= 4 and (unique | length) == length
    and all(.[]; type == "string" and (. as $x | $all | index($x)) != null)' <<<"$j" > /dev/null 2>&1 \
    || { echo "DA_APPLY_JOBS is not a list of 1-4 distinct known apply jobs: nothing presented (OPEN)"; return 2; }
  [ "$m" = compare-only ] || [ "$(jq length <<<"$j")" = 1 ] || { echo "DA_EXPECT=apply needs exactly 1 job in DA_APPLY_JOBS: nothing presented (OPEN)"; return 2; }
  DA_APPLY=$(jq -c . <<<"$j"); DA_MODE=$m; DA_COUNT=$(jq length <<<"$DA_APPLY"); }

# ---- the decision (pure: no I/O but its arguments)
da_decide(){ # SNAPSHOT-JSON CONTEXT-JSON: one verdict line (see the header)
  jq -nr --argjson s "$1" --argjson c "$2" --argjson names "$DA_APPLY" '
    def ep: if type == "string" then (sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601) else null end;
    def bad_review: (.state != "approved") or ([.environments[]?.name] != ["production"])
      or (.user.login != $c.reviewer) or (.user.type != "User");
    def review_text: "\(.state // "?") env=\([.environments[]?.name] | join(",")) by=\(.user.login // "?") type=\(.user.type // "?")";
    def states($d): [$d.statuses[]? | .state];
    def first_at($d; $st): ([$d.statuses[]? | select(.state == $st) | .created_at | ep] | min);
    def job($i): [$s.jobs[]? | select(.id == $i)];
    ($s.reviews | length) as $r
    | [$s.reviews[]? | select(bad_review)] as $badr
    | [$s.jobs[]? | select((.name | startswith("apply")) and (.status == "in_progress" or .status == "completed")
        and ((.id as $i | $c.done_jobs | index($i)) | not) and (.id != $c.job))] as $ran
    | [$s.deps[]? | select((.id as $i | $c.done_deps | index($i)) | not)] as $new
    | [$new[] | select(.id != $c.dep)] as $other
    | [$other[] | select(states(.) | any(. == "queued" or . == "in_progress" or . == "success" or . == "failure" or . == "error"))] as $moved
    | [$s.pending[]? | .environment.name] as $pend
    | [$s.jobs[]? | select(.status == "waiting")] as $waiting
    | if ($s.run.event != "push") or ($s.run.head_sha != $c.merge) or ($s.run.run_attempt != $c.attempt) then
        "STOP (1) run \($c.run) is not the authorized merge push run (event=\($s.run.event) head=\(($s.run.head_sha // "?")[0:12]) attempt=\($s.run.run_attempt))"
      elif ($badr | length) > 0 then
        (if ($badr | any(.state == "rejected")) then "STOP a deployment review was rejected: \($badr | map(review_text) | join("; "))"
         else "STOP unexpected review (only approved, production, \($c.reviewer), type User is allowed): \($badr | map(review_text) | join("; "))" end)
      elif ($ran | length) > 0 then
        "STOP (7) apply job started without being presented: \($ran | map("\(.name) (job \(.id), \(.status))") | join("; "))"
      elif ($moved | length) > 0 then
        "STOP (7) unexpected activity on deployment(s) not presented: \($moved | map("\(.id) [\(states(.) | join(","))]") | join("; "))"
      elif $c.phase == "wait" then
        if $r > $c.n then "STOP approval recorded before the request was presented (review history \($r), verified \($c.n))"
        elif ($pend | length) == 0 then
          (if $s.run.status == "completed" then "STOP run \($c.run) completed after \($c.n) of \($names | length) deployments" else "NONE" end)
        elif $pend != ["production"] then "STOP (2) the request is not exactly one production request: \($pend)"
        elif ($waiting | length) == 0 then "LAG a production request is pending but no job has status waiting"
        elif ($waiting | length) > 1 then "STOP (2) \($waiting | length) jobs are waiting; exactly one is expected"
        elif ($names | index($waiting[0].name)) == null then "STOP (2) the waiting job is not one of the \($names | length) apply jobs: \($waiting[0].name)"
        elif ($c.done_jobs | index($waiting[0].id)) != null then "STOP (2) a second request for \($waiting[0].name)"
        elif ($new | length) == 0 then "LAG no new production deployment of the merge commit listed yet"
        elif ($new | length) > 1 then "STOP (2) \($new | length) new production deployments of the merge commit; exactly one is expected"
        elif (states($new[0]) | any(. != "waiting")) then "STOP deployment \($new[0].id) already left waiting before it was presented [\(states($new[0]) | join(","))]"
        elif ([$new[0].statuses[]? | select(.state == "waiting") | (.log_url // "") | test("/actions/runs/\($c.run)/job/\($waiting[0].id)([^0-9]|$)")] | any | not) then
          "STOP ASSUMPTION FAILED: deployment \($new[0].id) is not bound to job \($waiting[0].id) of run \($c.run) (no waiting status whose log_url names them)"
        else "REQUEST \($waiting[0].id) \($new[0].id) \($waiting[0].name)" end
      else
        (job($c.job)) as $j
        | ([$new[] | select(.id == $c.dep)][0]) as $d
        | if ($j | length) != 1 then "STOP job \($c.job) is not exactly once in the job list"
          elif $d == null then "STOP the presented deployment \($c.dep) is no longer listed"
          elif $r < $c.n then "STOP the review history shrank (\($r), verified \($c.n))"
          elif $r > $c.n + 1 then "STOP \($r - $c.n) approvals recorded for one presented request (review history \($r), verified \($c.n))"
          elif ($waiting | map(select(.id != $c.job)) | length) > 0 then "STOP (7) another job is waiting while \($c.name) awaits your decision"
          elif ($other | length) > 0 then "STOP (7) another deployment request appeared while \($c.name) awaits your decision"
          elif $r == $c.n then
            (if $j[0].status == "waiting" and $pend == ["production"] and (states($d) | all(. == "waiting")) then "WAIT"
             else "LAG \($c.name) moved without a recorded review (job \($j[0].status), pending \($pend), deployment [\(states($d) | join(","))])" end)
          else
            first_at($d; "queued") as $q
            | if $q == null then "LAG approval recorded; deployment \($d.id) has no queued status yet"
              elif $q < $c.presented_at then "STOP approved before it was presented: deployment \($d.id) queued at \($q), presented at \($c.presented_at) (GitHub time)"
              elif ($pend | index("production")) != null then "LAG approval recorded; the request is still listed as pending"
              elif ($j[0].status | IN("queued", "in_progress", "completed") | not) then "LAG approval recorded; job \($c.job) is \($j[0].status)"
              else "APPROVED \($d.id) \($q)" end
          end
      end' 2> /dev/null || echo "STOP decision input unreadable"; }

# ---- replay of a finished run (pr rows RP0-RP4 of the r4 runner, and the test): the run as GitHub showed it at second T,
# rebuilt from the final snapshot. Deployment statuses carry times; the job state, the pending request and the number of
# reviews follow from them (a review is counted from its deployment's queued time: the review API has no time).
da_reconstruct(){ # FINAL-SNAPSHOT EPOCH
  jq -c --argjson t "$2" '
    def ep: sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601;
    def at($d): [$d.statuses[] | select((.created_at | ep) <= $t)];
    def jid($d): ([$d.statuses[] | (.log_url // "") | capture("/job/(?<j>[0-9]+)") | .j | tonumber] | first);
    . as $f
    | ([.deps[] | select((at(.) | length) > 0)]) as $seen
    | ([$seen[] | {j: jid(.), s: ([at(.)[] | .state] as $x | if ($x | index("success")) then "completed" elif ($x | index("in_progress")) then "in_progress"
        elif ($x | index("queued")) then "queued" else "waiting" end)}]) as $js
    | ([.deps[] | [.statuses[] | select(.state == "success") | .created_at | ep] | max] | max) as $end
    | {run: (.run + {status: (if $end != null and $t >= $end then "completed" else "in_progress" end)}),
       jobs: ([.jobs[] | select((.name | startswith("apply")) | not)] + [$js[] as $x | $f.jobs[] | select(.id == $x.j) | .status = $x.s
         | .conclusion = (if $x.s == "completed" then .conclusion else null end)]),
       pending: [$js[] | select(.s == "waiting") | {environment: {name: "production"}}],
       reviews: .reviews[0:([$seen[] | select(at(.) | any(.state == "queued"))] | length)],
       deps: [$seen[] | .statuses = at(.)]}' <<<"$1"; }

# ---- reads (GET only, through gh-lookups)
da_snapshot(){ # RUN ATTEMPT MERGE: {run, jobs, pending, reviews, deps} or exit 2 (unreadable: never a guessed value)
  local run jobs pend rev deps d st all='[]'
  run=$(gh_run_info "$1") || return 2
  jobs=$(gh_jobs "$1" "$2" 2> /dev/null) || return 2
  pend=$(gh_pending_list "$1") || return 2
  rev=$(gh_run_reviews "$1") || return 2
  deps=$(gh_env_deployments "$3" production) || return 2
  for d in $(jq -r '.[].id' <<<"$deps"); do
    st=$(gh_deploy_statuses "$d") || return 2
    all=$(jq -c --argjson a "$all" --argjson st "$st" --argjson d "$d" '$a + [{id: $d, created_at: (.[] | select(.id == $d) | .created_at), statuses: $st}]' <<<"$deps") || return 2; done
  jq -nc --argjson run "$run" --argjson jobs "$jobs" --argjson p "$pend" --argjson r "$rev" --argjson d "$all" \
    '{run: $run, jobs: $jobs.jobs, pending: $p, reviews: $r, deps: $d}'; }
da_ctx(){ # PHASE RUN MERGE ATTEMPT N DONE-JOBS DONE-DEPS JOB DEP PRESENTED NAME
  jq -nc --arg ph "$1" --argjson run "$2" --arg m "$3" --argjson a "$4" --argjson n "$5" --arg dj "$6" --arg dd "$7" \
    --argjson j "${8:-0}" --argjson d "${9:-0}" --argjson p "${10:-0}" --arg nm "${11:-}" --arg rv "$DA_REVIEWER" \
    '{phase: $ph, run: $run, merge: $m, attempt: $a, n: $n, done_jobs: [$dj | splits(" +") | select(length > 0) | tonumber],
      done_deps: [$dd | splits(" +") | select(length > 0) | tonumber], job: $j, dep: $d, presented_at: $p, name: $nm, reviewer: $rv}'; }

# ---- output, stop and the read-only watch after a stop
da_say(){ local l; for l in "$@"; do printf '%s\n' "$l"; { printf '%s\n' "$l" >&3; } 2> /dev/null || true; done; }
da_keep(){ [ -z "${EV_RUNDIR:-}" ] || { mkdir -p "$EV_RUNDIR/in" && printf '%s\n' "$2" > "$EV_RUNDIR/in/$1"; }; }
da_stop(){ # RUN MESSAGE: no write to GitHub; the owner decides what to reject or cancel
  da_say "SECURITY STOP: $2." \
    "  This script approved, rejected and cancelled nothing. Approve nothing further for run $1. In GitHub, reject any" \
    "  pending request of run $1 and cancel the run yourself if it is still active. Evidence kept in ${EV_RUNDIR:-?}." \
    "  Read-only watch until the run ends: any approval from now on is recorded as UNAUTHORIZED-AFTER-STOP."; }
da_after_stop(){ # RUN ATTEMPT MERGE N: read-only until the run completes (or DA_AFTER_STOP_WAIT); records later approvals
  local t=0 base r s k=0 rb rr q='[.reviews[] | select(.state == "approved")] | length'
  s=$(da_snapshot "$1" "$2" "$3") || s=""; base=$(jq -r "$q" <<<"$s" 2> /dev/null) || base=""
  rb=$(jq -r '[.reviews[] | select(.state != "approved")] | length' <<<"$s" 2> /dev/null) || rb=""
  [[ "$base$rb" =~ ^[0-9]+$ ]] || { da_say "  after-stop watch: review history unreadable; check the run in GitHub yourself (OPEN)"; return 2; }
  da_keep after-stop-0.json "$s"; da_say "  after-stop watch: $base approval(s) and $rb other review(s) at the stop ($4 verified by this script)"
  while :; do   # approvals and rejections are counted apart: a rejection after the stop is what the stop asks for
    rr=$(jq -r '[.reviews[] | select(.state != "approved")] | length' <<<"$s")
    [ "$rr" -gt "$rb" ] && { da_say "  after-stop watch: $((rr - rb)) new rejection(s) after the stop (as the stop asks)"; rb=$rr; }
    r=$(jq -r "$q" <<<"$s")
    if [ "$r" -gt "$base" ]; then   # the API gives no order: report the count and the whole history once it grows
      k=$((k + r - base))
      da_say "UNAUTHORIZED-AFTER-STOP: $((r - base)) new approval(s) after the SECURITY STOP; history now: $(jq -r '[.reviews[] | "\(.state) \([.environments[]?.name] | join(",")) \(.user.login) (\(.user.type))"] | join("; ")' <<<"$s")" \
        "  deployment statuses: $(jq -r '[.deps[] | "\(.id): " + ([.statuses[] | "\(.state)@\(.created_at)"] | join(","))] | join("; ")' <<<"$s")"
      da_keep "after-stop-$k.json" "$s"; base=$r; fi
    [ "$(jq -r '.run.status' <<<"$s")" = completed ] && break
    [ "$t" -ge "${DA_AFTER_STOP_WAIT:-3600}" ] && { da_say "  after-stop watch ended after $t s; the run is still active"; break; }
    sleep "${WP6_SB_POLL:-15}"; t=$((t + ${WP6_SB_POLL:-15}))
    s=$(da_snapshot "$1" "$2" "$3") || { da_say "  after-stop watch: snapshot unreadable (OPEN)"; return 2; }; done
  da_say "  after-stop watch: $k approval event(s) recorded after the stop; run status $(jq -r '.run.status' <<<"$s")"; }

# ---- C1: the independent read-only probe, run by this script before OWNER ACTION (F-056: no longer a manual step)
da_c1(){ # RUN ATTEMPT JOB: 0 C1_WAITING_CONFIRMED for that job, 1 C1_STOP (or a different job), 2 C1_OPEN / probe unusable
  local o rc i
  [ -n "${DA_C1:-}" ] && [ -r "$DA_C1" ] || { echo "  C1 probe not found (${DA_C1:-unset}): OPEN"; return 2; }
  [ "$(sha256sum < "$DA_C1" | cut -d' ' -f1)" = "${DA_C1_SHA:-}" ] || { echo "  C1 probe checksum is not the pinned ${DA_C1_SHA:0:12}: OPEN"; return 2; }
  for i in 1 2 3; do
    o=$(bash "$DA_C1" "$1" "$2" "$3" 2>&1); rc=$?; printf '%s\n' "$o" | sed 's/^/  c1| /'
    case "$rc:$(tail -1 <<<"$o")" in
      0:C1_WAITING_CONFIRMED) grep -qF "it is the presented job $3" <<<"$o" && return 0
        echo "  C1 confirmed a request but did not name job $3: STOP"; return 1;;
      1:C1_STOP) return 1;;
      2:C1_OPEN) [ "$i" = 3 ] || sleep "${WP6_SB_POLL:-15}";;
      *) echo "  C1 probe ended with exit $rc and no verdict token: OPEN"; return 2;; esac; done
  return 2; }

# ---- the job after an approval: compare success, apply skipped (compare-only) or apply success (apply)
da_job_done(){ # RUN ATTEMPT JOB
  local t=0 j s
  while :; do j=$(gh_jobs "$1" "$2" 2> /dev/null | jq -c --argjson i "$3" '.jobs[] | select(.id == $i)') || j=""
    s=$(jq -r '.status // empty' <<<"$j" 2> /dev/null); [ "$s" = completed ] && break
    [ "$t" -ge "${WP6_SB_JOB_WAIT:-2400}" ] && { echo "  job $3 not completed after $t s"; return 1; }
    sleep "${WP6_SB_POLL:-15}"; t=$((t + ${WP6_SB_POLL:-15})); done
  s=$(jq -r '[(.conclusion // "none"), ([.steps[]? | select(.name == "Plan on main and compare with the reviewed plan")] | if length == 1 then .[0].conclusion // "none" else "count=\(length)" end), ([.steps[]? | select(.name == "Apply the compared plan")] | if length == 1 then .[0].conclusion // "none" else "count=\(length)" end)] | join(" ")' <<<"$j")
  echo "  job $3: job/compare/apply = $s"
  if [ "$DA_MODE" = apply ]; then [ "$s" = "success success success" ]; else [ "$s" = "success success skipped" ]; fi; }

# ---- apply mode: after the one verified job, the completed run (pure decision + bounded read)
da_final_decide(){ # SNAPSHOT-JSON CONTEXT-JSON(job, dep, merge, attempt, reviewer): VERIFIED | WAIT | STOP <reason>
  jq -nr --argjson s "$1" --argjson c "$2" '
    [$s.jobs[]? | select(.name | startswith("apply"))] as $ap
    | [$s.jobs[]? | select((.name | startswith("apply")) | not) | select(.status != "completed" or (.conclusion | IN("success", "skipped") | not))] as $oth
    | if ($s.run.event == "push" and $s.run.head_sha == $c.merge and $s.run.run_attempt == $c.attempt | not) then "STOP final read: not the authorized merge push run"
      elif ($ap | length) != 1 or $ap[0].id != $c.job then "STOP final read: apply jobs in the run are not exactly the verified job \($c.job): \($ap | map("\(.name) (job \(.id), \(.status)/\(.conclusion // "none"))") | join("; "))"
      elif ($s.pending | length) > 0 then "STOP final read: a deployment request is still pending"
      elif [$s.deps[]? | select(.id != $c.dep)] | length > 0 then "STOP final read: another production deployment of the merge commit exists"
      elif ($s.reviews | length) != 1 or ([$s.reviews[] | select(.state != "approved" or .user.login != $c.reviewer or .user.type != "User")] | length) > 0 then "STOP final read: review history is not exactly the one approval by \($c.reviewer)"
      elif $s.run.status != "completed" then "WAIT"
      elif ($ap[0].status != "completed") or ($ap[0].conclusion != "success") then "STOP final read: \($ap[0].name) ended \($ap[0].status)/\($ap[0].conclusion // "none")"
      elif ($oth | length) > 0 then "STOP final read: job(s) not successful: \($oth | map("\(.name) \(.status)/\(.conclusion // "none")") | join("; "))"
      else "VERIFIED" end' 2> /dev/null || echo "STOP final read input unreadable"; }
da_final(){ # JOB DEP: 0 verified, 1 stop, 2 open (unreadable or not completed within WP6_SB_JOB_WAIT)
  local t=0 s c v
  c=$(jq -nc --argjson j "$1" --argjson d "$2" --arg m "$MERGE_" --argjson a "$ATT_" --arg rv "$DA_REVIEWER" '{job: $j, dep: $d, merge: $m, attempt: $a, reviewer: $rv}')
  while :; do s=$(da_snapshot "$RUN_" "$ATT_" "$MERGE_") || { da_say "  final read: snapshot unreadable (OPEN)"; return 2; }
    v=$(da_final_decide "$s" "$c")
    case "$v" in VERIFIED) da_say "  final read: run completed, the only apply job is job $1 (success), every other job success or skipped, one approval"; return 0;;
      WAIT) ;; *) da_keep "final-snapshot.json" "$s"; da_stop "$RUN_" "${v#STOP }"; return 1;; esac
    [ "$t" -ge "${WP6_SB_JOB_WAIT:-2400}" ] && { da_say "  final read: run not completed after $t s (OPEN)"; return 2; }
    sleep "${WP6_SB_POLL:-15}"; t=$((t + ${WP6_SB_POLL:-15})); done; }

# ---- the loop
da_step(){ # CONTEXT: read one snapshot and decide; sets DA_V (verdict) and DA_S (snapshot); exit 2 when unreadable
  DA_S=$(da_snapshot "$RUN_" "$ATT_" "$MERGE_") || { DA_V="UNREADABLE"; return 2; }
  DA_V=$(da_decide "$DA_S" "$1"); }
da_approvals(){ # RUN MERGE: AC11 for the 4 apply jobs; exit 0 all verified, 1 stop, 2 open. Every non-PASS end runs the watch.
  RUN_=$1; MERGE_=$2; local rc
  da_loop; rc=$?
  [ "$rc" = 0 ] || da_after_stop "$RUN_" "${ATT_:-1}" "$MERGE_" "$DA_N"
  return "$rc"; }
da_loop(){
  local n=0 t lag jid dep wn dj="" dd="" pt q c
  DA_N=0
  da_params || return 2
  [ -n "${DA_REVIEWER:-}" ] || { echo "DA_REVIEWER unset: nothing presented (OPEN)"; return 2; }
  ATT_=$(gh_run_attempt "$RUN_") || { echo "attempt of run $RUN_ unreadable: nothing presented (OPEN)"; return 2; }
  echo "attempt=$ATT_ (run $RUN_, pinned at read time)"
  while [ "$n" -lt "$DA_COUNT" ]; do
    t=0; lag=0
    while :; do   # wait for the next request
      c=$(da_ctx wait "$RUN_" "$MERGE_" "$ATT_" "$n" "$dj" "$dd")
      da_step "$c" || { da_stop "$RUN_" "snapshot of run $RUN_ unreadable"; return 1; }
      case "$DA_V" in
        NONE) lag=0;;
        REQUEST\ *) break;;
        LAG\ *) lag=$((lag + 1)); [ "$lag" -lt "${DA_LAG_MAX:-4}" ] || { da_keep "stop-snapshot.json" "$DA_S"; da_stop "$RUN_" "inconsistent for $lag reads: ${DA_V#LAG }"; return 1; };;
        *) da_keep "stop-snapshot.json" "$DA_S"; da_stop "$RUN_" "${DA_V#STOP }"; return 1;; esac
      [ "$t" -ge "${WP6_SB_APPROVAL_WAIT:-7200}" ] && { echo "no deployment request after $t s ($n of $DA_COUNT handled): OPEN"; return 2; }
      sleep "${WP6_SB_POLL:-15}"; t=$((t + ${WP6_SB_POLL:-15})); done
    read -r _ jid dep wn <<<"$DA_V"
    if [ "$DA_MODE" = apply ]; then   # the run's actual CI selection: no apply job outside the authorized set, before anything is shown
      q=$(jq -r --argjson names "$DA_APPLY" '[.jobs[]? | select((.name | startswith("apply")) and ((.name as $x | $names | index($x)) == null)) | "\(.name) (\(.status))"] | join("; ")' <<<"$DA_S")
      [ -z "$q" ] || { da_keep "stop-snapshot.json" "$DA_S"; da_stop "$RUN_" "the run holds apply job(s) outside the authorized set: $q"; return 1; }
    fi
    da_say "DEPLOYMENT REQUEST $((n + 1)) of $DA_COUNT: $wn (job $jid, deployment $dep)" \
      "  run $RUN_, event push, head = merge commit $MERGE_, attempt $ATT_, environment production (verified just now)" \
      "  review history: $n entries, all approved by $DA_REVIEWER (type User) for the $n verified requests" \
      "  C1: running the independent read-only probe for job $jid before anything is shown for approval"
    da_c1 "$RUN_" "$ATT_" "$jid"; c=$?
    case $c in 0) ;; 1) da_stop "$RUN_" "C1 did not confirm job $jid (C1_STOP)"; return 1;;
      *) da_say "C1 inconclusive for job $jid: OPEN. Do not approve it; nothing was presented for approval."; return 2;; esac
    c=$(da_ctx wait "$RUN_" "$MERGE_" "$ATT_" "$n" "$dj" "$dd")   # nothing may have changed while C1 ran
    da_step "$c" || { da_stop "$RUN_" "snapshot of run $RUN_ unreadable"; return 1; }
    [ "$DA_V" = "REQUEST $jid $dep $wn" ] || { da_keep "stop-snapshot.json" "$DA_S"; da_stop "$RUN_" "the request changed while C1 ran: ${DA_V}"; return 1; }
    if [ "$DA_MODE" = apply ]; then da_say "  C1_WAITING_CONFIRMED for job $jid; expected: a REAL APPLY of the plan reviewed on the merged PR (this job changes Azure)."
    else da_say "  C1_WAITING_CONFIRMED for job $jid; expected: compare only (the PR plans were \"No changes\")."; fi
    da_say \
      "  OWNER ACTION: in GitHub (https://github.com/$(_gh_repo)/actions/runs/$RUN_) approve ONLY \"$wn\". Reject anything else."
    pt=$(gh_server_epoch) || { da_stop "$RUN_" "GitHub time unreadable after the presentation; do not approve $wn"; return 1; }
    da_say "  presented at GitHub time $pt; waiting up to ${WP6_SB_DECISION_WAIT:-3600} s for your decision; this script approves nothing."
    t=0; lag=0
    while :; do   # the owner's decision on that one request
      c=$(da_ctx decision "$RUN_" "$MERGE_" "$ATT_" "$n" "$dj" "$dd" "$jid" "$dep" "$pt" "$wn")
      da_step "$c" || { da_stop "$RUN_" "snapshot of run $RUN_ unreadable"; return 1; }
      case "$DA_V" in
        WAIT) lag=0;;
        APPROVED\ *) break;;
        LAG\ *) lag=$((lag + 1)); [ "$lag" -lt "${DA_LAG_MAX:-4}" ] || { da_keep "stop-snapshot.json" "$DA_S"; da_stop "$RUN_" "inconsistent for $lag reads: ${DA_V#LAG }"; return 1; };;
        *) da_keep "stop-snapshot.json" "$DA_S"; da_stop "$RUN_" "${DA_V#STOP }"; return 1;; esac
      [ "$t" -ge "${WP6_SB_DECISION_WAIT:-3600}" ] && { da_say "no decision on $wn after $t s ($n of $DA_COUNT verified): nothing approved by this script; OPEN"; return 2; }
      sleep "${WP6_SB_POLL:-15}"; t=$((t + ${WP6_SB_POLL:-15})); done
    q=${DA_V##* }
    da_say "  $wn approved by $DA_REVIEWER (type User) after presentation (queued at $q >= presented $pt); request left pending; checking compare and apply"
    if [ "$DA_MODE" = apply ]; then
      da_job_done "$RUN_" "$ATT_" "$jid" || { da_stop "$RUN_" "(5)/(6) $wn did not end with compare success and apply success"; return 1; }
    else da_job_done "$RUN_" "$ATT_" "$jid" || { da_stop "$RUN_" "(5)/(6) $wn did not end with compare success and apply skipped"; return 1; }; fi
    n=$((n + 1)); DA_N=$n; dj="$dj $jid"; dd="$dd $dep"
    if [ "$DA_MODE" = apply ]; then da_say "verified $n of $DA_COUNT: $wn approved by the owner after C1 and presentation, compare success, apply step success"
    else da_say "verified $n of 4: $wn approved by the owner after C1 and presentation, compare success, apply step skipped"; fi; done
  if [ "$DA_MODE" = apply ]; then
    da_final "$jid" "$dep" || return $?
    echo "AC11: 1 of 1 deployment request observed by C1, presented, approved once by $DA_REVIEWER (type User) after presentation"
    echo "compare success and apply success; final read of the completed run verified"; return 0; fi
  echo "AC11: 4 of 4 deployment requests observed by C1, presented one at a time, each approved once by $DA_REVIEWER (type User) after presentation"
  echo "every compare success and every apply step skipped"; }
