#!/usr/bin/env bash
# Exemption growth is a governed exception (WP6 Step 6, register F-050, owner rule 2026-12-16). register-check keeps the
# rows of docs/validation/lint-exemptions.tsv equal to the counts declared in accepted findings; this check compares the
# change with its base commit, so that the count cannot simply be raised together with the list:
#   1. a new exemption needs a new register row: an exemption row added since BASE must cite a finding that does not
#      exist in the BASE register (the same change adds the finding, with its review date, closure criteria, boundary);
#   2. a finding that existed at BASE may not raise any "lint-exemptions:" count in its boundary;
#   3. an exempt file may not change while it stays exempt (an exemption covers a closed record, not later edits).
# Removing exemptions (and lowering counts) always passes. Runs in the CI selftest on every PR and push, with BASE = the
# PR base or the push's previous commit.
# Evidence (engineering assurance Stage A, F-051; DC1): every run prints one record
#   EVIDENCE exemption-diff event= base= head= checkout= base_rows= head_rows= added= result=
# with full 40-character commits, so a reader can see WHAT was compared. A comparison that compared nothing is not a PASS:
#   - EVENT (github.event_name, or "local") is required; without it the result is FAIL;
#   - workflow_dispatch has no base commit (the workflow passes the head itself): result NOT_APPLICABLE, exit 0, so a
#     manual run is not blocked, but no contract may accept it (docs/validation/applicability.tsv, dispatch-no-base);
#   - base = head (or base = the checked-out commit) is FAIL;
#   - HEAD_SHA (the PR head, or the pushed commit) must be the checked-out commit, or on pull_request the second parent
#     of the merge commit GitHub checks out; otherwise FAIL.
# Usage (repository root): EVENT=<event> [HEAD_SHA=<sha>] bash scripts/exemption-diff.sh BASE. Exit 0/1.
set -uo pipefail
B=${1:-}; EXF=docs/validation/lint-exemptions.tsv; REG=evidence/findings-register.tsv
. "$(dirname "$0")/lib/evidence.sh" || { echo "FAIL  exemption-diff: scripts/lib/evidence.sh missing"; exit 1; }
EVENT=${EVENT:-}; CO=$(git rev-parse HEAD 2>/dev/null); HS=${HEAD_SHA:-$CO}; BF=$(git rev-parse --verify -q "${B:-none}^{commit}" 2>/dev/null)
rec(){ ev_emit exemption-diff event="$EVENT" base="$BF" head="$HS" checkout="$CO" base_rows="${nb:-}" head_rows="${nh:-}" added="${na:-}" result="$1"; }
[ -n "$EVENT" ] || { rec FAIL; echo "FAIL  exemption-diff: EVENT not set (pull_request, push, workflow_dispatch or local)"; exit 1; }
if [ "$EVENT" = workflow_dispatch ]; then rec NOT_APPLICABLE
  echo "NOT_APPLICABLE  exemption-diff: a manual dispatch has no base commit; nothing was compared (no contract accepts this)"; exit 0; fi
[ -n "$B" ] && [ -n "$BF" ] || { rec FAIL; echo "FAIL  exemption-diff: base commit '$B' not available (fetch it)"; exit 1; }
[[ "$HS" =~ ^[0-9a-f]{40}$ ]] || { rec FAIL; echo "FAIL  exemption-diff: HEAD_SHA '$HS' is not a full commit"; exit 1; }
if [ "$HS" != "$CO" ] && ! { [ "$EVENT" = pull_request ] && [ "$(git rev-parse -q --verify HEAD^2 2>/dev/null)" = "$HS" ]; }; then
  rec FAIL; echo "FAIL  exemption-diff: head $HS is not the checked-out commit $CO (nor its PR merge parent)"; exit 1; fi
if [ "$BF" = "$HS" ] || [ "$BF" = "$CO" ]; then rec FAIL; echo "FAIL  exemption-diff: base = head (${BF:0:7}): a self-comparison proves nothing"; exit 1; fi
rows(){ git show "$1:$EXF" 2>/dev/null | tail -n +2 | grep . | LC_ALL=C sort; }
ids(){ git show "$1:$REG" 2>/dev/null | tail -n +2 | cut -f1; }
decl(){ awk -F'\t' 'NR > 1 { if (match($16, /lint-exemptions:( +[a-z][a-z0-9-]*=[0-9]+)+/)) { n = split(substr($16, RSTART + 16, RLENGTH - 16), t, " "); for (i = 1; i <= n; i++) if (t[i] != "") { split(t[i], kv, "="); print $1 " " kv[1] " " kv[2] } } }'; }
bad=""
headrows=$(tail -n +2 "$EXF" 2>/dev/null | grep . | LC_ALL=C sort); baserows=$(rows "$B"); baseids=$(ids "$B")
added=$(comm -13 <(echo "$baserows") <(echo "$headrows") | grep .)
while IFS=$'\037' read -r l p f; do [ -n "$l" ] || continue
  grep -qxF "$f" <<<"$baseids" && bad="$bad [$l $p added under $f, which already existed: a new exemption needs a new register row]"
done <<<"${added//$'\t'/$'\037'}"
bd=$(git show "$B:$REG" 2>/dev/null | decl); hd=$(decl < "$REG")
while read -r f l n; do [ -n "$f" ] || continue
  o=$(awk -v f="$f" -v l="$l" '$1 == f && $2 == l {print $3}' <<<"$bd")
  [ -n "$o" ] && [ "$n" -gt "$o" ] && bad="$bad [$f raised $l from $o to $n]"
  [ -z "$o" ] && grep -qxF "$f" <<<"$baseids" && bad="$bad [$f (existing finding) newly declares $l=$n]"
done <<<"$hd"
ch=$(git diff --name-only "$B" HEAD 2>/dev/null; git diff --name-only 2>/dev/null)
while IFS=$'\037' read -r l p f; do [ -n "$l" ] || continue
  grep -qxF "$p" <<<"$ch" && grep -qxF "$l"$'\t'"$p"$'\t'"$f" <<<"$baserows" && bad="$bad [$p changed while exempt from $l]"
done <<<"${headrows//$'\t'/$'\037'}"
nb=$(grep -c . <<<"$baserows"); nh=$(grep -c . <<<"$headrows"); na=$(grep -c . <<<"$added")
[ -z "$bad" ] && { rec PASS; echo "PASS  exemption-diff: $na exemptions added since ${B:0:7}, each under a new finding; no count raised on an existing finding; no exempt file changed"; exit 0; }
rec FAIL; echo "FAIL  exemption-diff:$bad"; exit 1
