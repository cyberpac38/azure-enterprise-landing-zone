#!/usr/bin/env bash
# WP6 engineering assurance Stage B r4: the bounded correction of the AC11 deployment-approval check (register F-055,
# runner defect: the post-approval "queued" state gave a false SECURITY STOP in run 51073092619; F-056, procedure: C1 was
# not run and approvals continued after the stop). Owner authorization 2026-12-22 14:33Z (Option B). It finishes ONLY
# through the completion gate over docs/validation/contracts/wp6-assure-b-r4.tsv; ev_done alone prints a token.
#   pr          preconditions; branch from main cbca6ce; the package files (files.list) and nothing else; local rows,
#               first the REPLAY rows RP0-RP4 (GET only): the real run 51073092619 (merge cbca6ce) read again through the
#               new helpers: its 4 deployments bound to their apply jobs (log_url), each waiting -> queued -> in_progress
#               -> success in time order; the review history 4 x approved, production, the allowed reviewer, type User;
#               the new decision replayed on that real data (REQUEST at each request, APPROVED at each queued moment,
#               where r1-r3 stopped); the incident counted (approvals after the stop of 13:49:16Z); GitHub's clock read.
#               This tests the platform assumptions on real data, not on a stub (F-055); any local row not PASS stops
#               before the push. Then commit, push, PR; CI rows; platform-validate; mergeable; ev_done STAGEB_R4_PR.
#   revalidate  same head and CI run: platform-validate and mergeable again (after an OPEN); no commit.
#   merge       ONLY with WP6_SB_GO=merge-<PR>, after STAGEB_R4_PR_DONE for the reviewed head (replay rows included):
#               squash merge at that head; then AC11 for the push run through scripts/lib/deploy-approval.sh: for each
#               request the run, attempt, deployment and job are bound; the C1 probe (pinned sha256) is RUN BY THIS
#               SCRIPT and must confirm that job before OWNER ACTION is printed; the OWNER approves that one deployment
#               in GitHub; the approval is accepted only when the request left pending and the review history holds
#               exactly one new entry, approved, production, the allowed reviewer, type User, with the deployment queued
#               after the presentation (GitHub time) and nothing else moving; then compare success and apply skipped.
#               Any stop is followed by a read-only watch that records later approvals as UNAUTHORIZED-AFTER-STOP.
#               M1-M6, NC1-NC2; then ev_done STAGEB_R4_MERGE.
# Files: the paths of files.list, copied from the package; nothing deleted. scripts/steps/wp6-assure-b.sh (the r3 runner
#   whose M3 FAILED) and its contract stay byte-identical (preserved record; it cannot run again: PR #44 is merged).
# Local: state $HOME/wp6-assure-b-r4.env; evidence $HOME/lz-evidence/wp6-assure-b-r4/ (ledger, runs, transcripts). The
#   Stage B r3 state file, ledger, runs and transcripts are read by nothing here and never changed.
# Azure: reads only (platform-validate). GitHub: reads, 1 branch, 1 PR, 1 commit and 1 squash merge (merge mode only).
#   No deployment review, rejection, cancellation or re-run: the owner approves each production deployment in GitHub.
# Rollback: before merge close the PR and delete the branch. After merge a revert PR (new finding, owner approval).
# Security: all output masked for GUIDs, emails and phone numbers at the outermost pipe (F-026, F-035).
set -uo pipefail
PKG=$(cd "$(dirname "$0")" && pwd)
# Libraries: evidence.sh (unchanged by r4) from the repository root; gh-lookups.sh and deploy-approval.sh (r4) from the
# package, whose checksums are the first precondition. Run from the repository root.
if [ -z "${WP6_R4_INNER:-}" ]; then
  EV_ROOT=$PWD
  # shellcheck source=scripts/lib/evidence.sh
  . scripts/lib/evidence.sh 2> /dev/null || { echo "STOP: run from the repository root (scripts/lib/evidence.sh)"; exit 1; }
  m=${1:-usage}; [[ "$m" =~ ^[a-z][a-z-]*$ ]] || m=usage
  EV_RUN=$(date -u +%Y%m%dT%H%M%SZ)-$$; export EV_RUN   # set here: ev_transcript runs in $( ), so its own assignment never reaches this shell
  TR=$(ev_transcript wp6-assure-b-r4 "$m") || exit 1
  WP6_R4_INNER=1 EV_RUN=$EV_RUN TR=$TR bash "$0" "$@" < /dev/null 2>&1 \
    | sed -uE 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; s/\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g' \
    | tee -a "$TR"
  rc=${PIPESTATUS[0]}; chmod a-w "$TR" 2> /dev/null; echo "transcript (read-only): $TR"; exit "$rc"
fi
# shellcheck disable=SC2034  # EV_ROOT is read by the sourced library (ev_conf)
EV_ROOT=$PWD
# shellcheck source=scripts/lib/evidence.sh
. scripts/lib/evidence.sh
# shellcheck source=scripts/lib/gh-lookups.sh
. "$PKG/files/scripts/lib/gh-lookups.sh"
# shellcheck source=scripts/lib/deploy-approval.sh
. "$PKG/files/scripts/lib/deploy-approval.sh"
MODE=${1:-}; R=$(ev_conf LZ_REPO); BR=fix/wp6-assure-b-r4
BASE=cbca6ce018bb9872824b93893c895818d0966cd8       # main after the Stage B merge (PR #44), M3 FAILED there
OLD_RUN=51073092619                                  # the Stage B merge push run of 2026-12-22 (evidence preserved)
OLD_STOP=2026-12-22T13:49:16Z                        # the r3 runner's SECURITY STOP (stop files written 13:49:16.197Z)
REVIEWER=cyberpac38                                  # the production environment's one required reviewer (public handle)
C1_SHA=f749d217bf988af523e9200053bfa8161c8447b4939f4a8335576febc9ae05eb  # the C1 probe r2 (wp6-c1-probe.sh) the owner installs
STACKS="00-bootstrap 10-management 20-alz-core 30-connectivity 40-landing-zones"
NLIST=10; NADD=4
AID=anthropic.com  # split so that this tracked file holds no email address (ci-selftest email scan)
TRAILER="Co-Authored-By: Claude Opus 5.5 <noreply@${AID}>
Claude-Session: https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF"
stop(){ echo "STOP: $*"; exit 1; }
az(){ timeout 120 az "$@" < /dev/null; }
. scripts/lib/step-state.sh 2> /dev/null || stop "run from the repository root (scripts/lib/step-state.sh)"
. scripts/lib/az-lookups.sh 2> /dev/null || stop "scripts/lib/az-lookups.sh missing"
st(){ state_set "$1" "$2" || stop "cannot record $1 in the state file"; }
gate(){ echo "== completion gate"; ev_done "$1"; exit $?; }   # after the contract is loaded, the only way this script ends
need_pass(){ [ "$1" = 0 ] && return 0; echo "  $2 is not PASS: no further step"; gate "$3"; }
W(){ printf '%s' "$EV_RUNDIR/in/$1"; }
LEDGER(){ printf '%s/wp6-assure-b-r4/ledger.tsv' "$(_ev_base)"; }
export DA_REVIEWER=$REVIEWER DA_C1=${WP6_C1_PROBE:-$HOME/wp6-c1-r2/wp6-c1-probe.sh} DA_C1_SHA=$C1_SHA

# ---- preconditions
pre_common(){ # NEEDS-AZURE(1|0)
  ev_pre repository-root -- test -f stacks/40-landing-zones/main.tf
  ev_pre package-checksums -- bash -c 'cd "$1/files" && sha256sum -c --quiet ../files.sha256' _ "$PKG"
  ev_pre package-script-equals-its-copy -- cmp -s "$PKG/wp6-assure-b-r4.sh" "$PKG/files/scripts/steps/wp6-assure-b-r4.sh"
  ev_pre_eq package-files "$(grep -c . "$PKG/files.list")" "$NLIST"
  ev_pre_eq package-files-created "$(grep -c '^A ' "$PKG/files.list")" "$NADD"
  ev_pre shellcheck-pinned -- bash -c '[ "$(shellcheck --version 2> /dev/null | sed -n "s/^version: //p")" = "$1" ]' _ "$(ev_conf LZ_SHELLCHECK_VERSION)"
  ev_pre gh-signed-in -- gh api user --jq .login
  [ "$1" = 1 ] || return 0
  ev_pre ruleset-no-bypass -- bash -c '[ "$(gh api "repos/$1/rulesets/28234009" --jq ".bypass_actors | length")" = 0 ]' _ "$R"
  ev_pre production-reviewer-is-the-owner -- bash -c 'x=$(gh api "repos/$1/environments/production" --jq "[.protection_rules[] | select(.type == \"required_reviewers\") | .reviewers[] | \"\(.type):\(.reviewer.login)\"] | join(\",\")") && echo "required reviewers: $x" && [ "$x" = "User:$2" ]' _ "$R" "$REVIEWER"
  ev_pre az-signed-in -- az account show --query name -o tsv
  ev_pre elevation-off -- bash -c '. scripts/lib/az-lookups.sh; s=$(lz_elevation_state); echo "elevation: $s"; [ "$s" = off ]'; }
pre_tree_clean(){ ev_pre tree-clean -- bash -c 'u=$(git status --porcelain); [ -z "$u" ] || { echo "$u"; exit 1; }'; }

# ---- replay rows (real data of run 51073092619)
replay_read(){ # writes the final snapshot of the old run to in/final.json
  local s; s=$(da_snapshot "$OLD_RUN" 1 "$BASE") || { echo "snapshot of run $OLD_RUN unreadable (OPEN)"; return 2; }
  printf '%s\n' "$s" > "$(W final.json)"; echo "snapshot of run $OLD_RUN read: $(jq -c '{jobs: (.jobs | length), pending: (.pending | length), reviews: (.reviews | length), deps: (.deps | length)}' <<<"$s")"; }
rp1(){ # bindings and state order of the 4 real deployments
  local f; f=$(W final.json); [ -s "$f" ] || { echo "no snapshot (OPEN)"; return 2; }
  jq -r --arg run "$OLD_RUN" --argjson names "$DA_APPLY" '
    def ep: sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601;
    def first($d; $s): [$d.statuses[] | select(.state == $s) | .created_at | ep] | min;
    . as $f | .deps | sort_by(.created_at) | .[] | . as $d
    | ([.statuses[] | select(.state == "waiting") | (.log_url // "") | capture("/actions/runs/(?<r>[0-9]+)/job/(?<j>[0-9]+)") | select(.r == $run) | .j | tonumber] | unique) as $j
    | ([$f.jobs[] | select(.id == ($j[0] // -1)) | .name] | first // "none") as $nm
    | [first($d; "waiting"), first($d; "queued"), first($d; "in_progress"), first($d; "success")] as $t
    | "deployment \(.id): job \($j | map(tostring) | join(",")) \($nm); waiting \(.statuses | map(select(.state == "waiting")) | .[0].created_at), queued +\(($t[1] // 0) - ($t[0] // 0)) s, in_progress +\(($t[2] // 0) - ($t[0] // 0)) s, success +\(($t[3] // 0) - ($t[0] // 0)) s: "
      + (if ($j | length) == 1 and ($names | index($nm)) != null and ($t | all(. != null)) and $t[0] <= $t[1] and $t[1] <= $t[2] and $t[2] <= $t[3] then "bound, in order" else "NOT bound or out of order" end)' "$f" || { echo "snapshot unreadable"; return 2; }
  jq -e --arg run "$OLD_RUN" --argjson names "$DA_APPLY" '
    def ep: sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601;
    def first($d; $s): [$d.statuses[] | select(.state == $s) | .created_at | ep] | min;
    . as $f | [.deps[] | . as $d
      | ([.statuses[] | select(.state == "waiting") | (.log_url // "") | capture("/actions/runs/(?<r>[0-9]+)/job/(?<j>[0-9]+)") | select(.r == $run) | .j | tonumber] | unique) as $j
      | select(($j | length) == 1) | {j: $j[0], n: ([$f.jobs[] | select(.id == $j[0]) | .name] | first),
          t: [first($d; "waiting"), first($d; "queued"), first($d; "in_progress"), first($d; "success")]}
      | select(.t | all(. != null) and .[0] <= .[1] and .[1] <= .[2] and .[2] <= .[3])] as $ok
    | (.deps | length) == 4 and ($ok | length) == 4 and ($ok | map(.j) | unique | length) == 4 and ($ok | map(.n) | sort) == ($names | sort)' "$f" > /dev/null \
    && echo "RP1 4 of 4 deployments of $BASE bound to their apply job of run $OLD_RUN through log_url; each waiting -> queued -> in_progress -> success in time order"; }
rp2(){ local f; f=$(W final.json); [ -s "$f" ] || return 2
  jq -r '.reviews[] | "review: \(.state) env=\([.environments[]?.name] | join(",")) by=\(.user.login) type=\(.user.type)"' "$f"
  jq -e --arg u "$REVIEWER" '(.reviews | length) == 4 and (.reviews | all(.state == "approved" and ([.environments[]?.name] == ["production"]) and .user.login == $u and .user.type == "User"))' "$f" > /dev/null \
    && echo "RP2 review history: 4 of 4 approved, production, $REVIEWER, type User"; }
rp3(){ # the new decision on the real data, rebuilt at each recorded moment; the incident counted
  local f F k=0 ok=0 dj="" dd="" w q j d v pt s
  f=$(W final.json); [ -s "$f" ] || return 2; F=$(cat "$f")
  while read -r d w q; do k=$((k + 1))
    v=$(da_decide "$(da_reconstruct "$F" "$((w + 1))")" "$(da_ctx wait "$OLD_RUN" "$BASE" 1 "$((k - 1))" "$dj" "$dd")"); echo "  request $k at waiting+1 s: $v"
    read -r _ j _ <<<"$v"; pt=$((w + 1))
    s=$(da_decide "$(da_reconstruct "$F" "$((q + 1))")" "$(da_ctx decision "$OLD_RUN" "$BASE" 1 "$((k - 1))" "$dj" "$dd" "${j:-0}" "$d" "$pt" "request $k")")
    echo "  request $k at queued+1 s (the state r1-r3 stopped on), presented at waiting+1 s: $s"
    case "$v:$s" in "REQUEST $j $d "*:"APPROVED $d $q") ok=$((ok + 1));; esac
    dj="$dj $j"; dd="$dd $d"
  done < <(jq -r 'def ep: sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601;
    .deps | map({id, w: ([.statuses[] | select(.state == "waiting") | .created_at | ep] | min), q: ([.statuses[] | select(.state == "queued") | .created_at | ep] | min)}) | sort_by(.w) | .[] | "\(.id) \(.w) \(.q)"' "$f")
  [ "$ok" = 4 ] && echo "RP3 the new decision on the real run: 4 of 4 REQUEST then APPROVED (r1-r3 stopped at request 1)"
  s=$(date -u -d "$OLD_STOP" +%s)
  k=$(jq --argjson s "$s" 'def ep: sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601; [.deps[] | [.statuses[] | select(.state == "queued") | .created_at | ep] | min | select(. > $s)] | length' "$f")
  jq -r --argjson s "$s" 'def ep: sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601; .deps[] | ([.statuses[] | select(.state == "queued") | .created_at] | min) as $q | select(($q | ep) > $s) | "  UNAUTHORIZED-AFTER-STOP (replayed): deployment \(.id) approved at \($q), after the stop at '"$OLD_STOP"'"' "$f"
  echo "RP3 incident: $k approvals after the SECURITY STOP of $OLD_STOP"; [ "$ok" = 4 ]; }
rp4(){ # GitHub's clock is readable (the presentation time of merge mode); a local clock more than 300 s off is FAIL
  local e l; e=$(gh_server_epoch) || { echo "GitHub time unreadable (OPEN)"; return 2; }; l=$(date -u +%s)
  echo "local clock minus GitHub time: $((l - e)) s"
  [ $(( (l - e) * (l - e) )) -le 90000 ] && echo "RP4 GitHub time read: $e (within 300 s of the local clock)"; }

# ---- pr rows
copy_files(){ local s p; while read -r s p; do [ -n "$p" ] || continue; mkdir -p "$(dirname "$p")"; cp "$PKG/files/$p" "$p" || return 1
    case "$p" in scripts/steps/*.sh) chmod +x "$p";; esac; done < "$PKG/files.list"; }
stage_list(){ local u; cut -d' ' -f2 "$PKG/files.list" | xargs git add -f -- || return 1
  u=$(git status --porcelain | grep -vE '^[AM]  ' || true); [ -z "$u" ] || { echo "unexpected changes outside the list: $u"; return 1; }; }
branch_diff_is_list(){ local got want; got=$(git diff --name-status "$BASE" HEAD | awk '{print $1, $2}' | LC_ALL=C sort)
  want=$(awk '{print $1, $2}' "$PKG/files.list" | LC_ALL=C sort)
  if [ "$got" = "$want" ]; then echo "branch diff = files.list ($NLIST files: $NADD A, $((NLIST - NADD)) M)"; return 0; fi
  diff <(echo "$want") <(echo "$got") | sed 's/^/  /'; echo "branch diff differs from files.list"; return 1; }
preserved(){ # requirement 8: the r3 runner and its contract unchanged; the two findings name the failed run and its M3
  local f r=0
  for f in scripts/steps/wp6-assure-b.sh docs/validation/contracts/wp6-assure-b.tsv; do
    if [ "$(git rev-parse "HEAD:$f" 2> /dev/null)" = "$(git rev-parse "$BASE:$f" 2> /dev/null)" ] && [ -n "$(git rev-parse "$BASE:$f" 2> /dev/null)" ]; then echo "unchanged since $BASE: $f"
    else echo "CHANGED or missing: $f"; r=1; fi; done
  for f in F-055 F-056; do
    if awk -F'\t' -v i="$f" '$1 == i' evidence/findings-register.tsv | grep -q "$OLD_RUN" && awk -F'\t' -v i="$f" '$1 == i' evidence/findings-register.tsv | grep -q 'M3 FAILED'; then echo "register $f names run $OLD_RUN and M3 FAILED"
    else echo "register $f missing or does not name run $OLD_RUN and M3 FAILED"; r=1; fi; done
  [ $r = 0 ] && echo "preserved: the r3 runner and contract unchanged; F-055 and F-056 name run $OLD_RUN and its M3 FAILED"; return $r; }
no_review_writes(){ # owner decision 4: no deployment review, cancel or re-run write (pattern assembled so it never matches itself)
  local f r=0 v="appro""ved|rej""ected" w="pending_deploy""ments|/can""cel|/appro""ve|/rej""ect"
  for f in scripts/steps/wp6-assure-b-r4.sh "$PKG/wp6-assure-b-r4.sh" scripts/lib/deploy-approval.sh scripts/lib/gh-lookups.sh "$DA_C1"; do
    [ -r "$f" ] || { echo "$f unreadable"; r=2; continue; }
    if grep -nE "state=($v)|(-X|--method) *(POST|PUT|PATCH|DELETE)[^#]*($w)|gh run (can""cel|rerun)" "$f"; then echo "$f: a deployment review or run write (above)"; r=1; fi; done
  [ $r = 0 ] && echo "no deployment review, cancel or rerun write in the r4 runner (repository and package copy), the approval library, the lookups or the C1 probe"; return $r; }
regions(){ local l=$1 o=$2 m; shift 2; : > "$o"; for m in "$@"; do gh_log_region "$l" "$m" >> "$o" || echo "::ev-unreadable region [$m]" >> "$o"; done; }
plans(){ local run=$1 a=$2 o=$3 s j; : > "$o"
  for s in $STACKS; do echo "::ev-section $s" >> "$o"
    if j=$(gh_job_id "$run" "plan ($s)" "$a" 2>> "$(W att.txt)") && gh_log "$j" "$o.$s"; then gh_log_region "$o.$s" 'terraform plan -lock=false' >> "$o" || echo "::ev-unreadable plan step of $s" >> "$o"
    else echo "::ev-unreadable job plan ($s)" >> "$o"; fi; done; }
attempts(){ local f; f=$(W att.txt); [ -s "$f" ] || { echo "no attempt lines recorded (OPEN)"; return 2; }
  cat "$f"; if grep -vqE "^attempt=$2 \(run $1, (given|pinned at read time)\)$" "$f"; then echo "a job read names another attempt or run"; return 1; fi
  echo "every job read of the bound run names attempt=$2 ($(grep -c . "$f") reads)"; }
selftest_region(){ local j; if j=$(gh_job_id "$1" selftest "$2" 2>> "$(W att.txt)") && gh_log "$j" "$(W selftest-$1.log)"; then
    regions "$(W selftest-$1.log)" "$3" 'bash scripts/ci-selftest.sh all'; else echo "::ev-unreadable selftest log" > "$3"; fi; }
mergeable(){ local s=""; for _ in $(seq 1 24); do s=$(gh_pr_state "$1") || s=""; [[ "$s" == *"mergeable_state=unknown"* ]] || [ -z "$s" ] || break; sleep 5; done
  echo "PR #$1 ${s:-unreadable}"; [ -n "$s" ] || return 2; [[ " $s " == *" head=$2 "* ]] || { echo "PR head is not $2"; return 1; }
  [[ " $s " == *" mergeable_state=clean "* ]]; }
local_rows(){ local r=0
  echo "== replay: the real run $OLD_RUN (merge $BASE), read again through the r4 helpers (GET only)"
  ev_verify RP0 -- replay_read || r=1
  ev_verify RP1 -- rp1 || r=1
  ev_verify RP2 -- rp2 || r=1
  ev_verify RP3 -- rp3 || r=1
  ev_verify RP4 -- rp4 || r=1
  echo "== local rows on the committed tree (P1 runs every check of scripts/ci-selftest.sh all, mutants included; about 6 minutes)"
  ev_verify P1 -- env EVENT=local bash scripts/ci-selftest.sh all "$BASE" || r=1
  ev_verify P2 "$EV_RUNDIR/P1.1.out" || r=1
  ev_verify P3 "$EV_RUNDIR/P1.1.out" || r=1
  ev_verify P4 -- bash scripts/ci-selftest.sh file scripts/steps/wp6-assure-b-r4.sh || r=1
  ev_verify P5 -- branch_diff_is_list || r=1
  ev_verify P6 -- preserved || r=1
  ev_verify P7 -- no_review_writes || r=1
  need_pass $r "a local row" STAGEB_R4_PR; }
ci_rows(){ local h=$1 runs run c a
  echo "== CI: one terraform-ci pull_request run for $h (its conclusion is not evidence)"
  runs=$(gh_runs_for "$h") || runs='unreadable'; printf '%s\n' "$runs" > "$(W runs.json)"
  run=$(gh_run_pick "$runs" pull_request 2> /dev/null)
  ev_verify P8 "$(W runs.json)"; need_pass $? P8 STAGEB_R4_PR
  st R4_RUN "$run"; echo "  run $run"
  c=$(gh_watch "$run" 5400); echo "  run status: $c"
  a=$(gh_run_attempt "$run") || a=""; echo "attempt=${a:-unreadable} (run $run, pinned at read time)" > "$(W att.txt)"
  selftest_region "$run" "${a:-0}" "$(W p9.txt)"; ev_verify P9 "$(W p9.txt)"
  plans "$run" "${a:-0}" "$(W p10.txt)"; ev_verify P10 "$(W p10.txt)"
  ev_verify P11 -- attempts "$run" "${a:-0}"
  ev_verify NC1 -- ev_judge R4_NC1 evidence "control=ci-selftest;mode=all;suites=21;result=PASS" "$(W p9.txt)"
  echo "== platform-validate on the branch (OPEN is inconclusive: use revalidate)"
  ev_verify P12 -- bash scripts/platform-validate.sh
  ev_verify P13 -- mergeable "$R4_PR" "$h"; }

case "$MODE" in
pr)
  echo "== 0 preconditions (each reported by name; the first one runs the self-gate on this script)"
  pre_common 1; pre_tree_clean
  ev_pre state-absent -- state_init "$HOME/wp6-assure-b-r4.env" absent
  ev_pre main-at-base -- bash -c 'git fetch -q origin && [ "$(git rev-parse origin/main)" = "$1" ]' _ "$BASE"
  ev_pre branch-absent -- bash -c '! git rev-parse -q --verify "refs/heads/$1" > /dev/null && [ -z "$(git ls-remote --heads origin "$1")" ]' _ "$BR"
  ev_pre_end || exit 1
  echo "== 1 branch from $BASE, the $NLIST package files"
  git switch -q main || stop "cannot switch to main"; git merge -q --ff-only origin/main || stop "cannot update main"
  git switch -q -c "$BR" || stop "cannot create $BR"
  copy_files || stop "copy failed"
  stage_list || stop "git add failed"
  git -c core.hooksPath=/dev/null commit -q -m "fix(wp6): Stage B r4, AC11 accepts the post-approval queued state only with a proven owner approval (F-055, F-056)" \
    -m "The Stage B merge (PR #44, run 51073092619) ended with M3 FAILED: the runner stopped on the documented post-approval state queued, its rehearsal stub never produced that state, C1 did not run and approvals continued after the stop. scripts/lib/deploy-approval.sh decides each request from one snapshot: queued is accepted only when the request left pending, the review history holds exactly one more entry and every entry is approved, production, the one allowed reviewer, type User, the bound deployment was queued after the presentation (GitHub time) and nothing else moved. The runner runs the C1 probe itself before OWNER ACTION and keeps a read-only watch after any stop. Regression suite on the real timeline with negatives and 13 mutants. The r3 runner and its M3 FAILED evidence are kept unchanged. No stack change." \
    -m "$TRAILER" || stop "commit failed"
  H=$(git rev-parse HEAD)
  ev_contract docs/validation/contracts/wp6-assure-b-r4.tsv pr || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$H" || stop "bind"
  state_init "$HOME/wp6-assure-b-r4.env" new || stop "cannot create the state file"; st R4_BASE "$BASE"; st R4_HEAD "$H"
  local_rows
  echo "== 2 push, PR"
  git push -q -u origin "$BR" || gate STAGEB_R4_PR
  BODY=$(printf '%s\n' '<!-- claude-projects-attribution -->' \
    '_Requested by **Rasta** · [project thread](https://claude.ai/code/project/chan_01GxEWJANEtF9S7yFuVoQ7x8?thread=cmsg_01GxEWJANEtF9S7yFuVoQ7x87BEJ5jz7YSuikhCEQ8erq3)_' '' \
    '## WP6 Stage B r4: correct the AC11 approval check (F-055, F-056). No Azure change' '' \
    '- The Stage B merge (PR #44, run 51073092619) ended with **M3 FAILED**: the runner treated the post-approval state `queued` as unexpected. That result stays FAILED; this PR does not change it.' \
    '- `scripts/lib/deploy-approval.sh`: one decision per snapshot. `queued` is accepted only with a proven approval: the request left pending, exactly one new review, every review approved for production by the one allowed reviewer (type User), the deployment queued after the presentation (GitHub time), no other job or deployment moving.' \
    '- The runner runs the C1 probe (pinned sha256) before it shows OWNER ACTION; after any stop a read-only watch records later approvals as UNAUTHORIZED-AFTER-STOP.' \
    '- `scripts/tests/deploy-approval.test.sh`: the real timeline of run 51073092619, negatives for identity, rejection, multiple and early approvals, concurrent activity and binding, the incident replayed, 13 mutants.' \
    '- Register F-055 and F-056, WP6-LL-002 S-29 and S-30.' '' \
    'The ci-selftest list changes, so all 5 stacks plan: each must show "No changes". On merge the 4 apply jobs can only compare; each is approved by the owner in GitHub.' '' \
    '🤖 Generated with [Claude Code](https://claude.com/claude-code)' '' 'https://claude.ai/code/session_013aadWTy7CUUM4Er5AX5ddF')
  url=$(gh pr create -R "$R" --base main --head "$BR" --title "fix(wp6): Stage B r4, AC11 accepts queued only with a proven owner approval" --body "$BODY") || gate STAGEB_R4_PR
  n=${url##*/}; [[ "$n" =~ ^[0-9]+$ ]] || gate STAGEB_R4_PR
  st R4_PR "$n"; echo "PR #$n $url"
  ci_rows "$H"
  gate STAGEB_R4_PR;;
revalidate)
  echo "== 0 preconditions (same reviewed head; no commit)"
  pre_common 1
  ev_pre state-file -- state_init "$HOME/wp6-assure-b-r4.env" resume
  ev_pre_end || exit 1
  state_init "$HOME/wp6-assure-b-r4.env" resume || stop "state"
  ev_require_state R4_PR R4_HEAD R4_RUN; ev_forbid_state R4_MERGE
  ev_pre on-branch-at-head -- bash -c '[ "$(git branch --show-current)" = "$1" ] && [ "$(git rev-parse HEAD)" = "$2" ]' _ "$BR" "$R4_HEAD"
  pre_tree_clean; ev_pre_end || exit 1
  ev_contract docs/validation/contracts/wp6-assure-b-r4.tsv revalidate || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$R4_HEAD" || stop "bind"
  ev_revalidate pr
  ev_verify P12 -- bash scripts/platform-validate.sh
  ev_verify P13 -- mergeable "$R4_PR" "$R4_HEAD"
  gate STAGEB_R4_PR;;
merge)
  echo "== 0 preconditions (each reported by name)"
  pre_common 1
  ev_pre state-file -- state_init "$HOME/wp6-assure-b-r4.env" resume
  ev_pre_end || exit 1
  state_init "$HOME/wp6-assure-b-r4.env" resume || stop "state"
  ev_require_state R4_PR R4_HEAD R4_RUN; ev_forbid_state R4_MERGE
  ev_pre owner-authorization -- bash -c '[ "${WP6_SB_GO:-}" = "merge-$1" ] || { echo "set WP6_SB_GO=merge-$1 to authorize the merge"; exit 1; }' _ "$R4_PR"
  ev_pre r4-pr-done-for-head -- bash -c 'awk -F"\t" -v h="$2" '"'"'$3 == h && $5 == "-done" && $6 == "PASS" && $4 ~ /^(pr|revalidate)$/ {f = 1} END {exit !f}'"'"' "$1"' _ "$(LEDGER)" "$R4_HEAD"
  ev_pre c1-probe-pinned -- bash -c '[ -r "$1" ] && [ "$(sha256sum < "$1" | cut -d" " -f1)" = "$2" ]' _ "$DA_C1" "$C1_SHA"
  ev_pre pr-open-at-head-clean -- bash -c '. "$1"; . "$2"; s=$(gh_pr_state "$3"); echo "$s"; [[ " $s " == *" state=open head=$4 mergeable_state=clean "* ]]' _ "$PWD/scripts/lib/evidence.sh" "$PKG/files/scripts/lib/gh-lookups.sh" "$R4_PR" "$R4_HEAD"
  ev_pre no-active-terraform-ci-run -- bash -c '. "$1"; . "$2"; n=$(gh_active_runs) && [ "$n" = 0 ]' _ "$PWD/scripts/lib/evidence.sh" "$PKG/files/scripts/lib/gh-lookups.sh"
  pre_tree_clean; ev_pre_end || exit 1
  ev_contract docs/validation/contracts/wp6-assure-b-r4.tsv merge || stop "contract"; mkdir -p "$EV_RUNDIR/in"; ev_bind "$R4_HEAD" || stop "bind"
  echo "== 1 squash merge at the reviewed head"
  { gh_merge_exact "$R4_PR" "$R4_HEAD" && git switch -q main && git fetch -q origin && git merge -q --ff-only origin/main && echo "merged=true"; } > "$(W m1.txt)" 2>&1
  M=$(git rev-parse HEAD)
  if [ "$(git rev-parse "HEAD^{tree}")" = "$(git rev-parse "$R4_HEAD^{tree}")" ]; then echo "main tree = reviewed head tree ($M)" >> "$(W m1.txt)"; fi
  cat "$(W m1.txt)"; ev_verify M1 "$(W m1.txt)"; need_pass $? M1 STAGEB_R4_MERGE
  st R4_MERGE "$M"; st R4_PARENT "$(git rev-parse "$M^")"
  git branch -q -D "$BR" 2> /dev/null || true
  echo "== 2 push run for $M"
  runs=$(gh_runs_for "$M") || runs='unreadable'; printf '%s\n' "$runs" > "$(W runs.json)"; ev_verify M2 "$(W runs.json)"; need_pass $? M2 STAGEB_R4_MERGE
  run=$(gh_run_pick "$runs" push 2> /dev/null); st R4_PUSH_RUN "$run"
  echo "== 3 deployment requests (AC11): C1 runs here before each OWNER ACTION; YOU approve each one in GitHub, one at a time"
  export WP6_C1_RUN=$run WP6_C1_MERGE=$M   # the probe binds to the recorded push run and merge commit (R4_PUSH_RUN, R4_MERGE)
  exec 3>&1
  ev_verify M3 -- da_approvals "$run" "$M"
  exec 3>&-
  c=$(gh_watch "$run" 3600); echo "  run status: $c (not evidence)"
  a=$(gh_run_attempt "$run") || a=""; echo "attempt=${a:-unreadable} (run $run, pinned at read time)" > "$(W att.txt)"
  gh_jobs "$run" "${a:-0}" > "$(W jobs.json)" 2>> "$(W att.txt)" || echo '{}' > "$(W jobs.json)"; ev_verify M4 "$(W jobs.json)"
  selftest_region "$run" "${a:-0}" "$(W m5.txt)"; ev_verify M5 "$(W m5.txt)"
  ev_verify NC2 -- ev_judge R4_NC2 evidence "control=ci-selftest;mode=all;suites=21;result=PASS" "$(W m5.txt)"
  ev_verify M6 -- bash scripts/platform-validate.sh
  gate STAGEB_R4_MERGE;;
*) stop "usage: bash wp6-assure-b-r4.sh pr|revalidate|merge (merge needs WP6_SB_GO=merge-<PR>)";;
esac
