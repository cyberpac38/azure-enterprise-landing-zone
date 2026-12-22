# shellcheck shell=bash
# Evidence contracts and the shared completion gate (engineering assurance Stage A, ADR-0006, register F-051).
# A step is DONE only when every row of its reviewed, machine-readable contract has been verified from evidence that the
# step retrieved itself. A successful CI job is never evidence that a control proved anything. Outcomes:
#   PASS            the evidence shows the criterion holds.
#   FAIL            the evidence shows it does not. FAIL stays FAIL.
#   OPEN            the evidence is missing, unreadable, ambiguous (0 or more than 1 record), stale or unresolvable.
#   NOT_APPLICABLE  only through a reviewed rule in docs/validation/applicability.tsv, and never on a mandatory row.
# Contract file (docs/validation/contracts/*.tsv), header: id mode kind need spec criterion
#   mode   comma list of the script modes the row belongs to
#   kind   cmd | validator | negative_control | run_bind | evidence | log_region | list_empty | job_steps | job_conclusion
#   need   mandatory | if:<rule in applicability.tsv>
#   spec   key=value pairs separated by ';'. A value "@KEY" is read from the shell variable KEY (the step state);
#          an unset KEY makes the row OPEN. scripts/evidence-lint.sh E4 checks every contract.
# Functions (the only ones a step script uses; scripts/evidence-lint.sh enforces it for new step scripts):
#   ev_contract FILE MODE      load and check the contract; start a new run directory (never reused) and the ledger
#   ev_bind HEAD               the 40-character commit every later record is bound to
#   ev_pre NAME -- CMD...      one precondition, reported by name with its observed output; ev_pre_eq NAME GOT WANT;
#   ev_require_state KEY...    ev_forbid_state KEY...; ev_pre_end stops after ALL preconditions were reported
#   ev_verify ID -- CMD...     run CMD, keep its masked output and exit code as the row's artifact, evaluate, record
#   ev_verify ID FILE          keep FILE (a log, a region, an API answer) as the row's artifact, evaluate, record
#   ev_done NAME               re-evaluate EVERY row of the mode from its kept artifact (never from the recorded outcome);
#                              all PASS: prints NAME_DONE, exit 0; any FAIL: NAME_FAILED, exit 1; else NAME_OPEN, exit 2
#   ev_emit CONTROL k=v...     one "EVIDENCE <control> k=v ..." record line (comparison controls and lints)
#   ev_transcript SCRIPT MODE  a new transcript path for this run; an earlier transcript is never overwritten
#   ev_revalidate MODES        list the rows an earlier run of MODES recorded for the bound head (revalidate mode)
#   ev_list_empty LABEL        parse "LABEL: [ ... ]" from stdin: EMPTY, NONEMPTY:<items>, ABSENT or AMBIGUOUS
#   ev_eval KIND SPEC ARTIFACT pure evaluation of one artifact (used by ev_verify, ev_done and the verify script)
#   ev_judge TOKEN KIND SPEC FILE [HEAD]  one-row judgment for negative/positive controls; its token line is suffixed
#                              "(one-row judgment, not a completion)" and can never stand for a step's completion
# Files: $HOME/lz-evidence/<script>/ledger.tsv (append-only), runs/<run>/<id>.<n>.out|.rc (made read-only by ev_done),
#   transcripts/<mode>-<run>.txt. EV_HOME replaces $HOME (tests, and the owner's V5 copy). Artifact text is masked for
#   GUIDs, emails and phone numbers before it is written. Lines marked "# @Mn" are the targets of the mutation tests in
#   scripts/tests/evidence.test.sh: a change that removes what they check makes that test fail.
# Self-gate (Stage B, B-4a): the first precondition or contract call of a running script ($0, a .sh file outside
#   scripts/tests/) runs "scripts/ci-selftest.sh file $0" (bash -n, the pinned ShellCheck, L-ATT, email scan) once per
#   process. FAIL or OPEN (ShellCheck missing or not the pinned version) is a failed precondition and ev_contract refuses,
#   so the script stops before it changes anything. A script that never calls the library is not gated: evidence-lint
#   (CI) requires every new step script to call ev_contract.
# Limits: the gate judges what the contract asks for; a weak contract is caught by review and evidence-lint E4, not here.
EV_ROOT=${EV_ROOT:-.}
EV_CONTRACT=""; EV_MODE=""; EV_HEAD=""; EV_SCRIPT=${EV_SCRIPT:-}; EV_DIR=""; EV_RUNDIR=""; EV_LEDGER=""
_EV_PRE_FAILS=0
_EV_HDR=$'id\tmode\tkind\tneed\tspec\tcriterion'
_EV_KINDS=" cmd validator negative_control run_bind evidence log_region list_empty job_steps job_conclusion "

ev_conf(){ # KEY: its value in docs/validation/assurance.conf (parsed, never executed)
  local f="$EV_ROOT/docs/validation/assurance.conf" l
  [ -f "$f" ] || return 1
  while IFS= read -r l || [ -n "$l" ]; do case "$l" in "$1="*) printf '%s' "${l#*=}"; return 0;; esac; done < "$f"
  return 1; }
# the one email pattern: ev_mask masks it, scripts/ci-selftest.sh refuses it in tracked files (Stage B, B-4)
EV_EMAIL_RE='[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
ev_mask(){ sed -uE "s/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/$EV_EMAIL_RE/<email>/g; s/\\+[0-9][0-9 ().-]{8,18}[0-9]/<phone>/g"; }
_EV_GATE_RC=${_EV_GATE_RC:-}   # kept when the library is sourced again in the same process (the gate ran once)
_ev_self_gate(){ # once per process: the running script ($0) must pass scripts/ci-selftest.sh file (B-4a). 0 PASS, 1 FAIL, 2 OPEN
  local g out
  [ -z "$_EV_GATE_RC" ] || return "$_EV_GATE_RC"
  case "$0" in *.sh) ;; *) return 0;; esac
  case "/$0" in */scripts/tests/*) return 0;; esac
  g=$EV_ROOT/scripts/ci-selftest.sh
  if [ ! -f "$g" ]; then out="OPEN  ci-selftest: $g missing"; _EV_GATE_RC=2
  else out=$(bash "$g" file "$0" < /dev/null 2>&1); _EV_GATE_RC=$?; case "$_EV_GATE_RC" in 0|1) ;; *) _EV_GATE_RC=2;; esac; fi
  printf '%s\n' "$out" | grep -E '^(PASS|FAIL|OPEN) |^EVIDENCE ci-selftest ' | sed 's/^/  self-gate: /'
  return "$_EV_GATE_RC"; }
_ev_gate_pre(){ local r; [ -n "$_EV_GATE_RC" ] && return 0; _ev_self_gate; r=$?
  case "$r" in 0) printf '  ok    pre self-gate (%s)\n' "$0";; 1) _EV_PRE_FAILS=$((_EV_PRE_FAILS + 1)); printf '  FAIL  pre self-gate: %s FAILED scripts/ci-selftest.sh file\n' "$0";;
    *) _EV_PRE_FAILS=$((_EV_PRE_FAILS + 1)); printf '  FAIL  pre self-gate: %s OPEN (ShellCheck missing or not the pinned version, or the gate unreadable)\n' "$0";; esac; }
_ev_base(){ printf '%s/%s' "${EV_HOME:-$HOME}" "$(ev_conf LZ_EVIDENCE_DIR || echo lz-evidence)"; }
_ev_clean(){ printf '%s' "$1" | tr '\t\n' '  ' | cut -c1-400; }

ev_emit(){ # CONTROL k=v ...: values hold no spaces; an empty value is written as "unset"
  local c=${1:-} kv out; shift || true
  [[ "$c" =~ ^[a-z][a-z0-9-]*$ ]] || { echo "EVIDENCE invalid-control result=FAIL"; return 1; }
  out="EVIDENCE $c"
  for kv in "$@"; do
    [[ "$kv" =~ ^[a-z][a-z0-9_]*=[^[:space:]]*$ ]] || { echo "EVIDENCE $c invalid-field=$(_ev_clean "${kv%%=*}" | tr ' ' '_') result=FAIL"; return 1; }
    [ -n "${kv#*=}" ] || kv="${kv%%=*}=unset"
    out="$out $kv"; done
  printf '%s\n' "$out"; }

ev_transcript(){ # SCRIPT MODE: prints a new file path for this run's transcript (one file per run, never reused)
  local n=${1:-} m=${2:-} d f
  [[ "$n" =~ ^[a-z0-9][a-z0-9.-]*$ ]] && [[ "$m" =~ ^[a-z0-9][a-z0-9-]*$ ]] || { echo "ev_transcript: bad name or mode" >&2; return 1; }
  EV_RUN=${EV_RUN:-$(date -u +%Y%m%dT%H%M%SZ)-${BASHPID:-$$}}; export EV_RUN
  d=$(_ev_base)/$n/transcripts; mkdir -p "$d" || return 1
  f=$d/$m-$EV_RUN.txt; ( set -C; : > "$f" ) 2> /dev/null || { echo "ev_transcript: $f exists; a transcript is never overwritten" >&2; return 1; } # @M10
  ln -sfn "$(basename "$f")" "$d/$m-latest.txt" 2> /dev/null || true
  printf '%s\n' "$f"; }

# ---- preconditions: every one is reported by name with what was observed; ev_pre_end stops after all of them
ev_pre(){ # NAME -- CMD...
  local name=${1:-} out rc; shift; [ "${1:-}" = -- ] && shift
  _ev_gate_pre
  out=$( ( "$@" ) 2>&1 ); rc=$?
  if [ "$rc" = 0 ]; then printf '  ok    pre %s\n' "$name"; return 0; fi
  _EV_PRE_FAILS=$((_EV_PRE_FAILS + 1)); printf '  FAIL  pre %s: exit %s%s\n' "$name" "$rc" "${out:+; observed: $(_ev_clean "$out")}" # @M11
  return 1; }
ev_pre_eq(){ # NAME OBSERVED EXPECTED
  _ev_gate_pre
  if [ "${2-}" = "${3-}" ]; then printf '  ok    pre %s (%s)\n' "$1" "$2"; return 0; fi
  _EV_PRE_FAILS=$((_EV_PRE_FAILS + 1)); printf '  FAIL  pre %s: observed [%s], expected [%s]\n' "$1" "$(_ev_clean "${2-}")" "$(_ev_clean "${3-}")"; return 1; }
ev_require_state(){ local k; _ev_gate_pre; for k in "$@"; do if [ -n "${!k:-}" ]; then printf '  ok    pre state %s present\n' "$k"
  else _EV_PRE_FAILS=$((_EV_PRE_FAILS + 1)); printf '  FAIL  pre state %s: missing\n' "$k"; fi; done; }
ev_forbid_state(){ local k; _ev_gate_pre; for k in "$@"; do if [ -z "${!k:-}" ]; then printf '  ok    pre state %s absent\n' "$k"
  else _EV_PRE_FAILS=$((_EV_PRE_FAILS + 1)); printf '  FAIL  pre state %s: already set (%s)\n' "$k" "$(_ev_clean "${!k}")"; fi; done; }
ev_pre_end(){ [ "$_EV_PRE_FAILS" = 0 ] && return 0
  echo "STOP: $_EV_PRE_FAILS precondition(s) failed, each listed above by name; nothing was changed"; return 1; }

# ---- contract, binding, ledger
_ev_rows(){ # FILE MODE: the rows whose mode list holds MODE
  awk -F'\t' -v m="$2" 'NR > 1 && NF { n = split($2, a, ","); for (i = 1; i <= n; i++) if (a[i] == m) { print; next } }' "$1"; }
_ev_ledger(){ # ID OUTCOME ARTIFACT SHA DETAIL
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%s)" "${EV_RUN:-?}" "${EV_HEAD:--}" "$EV_MODE" "$1" "$2" "$3" "$4" "$(_ev_clean "$5")" >> "$EV_LEDGER"; }
ev_contract(){ # FILE MODE
  local f=${1:-} m=${2:-} bad
  _ev_self_gate >&2 || { echo "ev_contract: self-gate $( [ "$_EV_GATE_RC" = 1 ] && echo FAILED || echo OPEN ) for $0 (scripts/ci-selftest.sh file); nothing recorded" >&2; return 1; } # @M12
  [ -f "$f" ] || { echo "ev_contract: contract $f missing" >&2; return 1; }
  [ "$(head -1 "$f")" = "$_EV_HDR" ] || { echo "ev_contract: $f header is not: id mode kind need spec criterion" >&2; return 1; }
  [[ "$m" =~ ^[a-z0-9][a-z0-9-]*$ ]] || { echo "ev_contract: bad mode '$m'" >&2; return 1; }
  [ -n "$(_ev_rows "$f" "$m")" ] || { echo "ev_contract: $f has no rows for mode $m (a mode without a contract cannot finish)" >&2; return 1; }
  bad=$(awk -F'\t' -v k="$_EV_KINDS" 'NR > 1 && NF && (index(k, " " $3 " ") == 0 || ($4 != "mandatory" && $4 !~ /^if:[a-z0-9-]+$/) || NF != 6 || $1 == "" || $2 == "" || $5 == "" || $6 == "") {print $1}' "$f" | paste -sd' ')
  [ -z "$bad" ] || { echo "ev_contract: $f rows with unknown kind, bad need, or not 6 non-empty columns: $bad" >&2; return 1; }
  EV_CONTRACT=$f; EV_MODE=$m; EV_SCRIPT=${EV_SCRIPT:-$(basename "$0" .sh)}
  EV_RUN=${EV_RUN:-$(date -u +%Y%m%dT%H%M%SZ)-${BASHPID:-$$}}; export EV_RUN
  [[ "$EV_RUN" =~ ^[0-9]{8}T[0-9]{6}Z-[0-9]+$ ]] || { echo "ev_contract: bad run id" >&2; return 1; }
  EV_DIR=$(_ev_base)/$EV_SCRIPT; EV_RUNDIR=$EV_DIR/runs/$EV_RUN; EV_LEDGER=$EV_DIR/ledger.tsv
  mkdir -p "$EV_DIR/runs" || return 1
  mkdir "$EV_RUNDIR" 2> /dev/null || { echo "ev_contract: run directory $EV_RUNDIR exists (a run is never reused)" >&2; return 1; }
  [ -f "$EV_LEDGER" ] || printf 'ts\trun\thead\tmode\tid\toutcome\tartifact\tsha256\tdetail\n' > "$EV_LEDGER"
  _ev_ledger "-contract" INFO - - "file=$f sha256=$(sha256sum < "$f" | cut -c1-64) mode=$m"; }
ev_bind(){ [[ "${1:-}" =~ ^[0-9a-f]{40}$ ]] || { echo "ev_bind: '${1:-}' is not a 40-character commit" >&2; return 1; }
  EV_HEAD=$1; _ev_ledger "-bind" INFO - - "head=$1"; }

# ---- evaluation (pure: artifact in, "OUTCOME detail" out)
_ev_spec(){ # SPEC: "key<TAB>value" lines with @KEY resolved; "UNRESOLVED<TAB>KEY" for an unset one
  local -a parts; local kv k v n
  IFS=';' read -ra parts <<<"$1"
  for kv in "${parts[@]}"; do [ -n "$kv" ] || continue; k=${kv%%=*}; v=${kv#*=}
    if [[ "$v" == @* ]]; then n=${v#@}; v=""; [[ "$n" =~ ^[A-Z][A-Z0-9_]*$ ]] && v=${!n:-}
      [ -n "$v" ] || { printf 'UNRESOLVED\t%s\n' "$n"; continue; }; fi
    printf '%s\t%s\n' "$k" "$v"; done; }
_ev_get(){ awk -F'\t' -v k="$1" '$1 == k {print $2; exit}' <<<"$2"; }
_ev_all(){ awk -F'\t' -v k="$1" '$1 == k {print $2}' <<<"$2"; }
ev_list_empty(){ # LABEL (stdin: log text)
  local label=$1 lines n rest inner
  lines=$(grep -F -- "$label: [" || true); n=$(grep -c . <<<"$lines")
  [ "$n" -gt 0 ] || { echo ABSENT; return 0; } # @M9
  [ "$n" = 1 ] || { echo AMBIGUOUS; return 0; }
  rest=${lines#*"$label: ["}; [[ "$rest" == *"]"* ]] || { echo ABSENT; return 0; }
  inner=${rest%%]*}; inner=${inner//[[:space:]]/}
  if [ -z "$inner" ]; then echo EMPTY; else echo "NONEMPTY:${rest%%]*}"; fi; }
_ev_records(){ grep -E "(^|[[:space:]])EVIDENCE $1( |\$)" "$2" | sed -E "s/^.*EVIDENCE $1 ?//"; }
_ev_field(){ tr ' ' '\n' <<<"$2" | awk -v k="$1" 'index($0, k "=") == 1 {print substr($0, length(k) + 2); exit}'; }
_ev_evidence(){ # SPEC-lines ART
  local s=$1 a=$2 ctl recs n r res base head k v got worst=PASS d="" o
  for ctl in $(_ev_get control "$s" | tr ',' ' '); do
    recs=$(_ev_records "$ctl" "$a"); n=$(grep -c . <<<"$recs")
    if [ "$n" = 0 ]; then o="OPEN $ctl: no EVIDENCE record"
    elif [ "$n" -gt 1 ]; then o="OPEN $ctl: $n records (ambiguous)" # @M4
    else r=$recs; res=$(_ev_field result "$r"); o=""
      if [[ " $r " == *" invalid-field="* ]]; then o="FAIL $ctl: malformed record"
      elif [ "$res" = FAIL ]; then o="FAIL $ctl: the control reported FAIL"
      elif [ "$res" != PASS ] && [ "$res" != NOT_APPLICABLE ]; then o="OPEN $ctl: result=${res:-missing}"; fi
      if [ -z "$o" ] && [ "$res" = PASS ]; then base=$(_ev_field base "$r"); head=$(_ev_field head "$r")
        if [ -n "$base$head" ]; then
          { [[ "$base" =~ ^[0-9a-f]{40}$ ]] && [[ "$head" =~ ^[0-9a-f]{40}$ ]]; } || o="FAIL $ctl: base/head not full commits"
          [ -z "$o" ] && [ "$base" = "$head" ] && o="FAIL $ctl: base = head (self-comparison)"; fi; fi
      if [ -z "$o" ]; then
        while IFS=$'\037' read -r k v; do [ -n "$k" ] || continue
          # a NOT_APPLICABLE record is still compared on its identity (base, head); its event is the rule's business
          [ "$res" = NOT_APPLICABLE ] && [ "$k" != base ] && [ "$k" != head ] && continue
          case "$k" in control|result) continue;; "$ctl".*) k=${k#"$ctl".};; *.*) continue;; esac
          got=$(_ev_field "$k" "$r")
          if [ -z "$got" ]; then o="FAIL $ctl: record has no $k"; break; fi
          if [ "$v" = '>0' ]; then { [[ "$got" =~ ^[0-9]+$ ]] && [ "$got" -gt 0 ]; } || { o="FAIL $ctl: $k=$got (want > 0)"; break; }
          elif [ "$got" != "$v" ]; then o="FAIL $ctl: $k=$got (want $v)"; break; fi # @M1
        done <<<"${s//$'\t'/$'\037'}"; fi
      if [ -z "$o" ] && [ "$res" = NOT_APPLICABLE ]; then o="NOT_APPLICABLE $ctl: $(cut -c1-200 <<<"$r")"; fi
      [ -n "$o" ] || o="PASS $ctl: $(cut -c1-200 <<<"$r")"; fi
    d="$d${d:+; }${o#* }"
    case "${o%% *}" in FAIL) worst=FAIL;; OPEN) [ "$worst" = FAIL ] || worst=OPEN;; NOT_APPLICABLE) [ "$worst" = PASS ] && worst=NOT_APPLICABLE;; esac
  done
  [ -n "$d" ] || { echo "OPEN spec names no control"; return; }
  echo "$worst $d"; }
_ev_jobs(){ # SPEC-lines ART kind
  local s=$1 a=$2 re want nj notc bad="" k v
  jq -e '.jobs | type == "array"' "$a" > /dev/null 2>&1 || { echo "OPEN jobs answer unreadable"; return; }
  re=$(_ev_get job "$s"); want=$(_ev_get jobs "$s")
  nj=$(jq --arg r "$re" '[.jobs[] | select(.name | test($r))] | length' "$a")
  notc=$(jq --arg r "$re" '[.jobs[] | select((.name | test($r)) and .status != "completed")] | length' "$a")
  [ "$notc" = 0 ] || { echo "OPEN $notc matching jobs not completed"; return; }
  [ "$nj" -gt 0 ] || { echo "OPEN no job matches /$re/"; return; }
  [ -z "$want" ] || [ "$nj" = "$want" ] || { echo "FAIL $nj jobs match /$re/ (want $want)"; return; }
  v=$(_ev_get conclusion "$s")
  [ -z "$v" ] || bad=$(jq -r --arg r "$re" --arg c "$v" '.jobs[] | select((.name | test($r)) and .conclusion != $c) | "\(.name)=\(.conclusion) "' "$a" | paste -sd' ')
  if [ "$3" != job_conclusion ]; then
    while IFS=$'\037' read -r k v; do [[ "$k" == step:* ]] || continue
      bad="$bad$(jq -r --arg r "$re" --arg n "${k#step:}" --arg c "$v" '.jobs[] | select(.name | test($r)) | . as $j | ([.steps[]? | select(.name == $n)] | if length != 1 then "\($j.name): step [\($n)] found \(length) times " elif .[0].conclusion != $c then "\($j.name): [\($n)]=\(.[0].conclusion) (want \($c)) " else empty end)' "$a")"
    done <<<"${s//$'\t'/$'\037'}"; fi
  [ -z "$bad" ] && echo "PASS $nj jobs match /$re/" || echo "FAIL $(_ev_clean "$bad")"; }
ev_eval(){ # KIND SPEC ARTIFACT-PREFIX
  local kind=$1 s a=$3 u rc want t res n w
  s=$(_ev_spec "$2"); u=$(_ev_all UNRESOLVED "$s" | paste -sd' ')
  [ -z "$u" ] || { echo "OPEN unresolved state value(s): $u"; return; }
  [ -f "$a.out" ] || { echo "OPEN no artifact (evidence missing or unreadable)"; return; }
  rc=$(cat "$a.rc" 2> /dev/null); [[ "$rc" =~ ^[0-9]+$ ]] || { echo "OPEN artifact has no exit code"; return; }
  case "$kind" in
  cmd)
    want=$(_ev_get rc "$s")
    if [ "$rc" != "${want:-0}" ]; then [ "$rc" = 2 ] && { echo "OPEN exit 2 (the command reported it could not decide)"; return; }; echo "FAIL exit $rc (want ${want:-0})"; return; fi
    while IFS= read -r t; do [ -n "$t" ] || continue; grep -qF -- "$t" "$a.out" || { echo "FAIL missing: $t"; return; }; done < <(_ev_all has "$s")
    while IFS= read -r t; do [ -n "$t" ] || continue; grep -qF -- "$t" "$a.out" && { echo "FAIL present: $t"; return; }; done < <(_ev_all not "$s")
    echo "PASS exit $rc; $(_ev_all has "$s" | grep -c .) required texts present";;
  validator)
    res=$(grep -E '^RESULT: (PASS|FAIL|OPEN)' "$a.out" | tail -1 | cut -d' ' -f2)
    case "$rc" in 1) echo "FAIL validator exit 1 (RESULT ${res:-none})"; return;; 0) ;; *) echo "OPEN validator exit $rc (RESULT ${res:-none})"; return;; esac
    [ "$res" = PASS ] || { echo "OPEN exit 0 without RESULT: PASS (${res:-no RESULT line})"; return; }
    n=$(grep -cE '^ *(FAIL|OPEN) ' "$a.out"); [ "$n" = 0 ] || { echo "FAIL RESULT: PASS beside $n FAIL/OPEN lines"; return; }
    for t in $(_ev_get ids "$s" | tr ',' ' '); do grep -qE "^ *PASS  $t " "$a.out" || { echo "OPEN required check $t has no PASS line (not run or not readable)"; return; }; done
    echo "PASS RESULT: PASS, $(grep -cE '^ *PASS ' "$a.out") PASS lines";;
  negative_control)
    t=$(_ev_get token "$s"); w=$(_ev_get expect "$s")
    grep -qE "^${t}_DONE( |\$)" "$a.out" && { echo "FAIL ${t}_DONE: the negative control passed"; return; }
    case "$w:$rc" in FAILED:1|OPEN:2) grep -qE "^${t}_$w( |\$)" "$a.out" && { echo "PASS ${t}_$w as designed (exit $rc)"; return; };; esac
    echo "OPEN expected ${t}_$w, got exit $rc: $(_ev_clean "$(grep -E "^${t}_" "$a.out" | head -1)")";;
  run_bind)
    jq -e 'type == "array"' "$a.out" > /dev/null 2>&1 || { echo "OPEN run list unreadable"; return; }
    n=$(jq length "$a.out"); [ "$n" = 1 ] || { echo "OPEN $n runs for the head (need exactly 1)"; return; }
    t=$(jq -r '.[0] | "\(.id) \(.event) \(.head_sha) \(.path)"' "$a.out")
    read -r rc res n w <<<"$t"
    [ "$res" = "$(_ev_get event "$s")" ] || { echo "FAIL run $rc event=$res (want $(_ev_get event "$s"))"; return; }
    [ "$n" = "$(_ev_get head "$s")" ] || { echo "FAIL run $rc head=$n (want $(_ev_get head "$s"))"; return; } # @M5
    [ -z "$(_ev_get workflow "$s")" ] || [ "$w" = "$(_ev_get workflow "$s")" ] || { echo "FAIL run $rc workflow=$w"; return; }
    echo "PASS run $rc ($res, $n)";;
  evidence) _ev_evidence "$s" "$a.out";;
  log_region)
    local p c ab secs ns=0 bad="" sec cnt
    p=$(_ev_get prefix "$s"); c=$(_ev_get count "$s"); ab=$(_ev_get absent "$s"); secs=$(_ev_get sections "$s")
    [ -s "$a.out" ] || { echo "OPEN empty region"; return; }
    grep -q '^::ev-unreadable ' "$a.out" && { echo "OPEN $(grep '^::ev-unreadable ' "$a.out" | head -1)"; return; }
    while IFS=$'\037' read -r sec cnt n; do ns=$((ns + 1))
      [ "$cnt" = "${c:-1}" ] || bad="$bad $sec:$cnt"; [ -z "$ab" ] || [ "$n" = 0 ] || bad="$bad $sec:absent-text"
    done < <(awk -v p="$p" -v ab="$ab" 'BEGIN { s = "-"; c = 0; x = 0; seen = 0 }
      /^::ev-section / { if (seen) print s "\037" c "\037" x; s = $2; c = 0; x = 0; seen = 1; next }
      { seen = 1; if (index($0, p) == 1) c++; if (ab != "" && index($0, ab) == 1) x++ }
      END { if (seen) print s "\037" c "\037" x }' "$a.out")
    [ -z "$secs" ] || [ "$ns" = "$secs" ] || { echo "FAIL $ns sections (want $secs)"; return; }
    [ -z "$bad" ] && echo "PASS $ns section(s): [$p] x${c:-1}" || echo "FAIL [$p] count:$bad";;
  list_empty)
    t=$(ev_list_empty "$(_ev_get label "$s")" < "$a.out")
    case "$t" in EMPTY) echo "PASS $(_ev_get label "$s"): [ ]";; NONEMPTY:*) echo "FAIL $(_ev_get label "$s"): [${t#NONEMPTY:}]";; *) echo "OPEN $(_ev_get label "$s"): $t";; esac;;
  job_steps|job_conclusion) _ev_jobs "$s" "$a.out" "$kind";;
  *) echo "FAIL unknown kind $kind";;
  esac; }

# ---- recording and the completion gate
ev_verify(){ # ID -- CMD... | ID FILE
  local id=${1:-} row kind need spec crit art n=1 o sha
  shift
  [ -n "$EV_CONTRACT" ] || { echo "ev_verify: no contract (ev_contract)" >&2; return 4; }
  [ -n "$EV_HEAD" ] || { echo "ev_verify: no bound head (ev_bind)" >&2; return 4; }
  row=$(_ev_rows "$EV_CONTRACT" "$EV_MODE" | awk -F'\t' -v i="$id" '$1 == i')
  [ -n "$row" ] || { echo "ev_verify: no row $id for mode $EV_MODE in $EV_CONTRACT" >&2; return 4; }
  IFS=$'\037' read -r _ _ kind need spec crit <<<"${row//$'\t'/$'\037'}"
  while [ -e "$EV_RUNDIR/$id.$n.out" ] || [ -e "$EV_RUNDIR/$id.$n.rc" ]; do n=$((n + 1)); done
  art=$EV_RUNDIR/$id.$n
  if [ "${1:-}" = -- ]; then shift
    ( set +e; "$@" ) < /dev/null 2>&1 | ev_mask > "$art.out"; echo "${PIPESTATUS[0]}" > "$art.rc"
  elif [ -n "${1:-}" ] && [ -r "$1" ]; then ev_mask < "$1" > "$art.out" && echo 0 > "$art.rc"
  fi
  if [ -f "$art.out" ]; then chmod a-w "$art.out" "$art.rc"; sha=$(cat "$art.out" "$art.rc" | sha256sum | cut -c1-64); else art=-; sha=-; fi
  o=$(ev_eval "$kind" "$spec" "$art")
  _ev_ledger "$id" "${o%% *}" "$art" "$sha" "${o#* }"
  printf '  %-14s %s  %s [%s]\n' "${o%% *}" "$id" "$crit" "${o#* }"
  case "${o%% *}" in PASS) return 0;; FAIL) return 1;; NOT_APPLICABLE) return 3;; *) return 2;; esac; }
_ev_rule_holds(){ # RULE KIND ART: the reviewed applicability rule exists for KIND and its condition holds on the artifact
  local f r k c cond kv rec
  f="$EV_ROOT/$(ev_conf LZ_APPLICABILITY || echo docs/validation/applicability.tsv)"
  r=$(awk -F'\t' -v r="$1" 'NR > 1 && $1 == r' "$f" 2> /dev/null); [ -n "$r" ] || return 1
  IFS=$'\037' read -r _ k c cond _ <<<"${r//$'\t'/$'\037'}"; [ "$k" = "$2" ] && [ -f "$3.out" ] || return 1
  rec=$(_ev_records "$c" "$3.out"); [ "$(grep -c . <<<"$rec")" = 1 ] || return 1
  for kv in ${cond//;/ }; do [ "$(_ev_field "${kv%%=*}" "$rec")" = "${kv#*=}" ] || return 1; done; }
ev_done(){ # NAME
  local name=${1:-} id modes kind need spec crit e ts art sha o worst=PASS nrow=0 now maxage
  [[ "$name" =~ ^[A-Z][A-Z0-9_]*$ ]] || { echo "ev_done: bad name" >&2; return 4; }
  if [ -z "$EV_CONTRACT" ] || [ -z "$EV_HEAD" ]; then echo "${name}_OPEN"; return 2; fi
  now=$(date -u +%s); maxage=$(ev_conf LZ_MAX_AGE_SECONDS || echo 86400)
  echo "== completion gate: $EV_CONTRACT, mode $EV_MODE, head $EV_HEAD (every row re-evaluated from its kept artifact)" # @M8
  while IFS=$'\037' read -r id modes kind need spec crit; do
    nrow=$((nrow + 1))
    e=$(awk -F'\t' -v i="$id" -v h="$EV_HEAD" -v ms=",$modes," 'NR > 1 && $5 == i && $3 == h && index(ms, "," $4 ",") > 0' "$EV_LEDGER" | tail -1)
    if [ -z "$e" ]; then o="OPEN no evidence recorded for this head"
    else IFS=$'\037' read -r ts _ _ _ _ _ art sha _ <<<"${e//$'\t'/$'\037'}"
      if [ $((now - ts)) -gt "$maxage" ]; then o="OPEN stale: recorded $((now - ts)) s ago (limit $maxage s)" # @M7
      elif [ "$art" != - ] && [ "$(cat "$art.out" "$art.rc" 2> /dev/null | sha256sum | cut -c1-64)" != "$sha" ]; then o="FAIL artifact changed or missing since it was recorded"
      else o=$(ev_eval "$kind" "$spec" "$art"); fi; fi # @M3
    if [ "$kind" = job_conclusion ] && [ "$need" = mandatory ]; then o="FAIL a job conclusion alone is not evidence"; fi
    if [ "${o%% *}" = NOT_APPLICABLE ] && { [ "$need" = mandatory ] || ! _ev_rule_holds "${need#if:}" "$kind" "$art"; }; then # @M6
      o="OPEN NOT_APPLICABLE counts only on a conditional row whose reviewed rule holds (${o#* })"; fi
    printf '  %-14s %s  %s [%s]\n' "${o%% *}" "$id" "$crit" "${o#* }"
    case "${o%% *}" in FAIL) worst=FAIL;; PASS|NOT_APPLICABLE) ;; *) [ "$worst" = FAIL ] || worst=OPEN;; esac # @M2
  done < <(_ev_rows "$EV_CONTRACT" "$EV_MODE" | tr '\t' '\037')   # \037: a tab IFS merges empty fields (S-7)
  [ "$nrow" -gt 0 ] || worst=OPEN
  _ev_ledger "-done" "$worst" - - "rows=$nrow name=$name"
  chmod -R a-w "$EV_RUNDIR" 2> /dev/null || true
  case "$worst" in
    PASS) echo "${name}_DONE"; return 0;;
    FAIL) echo "${name}_FAILED"; return 1;;
    *) echo "${name}_OPEN"; return 2;; esac; }
ev_judge(){ # TOKEN KIND SPEC FILE [HEAD]: judge FILE by ONE mandatory row (literal values) in a throwaway evidence home.
  # For negative and positive controls only. The token line always ends "(one-row judgment, not a completion)", so it can
  # never equal a step's completion line; a step completes only through ev_contract on a reviewed contract (lint E2).
  # Exit as ev_done (0 DONE, 1 FAILED, 2 OPEN); 3 when FILE is missing or empty (nothing was judged).
  local t=${1:-} k=${2:-} s=${3:-} f=${4:-} h=${5:-${EV_HEAD:-}} d rc out
  [[ "$t" =~ ^[A-Z][A-Z0-9_]*$ ]] || { echo "ev_judge: bad token name" >&2; return 4; }
  [[ "$h" =~ ^[0-9a-f]{40}$ ]] || { echo "ev_judge: no 40-character head" >&2; return 4; }
  [ -s "$f" ] || { echo "ev_judge: input missing or empty ($f): nothing judged"; return 3; }
  d=$(mktemp -d) || return 4
  printf '%s\n' "$_EV_HDR" > "$d/c.tsv"; printf 'X\tjudge\t%s\tmandatory\t%s\tone-row judgment\n' "$k" "$s" >> "$d/c.tsv"
  out=$( export EV_HOME=$d EV_SCRIPT=judge; unset EV_RUN; EV_CONTRACT=""; EV_HEAD=""
    ev_contract "$d/c.tsv" judge > /dev/null || exit 4; ev_bind "$h" || exit 4; ev_verify X "$f"; ev_done "$t" ); rc=$?
  chmod -R u+w "$d" 2> /dev/null; rm -rf "$d"
  sed -E "s/^(${t}_(DONE|FAILED|OPEN))\$/\1 (one-row judgment, not a completion)/" <<<"$out"; return $rc; }
ev_revalidate(){ # MODES (comma list): rows an earlier run of these modes recorded for the bound head; exit 2 if none
  local n
  [ -n "$EV_HEAD" ] && [ -f "$EV_LEDGER" ] || { echo "  no ledger or head"; return 2; }
  n=$(awk -F'\t' -v h="$EV_HEAD" -v ms=",$1," -v r="$EV_RUN" 'NR > 1 && $3 == h && $2 != r && index(ms, "," $4 ",") > 0 && $5 !~ /^-/' "$EV_LEDGER" \
    | awk -F'\t' '{ last[$5] = $0 } END { for (k in last) print last[k] }' | sort | tee /dev/stderr | grep -c .)
  echo "  $n rows recorded for head $EV_HEAD by an earlier run of [$1]; rows not repeated now are taken from them (age limit applies)"
  [ "$n" -gt 0 ] || return 2; }
