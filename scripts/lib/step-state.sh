# shellcheck shell=bash
# The only write path for step-script workflow state (WP6 Step 6, register F-049, WP6-LL-001 L8). A step script records
# what it has done (PR number, head, run IDs, timestamps) so that a later mode, or a re-run after a stop, can resume.
# Before this file, each script wrote its env file with printf >> and kept its own shell variables separately; the two
# diverged (WP6 Step 6: S6_RUN1 and S6_MERGE were written to the file but never set in the shell, and `set -u` stopped
# the script after the Azure change). Rule: "Workflow state must have a single write path. Persisted state and in-memory
# state may not be maintained separately."
#   state_init FILE absent|new|resume
#                                absent: FILE must not exist; nothing is created (the precondition of a first mode,
#                                checked before any work, so a stop before the first record leaves no file behind).
#                                new: FILE must not exist; creates it (mode 600) and makes it the state file.
#                                resume: FILE must exist; loads it into the shell (state_load).
#   state_set KEY VALUE          writes KEY to the file (replacing any earlier line for KEY, atomically), sets and
#                                exports KEY in the current shell, then re-reads the file and fails unless the
#                                persisted value equals VALUE. Returns 1 on any failure; callers stop on it.
#   state_load                   sets every KEY in the file in the current shell (exported); refuses a file holding
#                                anything but KEY=value lines (the file is never executed).
#   state_has KEY                true if KEY is set and non-empty in the shell (the shell mirrors the file).
# scripts/state-lint.sh fails any other access to a state file; scripts/tests/step-state.test.sh tests this file.
# Values hold no identifiers that must stay private (PR numbers, commit SHAs, run IDs, times); the file lives in $HOME.
_LZ_SF=""
_lz_state_key(){ [[ "${1:-}" =~ ^[A-Z][A-Z0-9_]*$ ]]; }
_lz_state_read(){ # FILE KEY: the persisted value of KEY (last line wins, as when the file was sourced); return 1 if absent
  local l v="" found=1
  while IFS= read -r l || [ -n "$l" ]; do
    [ -z "$l" ] && continue
    [[ "$l" == "$2="* ]] && { v=${l#*=}; found=0; }
  done < "$1"
  [ $found = 0 ] && printf '%s' "$v"; return $found; }
state_init(){
  local f=${1:-} m=${2:-}
  [ -n "$f" ] || { echo "state_init: no file" >&2; return 1; }
  case "$m" in
    absent) [ ! -e "$f" ] || { echo "state_init: $f exists (this mode already ran; resume with the next mode)" >&2; return 1; };;
    new) [ ! -e "$f" ] || { echo "state_init: $f exists (this mode already ran; resume with the next mode)" >&2; return 1; }
         ( umask 077 && : > "$f" ) || return 1; _LZ_SF=$f;;
    resume) [ -f "$f" ] || { echo "state_init: $f missing (run the earlier mode first)" >&2; return 1; }
         _LZ_SF=$f; state_load || { _LZ_SF=""; return 1; };;
    *) echo "state_init: mode must be absent, new or resume" >&2; return 1;;
  esac; }
state_load(){
  local l k
  [ -n "$_LZ_SF" ] && [ -f "$_LZ_SF" ] || { echo "state_load: state not initialised" >&2; return 1; }
  while IFS= read -r l || [ -n "$l" ]; do
    [ -z "$l" ] && continue
    k=${l%%=*}; { [[ "$l" == *=* ]] && _lz_state_key "$k"; } || { echo "state_load: $_LZ_SF has a line that is not KEY=value; refused" >&2; return 1; }
  done < "$_LZ_SF"
  while IFS= read -r l || [ -n "$l" ]; do
    [ -z "$l" ] && continue
    k=${l%%=*}; printf -v "$k" '%s' "${l#*=}"; export "${k?}"
  done < "$_LZ_SF"; }
state_set(){
  local k=${1:-} v=${2-} t got
  [ -n "$_LZ_SF" ] && [ -f "$_LZ_SF" ] || { echo "state_set: state not initialised" >&2; return 1; }
  _lz_state_key "$k" || { echo "state_set: invalid key '$k'" >&2; return 1; }
  [ $# = 2 ] || { echo "state_set: usage state_set KEY VALUE" >&2; return 1; }
  [[ "$v" != *$'\n'* ]] || { echo "state_set: $k value has a newline" >&2; return 1; }
  t=$(mktemp "$_LZ_SF.XXXXXX") || return 1
  { grep -v "^$k=" "$_LZ_SF"; printf '%s=%s\n' "$k" "$v"; } > "$t" && chmod 600 "$t" && mv -f "$t" "$_LZ_SF" || { rm -f "$t"; return 1; }
  printf -v "$k" '%s' "$v"; export "${k?}"
  got=$(_lz_state_read "$_LZ_SF" "$k") && [ "$got" = "$v" ] && [ "${!k}" = "$v" ] || { echo "state_set: $k did not persist" >&2; return 1; }; }
state_has(){ _lz_state_key "${1:-}" && [ -n "${!1:-}" ]; }
