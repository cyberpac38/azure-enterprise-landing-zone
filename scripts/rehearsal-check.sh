#!/usr/bin/env bash
# Rehearsal record check (WP6 Step 2, register F-029, owner decision 2026-12-11). The work-package rule "every package
# that creates resources ends with a destroy-and-rebuild rehearsal before the next package builds on it" was a line in
# docs/architecture/implementation-work-packages.md, and WP5 closed without one. This makes the rule checkable: every
# stack CI applies (stacks/* with *.tf, except 00-bootstrap, exempt by WP2 D1) has exactly one row in
# docs/validation/rehearsals.tsv, and the row's evidence reference resolves.
#   kind rehearsed  = owner destroy, then rebuild through the reviewed-plan path; date = rebuild date
#   kind substitute = an owner decision replaced the rehearsal (evidence must name the decision); date = decision date
#   kind planned    = the stack is new and its rehearsal step is scheduled; date may be empty. Allowed while a package is
#                     open; REHEARSAL_NO_PLANNED=1 (work-package gates) refuses it.
# What this cannot prove: that the rehearsal was done well. The owner's review of the step output covers that.
# No Azure, no GitHub API: safe in public CI. Usage (repository root): bash scripts/rehearsal-check.sh [file] [stacks dir]
# Exit 0 PASS, 1 FAIL.
set -uo pipefail
F=${1:-docs/validation/rehearsals.tsv}; SD=${2:-stacks}; NOPLAN=${REHEARSAL_NO_PLANNED:-0}
[ -f "$F" ] || { echo "FAIL  rehearsal: $F missing"; exit 1; }
[ "$(head -1 "$F")" = $'stack\twp\tkind\tdate\tevidence\tnote' ] || { echo "FAIL  rehearsal: header differs from stack, wp, kind, date, evidence, note"; exit 1; }
want=$(for d in "$SD"/*/; do d=${d%/}; compgen -G "$d/*.tf" > /dev/null && basename "$d"; done | grep -vx 00-bootstrap | sort)
probs=""; seen=""; sum=""
while IFS=$'\037' read -r st wp kind dt ev note extra; do
  p=""
  [ -z "${extra:-}" ] || p="$p extra-columns"
  [ -n "$st" ] || { probs="$probs row-without-stack;"; continue; }
  grep -qxF "$st" <<<"$seen" && p="$p duplicate"; seen=$(printf '%s\n%s' "$seen" "$st")
  [ "$st" = 00-bootstrap ] && p="$p exempt(WP2-D1)"
  grep -qxF "$st" <<<"$want" || [ "$st" = 00-bootstrap ] || p="$p no-such-stack"
  [[ "$wp" =~ ^WP[0-9]+$ ]] || p="$p wp=$wp"
  case "$kind" in
    rehearsed|substitute) [[ "$dt" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || p="$p date=$dt";;
    planned) [ "$NOPLAN" = 1 ] && p="$p planned(gate-refuses)"; [ -z "$dt" ] || [[ "$dt" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || p="$p date=$dt";;
    *) p="$p kind=$kind";;
  esac
  [ -n "$note" ] || p="$p missing:note"
  if [[ "$ev" == file:*#* ]]; then v=${ev#file:}; [ -f "${v%%#*}" ] && grep -qF -- "${v#*#}" "${v%%#*}" || p="$p evidence-unresolved"
  else p="$p evidence=$ev"; fi
  [ -z "$p" ] && sum="$sum, $st $kind${dt:+ $dt}" || probs="$probs $st:$p;"
done < <(tail -n +2 "$F" | tr '\t' '\037')
for s in $want; do grep -qxF "$s" <<<"$seen" || probs="$probs $s: no-row;"; done
[ -n "$want" ] || probs="$probs no-stacks-found;"
[ -z "$probs" ] && { echo "PASS  rehearsal: every CI-applied stack has a resolvable record (${sum#, })"; exit 0; }
echo "FAIL  rehearsal:$probs"; exit 1
