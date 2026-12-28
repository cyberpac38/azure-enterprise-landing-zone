#!/usr/bin/env bash
# Regression test for scripts/lib/deploy-approval.sh (Stage B r4; register F-055, F-056). The fixtures reproduce the
# real GitHub timeline of the Stage B merge push run 51073092619 (2026-12-22): the 4 apply jobs and their production
# deployments, each waiting -> queued (the approval) -> in_progress -> success, all 4 reviews approved by the owner
# (type User). Times and ids are the recorded ones (owner evidence, 14:27Z and 14:30Z); the job and deployment JSON is
# reconstructed in their shape, so the r4 runner's pr rows RP0-RP4 check the same assumptions on the real run before the push.
#   D*  da_decide on snapshots taken at chosen moments of that timeline (positive and negative)
#   L*  the whole loop da_approvals on the simulated timeline: GitHub clock, owner clicks, C1 probe (a fake with a
#       pinned checksum), sleep advancing the clock; the incident of 2026-12-22 is replayed (approvals after a stop)
#   mutants DA-M1..DA-M13: each weakening of the library must turn at least one case FAIL; a mutant counts as killed only
#       when this file itself reports FAIL (its summary line), never on a crash or a missing replacement
# Usage (repository root): bash scripts/tests/deploy-approval.test.sh. Exit 0 PASS, 1 FAIL.
set -uo pipefail
SRC=$(pwd); LIB=${DA_LIB:-$SRC/scripts/lib/deploy-approval.sh}
[ -r "$LIB" ] || { echo "FAIL  deploy-approval self-test: $LIB missing"; exit 1; }
# nothing from the caller's environment reaches the cases (the r4 runner exports the real probe path and checksum; found
# in the rehearsal through the runner's own P1 row): every input below is set here
unset DA_C1 DA_C1_SHA WP6_C1_RUN WP6_C1_MERGE DA_LAG_MAX WP6_SB_POLL WP6_SB_APPROVAL_WAIT WP6_SB_DECISION_WAIT WP6_SB_JOB_WAIT DA_AFTER_STOP_WAIT
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0; n=0
ok(){ n=$((n + 1)); echo "ok    $1"; }; ko(){ n=$((n + 1)); bad=1; echo "FAIL  $1"; }
# shellcheck source=scripts/lib/deploy-approval.sh
. "$LIB"
export DA_REVIEWER=cyberpac38; RUN=51073092619; M=cbca6ce018bb9872824b93893c895818d0966cd8; RP=cyberpac38/azure-enterprise-landing-zone
_gh_repo(){ echo "$RP"; }
ep(){ date -u -d "$1" +%s; }
TL='[{"job":157700574941,"name":"apply (10-management)","dep":8759988378,"w":["2026-12-22T13:48:20Z"],"q":"2026-12-22T13:49:10Z","i":"2026-12-22T13:49:16Z","s":"2026-12-22T13:49:35Z"},
{"job":157701479820,"name":"apply (20-alz-core)","dep":8760021025,"w":["2026-12-22T13:49:35Z"],"q":"2026-12-22T13:49:51Z","i":"2026-12-22T13:49:57Z","s":"2026-12-22T13:50:30Z"},
{"job":157702154073,"name":"apply (30-connectivity)","dep":8760045138,"w":["2026-12-22T13:50:31Z"],"q":"2026-12-22T13:50:40Z","i":"2026-12-22T13:50:46Z","s":"2026-12-22T13:51:03Z"},
{"job":157702549738,"name":"apply (40-landing-zones)","dep":8760059349,"w":["2026-12-22T13:51:03Z","2026-12-22T13:51:03Z"],"q":"2026-12-22T13:51:10Z","i":"2026-12-22T13:51:17Z","s":"2026-12-22T13:51:35Z"}]'
END=$(ep 2026-12-22T13:51:35Z)
snap(){ # EPOCH [JQ-FILTER]: the run as GitHub showed it at that second (the recorded timeline), then the filter
  jq -nc --argjson tl "$TL" --argjson t "$1" --argjson end "$END" --arg run "$RUN" --arg m "$M" --arg rp "$RP" '
    def ep: fromdateiso8601;
    def st($x; $state; $at): {state: $state, created_at: $at, log_url: "https://github.com/\($rp)/actions/runs/\($run)/job/\($x.job)"};
    {run: {event: "push", head_sha: $m, run_attempt: 1, status: (if $t >= $end then "completed" else "in_progress" end)},
     jobs: ([{id: 157699000001, name: "changes", status: "completed"}, {id: 157699000002, name: "selftest", status: "completed"},
             {id: 157699000003, name: "plan (10-management)", status: "completed"}]
            + [$tl[] | select(($t >= (.w[0] | ep)))
               | {id: .job, name: .name, run_id: ($run | tonumber), run_attempt: 1,
                  status: (if $t >= (.s | ep) then "completed" elif $t >= (.i | ep) then "in_progress" elif $t >= (.q | ep) then "queued" else "waiting" end),
                  conclusion: (if $t >= (.s | ep) then "success" else null end),
                  steps: [{name: "Plan on main and compare with the reviewed plan", conclusion: "success"}, {name: "Apply the compared plan", conclusion: "skipped"}]}]),
     pending: [$tl[] | select($t >= (.w[0] | ep) and $t < (.q | ep)) | {environment: {name: "production"}}],
     reviews: [$tl[] | select($t >= (.q | ep)) | {state: "approved", comment: "", environments: [{name: "production"}], user: {login: "cyberpac38", type: "User"}}],
     deps: [$tl[] | . as $x | select($t >= (.w[0] | ep))
            | {id: .dep, created_at: .w[0],
               statuses: ([.w[] | st($x; "waiting"; .)] + [["queued", .q], ["in_progress", .i], ["success", .s]
                          | select($t >= (.[1] | ep)) | st($x; .[0]; .[1])] | reverse)}]}
    | '"${2:-.}"; }
J1=157700574941; J2=157701479820; D1=8759988378; D2=8760021025
dec(){ da_decide "$1" "$2"; }
cw(){ da_ctx wait "$RUN" "$M" 1 "$1" "${2:-}" "${3:-}"; }                       # N DONE-JOBS DONE-DEPS
cd1(){ da_ctx decision "$RUN" "$M" 1 0 "" "" "$J1" "$D1" "$(t "$1")" "apply (10-management)"; }   # PRESENTED-AT (F-057: a time of 2026-12-22, never of the day the test runs)
is(){ # LABEL VERDICT-PREFIX ACTUAL
  case "$3" in "$2"*) ok "$1: $3";; *) ko "$1: wanted [$2...], got [$3]";; esac; }
t(){ ep "2026-12-22T$1Z"; }

echo "== D: decisions on snapshots of the real timeline"
# F-057 regression: the presentation time is the fixed UTC second of the real run, whatever day the test runs on
p=$(jq -r .presented_at <<<"$(cd1 13:48:30)")
[ "$p" = 1797947310 ] && ok "D0 presented time 13:48:30 is 2026-12-22T13:48:30Z (1797947310) on any run day (F-057)" || ko "D0 presented time is ${p:-unreadable}, wanted 1797947310 (2026-12-22T13:48:30Z): the test depends on the day it runs (F-057)"
is "D1 request 1 appears (13:48:25): presented as job 10, deployment 1" "REQUEST $J1 $D1 apply (10-management)" "$(dec "$(snap "$(t 13:48:25)")" "$(cw 0)")"
is "D2 before any request (13:48:00): nothing yet" "NONE" "$(dec "$(snap "$(t 13:48:00)")" "$(cw 0)")"
is "D3 owner deciding (13:48:40, presented 13:48:30)" "WAIT" "$(dec "$(snap "$(t 13:48:40)")" "$(cd1 13:48:30)")"
is "D4 13:49:12: job 10 queued just after the approval (the state r3 stopped on) is accepted with proof" "APPROVED $D1 $(t 13:49:10)" "$(dec "$(snap "$(t 13:49:12)")" "$(cd1 13:48:30)")"
is "D5 13:49:20: job 10 in_progress" "APPROVED $D1" "$(dec "$(snap "$(t 13:49:20)")" "$(cd1 13:48:30)")"
is "D6 request 2 (13:49:40) after job 10 verified" "REQUEST $J2 $D2 apply (20-alz-core)" "$(dec "$(snap "$(t 13:49:40)")" "$(cw 1 "$J1" "$D1")")"
is "D7 later matrix jobs listed as queued before their turn change nothing" "REQUEST $J1 $D1" "$(dec "$(snap "$(t 13:48:25)" '.jobs += [{id: 1, name: "apply (20-alz-core)", status: "queued"}, {id: 2, name: "apply (30-connectivity)", status: "pending"}]')" "$(cw 0)")"
is "D8 read lag: approval recorded, request still listed pending" "LAG" "$(dec "$(snap "$(t 13:49:12)" '.pending = [{environment: {name: "production"}}]')" "$(cd1 13:48:30)")"
is "D9 read lag: job queued but the review not listed yet" "LAG" "$(dec "$(snap "$(t 13:49:12)" '.reviews = []')" "$(cd1 13:48:30)")"
is "D10 read lag: request pending, job list not yet waiting" "LAG" "$(dec "$(snap "$(t 13:48:25)" '.jobs |= map(if .name == "apply (10-management)" then .status = "queued" else . end)')" "$(cw 0)")"
is "D11 read lag: request pending, deployment not listed yet" "LAG" "$(dec "$(snap "$(t 13:48:25)" '.deps = []')" "$(cw 0)")"
# reviewer identity
is "D12 approval by another user" "STOP unexpected review" "$(dec "$(snap "$(t 13:49:12)" '.reviews[0].user.login = "someone-else"')" "$(cd1 13:48:30)")"
is "D13 approval by a bot (type Bot)" "STOP unexpected review" "$(dec "$(snap "$(t 13:49:12)" '.reviews[0].user.type = "Bot"')" "$(cd1 13:48:30)")"
is "D14 approval by the owner login but type Organization" "STOP unexpected review" "$(dec "$(snap "$(t 13:49:12)" '.reviews[0].user.type = "Organization"')" "$(cd1 13:48:30)")"
is "D15 approval for another environment" "STOP unexpected review" "$(dec "$(snap "$(t 13:49:12)" '.reviews[0].environments = [{name: "staging"}]')" "$(cd1 13:48:30)")"
is "D16 approval for two environments at once" "STOP unexpected review" "$(dec "$(snap "$(t 13:49:12)" '.reviews[0].environments += [{name: "staging"}]')" "$(cd1 13:48:30)")"
is "D17 an earlier entry of the history by another user (no order assumed)" "STOP unexpected review" "$(dec "$(snap "$(t 13:49:40)" '.reviews = [{state: "approved", environments: [{name: "production"}], user: {login: "x", type: "User"}}]')" "$(cw 1 "$J1" "$D1")")"
# rejection
is "D18 rejection" "STOP a deployment review was rejected" "$(dec "$(snap "$(t 13:49:12)" '.reviews[0].state = "rejected"')" "$(cd1 13:48:30)")"
# unexpected or multiple approvals
is "D19 two approvals recorded for one presented request" "STOP 2 approvals" "$(dec "$(snap "$(t 13:49:12)" '.reviews += [.reviews[0]]')" "$(cd1 13:48:30)")"
is "D20 approved before it was presented (queued 13:49:10, presented 13:49:11)" "STOP approved before it was presented" "$(dec "$(snap "$(t 13:49:12)")" "$(cd1 13:49:11)")"
is "D21 approval in the history before presentation (wait phase)" "STOP approval recorded before the request was presented" "$(dec "$(snap "$(t 13:48:25)" '.reviews = [{state: "approved", environments: [{name: "production"}], user: {login: "cyberpac38", type: "User"}}]')" "$(cw 0)")"
is "D22 request's deployment already queued when first seen" "STOP" "$(dec "$(snap "$(t 13:49:12)")" "$(cw 0)")"
is "D23 review history shrank" "STOP the review history shrank" "$(dec "$(snap "$(t 13:49:40)" '.reviews = []')" "$(da_ctx decision "$RUN" "$M" 1 1 "$J1" "$D1" "$J2" "$D2" "$(t 13:49:36)" "apply (20-alz-core)")")"
# concurrent job and deployment activity
is "D24 an apply job not presented is in_progress" "STOP (7) apply job started without being presented" "$(dec "$(snap "$(t 13:48:40)" '.jobs += [{id: 5, name: "apply (20-alz-core)", status: "in_progress"}]')" "$(cd1 13:48:30)")"
is "D25 another deployment of the merge commit moved to queued" "STOP (7) unexpected activity on deployment" "$(dec "$(snap "$(t 13:48:40)" '.deps += [{id: 9, created_at: "2026-12-22T13:48:30Z", statuses: [{state: "queued", created_at: "2026-12-22T13:48:35Z"}]}]')" "$(cd1 13:48:30)")"
is "D26 a second request appears while deciding" "STOP (7) another" "$(dec "$(snap "$(t 13:48:40)" '.deps += [{id: 9, created_at: "2026-12-22T13:48:35Z", statuses: [{state: "waiting", created_at: "2026-12-22T13:48:35Z"}]}]')" "$(cd1 13:48:30)")"
is "D27 a second job waiting while deciding" "STOP (7) another job is waiting" "$(dec "$(snap "$(t 13:48:40)" '.jobs += [{id: 5, name: "apply (20-alz-core)", status: "waiting"}]')" "$(cd1 13:48:30)")"
is "D28 two jobs waiting for one request" "STOP (2) 2 jobs are waiting" "$(dec "$(snap "$(t 13:48:25)" '.jobs += [{id: 5, name: "apply (20-alz-core)", status: "waiting"}]')" "$(cw 0)")"
# run, request and binding
is "D29 run attempt 2 (a re-run)" "STOP (1)" "$(dec "$(snap "$(t 13:48:25)" '.run.run_attempt = 2')" "$(cw 0)")"
is "D30 run head is not the merge commit" "STOP (1)" "$(dec "$(snap "$(t 13:48:25)" '.run.head_sha = "0000000000000000000000000000000000000000"')" "$(cw 0)")"
is "D31 pull_request run" "STOP (1)" "$(dec "$(snap "$(t 13:48:25)" '.run.event = "pull_request"')" "$(cw 0)")"
is "D32 request for another environment" "STOP (2) the request is not exactly one production request" "$(dec "$(snap "$(t 13:48:25)" '.pending = [{environment: {name: "staging"}}]')" "$(cw 0)")"
is "D33 two pending requests" "STOP (2)" "$(dec "$(snap "$(t 13:48:25)" '.pending += .pending')" "$(cw 0)")"
is "D34 deployment bound to another job (log_url)" "STOP ASSUMPTION FAILED" "$(dec "$(snap "$(t 13:48:25)" '.deps[0].statuses[0].log_url = "https://github.com/x/actions/runs/51073092619/job/1"')" "$(cw 0)")"
is "D35 deployment status without log_url" "STOP ASSUMPTION FAILED" "$(dec "$(snap "$(t 13:48:25)" 'del(.deps[0].statuses[0].log_url)')" "$(cw 0)")"
is "D36 a job id that is a prefix of the bound one is not a binding" "STOP ASSUMPTION FAILED" "$(dec "$(snap "$(t 13:48:25)" '.deps[0].statuses[0].log_url |= sub("[0-9]$"; "")')" "$(cw 0)")"
is "D37 waiting job is not an apply job" "STOP (2) the waiting job is not one of the 4 apply jobs" "$(dec "$(snap "$(t 13:48:25)" '.jobs |= map(if .status == "waiting" then .name = "apply (99-other)" else . end)')" "$(cw 0)")"
is "D38 run completed before 4 requests" "STOP run $RUN completed after 1 of 4" "$(dec "$(snap "$(t 13:49:36)" '.run.status = "completed" | .pending = [] | .deps |= map(select(.id != 8760021025)) | .jobs |= map(select(.name != "apply (20-alz-core)"))')" "$(cw 1 "$J1" "$D1")")"
is "D39 unreadable snapshot" "STOP decision input unreadable" "$(dec 'not json' "$(cw 0)")"
o=$(snap "$(t 13:48:25)"); x=$(dec "$o" "$(cw 0)")
[ "$x" = "$(dec "$o" "$(cw 0)")" ] && ok "D40 deterministic: same snapshot, same verdict" || ko "D40 not deterministic"

echo "== R: replay of a finished run (what pr rows RP0-RP4 do with the real run): rebuilt moments equal the timeline"
F=$(snap "$((END + 60))")
rk(){ jq -c '{run: .run.status, jobs: [.jobs[] | select(.name | startswith("apply")) | [.id, .status]] | sort, pending: .pending, reviews: (.reviews | length),
  deps: [.deps[] | [.id, ([.statuses[] | .state] | sort)]] | sort}' <<<"$1"; }
r=0; for x in 13:48:00 13:48:25 13:49:12 13:49:20 13:49:40 13:50:41 13:51:05 13:51:12 13:51:40; do
  [ "$(rk "$(da_reconstruct "$F" "$(t "$x")")")" = "$(rk "$(snap "$(t "$x")")")" ] || { r=1; echo "  differs at $x"; }; done
[ $r = 0 ] && ok "R1 da_reconstruct of the final run equals the recorded timeline at 9 moments" || ko "R1 reconstruct"
is "R2 rebuilt 13:49:12 (job 10 queued) decides APPROVED" "APPROVED $D1" "$(dec "$(da_reconstruct "$F" "$(t 13:49:12)")" "$(cd1 13:48:30)")"
is "R3 without log_url no job can be bound: never a REQUEST (LAG, the loop stops after 4)" "LAG" "$(dec "$(da_reconstruct "$(jq -c 'del(.deps[].statuses[].log_url)' <<<"$F")" "$(t 13:48:25)")" "$(cw 0)")"

echo "== L: the loop on the simulated timeline (GitHub clock, owner clicks, C1 probe with a pinned checksum)"
mkdir -p "$T/c1"
printf '%s\n' '#!/usr/bin/env bash' 'case "${C1_MODE:-ok}:$3" in' \
  'stop:*) echo C1_STOP; exit 1;;' "stop2:$J2) echo C1_STOP; exit 1;;" 'open:*) echo C1_OPEN; exit 2;;' \
  'other:*) echo "confirmed: job 1; it is the presented job 1"; echo C1_WAITING_CONFIRMED; exit 0;;' \
  '*) echo "confirmed: it is the presented job $3"; echo C1_WAITING_CONFIRMED; exit 0;; esac' > "$T/c1/probe.sh"
GOOD_SHA=$(sha256sum < "$T/c1/probe.sh" | cut -d' ' -f1)
loop(){ # CLOCK-START [SNAP-FILTER]: run da_approvals in a subshell with the timeline as GitHub; prints output, exit code
  ( CLOCK=$1; FILTER=${2:-.}
    sleep(){ CLOCK=$((CLOCK + ${1%s})); }
    gh_run_attempt(){ echo 1; }
    gh_server_epoch(){ echo "$CLOCK"; }
    da_snapshot(){ snap "$CLOCK" "$FILTER"; }
    da_job_done(){ local s; s=$(jq -r --argjson j "$3" '.[] | select(.job == $j) | .s' <<<"$TL"); s=$(ep "$s")
      [ "$CLOCK" -ge "$s" ] || CLOCK=$s; echo "  job $3: job/compare/apply = success success skipped"; }
    export DA_C1=${TC1-$T/c1/probe.sh} DA_C1_SHA=${TC1_SHA-$GOOD_SHA} WP6_SB_POLL=5 DA_AFTER_STOP_WAIT=600
    da_approvals "$RUN" "$M" 3> /dev/null ) 2>&1; }
o=$(loop "$(t 13:48:00)"); rc=$?
{ [ $rc = 0 ] && grep -q '^AC11: 4 of 4 deployment requests observed by C1' <<<"$o" && [ "$(grep -c '^verified [1-4] of 4' <<<"$o")" = 4 ] \
  && ! grep -q 'SECURITY STOP' <<<"$o"; } && ok "L1 the real timeline of run 51073092619 (approvals 50, 16, 9, 7 s after each request): 4 of 4 verified, no stop" || ko "L1 real timeline: rc=$rc $(tail -3 <<<"$o")"
[ "$(grep -c 'OWNER ACTION' <<<"$o")" = 4 ] && [ "$(grep -c 'C1_WAITING_CONFIRMED for job' <<<"$o")" = 4 ] \
  && [ "$(grep -n 'C1_WAITING_CONFIRMED for job' <<<"$o" | head -1 | cut -d: -f1)" -lt "$(grep -n 'OWNER ACTION' <<<"$o" | head -1 | cut -d: -f1)" ] \
  && ok "L2 every OWNER ACTION comes after C1 confirmed that job" || ko "L2 C1 before OWNER ACTION"
o=$(TC1="" loop "$(t 13:48:00)"); rc=$?
[ $rc = 2 ] && ! grep -q 'OWNER ACTION' <<<"$o" && grep -q 'C1 probe not found' <<<"$o" && ok "L3 C1 probe missing: OPEN, nothing presented for approval" || ko "L3 rc=$rc"
o=$(TC1_SHA=0000 loop "$(t 13:48:00)"); rc=$?
[ $rc = 2 ] && ! grep -q 'OWNER ACTION' <<<"$o" && grep -q 'checksum is not the pinned' <<<"$o" && ok "L4 C1 probe changed (checksum): OPEN, nothing presented" || ko "L4 rc=$rc"
o=$(C1_MODE=stop loop "$(t 13:48:00)"); rc=$?
[ $rc = 1 ] && ! grep -q 'OWNER ACTION' <<<"$o" && grep -q 'SECURITY STOP: C1 did not confirm' <<<"$o" && ok "L5 C1_STOP: SECURITY STOP, nothing presented" || ko "L5 rc=$rc"
o=$(C1_MODE=other loop "$(t 13:48:00)"); rc=$?
[ $rc = 1 ] && ! grep -q 'OWNER ACTION' <<<"$o" && ok "L6 C1 confirmed another job: STOP, nothing presented" || ko "L6 rc=$rc"
o=$(C1_MODE=open WP6_SB_POLL=5 loop "$(t 13:48:00)"); rc=$?
[ $rc = 2 ] && ! grep -q 'OWNER ACTION' <<<"$o" && ok "L7 C1_OPEN three times: OPEN, nothing presented" || ko "L7 rc=$rc"
# the incident: request 1 verified, a stop at request 2, then the owner approves 2, 3 and 4 anyway (the real times)
o=$(C1_MODE=stop2 loop "$(t 13:48:00)"); rc=$?
{ [ $rc = 1 ] && grep -q '^verified 1 of 4' <<<"$o" && grep -q 'SECURITY STOP: C1 did not confirm job '"$J2" <<<"$o" \
  && [ "$(grep -c '^UNAUTHORIZED-AFTER-STOP' <<<"$o")" -ge 1 ] && grep -q 'after-stop watch: 3 approval event(s) recorded after the stop; run status completed' <<<"$o"; } \
  && ok "L8 incident replay: the stop at request 2 and approvals 2-4 recorded as UNAUTHORIZED-AFTER-STOP (3)" || ko "L8 rc=$rc $(tail -4 <<<"$o")"
# the owner does what the stop asks: requests 2-4 rejected after the stop are not counted as approvals
o=$(C1_MODE=stop2 loop "$(t 13:48:00)" '.reviews |= [to_entries[] | if .key >= 1 then .value.state = "rejected" else . end | .value]'); rc=$?
{ [ $rc = 1 ] && ! grep -q '^UNAUTHORIZED-AFTER-STOP' <<<"$o" && grep -q 'new rejection(s) after the stop (as the stop asks)' <<<"$o" \
  && grep -q 'after-stop watch: 0 approval event(s) recorded after the stop' <<<"$o"; } \
  && ok "L14 rejections after the stop are recorded as rejections, never as UNAUTHORIZED-AFTER-STOP" || ko "L14 rc=$rc $(tail -4 <<<"$o")"
o=$(loop "$(t 13:48:00)" 'if .run.status == "in_progress" then .reviews = [] else . end'); rc=$?
[ $rc = 1 ] && grep -q 'SECURITY STOP: inconsistent for 4 reads' <<<"$o" && ok "L9 job left waiting but no review ever listed: stop after 4 lagging reads" || ko "L9 rc=$rc $(tail -2 <<<"$o")"
o=$(loop "$(t 13:48:00)" 'if (.reviews | length) == 1 then .reviews[0].user.type = "Bot" else . end'); rc=$?
[ $rc = 1 ] && grep -q 'SECURITY STOP: unexpected review' <<<"$o" && ! grep -q '^verified 1 of 4' <<<"$o" && ok "L10 approval by a bot: stop, nothing verified" || ko "L10 rc=$rc"
o=$(loop "$(t 13:48:00)" '.reviews |= map(.state = "rejected")'); rc=$?
[ $rc = 1 ] && grep -q 'SECURITY STOP: a deployment review was rejected' <<<"$o" && ok "L11 rejection: stop (M3 not PASS)" || ko "L11 rc=$rc"
o=$(DA_REVIEWER="" loop "$(t 13:48:00)"); rc=$?
[ $rc = 2 ] && ! grep -q 'OWNER ACTION' <<<"$o" && ok "L12 no allowed reviewer configured: OPEN" || ko "L12 rc=$rc"
# no review write anywhere in the library (owner decision 4)
if grep -nE 'state=(approved|rejected)|-X (POST|PUT|PATCH|DELETE)|--method|/cancel|/rerun|gh run (cancel|rerun)' "$LIB" | grep -v '^[0-9]*:[[:space:]]*#'; then ko "L13 a write in the library"
else ok "L13 the library holds no review, cancel, re-run or other write"; fi

if [ -z "${DA_MUTANT_RUN:-}" ] && [ "$bad" != 0 ]; then ko "mutants not run: the unmutated library already fails (a kill would prove nothing)"
elif [ -z "${DA_MUTANT_RUN:-}" ]; then
  echo "== mutants (killed only when this test reports FAIL on a case the unmutated library passed)"
  mut(){ # ID OLD NEW
    local f="$T/m-$1.sh" o
    python3 -c 'import sys; s=open(sys.argv[1]).read(); o=sys.argv[3]; c=s.count(o)
sys.exit(3) if c != 1 else open(sys.argv[2],"w").write(s.replace(o, sys.argv[4]))' "$LIB" "$f" "$2" "$3" \
      || { ko "[mutant] $1 not applied (the text is not exactly once in the library)"; return; }
    o=$(DA_LIB="$f" DA_MUTANT_RUN=1 bash "$SRC/scripts/tests/deploy-approval.test.sh" 2>&1)
    if grep -q '^FAIL  deploy-approval self-test:' <<<"$o" && grep -q '^FAIL  [DL][0-9]' <<<"$o"; then echo "[mutant] $1 killed ($(grep -m1 '^FAIL  [DL][0-9]' <<<"$o" | cut -c7-60))"
    elif grep -q '^PASS  deploy-approval self-test:' <<<"$o"; then ko "[mutant] $1 SURVIVED"
    else ko "[mutant] $1 INCONCLUSIVE (no verdict line)"; fi; }
  mut DA-M1 '(.user.login != $c.reviewer) or ' ''
  mut DA-M2 ' or (.user.type != "User")' ''
  mut DA-M3 'elif $q < $c.presented_at then' 'elif false then'
  mut DA-M4 'elif $r > $c.n + 1 then' 'elif false then'
  mut DA-M5 'elif ($pend | index("production")) != null then' 'elif false then'
  mut DA-M6 'elif ($ran | length) > 0 then' 'elif false then'
  mut DA-M7 'elif ($moved | length) > 0 then' 'elif false then'
  mut DA-M8 ' or ($s.run.run_attempt != $c.attempt)' ''
  mut DA-M9 'test("/actions/runs/\($c.run)/job/\($waiting[0].id)([^0-9]|$)")' 'true'
  mut DA-M10 'da_c1 "$RUN_" "$ATT_" "$jid"; c=$?' 'c=0'
  mut DA-M11 '[ "$rc" = 0 ] || da_after_stop' '[ "$rc" = 0 ] || true da_after_stop'
  mut DA-M12 'IN("queued", "in_progress", "completed")' 'IN("in_progress", "completed")'
  mut DA-M13 'if $r > $c.n then "STOP approval recorded' 'if false then "STOP approval recorded'
fi
[ "$bad" = 0 ] && { echo "PASS  deploy-approval self-test: $n cases (real timeline of run 51073092619, negatives, loop${DA_MUTANT_RUN:+; mutant run})"; exit 0; }
echo "FAIL  deploy-approval self-test: see FAIL lines above ($n cases)"; exit 1
