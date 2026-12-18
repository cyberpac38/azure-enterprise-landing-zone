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
[ "$(L gh_job_id 7 selftest)" = 11 ] && ok "job id by exact name" || ko "job id"
L gh_job_id 7 'plan (10-management)' > /dev/null; [ $? = 2 ] && ok "two jobs with one name: exit 2" || ko "dup job"
L gh_job_id 7 nope > /dev/null; [ $? = 2 ] && ok "no such job: exit 2" || ko "no job"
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
for st in queued in_progress waiting requested pending action_required; do put "GET repos/$R/actions/workflows/terraform-ci.yml/runs?status=$st&per_page=1" '{"total_count":0}'; done
[ "$(L gh_active_runs)" = 0 ] && ok "active runs: 0 across queued, in progress, waiting, requested, pending, action_required" || ko "active 0"
put "GET repos/$R/actions/workflows/terraform-ci.yml/runs?status=waiting&per_page=1" '{"total_count":1}'
[ "$(L gh_active_runs)" = 1 ] && ok "active runs: a run waiting for approval counts" || ko "active waiting"
rm -f "$T/s/GET_repos_${R//\//_}_actions_workflows_terraform-ci.yml_runs_status_queued_per_page_1"
L gh_active_runs > /dev/null 2>&1; [ $? = 2 ] && ok "active runs: one status unreadable gives exit 2, not 0" || ko "active unreadable"
[ $bad = 0 ] && echo "PASS  gh-lookups self-test: $n cases (run binding, jobs, log normalisation and retries, watch timeout, PR state, merge guard, step regions); every unreadable path gives exit 2" \
  || { echo "FAIL  gh-lookups self-test"; exit 1; }
