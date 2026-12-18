#!/usr/bin/env bash
# Evidence lint (engineering assurance Stage A, register F-051; exemptions F-052). New step scripts must finish through
# the shared completion gate (scripts/lib/evidence.sh) and read CI evidence only through scripts/lib/gh-lookups.sh.
# Scope: scripts/steps/*.sh (owner-run step scripts) and docs/validation/contracts/*.tsv. Validators are out of scope
# here (their run reads are Stage E work). A line inside a comment is ignored. Rules (a NEW step script is never exempt):
#   E1  a completion token (NAME_DONE) printed with echo/printf: only ev_done may print one
#   E2  no "ev_contract docs/validation/contracts/<file>.tsv" call, an ev_contract call on any other path (a throwaway
#       contract could print a completion token; one-row judgments use ev_judge), the file missing, or a top-level mode
#       of the script's case statement ("pr)", "merge)" ...) without a row in that contract
#   E3  GitHub run or log retrieval outside scripts/lib/gh-lookups.sh: actions/jobs/.../logs, actions/runs?, gh run view --log
#   E4  contract lint: header, known kind, need mandatory|if:<reviewed rule>; a mode with CI-reading rows (evidence,
#       log_region, list_empty, job_steps) has a run_bind row; an evidence row for a comparison control of
#       docs/validation/evidence-controls.tsv gives every identity key as @STATE (a literal base or head is refused);
#       a mandatory job_conclusion row (a job conclusion alone is not evidence); every by= reference of an obligation
#       row (bootstrap.tsv) names an existing contract row or a later stage
#   E5  an exemption row in docs/validation/lint-exemptions.tsv without its complete justification row (the check is
#       register-check's, run here in justification-only mode so there is one implementation)
#   E6  "|| stop" after conditions joined with && on one line: one message for several conditions hides which one
#       failed (B-0 defect 2); use ev_pre / ev_require_state, which report each condition by name
#   E7  output written with tee, > or >> to a fixed home-directory path: a later run overwrites the evidence of an
#       earlier one (B-0 defect 3); use ev_transcript and the run directory of ev_verify
# Exemptions: rows "evidence-lint<TAB>path<TAB>F-052" in docs/validation/lint-exemptions.tsv (closed list, boundary
# evidence-lint=21; a new row needs a new accepted finding: register-check + exemption-diff). EVIDENCE_LINT_NO_EXEMPT=1
# scans the exempt files too (the self-test shows each exempt record really breaks a rule).
# Limits: a text lint, not a parser. A token assembled at run time, a fetch spelled differently, a multi-line
# "{ ...; } || stop" or a path held in a variable pass it; the gate (ev_done) and review are the second line.
# Usage (repository root): bash scripts/evidence-lint.sh [root]. Prints an EVIDENCE record. Exit 0 PASS, 1 FAIL.
set -uo pipefail
ROOT=${1:-.}
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/lib/evidence.sh" || { echo "FAIL  evidence-lint: scripts/lib/evidence.sh missing"; exit 1; }
# shellcheck disable=SC2034  # EV_ROOT is read by the sourced library (ev_conf)
EV_ROOT=$ROOT
KINDS=" cmd validator negative_control run_bind evidence log_region list_empty job_steps job_conclusion obligation "
EXEMPT=$(awk -F'\t' 'NR > 1 && $1 == "evidence-lint" {print $2}' "$ROOT/docs/validation/lint-exemptions.tsv" 2> /dev/null)
APPL=$(awk -F'\t' 'NR > 1 && NF {print $1}' "$ROOT/docs/validation/applicability.tsv" 2> /dev/null)
CTLS="$ROOT/docs/validation/evidence-controls.tsv"
n=0; ne=0; tot=0; nc=0; bad=""
hit(){ bad="$bad $1:[$2 $3]"; }
for f in "$ROOT"/scripts/steps/*.sh; do
  [ -f "$f" ] || continue; rel=${f#"$ROOT"/}; tot=$((tot + 1))
  if [ -z "${EVIDENCE_LINT_NO_EXEMPT:-}" ] && grep -qxF "$rel" <<<"$EXEMPT"; then ne=$((ne + 1)); continue; fi
  n=$((n + 1))
  body=$(sed -E 's/^[[:space:]]*#.*//' "$f")
  m=$(grep -nE '(echo|printf)[^#]*[A-Z][A-Z0-9_]*_DONE([^A-Za-z0-9_]|$)' <<<"$body" | head -3 | cut -d: -f1 | paste -sd,)
  [ -z "$m" ] || hit "$rel" E1 "completion token printed outside ev_done, lines $m"
  # every ev_contract call names a reviewed contract file literally; one-row judgments use ev_judge (never a completion)
  # each call is checked on its own (two calls on one line are two calls)
  m=$(grep -noE '(^|[^A-Za-z0-9_])ev_contract([[:space:]]+[^[:space:];|&)]*)?' <<<"$body" | awk -F: '{l = $1; sub(/^[^:]*:/, ""); sub(/^[^e]*ev_contract[[:space:]]*/, ""); if ($0 !~ /^"?docs\/validation\/contracts\/[A-Za-z0-9._-]+\.tsv"?$/) print l}' | sort -un | head -3 | paste -sd,)
  [ -z "$m" ] || hit "$rel" E2 "ev_contract on a contract that is not a literal docs/validation/contracts/*.tsv path, lines $m"
  # the reviewed contracts the script names; each top-level mode needs a row in one of them (ev_contract refuses a mode
  # without rows at run time as well)
  cs=$(grep -oE 'ev_contract[[:space:]]+"?docs/validation/contracts/[A-Za-z0-9._-]+\.tsv' <<<"$body" | sed -E 's/ev_contract[[:space:]]+"?//' | sort -u)
  if [ -z "$cs" ]; then hit "$rel" E2 "no ev_contract call"
  else
    miss=""; for c in $cs; do [ -f "$ROOT/$c" ] || { hit "$rel" E2 "contract $c missing"; miss=1; }; done
    if [ -z "$miss" ]; then
      for mo in $(grep -oE '^[a-z][a-z0-9|-]*\)' <<<"$body" | tr -d ')' | tr '|' '\n' | sort -u); do
        hasrow=""; for c in $cs; do [ -n "$(_ev_rows "$ROOT/$c" "$mo")" ] && hasrow=1; done
        [ -n "$hasrow" ] || hit "$rel" E2 "mode $mo has no row in $(paste -sd' ' <<<"$cs")"; done; fi; fi
  m=$(grep -nE 'actions/jobs/[^[:space:]]*/logs|actions/runs\?|gh run view[^|;&]*--log' <<<"$body" | head -3 | cut -d: -f1 | paste -sd,)
  [ -z "$m" ] || hit "$rel" E3 "run or log retrieval outside gh-lookups.sh, lines $m"
  m=$(grep -nE '&&[^#]*\|\|[[:space:]]*stop([^A-Za-z0-9_]|$)' <<<"$body" | head -3 | cut -d: -f1 | paste -sd,)
  [ -z "$m" ] || hit "$rel" E6 "one stop message for several && conditions, lines $m"
  m=$(grep -nE '(tee([[:space:]]+-a)?|>>?)[[:space:]]*"?(\$HOME|\$\{HOME\}|~)/' <<<"$body" | head -3 | cut -d: -f1 | paste -sd,)
  [ -z "$m" ] || hit "$rel" E7 "output to a fixed home-directory file, lines $m"
done
# E4 contract lint
for c in "$ROOT"/docs/validation/contracts/*.tsv; do
  [ -f "$c" ] || continue; nc=$((nc + 1)); rel=${c#"$ROOT"/}
  [ "$(head -1 "$c")" = "$_EV_HDR" ] || { hit "$rel" E4 "header"; continue; }
  while IFS=$'\037' read -r id mo kind need spec crit extra; do
    [ -n "$id" ] || continue
    { [ -n "$mo" ] && [ -n "$kind" ] && [ -n "$need" ] && [ -n "$spec" ] && [ -n "$crit" ] && [ -z "${extra:-}" ]; } || hit "$rel" E4 "$id: not 6 non-empty columns"
    [[ "$KINDS" == *" $kind "* ]] || hit "$rel" E4 "$id: unknown kind $kind"
    if [[ "$need" == if:* ]]; then grep -qxF "${need#if:}" <<<"$APPL" || hit "$rel" E4 "$id: rule ${need#if:} not in applicability.tsv"
    elif [ "$need" != mandatory ]; then hit "$rel" E4 "$id: need $need"; fi
    [ "$kind:$need" = job_conclusion:mandatory ] && hit "$rel" E4 "$id: mandatory row on a job conclusion alone"
    if [ "$kind" = evidence ]; then
      for ctl in $(sed -nE 's/(^|.*;)control=([^;]*).*/\2/p' <<<"$spec" | tr ',' ' '); do
        for ik in $(awk -F'\t' -v c="$ctl" 'NR > 1 && $1 == c {print $3}' "$CTLS" 2> /dev/null | tr ',' ' '); do
          v=$(tr ';' '\n' <<<"$spec" | awk -v k="$ik" -v q="$ctl.$ik" 'index($0, k "=") == 1 || index($0, q "=") == 1 {sub(/^[^=]*=/, ""); print; exit}')
          [[ "$v" =~ ^@[A-Z][A-Z0-9_]*$ ]] || hit "$rel" E4 "$id: $ctl $ik must be @STATE, not [${v:-absent}]"; done; done; fi
    if [ "$kind" = obligation ]; then
      for ref in $(sed -nE 's/(^|.*;)by=([^;]*).*/\2/p' <<<"$spec" | tr ',' ' '); do
        case "$ref" in stage:[A-Z]|build:*|owner:*) ;;
          *:*) [ -n "$(awk -F'\t' -v i="${ref#*:}" 'NR > 1 && $1 == i' "$ROOT/docs/validation/contracts/${ref%%:*}" 2> /dev/null)" ] || hit "$rel" E4 "$id: by=$ref unresolved";;
          *) hit "$rel" E4 "$id: by=$ref unresolved";; esac; done; fi
  done < <(tail -n +2 "$c" | tr '\t' '\037')   # \037: a tab IFS merges empty fields (S-7)
  for mo in $(awk -F'\t' 'NR > 1 && $3 ~ /^(evidence|log_region|list_empty|job_steps)$/ {print $2}' "$c" | tr ',' '\n' | sort -u); do
    [ -n "$(_ev_rows "$c" "$mo" | awk -F'\t' '$3 == "run_bind"')" ] || hit "$rel" E4 "mode $mo reads CI evidence without a run_bind row"; done
done
# E5 exemption justifications (one implementation: register-check)
if [ -f "$ROOT/scripts/register-check.sh" ]; then
  o=$(cd "$ROOT" && REGISTER_JUSTIFICATIONS_ONLY=1 bash scripts/register-check.sh 2>&1) || hit docs/validation/exemption-justifications.tsv E5 "$(_ev_clean "$o")"
else hit scripts/register-check.sh E5 "missing"; fi
if [ "$n" = 0 ]; then
  ev_emit evidence-lint scanned=0 exempt="$ne" total="$tot" contracts="$nc" rules=7 result=FAIL
  echo "FAIL  evidence-lint: no step scripts scanned under $ROOT"; exit 1; fi
if [ -z "$bad" ]; then
  ev_emit evidence-lint scanned="$n" exempt="$ne" total="$tot" contracts="$nc" rules=7 result=PASS
  echo "PASS  evidence-lint: $n step scripts (+$ne exempt records of $tot), $nc contracts, 7 rules; completion only through ev_done"; exit 0; fi
ev_emit evidence-lint scanned="$n" exempt="$ne" total="$tot" contracts="$nc" rules=7 result=FAIL
echo "FAIL  evidence-lint:$bad"; exit 1
