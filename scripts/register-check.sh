#!/usr/bin/env bash
# Findings register check (Findings Must Become Controls). No Azure, no GitHub API, no secrets: safe in public CI.
# Carried unchanged in substance from WP4 V16; runs on every PR and push (terraform-ci selftest, required through
# ci-result), daily (register-daily.yml) and in every gate (platform-validate.sh P16). WP5 G1/G6, register F-019.
# Usage (repository root): bash scripts/register-check.sh [register.tsv]   Env REGISTER_TODAY=YYYY-MM-DD (tests only).
# Env REGISTER_LEADTIME_DAYS=N (WP6 DP10 A, used only by register-daily.yml): an ACCEPTED risk whose review or expiry
# date falls within N days also fails, so the owner is warned while there is time. PR checks run without it.
# Lint exemptions (WP6 Step 6, F-050, owner rule 2026-12-16): with no register argument (every real caller), the check
# also reads docs/validation/lint-exemptions.tsv (or the second argument): every exemption row must name an existing
# file and cite an ACCEPTED finding (so it has a review date, closure criteria, a boundary and an expansion control), and
# that finding's boundary must declare "lint-exemptions: <lint>=<n> ..." with n equal to its rows for each lint, both
# ways. Adding an exemption therefore changes a register row; scripts/exemption-diff.sh (CI) requires it to be a NEW row.
# Exemption justifications (engineering assurance Stage A, owner decision C-6, F-051/F-052): every exemption row must have
# exactly one row in docs/validation/exemption-justifications.tsv (or the third argument) with all 8 fields: the file, why
# the exemption is necessary, the finding, the review date (not lapsed), the closure criteria, the control bypassed, the
# compensating control and the evidence; and every justification row must match an exemption row (both ways).
# Env REGISTER_JUSTIFICATIONS_ONLY=1 runs only that justification check (scripts/evidence-lint.sh E5 uses it, so the
# rule has one implementation). With REGISTER_RECORD=1 (the CI selftest) a full run also prints one record first:
#   EVIDENCE register rows= accepted= closed= planned= exemptions= justifications= result=   (rows = 0 is FAIL)
# It is off by default because platform-validate P16 reads this script's output as a single line.
# Exit 0 PASS, 1 FAIL. Prints finding IDs and problems only.
set -uo pipefail
. "$(dirname "$0")/lib/evidence.sh" || { echo "FAIL  register: scripts/lib/evidence.sh missing"; exit 1; }
EXF=${2:-}; [ $# -eq 0 ] && EXF=docs/validation/lint-exemptions.tsv
JUF=""; [ -n "$EXF" ] && JUF=${3:-docs/validation/exemption-justifications.tsv}
JUH=$'lint\tpath\tfinding\twhy\tbypassed_control\tcompensating_control\treview_date\tclosure\tevidence'
justif(){ # problems of the justification file against the exemption file; sets njs
  local l p fd w bc cc rd cl ev extra m
  njs=0
  [ -f "$JUF" ] || { echo " exemption-justifications: $JUF missing;"; return; }
  [ "$(head -1 "$JUF")" = "$JUH" ] || { echo " exemption-justifications: header must be lint path finding why bypassed_control compensating_control review_date closure evidence;"; return; }
  njs=$(tail -n +2 "$JUF" | grep -c .)
  # shellcheck disable=SC2034  # every field is read indirectly (${!x}) in the completeness loop below
  while IFS=$'\037' read -r l p fd w bc cc rd cl ev extra; do [ -n "$l$p" ] || continue
    m=""; for x in l p fd w bc cc rd cl ev; do [ -n "${!x}" ] || m="$m $x"; done
    [ -z "${extra:-}" ] || m="$m extra-columns"
    { [[ "$rd" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && [[ ! "$rd" < "$TODAY" ]]; } || m="$m review_date=$rd(lapsed-or-invalid)"
    [ -z "$m" ] || echo " exemption-justifications: $l $p:$m;"
  done < <(tail -n +2 "$JUF" | tr '\t' '\037')   # \037: a tab IFS would merge an empty field away
  m=$(comm -3 <(tail -n +2 "$EXF" | grep . | LC_ALL=C sort) <(tail -n +2 "$JUF" | grep . | cut -f1-3 | LC_ALL=C sort) | tr '\t' ' ' | sed 's/^ */[/; s/$/]/' | paste -sd' ')
  [ -z "$m" ] || echo " exemption-justifications: exemption rows and justification rows differ (left: exemption only, indented: justification only) $m;"
  m=$(tail -n +2 "$JUF" | grep . | cut -f1-3 | sort | uniq -d | tr '\t' ' ' | paste -sd,)
  [ -z "$m" ] || echo " exemption-justifications: duplicate rows $m;"; }
REG=${1:-evidence/findings-register.tsv}; TODAY=${REGISTER_TODAY:-$(date -u +%F)}
LEAD=${REGISTER_LEADTIME_DAYS:-0}; [[ "$LEAD" =~ ^[0-9]+$ ]] || { echo "FAIL  register: REGISTER_LEADTIME_DAYS=$LEAD"; exit 1; }
LIMIT=$(date -u -d "$TODAY + $LEAD days" +%F)
if [ -n "${REGISTER_JUSTIFICATIONS_ONLY:-}" ]; then
  EXF=docs/validation/lint-exemptions.tsv; JUF=docs/validation/exemption-justifications.tsv; jp=$(justif); njs=$(tail -n +2 "$JUF" 2>/dev/null | grep -c .)
  [ -z "$jp" ] && { echo "PASS  exemption justifications: $njs rows, one per exemption, all 8 fields, review dates not lapsed"; exit 0; }
  echo "FAIL  exemption justifications:$jp"; exit 1; fi
# A reference resolves when it points at something that exists now:
#   validator:<name>:<check>  -> scripts/<name>-validate.sh has a "# <check> " header or a "<check> " result label
#   adr:<nnnn>                -> docs/adr/<nnnn>-*.md
#   test:<path>               -> file exists
#   file:<path>#<text>        -> file exists and contains <text>
resolve(){ local ref k v ok=0; IFS=';' read -ra refs <<<"$1"; [ ${#refs[@]} -gt 0 ] || return 1
  for ref in "${refs[@]}"; do ref=$(sed 's/^ *//; s/ *$//' <<<"$ref"); k=${ref%%:*}; v=${ref#*:}
    case "$k" in
      validator) grep -qE "^# ${v##*:} |\"${v##*:} " "scripts/${v%%:*}-validate.sh" 2>/dev/null || return 1;;
      adr) compgen -G "docs/adr/${v}-*.md" > /dev/null || return 1;;
      test) [ -f "$v" ] || return 1;;
      file) [ -f "${v%%#*}" ] && grep -qF -- "${v#*#}" "${v%%#*}" || return 1;;
      *) return 1;; esac; ok=1; done; [ $ok = 1 ]; }
[ -f "$REG" ] || { echo "FAIL  register: $REG missing"; exit 1; }
H=$(head -1 "$REG"); WANTH=$'id\ttitle\tsource\ttype\tstatus\tcontrol_type\tcontrol_ref\tprevention_control\tdetection_method\towner\treview_date\texpiry_date\tclosure_criteria\taccepted\tnot_accepted\tboundary\texpansion_control'
[ "$H" = "$WANTH" ] || { echo "FAIL  register: header differs from the 17 required columns"; exit 1; }
nrow=0; probs=""; ids=""
# shellcheck disable=SC2034  # the field names are read indirectly through ${!fld} in the required-field loop below
while IFS=$'\037' read -r id title src typ st ct cref prev det own rev exp clo acc nacc bnd expc extra; do
  nrow=$((nrow+1)); p=""
  [ -z "${extra:-}" ] || p="$p extra-columns"
  for fld in id title src typ st ct prev det own clo; do [ -n "${!fld}" ] || p="$p missing:$fld"; done
  [[ "$id" =~ ^F-[0-9]{3}$ ]] || p="$p id=$id"
  grep -qxF "$id" <<<"$ids" && p="$p duplicate-id"; ids=$(printf '%s\n%s' "$ids" "$id")
  [[ "$st" =~ ^(closed|accepted|planned)$ ]] || p="$p status=$st"
  [[ "$ct" =~ ^[1-9](,[1-9])*$ ]] || p="$p control_type=$ct"
  resolve "$prev" || p="$p prevention_control-unresolved"
  [ -z "$cref" ] || resolve "$cref" || p="$p control_ref-unresolved"
  [ "$prev" != "$det" ] || p="$p prevention=detection"
  if [ "$st" != closed ]; then [[ "$rev" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && [[ ! "$rev" < "$TODAY" ]] || p="$p review_date=$rev(lapsed-or-missing)"; fi
  [ -z "$exp" ] || { [[ "$exp" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && [[ ! "$exp" < "$TODAY" ]]; } || p="$p expired=$exp"
  if [ "$st" = accepted ]; then for fld in acc nacc bnd expc; do [ -n "${!fld}" ] || p="$p missing:$fld"; done
    resolve "$expc" || p="$p expansion_control-unresolved"
    if [ "$LEAD" -gt 0 ]; then for d in "$rev" "$exp"; do [ -n "$d" ] && [[ "$d" < "$LIMIT" ]] && p="$p due:$d(within-${LEAD}d)"; done; fi; fi
  [ -z "$p" ] || probs="$probs $id:$p;"
done < <(tail -n +2 "$REG" | tr '\t' '\037')  # \037: a non-whitespace separator, so empty fields do not collapse
nex=0
if [ -n "$EXF" ]; then
  if [ ! -f "$EXF" ]; then probs="$probs lint-exemptions: $EXF missing;"
  elif [ "$(head -1 "$EXF")" != $'lint\tpath\tfinding' ]; then probs="$probs lint-exemptions: header must be lint<TAB>path<TAB>finding;"
  else
    nex=$(tail -n +2 "$EXF" | grep -c .)
    # rows -> "finding lint" counts; every path must exist; every finding must be accepted
    while IFS=$'\037' read -r l pth fid; do
      [ -n "$l$pth$fid" ] || continue
      [ -f "$pth" ] || probs="$probs lint-exemptions: $l $pth: no such file;"
      [[ "$fid" =~ ^F-[0-9]{3}$ ]] || probs="$probs lint-exemptions: $l $pth: finding '$fid';"
    done < <(tail -n +2 "$EXF" | tr '\t' '\037')
    for fid in $(tail -n +2 "$EXF" | cut -f3 | sort -u); do
      fst=$(awk -F'\t' -v f="$fid" 'NR > 1 && $1 == f {print $5}' "$REG")
      [ "$fst" = accepted ] || probs="$probs lint-exemptions: $(awk -F'\t' -v f="$fid" 'NR > 1 && $3 == f' "$EXF" | grep -c .) rows cite $fid (status ${fst:-missing}; must be an accepted finding);"; done
    want=$(tail -n +2 "$EXF" | awk -F'\t' 'NF {print $3 " " $1}' | sort | uniq -c | awk '{print $2 " " $3 "=" $1}' | sort)
    # declared: every "lint-exemptions:" boundary token in the register, "finding lint=n"
    got=$(tail -n +2 "$REG" | awk -F'\t' '{ if (match($16, /lint-exemptions:( +[a-z][a-z0-9-]*=[0-9]+)+/)) { n = split(substr($16, RSTART + 16, RLENGTH - 16), t, " "); for (i = 1; i <= n; i++) if (t[i] != "") print $1 " " t[i] } }' | sort)
    [ "$want" = "$got" ] || probs="$probs lint-exemptions: rows [$(paste -sd, <<<"$want")] != declared in register boundaries [$(paste -sd, <<<"$got")];"
    probs="$probs$(justif)"; njs=$(tail -n +2 "$JUF" 2>/dev/null | grep -c .)
  fi
fi
cnt(){ tail -n +2 "$REG" | awk -F'\t' -v s="$1" '$5 == s' | grep -c .; }
rec(){ [ -n "${REGISTER_RECORD:-}" ] || return 0; ev_emit register rows="$nrow" accepted="$(cnt accepted)" closed="$(cnt closed)" planned="$(cnt planned)" exemptions="$nex" justifications="${njs:-0}" result="$1"; }
if [ -z "$probs" ] && [ "$nrow" -gt 0 ]; then
  rec PASS
  echo "PASS  register: $nrow findings ($(cut -f5 "$REG" | tail -n +2 | sort | uniq -c | awk '{printf "%s%s %s", (NR>1?", ":""), $1, $2}')); every prevention control resolves; accepted risks bounded; no lapsed review or expiry (today $TODAY)$([ -n "$EXF" ] && echo "; $nex lint exemptions match their accepted findings, $njs justified")$([ "$LEAD" -gt 0 ] && echo "; no accepted review or expiry within $LEAD days")"
  exit 0
fi
rec FAIL; echo "FAIL  register ($nrow rows, today $TODAY):$probs"; exit 1
