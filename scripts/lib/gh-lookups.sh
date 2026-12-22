# shellcheck shell=bash
# The only place step scripts read GitHub Actions runs, jobs and job logs (engineering assurance Stage A, DC3 and DC5;
# scripts/evidence-lint.sh E3 refuses run or log retrieval anywhere else in a new step script). Read-only except
# gh_merge_exact. Every function says "unreadable" with exit 2 rather than guessing: the caller records OPEN.
#   gh_runs_for SHA [WORKFLOW]   JSON array of the runs of WORKFLOW (path, default LZ_CI_WORKFLOW) for commit SHA, all
#                                events; waits up to GH_WAIT seconds (default 180) for at least one to appear. The
#                                contract's run_bind row decides: exactly 1 with the right event and head, else OPEN/FAIL.
#   gh_run_pick LIST EVENT       the id of the single run of EVENT in LIST (empty if not exactly one)
#   gh_watch RUN [SECONDS]       wait until the run is completed (default 3600 s); prints "<status> <conclusion>";
#                                exit 0 completed, 2 timeout or unreadable. Never treats a conclusion as evidence.
#   gh_jobs RUN [ATTEMPT]        the jobs of that run attempt: {"attempt":N,"jobs":[...]} (all pages). Without ATTEMPT
#                                the run's current attempt is read ONCE (run_attempt), pinned for every page and
#                                printed "attempt=N" on stderr (Stage B, B-3: a re-run cannot change what is read)
#   gh_run_attempt RUN           the run's current attempt; a step script reads it once and passes it to every later read
#   gh_job_id RUN NAME [ATTEMPT] the id of the single job named NAME in that attempt (exit 2 unless exactly one); the
#                                pinned attempt is printed "attempt=N" on stderr. New step scripts pass ATTEMPT
#                                (scripts/lookup-lint.sh L-ATT)
#   gh_log JOB FILE              the job log as rendered by GitHub, normalised (escape sequences, carriage returns and the
#                                leading timestamps removed), with retries; exit 2 and no FILE when unreadable
#   gh_norm                      that normalisation, stdin to stdout (tests use it on the stored real-log fixtures)
#   gh_log_region FILE MARK      the output of the one step whose script holds MARK: the lines after that step's
#                                "##[group]Run ..." block up to the next step. Exit 2 unless exactly one step matches
#   gh_pr_state PR               "state=<s> head=<sha> mergeable_state=<m>"
#   gh_merge_exact PR HEAD       squash-merge only if the PR head is HEAD (also enforced by GitHub through sha=)
#   gh_active_runs [WORKFLOW]    runs of WORKFLOW queued, in progress, waiting, requested, pending or action_required: the
#                                number of DISTINCT run ids on stdout; one line "id status created_at event head_sha7"
#                                per run on stderr (Stage B, B-2: a count alone cannot be checked)
#   gh_pending RUN               number of pending deployments of the run; gh_deployments_since ENV ISO: deployments
#                                to ENV created at or after ISO (count)
#   Stage B r4 (F-055), for scripts/lib/deploy-approval.sh, each a GET, JSON on stdout, exit 2 when unreadable:
#   gh_run_info RUN              {event, head_sha, run_attempt, status} of the run
#   gh_pending_list RUN          the run's pending deployment requests (array)
#   gh_run_reviews RUN           the run's deployment review history (array: state, environments, user)
#   gh_env_deployments SHA ENV   the deployments of commit SHA to environment ENV (array, all pages)
#   gh_deploy_statuses ID        the statuses of one deployment (array, all pages)
#   gh_server_epoch              GitHub's own clock (the Date header of GET /rate_limit) as epoch seconds
# Repository and workflow come from docs/validation/assurance.conf (ev_conf in scripts/lib/evidence.sh).
_gh_repo(){ ev_conf LZ_REPO; }
gh_norm(){ sed -E $'s/\x1b\\[[0-9;?]*[ -/]*[@-~]//g; s/\x1b//g; s/\r$//; s/^\xef\xbb\xbf//; s/^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z ?//'; }
gh_runs_for(){ # SHA [WORKFLOW]
  local sha=${1:-} wf=${2:-} r t=0 j n
  [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || { echo "gh_runs_for: need a 40-character commit" >&2; return 2; }
  wf=${wf:-$(ev_conf LZ_CI_WORKFLOW)}; r=$(_gh_repo) || return 2
  while :; do
    j=$(gh api "repos/$r/actions/runs?head_sha=$sha&per_page=100" 2> /dev/null) || j=""
    if [ -n "$j" ] && jq -e '.workflow_runs | type == "array"' > /dev/null 2>&1 <<<"$j"; then
      n=$(jq --arg w "$wf" '[.workflow_runs[] | select(.path == $w)] | length' <<<"$j")
      [ "$n" -gt 0 ] && break; fi
    [ "$t" -ge "${GH_WAIT:-180}" ] && break; sleep 10; t=$((t + 10)); done
  [ -n "$j" ] || return 2
  jq --arg w "$wf" '[.workflow_runs[] | select(.path == $w) | {id, event, head_sha, path, status, conclusion, created_at}]' <<<"$j"; }
gh_run_pick(){ jq -r --arg e "$2" '[.[] | select(.event == $e)] | if length == 1 then .[0].id else empty end' <<<"$1"; }
gh_watch(){ # RUN [SECONDS]
  local run=${1:-} lim=${2:-3600} t=0 s r
  r=$(_gh_repo) || return 2
  while :; do
    s=$(gh api "repos/$r/actions/runs/$run" --jq '"\(.status) \(.conclusion)"' 2> /dev/null) || s=""
    case "$s" in completed*) echo "$s"; return 0;; esac
    [ "$t" -ge "$lim" ] && { echo "${s:-unreadable} (not completed after $lim s)"; return 2; }
    sleep 15; t=$((t + 15)); done; }
gh_run_attempt(){ # RUN: the run's current attempt (a positive number), read once; exit 2 when unreadable
  local r a; r=$(_gh_repo) || return 2
  a=$(gh api "repos/$r/actions/runs/$1" --jq '.run_attempt' 2> /dev/null) || return 2
  [[ "$a" =~ ^[1-9][0-9]*$ ]] || return 2; echo "$a"; }
gh_jobs(){ # RUN [ATTEMPT]: the jobs of that attempt (pinned evidence, Stage A S-16: a re-run replaces the latest attempt's
  # jobs and logs, so evidence from an earlier attempt must name it). Without ATTEMPT the current attempt is read once and
  # pinned (Stage B, B-3), so every page comes from one attempt and the caller's artifact can name it.
  local r p=1 all='[]' j u a=${2:-}
  r=$(_gh_repo) || return 2
  if [ -z "$a" ]; then a=$(gh_run_attempt "$1") || { echo "gh_jobs: run $1: attempt unreadable" >&2; return 2; }
    echo "attempt=$a (run $1, pinned at read time)" >&2; fi
  [[ "$a" =~ ^[1-9][0-9]*$ ]] || return 2
  u="repos/$r/actions/runs/$1/attempts/$a/jobs"
  while :; do j=$(gh api "$u?per_page=100&page=$p" 2> /dev/null) || return 2
    all=$(jq -c --argjson a "$all" '$a + .jobs' <<<"$j") || return 2
    [ "$(jq '.jobs | length' <<<"$j")" -lt 100 ] && break; p=$((p + 1)); done
  jq -c --argjson n "$a" '{attempt: $n, jobs: .}' <<<"$all"; }
gh_job_id(){ # RUN NAME [ATTEMPT]: the id of the one job with that exact name in that attempt (pinned when not given)
  local js id
  js=$(gh_jobs "$1" "${3:-}") || return 2
  [ -z "${3:-}" ] || echo "attempt=$3 (run $1, given)" >&2
  id=$(jq -r --arg n "$2" '[.jobs[] | select(.name == $n)] | if length == 1 then .[0].id else empty end' <<<"$js")
  [ -n "$id" ] || return 2; echo "$id"; }
gh_job_bound(){ # RUN NAME ATTEMPT SHA: the id of the one job NAME of that run ATTEMPT, only if the API reports that job
  # with exactly that attempt and commit (evidence identity = run + attempt + job + commit, S-16). Anything missing,
  # ambiguous or different gives exit 2 (the caller records OPEN) with the reason on stderr, never a guessed job.
  local js m
  [[ "${3:-}" =~ ^[1-9][0-9]*$ ]] || { echo "gh_job_bound: attempt '${3:-}' is not a positive number" >&2; return 2; }
  [[ "${4:-}" =~ ^[0-9a-f]{40}$ ]] || { echo "gh_job_bound: commit is not 40 characters" >&2; return 2; }
  js=$(gh_jobs "$1" "$3") || { echo "gh_job_bound: run $1 attempt $3: jobs unreadable" >&2; return 2; }
  m=$(jq -r --arg n "$2" '[.jobs[] | select(.name == $n)] | if length == 1 then .[0] | "\(.id) \(.run_attempt) \(.head_sha)" else "count=\(length)" end' <<<"$js") || return 2
  [[ "$m" =~ ^([0-9]+)\ ([0-9]+)\ ([0-9a-f]{40})$ ]] || { echo "gh_job_bound: run $1 attempt $3 job [$2]: ${m:-unreadable} (missing or ambiguous)" >&2; return 2; }
  [ "${BASH_REMATCH[2]}" = "$3" ] || { echo "gh_job_bound: run $1 job [$2] reports attempt ${BASH_REMATCH[2]}, not $3" >&2; return 2; }
  [ "${BASH_REMATCH[3]}" = "$4" ] || { echo "gh_job_bound: run $1 attempt $3 job [$2] commit ${BASH_REMATCH[3]:0:12} is not ${4:0:12}" >&2; return 2; }
  echo "${BASH_REMATCH[1]}"; }
gh_log(){ # JOB FILE
  local r e
  r=$(_gh_repo) || return 2; rm -f "$2"; e=$(mktemp)
  for _ in 1 2 3 4 5 6; do
    if gh api --allow-escape-sequences "repos/$r/actions/jobs/$1/logs" 2> "$e" | gh_norm > "$2.part" && [ -s "$2.part" ]; then
      mv "$2.part" "$2"; rm -f "$e"; return 0; fi
    sleep "${GH_LOG_RETRY_SLEEP:-10}"; done
  echo "gh_log: job $1 log unreadable: $(head -c 200 "$e")" >&2; rm -f "$e" "$2.part"; return 2; }
gh_log_region(){ # FILE MARK
  local n
  [ -s "$1" ] || return 2
  n=$(awk -v m="$2" '/^##\[group\]Run / { g = 1; hit = 0; next } /^##\[endgroup\]/ { if (g && hit) c++; g = 0; next } g && index($0, m) { hit = 1 } END { print c + 0 }' "$1")
  [ "$n" = 1 ] || { echo "gh_log_region: $n steps hold [$2] (need exactly 1)" >&2; return 2; }
  awk -v m="$2" '/^##\[group\]Run / { if (out) exit; g = 1; hit = 0; next }
    /^##\[endgroup\]/ { if (g && hit) out = 1; g = 0; next }
    g { if (index($0, m)) hit = 1; next }
    out { print }' "$1"; }
gh_pr_state(){ local r; r=$(_gh_repo) || return 2
  gh api "repos/$r/pulls/$1" --jq '"state=\(.state) head=\(.head.sha) mergeable_state=\(.mergeable_state)"' 2> /dev/null || return 2; }
gh_merge_exact(){ # PR HEAD
  local r st
  r=$(_gh_repo) || return 2; st=$(gh_pr_state "$1") || return 2
  [[ " $st " == *" head=$2 "* ]] || { echo "gh_merge_exact: PR $1 is not at $2 ($st); not merged"; return 1; }
  gh api -X PUT "repos/$r/pulls/$1/merge" -f merge_method=squash -f sha="$2" --jq '"merged=\(.merged) sha=\(.sha)"'; }
gh_active_runs(){ # [WORKFLOW]: number of distinct runs of WORKFLOW that are queued, in progress, waiting, requested,
  # pending or action_required (exit 2 unreadable). A run seen under two statuses (it moved between queries) counts once.
  local r wf=${1:-} st x all='[]'
  r=$(_gh_repo) || return 2; wf=${wf:-$(ev_conf LZ_CI_WORKFLOW)}; wf=${wf##*/}
  for st in queued in_progress waiting requested pending action_required; do
    x=$(gh api "repos/$r/actions/workflows/$wf/runs?status=$st&per_page=100" 2> /dev/null) || return 2
    jq -e '.workflow_runs | type == "array"' > /dev/null 2>&1 <<<"$x" || return 2
    [ "$(jq '.total_count' <<<"$x")" -le 100 ] 2> /dev/null || return 2   # more than one page: not read completely
    all=$(jq -c --argjson a "$all" --arg s "$st" '$a + [.workflow_runs[] | {id, status: (.status // $s), created_at, event, h: ((.head_sha // "") | .[0:7])}]' <<<"$x") || return 2; done
  jq -r 'unique_by(.id) | .[] | "\(.id) \(.status) \(.created_at) \(.event) \(.h)"' <<<"$all" >&2
  jq 'unique_by(.id) | length' <<<"$all"; }
gh_pending(){ local r; r=$(_gh_repo) || return 2; gh api "repos/$r/actions/runs/$1/pending_deployments" --jq 'length' 2> /dev/null || return 2; }
gh_deployments_since(){ local r; r=$(_gh_repo) || return 2
  gh api "repos/$r/deployments?environment=$1&per_page=100" 2> /dev/null | jq --arg t "$2" '[.[] | select(.created_at >= $t)] | length' || return 2; }
_gh_pages(){ # PATH [QUERY]: every page of an array endpoint, concatenated; exit 2 unreadable
  local p=1 all='[]' j q=${2:+$2&}
  while :; do j=$(gh api "$1?${q}per_page=100&page=$p" 2> /dev/null) || return 2
    jq -e 'type == "array"' > /dev/null 2>&1 <<<"$j" || return 2
    all=$(jq -c --argjson a "$all" '$a + .' <<<"$j") || return 2
    [ "$(jq length <<<"$j")" -lt 100 ] && break; p=$((p + 1)); done
  printf '%s\n' "$all"; }
gh_run_info(){ local r o; r=$(_gh_repo) || return 2
  o=$(gh api "repos/$r/actions/runs/$1" 2> /dev/null) || return 2
  jq -ce '{event, head_sha, run_attempt, status} | select((.run_attempt | type) == "number")' <<<"$o" 2> /dev/null || return 2; }
gh_pending_list(){ local r o; r=$(_gh_repo) || return 2
  o=$(gh api "repos/$r/actions/runs/$1/pending_deployments" 2> /dev/null) || return 2
  jq -ce 'select(type == "array")' <<<"$o" 2> /dev/null || return 2; }
gh_run_reviews(){ local r o; r=$(_gh_repo) || return 2
  o=$(gh api "repos/$r/actions/runs/$1/approvals" 2> /dev/null) || return 2
  jq -ce 'select(type == "array")' <<<"$o" 2> /dev/null || return 2; }
gh_env_deployments(){ local r; r=$(_gh_repo) || return 2; [[ "${1:-}" =~ ^[0-9a-f]{40}$ ]] || return 2
  _gh_pages "repos/$r/deployments" "sha=$1&environment=$2"; }
gh_deploy_statuses(){ local r; r=$(_gh_repo) || return 2; [[ "${1:-}" =~ ^[0-9]+$ ]] || return 2
  _gh_pages "repos/$r/deployments/$1/statuses"; }
gh_server_epoch(){ local d e
  d=$(gh api -i rate_limit 2> /dev/null | tr -d '\r' | sed -n 's/^[Dd]ate: //p' | head -1) || return 2
  [ -n "$d" ] && e=$(date -u -d "$d" +%s 2> /dev/null) && [[ "$e" =~ ^[0-9]+$ ]] || return 2; echo "$e"; }
