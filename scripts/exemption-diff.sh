#!/usr/bin/env bash
# Exemption growth is a governed exception (WP6 Step 6, register F-050, owner rule 2026-12-16). register-check keeps the
# rows of docs/validation/lint-exemptions.tsv equal to the counts declared in accepted findings; this check compares the
# change with its base commit, so that the count cannot simply be raised together with the list:
#   1. a new exemption needs a new register row: an exemption row added since BASE must cite a finding that does not
#      exist in the BASE register (the same change adds the finding, with its review date, closure criteria, boundary);
#   2. a finding that existed at BASE may not raise any "lint-exemptions:" count in its boundary;
#   3. an exempt file may not change while it stays exempt (an exemption covers a closed record, not later edits).
# Removing exemptions (and lowering counts) always passes. Runs in the CI selftest on every PR and push, with BASE = the
# PR base or the push's previous commit. Usage (repository root): bash scripts/exemption-diff.sh BASE. Exit 0/1.
set -uo pipefail
B=${1:-}; EXF=docs/validation/lint-exemptions.tsv; REG=evidence/findings-register.tsv
[ -n "$B" ] && git cat-file -e "$B^{commit}" 2>/dev/null || { echo "FAIL  exemption-diff: base commit '$B' not available (fetch it)"; exit 1; }
rows(){ git show "$1:$EXF" 2>/dev/null | tail -n +2 | grep . | LC_ALL=C sort; }
ids(){ git show "$1:$REG" 2>/dev/null | tail -n +2 | cut -f1; }
decl(){ awk -F'\t' 'NR > 1 { if (match($16, /lint-exemptions:( +[a-z][a-z0-9-]*=[0-9]+)+/)) { n = split(substr($16, RSTART + 16, RLENGTH - 16), t, " "); for (i = 1; i <= n; i++) if (t[i] != "") { split(t[i], kv, "="); print $1 " " kv[1] " " kv[2] } } }'; }
bad=""
headrows=$(tail -n +2 "$EXF" 2>/dev/null | grep . | LC_ALL=C sort); baserows=$(rows "$B"); baseids=$(ids "$B")
added=$(comm -13 <(echo "$baserows") <(echo "$headrows") | grep .)
while IFS=$'\t' read -r l p f; do [ -n "$l" ] || continue
  grep -qxF "$f" <<<"$baseids" && bad="$bad [$l $p added under $f, which already existed: a new exemption needs a new register row]"
done <<<"$added"
bd=$(git show "$B:$REG" 2>/dev/null | decl); hd=$(decl < "$REG")
while read -r f l n; do [ -n "$f" ] || continue
  o=$(awk -v f="$f" -v l="$l" '$1 == f && $2 == l {print $3}' <<<"$bd")
  [ -n "$o" ] && [ "$n" -gt "$o" ] && bad="$bad [$f raised $l from $o to $n]"
  [ -z "$o" ] && grep -qxF "$f" <<<"$baseids" && bad="$bad [$f (existing finding) newly declares $l=$n]"
done <<<"$hd"
ch=$(git diff --name-only "$B" HEAD 2>/dev/null; git diff --name-only 2>/dev/null)
while IFS=$'\t' read -r l p f; do [ -n "$l" ] || continue
  grep -qxF "$p" <<<"$ch" && grep -qxF "$l"$'\t'"$p"$'\t'"$f" <<<"$baserows" && bad="$bad [$p changed while exempt from $l]"
done <<<"$headrows"
[ -z "$bad" ] && { echo "PASS  exemption-diff: $(grep -c . <<<"$added") exemptions added since ${B:0:7}, each under a new finding; no count raised on an existing finding; no exempt file changed"; exit 0; }
echo "FAIL  exemption-diff:$bad"; exit 1
