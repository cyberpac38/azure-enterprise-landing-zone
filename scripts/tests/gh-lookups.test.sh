#!/usr/bin/env bash
# Unit test for scripts/lib/gh-lookups.sh (Stage A, F-051; DC3, DC5) with a stubbed gh on PATH: each answer comes from a
# file named after the API path; a missing file answers HTTP 404. Every unreadable path must give exit 2 (the caller
# records OPEN), never a guessed value; a merge is refused unless the PR head is the reviewed head.
set -uo pipefail
SRC=$(pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0; n=0
ok(){ n=$((n + 1)); echo "ok    $1"; }; ko(){ n=$((n + 1)); bad=1; echo "FAIL  $1"; }
mkdir -p "$T/bin" "$T/s"
cat > "$T/bin/gh" <<'STUB'
#!/usr/bin/env bash
# stub: gh api [--allow-escape-sequences] [-X M] PATH [--jq Q] [-f k=v ...]
shift; q=""; p=""; m=GET
while [ $# -gt 0 ]; do case "$1" in --allow-escape-sequences) ;; -X) m=$2; shift;; --jq) q=$2; shift;; -f) shift;; *) p=$1;; esac; shift; done
echo "$m $p" >> "$GH_STUB/calls"
f="$GH_STUB/$(printf '%s' "$m $p" | tr '/?&= ' '_____')"
[ -f "$f" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
if [ -n "$q" ]; then jq -r "$q" "$f"; else cat "$f"; fi
STUB
chmod +x "$T/bin/gh"
put(){ printf '%s\n' "$2" > "$T/s/$(printf '%s' "$1" | tr '/?&= ' '_____')"; }
R=cyberpac38/azure-enterprise-landing-zone; A=$(printf 'a%.0s' {1..40}); B=$(printf 'b%.0s' {1..40})
L(){ (export PATH="$T/bin:$PATH" GH_STUB="$T/s" EV_ROOT="$SRC" GH_WAIT=0 GH_LOG_RETRY_SLEEP=0; . scripts/lib/evidence.sh; . scripts/lib/gh-lookups.sh; "$@"); }
WF=.github/workflows/terraform-ci.yml
put "GET repos/$R/actions/runs?head_sha=$A&per_page=100" "{\"workflow_runs\":[{\"id\":7,\"event\":\"pull_request\",\"head_sha\":\"$A\",\"path\":\"$WF\"},{\"id\":8,\"event\":\"pull_request\",\"head_sha\":\"$A\",\"path\":\".github/workflows/oidc-smoke.yml\"}]}"
o=$(L gh_runs_for "$A"); [ "$(jq length <<<"$o")" = 1 ] && [ "$(L gh_run_pick "$o" pull_request)" = 7 ] && ok "one run of the CI workflow for the head (another workflow ignored)" || ko "runs_for: $o"
[ -z "$(L gh_run_pick "$o" push)" ] && ok "no run of the wanted event: empty pick" || ko "pick push"
put "GET repos/$R/actions/runs?head_sha=$B&per_page=100" '{"workflow_runs":[]}'
o=$(L gh_runs_for "$B"); [ "$o" = "[]" ] && ok "no run yet: an empty list (the contract makes it OPEN)" || ko "zero runs: $o"
o=$(L gh_runs_for "$B" x 2>&1); rc=$?; [ $rc = 0 ] && ok "a workflow with no runs: empty list" || ko "rc=$rc"
o=$(L gh_runs_for short 2>&1); [ $? = 2 ] && ok "a short commit refused (exit 2)" || ko "short: $o"
o=$(L gh_runs_for "$(printf 'c%.0s' {1..40})" 2>&1); [ $? = 2 ] && ok "API unreadable: exit 2" || ko "unreadable runs: $o"
put "GET repos/$R/actions/runs/7/jobs?per_page=100&page=1" '{"jobs":[{"id":11,"name":"selftest"},{"id":12,"name":"plan (10-management)"},{"id":13,"name":"plan (10-management)"}]}'
# Stage B (B-3): without an attempt the run's current attempt (here 2) is read once and pinned; the attempt-less
# endpoint above is never read again
put "GET repos/$R/actions/runs/7" '{"status":"completed","conclusion":"success","run_attempt":2}'
put "GET repos/$R/actions/runs/7/attempts/2/jobs?per_page=100&page=1" '{"jobs":[{"id":11,"name":"selftest"},{"id":12,"name":"plan (10-management)"},{"id":13,"name":"plan (10-management)"}]}'
[ "$(L gh_job_id 7 selftest 2> /dev/null)" = 11 ] && ok "job id by exact name" || ko "job id"
L gh_job_id 7 'plan (10-management)' > /dev/null 2>&1; [ $? = 2 ] && ok "two jobs with one name: exit 2" || ko "dup job"
L gh_job_id 7 nope > /dev/null 2>&1; [ $? = 2 ] && ok "no such job: exit 2" || ko "no job"
# attempts (S-16): a re-run run keeps attempt 1's jobs and logs under their own ids; evidence from attempt 1 must read them
put "GET repos/$R/actions/runs/7/attempts/1/jobs?per_page=100&page=1" '{"jobs":[{"id":21,"name":"selftest"}]}'
[ "$(L gh_job_id 7 selftest 1 2> /dev/null)" = 21 ] && ok "attempt 1 pinned: its own job id, not the latest attempt's" || ko "attempt 1"
: > "$T/s/calls"; o=$(L gh_job_id 7 selftest 2> "$T/att.err")
[ "$o" = 11 ] && grep -qx 'attempt=2 (run 7, pinned at read time)' "$T/att.err" && ok "no attempt given: the current attempt (2) read once, pinned and printed" || ko "pinned latest: $o $(cat "$T/att.err")"
[ "$(grep -c "^GET repos/$R/actions/runs/7$" "$T/s/calls")" = 1 ] && grep -q "^GET repos/$R/actions/runs/7/attempts/2/jobs" "$T/s/calls" && ! grep -q "^GET repos/$R/actions/runs/7/jobs" "$T/s/calls" \
  && ok "pinned read: run_attempt read once, then only the attempt-2 endpoint (never the moving latest-attempt endpoint)" || ko "pinned read calls: $(cat "$T/s/calls")"
o=$(L gh_jobs 7 2> /dev/null); [ "$(jq -r .attempt <<<"$o")" = 2 ] && [ "$(jq '.jobs | length' <<<"$o")" = 3 ] && ok "gh_jobs answer names its attempt (attempt=2, 3 jobs)" || ko "jobs attempt field: $o"
o=$(L gh_jobs 7 1 2> /dev/null); [ "$(jq -r .attempt <<<"$o")" = 1 ] && ok "gh_jobs with an attempt names that attempt" || ko "jobs attempt 1: $o"
L gh_job_id 9 selftest > /dev/null 2>&1; [ $? = 2 ] && ok "no attempt given and run_attempt unreadable: exit 2 (never the latest endpoint)" || ko "attempt unreadable"
put "GET repos/$R/actions/runs/6" '{"status":"completed","run_attempt":null}'
L gh_jobs 6 > /dev/null 2>&1; [ $? = 2 ] && ok "run_attempt null: exit 2" || ko "attempt null"
o=$(L gh_job_id 7 selftest 1 2>&1 > /dev/null); grep -qx 'attempt=1 (run 7, given)' <<<"$o" && ok "a given attempt is printed too" || ko "given attempt print: $o"
L gh_job_id 7 selftest 3 > /dev/null; [ $? = 2 ] && ok "an attempt the API does not serve: exit 2" || ko "attempt 3"
L gh_job_id 7 selftest x > /dev/null; [ $? = 2 ] && ok "a malformed attempt is refused: exit 2" || ko "attempt x"
# in-test mutant GL1: the attempt is ignored (always the latest); the pinned case must catch it
sed 's#u="repos/$r/actions/runs/$1/attempts/$a/jobs"#u="repos/$r/actions/runs/$1/jobs"#' scripts/lib/gh-lookups.sh > "$T/gl1.sh"
if [ "$(diff scripts/lib/gh-lookups.sh "$T/gl1.sh" | grep -c '^>')" = 1 ]; then
  m=$( (export PATH="$T/bin:$PATH" GH_STUB="$T/s" EV_ROOT="$SRC"; . scripts/lib/evidence.sh; . "$T/gl1.sh"; gh_job_id 7 selftest 1 2> /dev/null) )
  [ "$m" != 21 ] && ok "mutant GL1 attempt ignored killed (pinned case got ${m:-nothing})" || ko "mutant GL1 SURVIVED"
else ko "mutant GL1 not applied (update the mutant)"; fi
# evidence identity (S-16): run + attempt + job + commit; anything missing, ambiguous or different is exit 2 (OPEN)
put "GET repos/$R/actions/runs/9/attempts/1/jobs?per_page=100&page=1" "{\"jobs\":[{\"id\":31,\"name\":\"selftest\",\"run_attempt\":1,\"head_sha\":\"$A\"},{\"id\":32,\"name\":\"dup\",\"run_attempt\":1,\"head_sha\":\"$A\"},{\"id\":33,\"name\":\"dup\",\"run_attempt\":1,\"head_sha\":\"$A\"},{\"id\":34,\"name\":\"wrongatt\",\"run_attempt\":2,\"head_sha\":\"$A\"}]}"
[ "$(L gh_job_bound 9 selftest 1 "$A")" = 31 ] && ok "bound: run, attempt, job and commit all match" || ko "bound"
o=$(L gh_job_bound 9 selftest 1 "$B" 2>&1); [ $? = 2 ] && grep -q 'commit' <<<"$o" && ok "bound: another commit gives exit 2 with the reason" || ko "bound sha: $o"
o=$(L gh_job_bound 9 wrongatt 1 "$A" 2>&1); [ $? = 2 ] && grep -q 'reports attempt 2' <<<"$o" && ok "bound: a job reporting another attempt gives exit 2" || ko "bound att: $o"
o=$(L gh_job_bound 9 dup 1 "$A" 2>&1); [ $? = 2 ] && grep -q 'count=2' <<<"$o" && ok "bound: two jobs with the name (ambiguous) give exit 2" || ko "bound dup: $o"
o=$(L gh_job_bound 9 nope 1 "$A" 2>&1); [ $? = 2 ] && grep -q 'count=0' <<<"$o" && ok "bound: no such job in that attempt gives exit 2" || ko "bound none: $o"
L gh_job_bound 9 selftest 2 "$A" > /dev/null 2>&1; [ $? = 2 ] && ok "bound: an attempt the API does not serve gives exit 2" || ko "bound 404"
L gh_job_bound 9 selftest 0 "$A" > /dev/null 2>&1; [ $? = 2 ] && L gh_job_bound 9 selftest "" "$A" > /dev/null 2>&1; [ $? = 2 ] && ok "bound: attempt 0 or empty refused" || ko "bound att0"
L gh_job_bound 9 selftest 1 abc > /dev/null 2>&1; [ $? = 2 ] && ok "bound: a short commit refused" || ko "bound short"
# in-test mutants GL2 (attempt check removed) and GL3 (commit check removed): each must be killed by its case above
glm(){ # NAME DESCRIPTION SED-EXPRESSION CASE-ARGS...: the mutant must change exactly one line and the case must then pass
  local mn=$1 md=$2 me=$3; shift 3; sed "$me" scripts/lib/gh-lookups.sh > "$T/$mn.sh"
  [ "$(diff scripts/lib/gh-lookups.sh "$T/$mn.sh" | grep -c '^>')" = 1 ] || { ko "mutant $mn not applied (update the mutant)"; return; }
  # shellcheck source=scripts/lib/gh-lookups.sh
  ( export PATH="$T/bin:$PATH" GH_STUB="$T/s" EV_ROOT="$SRC"; . scripts/lib/evidence.sh; . "$T/$mn.sh"; gh_job_bound "$@" ) > /dev/null 2>&1
  [ $? = 2 ] && ko "mutant $mn SURVIVED ($md)" || ok "mutant $mn $md killed"; }
glm GL2 "attempt check removed" 's/^  \[ "${BASH_REMATCH\[2\]}" = "$3" \] ||/  true ||/' 9 wrongatt 1 "$A"
glm GL3 "commit check removed" 's/^  \[ "${BASH_REMATCH\[3\]}" = "$4" \] ||/  true ||/' 9 selftest 1 "$B"
printf '\xef\xbb\xbf2026-12-17T20:50:01.1234567Z \x1b[36;1mselection: changed stacks only -> [ ]; apply candidates: [ ]\x1b[0m\r\n2026-12-17T20:50:01.2Z ##[group]Run x\n' > "$T/s/GET_repos_${R//\//_}_actions_jobs_11_logs"
L gh_log 11 "$T/log"; rc=$?
[ $rc = 0 ] && [ "$(head -1 "$T/log")" = 'selection: changed stacks only -> [ ]; apply candidates: [ ]' ] && ok "log normalised: BOM, escapes, CR and timestamp removed" || ko "log: rc=$rc $(head -1 "$T/log" | od -c | head -2)"
L gh_log 99 "$T/nolog" 2> /dev/null; rc=$?; [ $rc = 2 ] && [ ! -e "$T/nolog" ] && [ "$(grep -c 'jobs/99/logs' "$T/s/calls")" = 6 ] && ok "log 404: 6 tries, exit 2, no file" || ko "log 404 rc=$rc"
put "GET repos/$R/actions/runs/7" '{"status":"in_progress","conclusion":null}'
o=$(L gh_watch 7 0); [ $? = 2 ] && grep -q 'not completed' <<<"$o" && ok "watch timeout: exit 2 (OPEN), never a conclusion" || ko "watch: $o"
put "GET repos/$R/actions/runs/7" '{"status":"completed","conclusion":"failure"}'
o=$(L gh_watch 7 0); [ $? = 0 ] && [ "$o" = "completed failure" ] && ok "watch completed: reports the conclusion without judging it" || ko "watch done: $o"
o=$(L gh_watch 77 0); [ $? = 2 ] && ok "watch of an unreadable run: exit 2" || ko "watch unreadable: $o"
put "GET repos/$R/pulls/5" "{\"state\":\"open\",\"head\":{\"sha\":\"$A\"},\"mergeable_state\":\"clean\"}"
put "PUT repos/$R/pulls/5/merge" "{\"merged\":true,\"sha\":\"$B\"}"
o=$(L gh_pr_state 5); [ "$o" = "state=open head=$A mergeable_state=clean" ] && ok "PR state line" || ko "pr state: $o"
: > "$T/s/calls"; o=$(L gh_merge_exact 5 "$B"); rc=$?
[ $rc = 1 ] && ! grep -q '^PUT' "$T/s/calls" && ok "merge refused when the PR head is not the reviewed head; no merge call made" || ko "merge guard rc=$rc $o"
o=$(L gh_merge_exact 5 "$A"); [ "$o" = "merged=true sha=$B" ] && grep -q "^PUT repos/$R/pulls/5/merge" "$T/s/calls" && ok "merge at the reviewed head" || ko "merge: $o"
printf '##[group]Run a\nmark-x\n##[endgroup]\none\n##[group]Run b\nmark-x\n##[endgroup]\ntwo\n' > "$T/two"
L gh_log_region "$T/two" mark-x > /dev/null 2>&1; [ $? = 2 ] && ok "two steps hold the mark: exit 2" || ko "region ambiguity"
printf '##[group]Run a\nmark-a\n##[endgroup]\none\n##[group]Run b\nmark-b\n##[endgroup]\ntwo\n' > "$T/two2"
[ "$(L gh_log_region "$T/two2" mark-a)" = one ] && ok "region = the lines of that step only" || ko "region content"
put "GET repos/$R/actions/runs/7/pending_deployments" '[]'
[ "$(L gh_pending 7)" = 0 ] && ok "pending deployments counted" || ko "pending"
L gh_pending 78 > /dev/null 2>&1; [ $? = 2 ] && ok "pending deployments unreadable: exit 2" || ko "pending unreadable"
# Stage B r4 (F-055): the reads behind the deployment-approval decision; each unreadable answer gives exit 2
put "GET repos/$R/actions/runs/9" '{"event":"push","head_sha":"'"$A"'","run_attempt":1,"status":"in_progress","path":"x"}'
[ "$(L gh_run_info 9)" = '{"event":"push","head_sha":"'"$A"'","run_attempt":1,"status":"in_progress"}' ] && ok "r4 run info: event, head, attempt, status" || ko "run info"
put "GET repos/$R/actions/runs/10" '{"message":"Not Found"}'
L gh_run_info 10 > /dev/null 2>&1; [ $? = 2 ] && ok "r4 run info without an attempt: exit 2" || ko "run info no attempt"
put "GET repos/$R/actions/runs/9/pending_deployments" '[{"environment":{"name":"production"}}]'
[ "$(L gh_pending_list 9 | jq -r '.[0].environment.name')" = production ] && ok "r4 pending list" || ko "pending list"
put "GET repos/$R/actions/runs/10/pending_deployments" '{"message":"x"}'
L gh_pending_list 10 > /dev/null 2>&1; [ $? = 2 ] && ok "r4 pending list that is not an array: exit 2" || ko "pending list object"
put "GET repos/$R/actions/runs/9/approvals" '[{"state":"approved","environments":[{"name":"production"}],"user":{"login":"u","type":"User"}}]'
[ "$(L gh_run_reviews 9 | jq length)" = 1 ] && ok "r4 review history" || ko "reviews"
L gh_run_reviews 11 > /dev/null 2>&1; [ $? = 2 ] && ok "r4 review history unreadable: exit 2" || ko "reviews unreadable"
put "GET repos/$R/deployments?sha=$A&environment=production&per_page=100&page=1" "$(jq -nc '[range(100) | {id: ., created_at: "t"}]')"
put "GET repos/$R/deployments?sha=$A&environment=production&per_page=100&page=2" '[{"id":100,"created_at":"t"}]'
[ "$(L gh_env_deployments "$A" production | jq length)" = 101 ] && ok "r4 deployments of a commit: all pages (101)" || ko "deployments pages"
L gh_env_deployments short production > /dev/null 2>&1; [ $? = 2 ] && ok "r4 deployments of a short commit: exit 2" || ko "deployments short"
put "GET repos/$R/deployments/77/statuses?per_page=100&page=1" '[{"state":"waiting","created_at":"2026-12-22T13:48:20Z","log_url":"u"}]'
[ "$(L gh_deploy_statuses 77 | jq -r '.[0].state')" = waiting ] && ok "r4 deployment statuses" || ko "statuses"
L gh_deploy_statuses 78 > /dev/null 2>&1; [ $? = 2 ] && ok "r4 deployment statuses unreadable: exit 2" || ko "statuses unreadable"
printf 'HTTP/2.0 200 OK\r\nDate: Tue, 22 Dec 2026 13:49:16 GMT\r\n\r\n{}\n' > "$T/s/GET_rate_limit"
[ "$(L gh_server_epoch)" = "$(date -u -d 2026-12-22T13:49:16Z +%s)" ] && ok "r4 GitHub time from the Date header" || ko "server epoch: $(L gh_server_epoch)"
printf 'HTTP/2.0 200 OK\r\n\r\n{}\n' > "$T/s/GET_rate_limit"
L gh_server_epoch > /dev/null 2>&1; [ $? = 2 ] && ok "r4 GitHub time without a Date header: exit 2" || ko "server epoch no date"
# active runs (Stage B, B-2): distinct run ids across the 6 status queries; one diagnostic line per run on stderr
AR(){ put "GET repos/$R/actions/workflows/terraform-ci.yml/runs?status=$1&per_page=100" "$2"; }
for st in queued in_progress waiting requested pending action_required; do AR "$st" '{"total_count":0,"workflow_runs":[]}'; done
[ "$(L gh_active_runs 2> /dev/null)" = 0 ] && ok "active runs: 0 across queued, in progress, waiting, requested, pending, action_required" || ko "active 0"
RUNW="{\"id\":501,\"status\":\"waiting\",\"created_at\":\"2026-12-20T01:00:00Z\",\"event\":\"push\",\"head_sha\":\"$A\"}"
AR waiting "{\"total_count\":1,\"workflow_runs\":[$RUNW]}"
o=$(L gh_active_runs 2> "$T/ar.err"); [ "$o" = 1 ] && [ "$(cat "$T/ar.err")" = "501 waiting 2026-12-20T01:00:00Z push aaaaaaa" ] && ok "active runs: one waiting run counts 1 and is listed (id status created_at event head)" || ko "active waiting: $o / $(cat "$T/ar.err")"
AR in_progress "{\"total_count\":1,\"workflow_runs\":[${RUNW/waiting/in_progress}]}"
o=$(L gh_active_runs 2> "$T/ar.err"); [ "$o" = 1 ] && [ "$(grep -c . "$T/ar.err")" = 1 ] && ok "active runs: the same run under two statuses counts once and is listed once" || ko "dedupe: $o / $(cat "$T/ar.err")"
sed 's/unique_by(.id) | length/length/' scripts/lib/gh-lookups.sh > "$T/gl5.sh"
if [ "$(diff scripts/lib/gh-lookups.sh "$T/gl5.sh" | grep -c '^>')" = 1 ]; then
  m=$( (export PATH="$T/bin:$PATH" GH_STUB="$T/s" EV_ROOT="$SRC"; . scripts/lib/evidence.sh; . "$T/gl5.sh"; gh_active_runs 2> /dev/null) )
  [ "$m" != 1 ] && ok "mutant GL5 dedupe removed killed (counted ${m:-nothing})" || ko "mutant GL5 SURVIVED"
else ko "mutant GL5 not applied (update the mutant)"; fi
AR queued '{"total_count":101,"workflow_runs":[]}'
L gh_active_runs > /dev/null 2>&1; [ $? = 2 ] && ok "active runs: more than one page in a status gives exit 2 (not read completely)" || ko "active >100"
rm -f "$T/s/GET_repos_${R//\//_}_actions_workflows_terraform-ci.yml_runs_status_queued_per_page_100"
L gh_active_runs > /dev/null 2>&1; [ $? = 2 ] && ok "active runs: one status unreadable gives exit 2, not 0" || ko "active unreadable"
# ---- P11 of scripts/steps/wp6-assure-a.sh (S-16, S-17): the step script's own FIXTURES table and fixtures() function,
# extracted unchanged and run against a stub that serves each fixture's pinned attempt (job with that attempt and commit,
# log = the stored lines) and, for the 2 re-run runs, a later attempt 2 whose log lacks them. Identity or read problems
# must give OPEN (exit 2), a stored line absent from the bound log FAIL (exit 1), only the exact binding PASS.
SA=scripts/steps/wp6-assure-a.sh; FXD=scripts/tests/fixtures/rendered
{ awk '/^FIXTURES="/{p=1} p{print; if (/"$/ && NR > 1 && !/^FIXTURES="[^"]*$/) exit}' "$SA"; awk '/^fixtures\(\)\{/{p=1} /^jobblock\(\)\{/{exit} p' "$SA"; } > "$T/p11fn.sh"
p11rows(){ awk '/^FIXTURES="/{p=1; sub(/^FIXTURES="/, "")} p{l=$0; e=sub(/"$/, "", l); print l; if (e) exit}' "$SA"; }
p11stub(){ # MODE: ok | badsha | badatt | dup | noattempt | nolog | emptylog | dropline (each mode changes the apply fixture only)
  local d=$T/s11 f run att sha jobs j id=500 a1 lt lg; rm -rf "$d"; mkdir -p "$d"
  while IFS='|' read -r f run att sha jobs; do [ -n "$f" ] || continue; IFS=',' read -ra jl <<<"$jobs"; a1='[]'; lt='[]'
    for j in "${jl[@]}"; do id=$((id + 1)); lg="$d/GET_repos_${R//\//_}_actions_jobs_${id}_logs"
      a1=$(jq -c --arg n "$j" --argjson i $id --argjson a "$att" --arg s "$sha" '. + [{id: $i, name: $n, run_attempt: $a, head_sha: $s}]' <<<"$a1")
      grep -v '^#fixture:' "$FXD/$f" | sed 's/^/2026-12-14T18:31:11.0000000Z /' > "$lg"
      if [ "$f" = apply-49360257497.log ]; then case "$1" in
        badsha) a1=$(jq -c '.[-1].head_sha = "'"$(printf 'f%.0s' {1..40})"'"' <<<"$a1");;
        badatt) a1=$(jq -c '.[-1].run_attempt = 2' <<<"$a1");;
        dup) a1=$(jq -c '. + [.[-1] | .id = 999]' <<<"$a1");;
        nolog) rm -f "$lg";;
        emptylog) : > "$lg";;
        dropline) sed -i '/RESPONSE 400/d' "$lg";; esac; fi
      id=$((id + 1)); lt=$(jq -c --arg n "$j" --argjson i $id --arg s "$sha" '. + [{id: $i, name: $n, run_attempt: 2, head_sha: $s}]' <<<"$lt")
      echo "2026-12-14T20:20:00.0000000Z attempt 2 succeeded" > "$d/GET_repos_${R//\//_}_actions_jobs_${id}_logs"; done
    printf '%s\n' "{\"jobs\":$a1}" > "$d/$(printf '%s' "GET repos/$R/actions/runs/$run/attempts/$att/jobs?per_page=100&page=1" | tr '/?&= ' '_____')"
    [ "$1" = noattempt ] && [ "$f" = apply-49360257497.log ] && rm -f "$d/$(printf '%s' "GET repos/$R/actions/runs/$run/attempts/$att/jobs?per_page=100&page=1" | tr '/?&= ' '_____')"
    case "$run" in 49360257497|49645213751) l2="{\"jobs\":$lt}";; *) l2="{\"jobs\":$a1}";; esac
    printf '%s\n' "$l2" > "$d/$(printf '%s' "GET repos/$R/actions/runs/$run/jobs?per_page=100&page=1" | tr '/?&= ' '_____')"
    [ "$l2" = "{\"jobs\":$lt}" ] && printf '%s\n' "$l2" > "$d/$(printf '%s' "GET repos/$R/actions/runs/$run/attempts/2/jobs?per_page=100&page=1" | tr '/?&= ' '_____')"
  done < <(p11rows); }
p11(){ # MODE [FUNCTION-FILE]: run fixtures() against the stub; prints its output and "rc=N"
  local fn=${2:-$T/p11fn.sh}; mkdir -p "$T/p11run"; p11stub "$1"
  # shellcheck source=/dev/null
  ( export PATH="$T/bin:$PATH" GH_STUB="$T/s11" EV_ROOT="$SRC" GH_LOG_RETRY_SLEEP=0; . scripts/lib/evidence.sh; . scripts/lib/gh-lookups.sh
    W(){ printf '%s' "$T/p11run/$1"; }; . "$fn"; fixtures; echo "rc=$?" ) 2>&1; }
p11case(){ # LABEL MODE WANT-RC WANT-TEXT [FUNCTION-FILE]
  local o; o=$(p11 "$2" "${5:-}"); if grep -qx "rc=$3" <<<"$o" && grep -qF -- "$4" <<<"$o"; then ok "P11: $1"; else ko "P11: $1: $(tail -3 <<<"$o")"; fi; }
[ "$(p11rows | grep -c .)" = 6 ] && ok "P11: the step script's table has 6 fixture rows" || ko "P11: table rows $(p11rows | grep -c .)"
p11case "correct attempt and commit: 6 of 6 compared, PASS" ok 0 "fixtures: 6 of 6 checked"
p11case "API reports another commit for the job: OPEN" badsha 2 "is not bb78aae53931 (OPEN)"
p11case "API reports another attempt for the job: OPEN" badatt 2 "reports attempt 2, not 1 (OPEN)"
p11case "two jobs with the name in the attempt (ambiguous): OPEN" dup 2 "count=2 (missing or ambiguous) (OPEN)"
p11case "the pinned attempt is not served (missing evidence): OPEN" noattempt 2 "jobs unreadable (OPEN)"
p11case "the bound job's log is unreadable: OPEN, never pasted-source" nolog 2 "only 0 of 1 job logs readable in run 49360257497 attempt 1 (OPEN)"
p11case "the bound job's log is empty: OPEN, never pasted-source" emptylog 2 "only 0 of 1 job logs readable in run 49360257497 attempt 1 (OPEN)"
p11case "a stored line absent from the bound log: FAIL" dropline 1 "fixture line not found: apply-49360257497.log: RESPONSE 400"
sed 's/^FIXTURES="apply-49360257497.log|49360257497|1|/FIXTURES="apply-49360257497.log|49360257497|2|/' "$T/p11fn.sh" > "$T/p11w.sh"
[ "$(diff "$T/p11fn.sh" "$T/p11w.sh" | grep -c '^>')" = 1 ] && p11case "script pins another attempt than the fixture header: OPEN" ok 2 "header does not name run 49360257497 attempt 2" "$T/p11w.sh" \
  || ko "P11: wrong-pin variant not applied"
[ "$(grep -v '^ *#' "$T/p11fn.sh" | grep -c 'pasted-source')" = 0 ] && ok "P11: no automatic pasted-source path in fixtures() (code lines)" || ko "P11: a pasted-source path exists"
# mutants of fixtures(): each must change one line and be killed by its case
p11mut(){ # NAME DESCRIPTION SED MODE: killed when the mutant does not give the unmutated result for MODE
  local o; sed "$3" "$T/p11fn.sh" > "$T/$1.sh"
  [ "$(diff "$T/p11fn.sh" "$T/$1.sh" | grep -c '^>')" = 1 ] || { ko "mutant $1 not applied (update the mutant)"; return; }
  o=$(p11 "$4" "$T/$1.sh"); grep -qx 'rc=0' <<<"$o" && ko "mutant $1 SURVIVED ($2)" || ok "mutant $1 $2 killed"; }
p11mut P11M1 "attempt and commit binding dropped (the v1 behaviour, latest attempt)" 's/l=$(gh_job_bound "$run" "$j" "$att" "$sha" 2> "$all.why")/l=$(gh_job_id "$run" "$j" 2> "$all.why")/' ok
p11mut P11M2 "partial or unreadable logs accepted" 's/^    \[ "$got" = "${#js\[@\]}" \] ||/    true ||/' emptylog
[ $bad = 0 ] && echo "PASS  gh-lookups self-test: $n cases (run binding, jobs, attempts pinned and printed, active-run dedupe and listing, evidence identity, P11 fixtures, log normalisation and retries, watch timeout, PR state, merge guard, step regions); every unreadable path gives exit 2" \
  || { echo "FAIL  gh-lookups self-test"; exit 1; }
