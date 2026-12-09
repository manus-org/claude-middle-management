#!/usr/bin/env bash
# middle-management plugin — the coordinator seat: claim / release / status, and under T3 Code
#   t3-bind / t3-handover [--cancel] (the sidecar orchestrator.t3.json next to the marker, plan 1.1/1.2, D0).
# Consumers: commands/orchestrator.md (the /orchestrator slash command), the
#   stale-marker hint printed by hooks/session-role.sh, tests/run.sh, tests/t3-seat.sh.
#   The sidecar it writes is read by hooks/t3-report.sh, hooks/session-role.sh, scripts/t3-wake.sh,
#   scripts/t3-watch.py, scripts/peer-state.py and scripts/orch-heartbeat.sh.
#   The marker it writes is read by hooks/session-role.sh and scripts/morning-t3.sh (--check: names it in the
#   alarm text when the ritual did not run); the wrap entry it backfills on an expired seat or a morning / daytime takeover (claim
#   --morning, claim --revive) is read by scripts/peer-state.py. claim --revive writes
#   <seat dir>/revive-t3/status, read by scripts/t3-watch.py, scripts/t3-inbox.py and hooks/t3-report.sh. orchestrator.t3.previous.json (morning takeover) is read by t3-bind
#   and status here only.
#   Calls scripts/peer-state.py (stale-seat check on claim, holder line on status) and, only
#   when the config has a "scopes" key or "scopeMode": "per-root", scripts/scope.py (which seat this
#   session's scope uses); t3-bind calls scripts/t3-wake.sh (the one takeover wake to the old holder).
#
# Why a marker file and not the session name: an editor tab title never reaches the
# session registry, and `claude -n <name>` only exists at start — but the coordinator
# seat must be handed over mid-conversation. Paths resolve through config-check.sh.
set -u

DIR="$(cd "$(dirname "$0")" && pwd)"
SELF="$DIR/orchestrator.sh"
CFG_DIR="$(bash "$DIR/config-check.sh" dir)"
MARKER="$CFG_DIR/state/orchestrator"
REG="$CFG_DIR/sessions"
# The file peer-state.py reads the seat's second signal out of, resolved the same way it does
# ($MM_SESSION_LOG > the sessionLog config key > ~/logs/session-log.md). Named, not assumed: a
# refusal that cannot say WHICH file is missing leaves the user with nothing to create.
SESSION_LOG="$(bash "$DIR/config-check.sh" session-log)"
command -v jq >/dev/null 2>&1 || { echo "jq is not installed — aborted."; exit 1; }

# Identify this session: walk up the process tree until a registry file matches.
me=""; p=$$
while [ -n "$p" ] && [ "$p" -gt 1 ] 2>/dev/null; do
  [ -f "$REG/$p.json" ] && { me="$p"; break; }
  p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')
done
[ -z "$me" ] && {
  echo "No session registry entry found for this process (looked in $REG)."
  echo "Are you running inside a Claude Code session? A sandboxed bash can hide the process tree from this script."
  exit 1; }
MY_ID=$(jq -r '.sessionId' "$REG/$me.json")
MY_NAME=$(jq -r '.name // "unnamed"' "$REG/$me.json")

# Scopes (README "Scopes"): with a non-empty "scopes" key the seat is the one of THIS session's
# scope, decided by the directory it was started in (its registry cwd). No key: nothing here runs.
# Trade-off: with scopes, status and release need python3 too; the escape hatch is removing the key.
SCOPE=""
if jq -e '([.scopes | arrays | .[]] | length > 0) or (.scopeMode == "per-root")' "$(bash "$DIR/config-check.sh" file)" >/dev/null 2>&1; then
  S=$(python3 "$DIR/scope.py" of "$(jq -r '.cwd | if type == "string" then . else "" end' "$REG/$me.json")" 2>/dev/null) || {
    echo "Scopes are configured, but this session's scope could not be resolved ($DIR/scope.py, python3). Nothing changed."; exit 1; }
  IFS=$'\t' read -r SCOPE SDIR _ <<<"$S"
  MARKER="$SDIR/orchestrator"
  # scopeMode per-root: a session started outside every project root has no seat (no catch-all).
  if [ "$SCOPE" = none ]; then
    case "${1:-status}" in
      claim|t3-bind|t3-handover) echo "REFUSED: this session was started outside every project root (scopeMode per-root): there is no coordinator seat here. Start the coordinator in the project's folder."; exit 1 ;;
      *) echo "Standalone: this session was started outside every project root (scopeMode per-root), so it has no scope and no coordinator."; exit 0 ;;
    esac
  fi
fi
# T3 Code (plan 1.1): the coordinator's thread binding beside the marker. reportUrl is a capability
# into a full-access thread: it is never printed, logged or put in argv.
SIDE="$(dirname "$MARKER")/orchestrator.t3.json"
# The predecessor a morning takeover deleted the sidecar of (no reportUrl in it): t3-bind files it as
# "previous", so status and the settle step still name its thread and report task.
PREVF="$(dirname "$MARKER")/orchestrator.t3.previous.json"
side() { jq -r "$1" "$SIDE" 2>/dev/null; }   # $1 = a jq filter that never selects reportUrl
side_id() { [ -f "$SIDE" ] && side '.sessionId // empty'; }
# Rewrite the sidecar from a jq filter on the old one ($1, args after it), 0600 from the first byte,
# atomically (tmp in the same dir + mv), so a reader never sees half a file or a looser mode.
side_write() {
  local f="$1" tmp; shift
  tmp=$(umask 077; mktemp "$SIDE.XXXXXX") || return 1
  if [ -f "$SIDE" ]; then jq "$@" "$f" "$SIDE" > "$tmp"; else jq -n "$@" "$f" > "$tmp"; fi     && chmod 600 "$tmp" && mv -f "$tmp" "$SIDE" || { rm -f "$tmp"; return 1; }
}
# This session's own T3 thread (F2): the one provider log keyed with its session id, ':' as '-'.
my_thread() {
  local m; m=$(grep -lF "\"session_id\":\"$MY_ID\"" "${T3CODE_HOME:-$HOME/.t3}"/userdata/logs/provider/events.*.log 2>/dev/null)
  [ -n "$m" ] && [ "$(printf '%s\n' "$m" | wc -l)" -eq 1 ] || return 1
  m=${m##*/events.}; printf '%s' "${m%.log}"
}
norm() { printf '%s' "${1//:/-}"; }
# Flags (anywhere after the subcommand): --t3-asleep-ok (only on the user's word), --morning (the
# morning thread; only with the standing word in the config key morningTakeover), --revive (the
# fresh coordinator started by day by scripts/t3-watch.py: the --morning route with its own word
# reviveTakeover and status file revive-t3/status, no morning-ritual line; a holder whose wrap
# closed its session needs no quiet time), --thread/--title/--task/--model (t3-bind, claim
# --thread), --to-thread/--to-title (t3-handover), --cancel (t3-handover: withdraw the open handover).
ASLEEP_OK=""; MORNING=""; REVIVE=""; F_THREAD=""; F_TITLE=""; F_TASK=""; F_MODEL=""; F_TO_THREAD=""; F_TO_TITLE=""; CANCEL=""; POS=()
CMD="${1:-status}"; [ $# -gt 0 ] && shift
while [ $# -gt 0 ]; do
  case "$1" in
    --t3-asleep-ok) ASLEEP_OK=1 ;;
    --morning)   MORNING=1 ;;
    --revive)    MORNING=1; REVIVE=1 ;;
    --thread)    F_THREAD="${2:-}"; shift ;;
    --title)     F_TITLE="${2:-}"; shift ;;
    --task)      F_TASK="${2:-}"; shift ;;
    --model)     F_MODEL="${2:-}"; shift ;;
    --to-thread) F_TO_THREAD="${2:-}"; shift ;;
    --to-title)  F_TO_TITLE="${2:-}"; shift ;;
    --cancel)    CANCEL=1 ;;
    *) POS+=("$1") ;;
  esac
  shift
done
set -- "$CMD" "${POS[@]}"
# The takeover route's words: the morning thread's, or the daytime one's.
ROUTE=--morning; WORD=morningTakeover; WHEN=morning
[ -n "$REVIVE" ] && { ROUTE=--revive; WORD=reviveTakeover; WHEN=daytime; }

# Alive = a registry entry with this sessionId, kind "interactive" and a pid that answers
# kill -0 — the same rule hooks/session-role.sh applies (the sessionId is the identity, .name
# is display only). A bg/daemon entry counts as a holder for NEITHER of the two.
alive_name() {  # $1 = sessionId -> name, if its process is still running
  cat "$REG"/*.json 2>/dev/null \
    | jq -r --arg id "$1" 'select(.sessionId==$id and .kind == "interactive") | [.pid, .name // "unnamed"] | @tsv' 2>/dev/null \
    | { while IFS=$'\t' read -r pid name; do
          kill -0 "$pid" 2>/dev/null && { printf '%s' "$name"; break; }
        done; }
}
held_id() { [ -f "$MARKER" ] && head -1 "$MARKER" | tr -d '[:space:]'; }
# Taking the marker is a read-check-write, and that is not one operation: three claims over the
# same stale holder each decided "take it" and each reported success (the role hook demoted the
# losers a turn later — after two ORCHESTRATOR banners had already been printed). Under flock the
# winner is decided before anyone writes; without flock the marker is written and read back, which
# still names whoever got there last. rc 3 = somebody else holds it now, rc 1 = the write itself
# failed. A failed write is never reported as a successful claim — a session that believes it holds
# a seat it does not is the same two-coordinator failure by another route.
take_marker() {
  mkdir -p "$(dirname "$MARKER")" 2>/dev/null || return 1
  if command -v flock >/dev/null 2>&1; then
    ( flock 9 || exit 1
      [ "$(held_id)" = "$HID" ] || exit 3
      printf '%s\n' "$MY_ID" > "$MARKER" ) 9<>"$MARKER"
    return $?
  fi
  [ "$(held_id)" = "$HID" ] || return 3      # it changed while we were deciding
  printf '%s\n' "$MY_ID" > "$MARKER" || return 1
  [ "$(held_id)" = "$MY_ID" ] || return 3    # ...or a moment after we wrote
}
# True only when the user explicitly disabled Remote Control at startup. String-compared
# on purpose: jq's // operator would swallow an explicit false, and an ABSENT key must
# not trigger the reminder (RC-off is no default on other people's machines).
rc_off() { [ "$(jq -r '.remoteControlAtStartup' "$CFG_DIR/settings.json" 2>/dev/null)" = "false" ]; }

# How long a wrapped holder must have been quiet before its seat may be taken without asking it.
# 60 = the regular prompt-cache TTL: under the hour the holder's cache is usually still warm and
# an appeal ("please release the seat") costs it very little — past it the appeal makes it re-pay
# its ENTIRE conversation as fresh input tokens, which is the whole reason this route exists.
# Not a guarantee: under usage overage the TTL drops to five minutes, so 60 is an upper bound on
# "cheap to wake", not a promise — which is why it is an env var and not a constant.
STALE_MIN="${MM_STALE_SEAT_MIN:-60}"
# How long ANY holder must have been quiet before its seat counts as expired, closing line or not
# (issue #1). Six hours is past every prompt cache and past a working day's lunch break: a holder
# that quiet re-pays its whole context when woken, and the session log that the wrap would have
# completed is either already completed or the holder did nothing at all in that time. Observed:
# a coordinator idle 12h26m, log entry completed, no closing line - BUSY, and the only way out was
# waking it (~500k tokens) or deleting the marker by hand.
EXPIRED_MIN="${MM_EXPIRED_SEAT_MIN:-360}"
# Checked inside `claim`, and only where the value is actually used — NOT at file scope. `status`
# and `release` must keep working whatever this variable contains: release is the emergency exit
# that switches the regime off after a coordinator died, and a stray export in someone's shell
# profile must not block it with a message about an unrelated feature.
check_min() {  # $1 = the shell variable holding the value, $2 = the env name it came from
  local v="${!1}" why=""
  case "$v" in
    ''|*[!0-9]*)  why="is not a whole number of minutes" ;;
    ????????*)    why="is far outside 1..525600 minutes" ;;   # 8+ digits, see the int64 note below
    # 10#: a leading zero is a minute count to a human and octal to bash — $((08 * 60)) aborts the
    # whole script with "value too great for base", no refusal, no explanation. The upper bound is
    # the other half of the same arithmetic: it is int64, so from ~1.5e17 on the value * 60 wraps
    # NEGATIVE and every idle age clears the threshold — the huge value someone sets to switch this
    # route OFF would take every seat instead. Out of range keeps the seat; that is the direction
    # an absurd value was reaching for anyway.
    *) v=$((10#$v)); printf -v "$1" '%s' "$v"
       [ "$v" -ge 1 ] && [ "$v" -le 525600 ] \
         || why="is not between 1 and 525600 minutes (one year)" ;;
  esac
  [ -z "$why" ] && return 0
  echo "$2=\"${!2:-}\" $why — refused; the coordinator seat stays where it is."
  exit 1
}

# What the holder is doing, read off DISK (its registry entry, transcript and log) by
# peer-state.py — the holder itself is never messaged and pays nothing. Sets W (wrapped:
# yes/no/unknown), LOGOK (its session log entry says completed: true/false/null), IDLE_S/IDLE,
# CTX, EV (the signals that decided W), LAST (its own last line), TR (its transcript path), and
# NOREAD when the reader could not be run at all. All empty when the reader is absent, fails, or answers unparseably:
# an empty W means "we do not know", and every caller must then treat the holder as working.
# Fail closed — two coordinators at once is a worse failure than one expensive wake.
read_peer() {  # $1 = sessionId
  W=""; LOGOK=""; IDLE_S=""; IDLE=""; CTX=""; EV=""; LAST=""; TR=""; NOREAD=""; CLOSED=""
  [ -f "$DIR/peer-state.py" ] || { NOREAD="scripts/peer-state.py is not there"; return 0; }
  # jq is checked at the top of this script; python3 is checked here and not there, because
  # only this route needs it — status and release must not die on a machine without it.
  command -v python3 >/dev/null 2>&1 || { NOREAD="python3 is not installed"; return 0; }
  # Bounded on purpose: a reader that hangs (huge transcript, NFS-backed home) would stall an
  # interactive claim for as long as it hangs. A timeout is just another reader failure — no
  # answer, no takeover. Unquoted so an absent `timeout` drops out of the command line entirely.
  TMO=""; command -v timeout >/dev/null 2>&1 && TMO="timeout 10"
  PEER_JSON=$($TMO python3 "$DIR/peer-state.py" --session-id "$1" --json 2>/dev/null) || {
    NOREAD="peer-state.py failed or timed out"; return 0; }
  # log_completed is stringified, never empty: tab is IFS whitespace, so an empty field would
  # shift every column after it.
  PEER_ROW=$(printf '%s' "$PEER_JSON" | jq -er '.[0]
      | select(.wrapped != null and .idle_seconds != null)
      | [.wrapped, (.log_completed | tostring), .idle_seconds, (.idle // "?"), (.ctx // "?"),
         ((.evidence // []) | join("; ") | gsub("\t"; " ")),
         ((.last // "-") | gsub("\t"; " ")), (.transcript // "-")] | @tsv' 2>/dev/null) || return 0
  IFS=$'\t' read -r W LOGOK IDLE_S IDLE CTX EV LAST TR <<<"$PEER_ROW"
  # Its closed marker decided the verdict (its wrap ran): the morning route then writes no second one.
  # An asleep T3 holder has no registry entry left, so its log entry (looked up by name) reads null.
  CLOSED=$(printf '%s' "$PEER_JSON" | jq -r 'if .[0].closed_marker then "yes" else "no" end' 2>/dev/null)
}

# Expired (issue #1): past EXPIRED_MIN the holder's closing line is no longer required. The reader
# must still have READ the holder (W yes|no — "unknown" or no answer fails closed, as everywhere in
# this script), and nothing of that session may have moved in that time: not its transcript
# (IDLE_S) and not the folder beside it, where a foreground sub-agent and tool results keep writing
# while the main transcript stays quiet. A find that cannot read that folder counts as activity.
# ponytail: a background Bash job writes to /tmp/claude-<uid>/…/tasks/, not here, so a holder
# babysitting a 6 h+ job reads as expired; accepted, quiet that long is what the issue calls expired.
expired() {
  case "$W" in yes|no) ;; *) return 1 ;; esac
  [ "${IDLE_S:-x}" -ge "$((EXPIRED_MIN * 60))" ] 2>/dev/null || return 1
  local d="${TR%.jsonl}" hit
  [ -f "$TR" ] || return 1                   # no transcript read = nothing to measure the quiet on
  [ -d "$d" ] || return 0
  hit=$(find "$d" -type f -mmin "-$EXPIRED_MIN" -print -quit 2>/dev/null) || { FOLDER_MOVED=1; return 1; }
  [ -z "$hit" ] || { FOLDER_MOVED=1; return 1; }
}
log_state() {
  case "$LOGOK" in
    true)  echo "completed" ;;
    false) echo "NOT completed (its last entry says otherwise; work may be unfinished, see its transcript)" ;;
    *)     if [ -f "$SESSION_LOG" ]; then echo "no entry under its name"; else echo "none (no session log at $SESSION_LOG)"; fi ;;
  esac
}
# The holder's wrap entry, written FOR it by the session that took the expired seat: the documented
# shape (README, "The session log"), appended at the end, a day heading first when the file's last one
# is not today, and the closed marker keyed by the holder's sessionId, so the tab list reads it as
# finished from now on. Nothing in it is invented: idle, log state and last line are what was read.
BF_WHY="coordinator seat expired"; BF_ON="taking the expired coordinator seat"; BF_MIN_VAR=EXPIRED_MIN
backfill() {
  local day hhmm last
  day=$(date +%F); hhmm=$(date +%H:%M)
  mkdir -p "$(dirname "$SESSION_LOG")" 2>/dev/null
  last=$(sed -nE 's/^##[[:space:]]+([0-9]{4}-[0-9]{2}-[0-9]{2})[[:space:]]*$/\1/p' "$SESSION_LOG" 2>/dev/null | tail -1)
  {
    [ "$last" = "$day" ] || printf '\n## %s\n' "$day"
    printf '\n### %s – [%s] – %s, wrap backfilled\n' "$hhmm" "${BF_NAME:-${HNAME%% *}}" "$BF_WHY"
    printf -- '- Backfilled by %s (%s) on %s; the holder was NOT messaged.\n' "$MY_NAME" "$MY_ID" "$BF_ON"
    printf -- '- Idle %s (threshold %s min); its own session-log entry: %s.\n' "$IDLE" "${!BF_MIN_VAR}" "$(log_state)"
    printf -- '- Its last line: %s\n' "$LAST"
    printf -- '- Status: completed\n'
    printf -- '- Session: closed · %s — backfilled by %s at %s %s\n' "$HID" "$MY_NAME" "$day" "$hhmm"
  } >> "$SESSION_LOG" || return 1
  # Its open-items drop gets a WRAPPED line too, noting that its items were not swept. The closed
  # marker above already keeps `open-items.py list` from calling the holder "died unwrapped" (and the
  # next ritual from resuming it, the wake this takeover exists to avoid); the line says so in the drop.
  local drop="$CFG_DIR/open-items/${HID:0:8}-session-notes.md"
  [ -f "$drop" ] && printf -- '- WRAPPED %s · backfilled by %s at %s (%s; items not swept, file the open keys from list)\n' \
    "$hhmm" "$MY_NAME" "$day" "$BF_WHY" >> "$drop"
  return 0
}

# claim --morning's outcome for the morning chain (README "Morning coordinator in T3 Code"): the
# trigger's status <seat dir>/morning-t3/status says "posted" while its thread has not claimed, and
# hooks/t3-report.sh and scripts/t3-watch.py hold every wake into the night coordinator meanwhile.
# Every exit of claim --morning ends that hold (claimed / refused); a refusal also reaches the user,
# because the night coordinator keeps the seat and the morning thread sits there waiting. The refused
# claimer's sessionId goes into the 5th column: t3-report.sh keeps holding that one session's turns
# (the user already has the REFUSED notice), so the refusal does not wake the night coordinator.
# A lost race (RACE LOST) writes nothing: the winner's claim records the outcome.
morning_outcome() {
  local rc=$? f d st state cmd msg
  f="$(dirname "$MARKER")/$([ -n "$REVIVE" ] && echo revive || echo morning)-t3/status"
  IFS=$'\t' read -r d st at _ < "$f" 2>/dev/null || return 0
  # --revive: a post from before midnight counts too (t3-watch.py reads its outcome for 24 h)
  case "$at" in ''|*[!0-9]*) at=0 ;; esac
  { [ "$d" = "$(date +%F)" ] || { [ -n "$REVIVE" ] && [ $(( $(date +%s) - at )) -lt 86400 ]; }; } \
    && [ "$st" = posted ] && [ -z "${RACE_LOST:-}" ] || return 0
  if [ "$rc" -eq 0 ]; then state=claimed; else state=refused; fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$d" "$state" "$(date +%s)" "$$" "$MY_ID" > "$f.tmp" 2>/dev/null && mv -f "$f.tmp" "$f"
  [ "$state" = refused ] && [ -z "$REVIVE" ] || return 0     # --revive: scripts/t3-watch.py tells the user
  cmd=$(jq -r '.notifyCommand // ""' "$(bash "$DIR/config-check.sh" file)" 2>/dev/null)
  msg="🔴 The morning coordinator could not take over: the night coordinator keeps the seat

Today's morning thread in T3 says why and waits there.
Open it in T3 and answer it, or close it if the night coordinator should stay.
Detail: claim --morning exit $rc"
  [ -n "$cmd" ] && { printf '%s\n' "$msg" | sh -c "$cmd" notify "$msg" >/dev/null 2>&1 || echo "WARNING: the refusal notice could not be sent (notifyCommand)."; }
  return 0
}

HID=$(held_id); HNAME=""; [ -n "$HID" ] && HNAME=$(alive_name "$HID")
# A holder alive in ANOTHER scope (a root was added, moved or nested over its start dir) does not
# hold this seat: the role hook already calls it "not visibly alive", so claim and release <id> must
# work here too. Fail closed: only a successful resolution to a different scope clears HNAME.
HSCOPE=""; HUNKNOWN=""
if [ -n "$SCOPE" ] && [ -n "$HNAME" ]; then
  HCWD=$(cat "$REG"/*.json 2>/dev/null \
    | jq -r --arg id "$HID" 'select(.sessionId==$id and .kind == "interactive")
        | [.pid, (.cwd | if type == "string" and . != "" then . else "-" end)] | @tsv' 2>/dev/null \
    | { while IFS=$'\t' read -r pid c; do kill -0 "$pid" 2>/dev/null && { printf '%s' "$c"; break; }; done; })
  if [ -n "$HCWD" ]; then
    # rc 3 = its worktree could not be resolved (git failed): unknown scope, so no takeover at all.
    if HS=$(python3 "$DIR/scope.py" of "$HCWD" 2>/dev/null); then
      [ "${HS%%$'\t'*}" != "$SCOPE" ] && { HSCOPE="${HS%%$'\t'*}"; HNAME=""; }
    else HUNKNOWN=1; fi
  fi
fi
moved_note() {  # the reason a living holder does not count, when that is the reason
  if [ -n "$HSCOPE" ]; then
    echo "(The holder $HID is alive, but it now belongs to scope $HSCOPE, so it no longer holds this seat.)"
  fi
}
if [ -n "$SCOPE" ]; then echo "Scope: $SCOPE (seat marker $MARKER)"; fi

case "${1:-status}" in
  claim)
    # The morning route (README "Morning coordinator in T3 Code"): the user's standing word lives in
    # the config, so no one is asked at runtime. Without it --morning refuses outright, whatever the
    # seat looks like: a flag that silently degrades to a plain claim would hide a missing word.
    if [ -n "$MORNING" ]; then
      trap morning_outcome EXIT
      OKBY=$(jq -r --arg w "$WORD" 'if (.[$w] | type) == "object" and .[$w].allowed == true
                    then (.[$w].okBy | strings | select(test("\\S"))) else empty end' \
               "$(bash "$DIR/config-check.sh" file)" 2>/dev/null)
      [ -n "$OKBY" ] || {
        echo "REFUSED: claim $ROUTE needs the user's standing word in the config: \"$WORD\": {\"allowed\": true,"
        echo "  \"okBy\": \"<who, date>\"} (/middle-management-setup). Nothing changed."
        exit 1; }
    fi
    if [ -n "$HUNKNOWN" ] && [ "$HID" != "$MY_ID" ]; then
      echo "BUSY: the coordinator \"$HNAME\" is alive, but its scope cannot be resolved right now (scope.py: git failed on"
      echo "its worktree $HCWD). The seat stays where it is; try again once git answers."
      exit 1
    fi
    # T3 handover (D0, wake-flow.md): the outgoing coordinator named THIS thread with t3-handover, so
    # the successor takes the seat whether the holder is still working, wrapping or asleep. The thread
    # is --thread (from t3_thread_list currentThreadId) or this session's provider log.
    HANDOVER=""
    if [ -n "$HID" ] && [ "$HID" != "$MY_ID" ] && [ "$(side_id)" = "$HID" ]; then
      TO=$(side '.handover.toThreadId // empty'); MYT="${F_THREAD:-$(my_thread)}"
      if [ -n "$TO" ] && [ -n "$MYT" ] && [ "$(norm "$TO")" = "$(norm "$MYT")" ]; then
        HANDOVER=1; echo "HANDOVER: $(side '.title // "the coordinator"') handed this seat to this thread ($MYT). Taking it over."
        echo "  next: create your report task and run t3-bind; it wakes the previous holder once."
      fi
    fi
    # Asleep is not gone (plan 1.2.6, F13): T3 ends an idle thread's process after 30 min, the seat
    # holder then has no live registry entry, but its thread still wakes on every message.
    if [ -z "$HANDOVER" ] && [ -n "$HID" ] && [ -z "$HNAME" ] && [ "$HID" != "$MY_ID" ] && [ "$(side_id)" = "$HID" ]; then
      if [ -z "$ASLEEP_OK" ] && [ -z "$MORNING" ]; then
        echo "REFUSED: the coordinator $HID is asleep in T3 thread \"$(side '.title // "?"')\" ($(side '.threadId // "?"')), not gone."
        echo "Wake it: t3_thread_send $(side '.threadId // "?"') (a message wakes a T3 thread). A handover goes through"
        echo "its t3-handover. Only on your user's explicit word: claim --t3-asleep-ok (the morning thread: claim --morning,"
        echo "which needs that word stored in the config key morningTakeover)."
        exit 1
      fi
      OLD_TASK=$(side '.reportTaskId // "?"'); OLD_THREAD=$(side '.threadId // "?"')
      if [ -n "$MORNING" ] && [ -z "$ASLEEP_OK" ]; then
        # Asleep is proven (no live process, the sidecar names it); quiet is read off disk on top, so a
        # holder that was still typing a minute before its thread went idle keeps its seat. Fail closed.
        check_min STALE_MIN MM_STALE_SEAT_MIN
        read_peer "$HID"
        # --revive: a holder whose own wrap closed its session (closed marker) is done; no quiet time.
        case "$W" in
          yes|no) { [ -n "$REVIVE" ] && [ "$CLOSED" = yes ]; } || [ "${IDLE_S:-x}" -ge "$((STALE_MIN * 60))" ] 2>/dev/null || {
                    echo "REFUSED ($ROUTE): the asleep coordinator $HID moved $IDLE ago (threshold ${STALE_MIN} min, MM_STALE_SEAT_MIN)."
                    echo "  It may still be in use. Nothing changed; your user decides (claim --t3-asleep-ok on their word)."
                    exit 1; } ;;
          *) echo "REFUSED ($ROUTE): the asleep coordinator $HID could not be read off disk (${NOREAD:-no usable answer from peer-state.py})."
             echo "  Without that read the takeover fails closed. Nothing changed."
             exit 1 ;;
        esac
        BF_NAME="$(side '.title // empty')"; [ -n "$BF_NAME" ] || BF_NAME="${HID:0:8}"
        if [ -z "$REVIVE" ]; then echo "MORNING TAKEOVER (standing word: $OKBY): the coordinator \"$BF_NAME\" is asleep in T3 thread $OLD_THREAD and"
        else echo "DAYTIME TAKEOVER (--revive, standing word: $OKBY): the coordinator \"$BF_NAME\" (session $HID) is asleep in T3 thread $OLD_THREAD and"; fi
        echo "  has not moved in $IDLE ($([ "$CLOSED" = yes ] && echo "its wrap closed its session" || echo "threshold ${STALE_MIN} min")). Taking the seat; the holder is NOT messaged."
        echo "  log      : $(log_state)"
        echo "  last line: $LAST"
        # The sidecar goes (its reportUrl must ring nobody's thread any more); who it named stays on
        # record, without the URL, for status and the settle step: the note, written only once the
        # marker is won (a lost race changes nothing), names its claimer, and only that claimer's
        # t3-bind consumes it.
        PREV_NOTE=$(jq -c --arg by "$MY_ID" '{sessionId, threadId, title, reportTaskId, by: $by}' "$SIDE" 2>/dev/null)
        DROP_SIDE=morning
        if [ "$LOGOK" != true ] && [ "$CLOSED" != yes ]; then
          BACKFILL=1; BF_WHY="coordinator asleep at the $WHEN takeover"; BF_ON="the $WHEN takeover (standing word: $OKBY)"; BF_MIN_VAR=STALE_MIN
        fi
      else
        DROP_SIDE=override
      fi
    elif [ -n "$MORNING" ] && [ -z "$HANDOVER" ] && [ -n "$HID" ] && [ -z "$HNAME" ] && [ "$HID" != "$MY_ID" ] && [ -z "$HSCOPE" ]; then
      # A gone holder outside T3 (closed tab, no sidecar): the seat was free to take before; the morning
      # route adds its wrap when its log entry is not completed and the reader could read it.
      read_peer "$HID"
      case "$W" in yes|no)
        if [ "$LOGOK" != true ] && [ "$CLOSED" != yes ]; then
          BF_NAME="${HID:0:8}"; check_min STALE_MIN MM_STALE_SEAT_MIN
          BACKFILL=1; BF_WHY="coordinator gone at the $WHEN takeover"; BF_ON="the $WHEN takeover (standing word: $OKBY)"; BF_MIN_VAR=STALE_MIN
        fi ;;
      esac
    fi
    if [ -z "$HANDOVER" ] && [ -n "$HNAME" ] && [ "$HID" != "$MY_ID" ]; then
      # Its tab is open — but it may have wrapped last night and simply never been closed.
      # Ask the disk instead of the session: only a holder that demonstrably wrapped AND has
      # been quiet past the cache window loses its seat, and the evidence is printed so the
      # takeover is auditable in this transcript.
      check_min STALE_MIN MM_STALE_SEAT_MIN; check_min EXPIRED_MIN MM_EXPIRED_SEAT_MIN
      # An expiry under the stale threshold would take a seat the two-signal rule still protects.
      [ "$EXPIRED_MIN" -ge "$STALE_MIN" ] || {
        echo "MM_EXPIRED_SEAT_MIN=$EXPIRED_MIN is below MM_STALE_SEAT_MIN=$STALE_MIN — refused; the coordinator seat stays where it is."
        exit 1; }
      read_peer "$HID"
      # Below MM_EXPIRED_SEAT_MIN: TWO agreeing signals, not one. The tab list (peer-state.py --wrapped) runs on the closing
      # line alone and may be generous: its false positive costs the user one glance at a tab. The
      # seat may not be, because two coordinators at once is the worst failure this plugin can
      # produce — and the sentence that decides it ("the tab can be closed") is one a WORKING
      # coordinator writes after every wrap, about somebody else's tab. So a takeover needs the
      # holder's own closing line AND its session-log entry reading completed, and the idle age on
      # top of both. One signal short is an appeal, not a takeover — until the seat expires.
      if [ "$W" = "yes" ] && [ "$LOGOK" = "true" ] \
         && [ "${IDLE_S:-x}" -ge "$((STALE_MIN * 60))" ] 2>/dev/null; then
        echo "STALE SEAT: \"$HNAME\" reads as wrapped — closing line AND session log agree — and has not moved in $IDLE. Taking it over."
        echo "  holder   : \"$HNAME\" ($HID), idle $IDLE, ctx $CTX tokens — what waking it would cost"
        echo "  signals  : $EV"
        echo "  last line: $LAST"
        echo "  (Read off disk by peer-state.py; the holder was NOT messaged. Threshold: ${STALE_MIN} min.)"
      elif expired; then
        # Past the long threshold the appeal is the expensive route by definition: the holder's
        # cache is long cold. Take the seat and write the wrap it never wrote — never message it.
        if [ "$LOGOK" = "true" ]; then why="its session log entry reads completed"
        else why="nothing in its transcript or session folder moved in that time"; fi
        echo "EXPIRED SEAT: \"$HNAME\" has not moved in $IDLE (threshold ${EXPIRED_MIN} min) and $why. Taking it over."
        echo "  holder   : \"$HNAME\" ($HID), idle $IDLE, ctx $CTX tokens — what waking it would cost"
        echo "  log      : $(log_state)"
        echo "  signals  : $EV"
        echo "  last line: $LAST"
        echo "  (Read off disk by peer-state.py; the holder was NOT messaged. Its wrap entry is backfilled.)"
        BACKFILL=1
      else
        # "No entry for this session" and "no log on this machine at all" read identically in the
        # reader (log_completed stays null for both) and are completely different problems: the
        # first waits for that session's wrap, the second means nothing will EVER produce the
        # signal until a log exists. A stranger hitting the second one got told to look for an
        # entry in a file that was not there. So the file itself is tested here, and the refusal
        # names it, who writes it, and the way out when the holder is dead.
        NOLOG=""
        if [ -n "${FOLDER_MOVED:-}" ]; then W=folder; fi
        case "$W" in
          folder) why="its transcript is quiet for $IDLE, but its session folder (${TR%.jsonl}) moved within ${EXPIRED_MIN} min — a sub-agent or tool is still writing, so it is not expired" ;;
          yes) case "$LOGOK" in
                 true)  why="it wrapped, but has been idle only $IDLE (threshold ${STALE_MIN} min) — its prompt cache is probably still warm, so appealing there is cheap" ;;
                 false) why="its last line reads as wrapped, but its own session log entry is not completed (idle $IDLE) — that is one of the two signals the seat needs, so this stays an appeal" ;;
                 *)     if [ -f "$SESSION_LOG" ]; then
                          why="its last line reads as wrapped, but there is no session log entry under its name (idle $IDLE) — that is one of the two signals the seat needs, so this stays an appeal"
                        else
                          NOLOG=1
                          why="its last line reads as wrapped, but this machine has no session log at all (idle $IDLE) — the second signal the seat needs cannot exist yet, so this stays an appeal"
                        fi ;;
               esac ;;
          no)  why="it is alive and still working (last activity $IDLE ago) — waking it costs it its whole context" ;;
          *)   why="peer-state.py gave no usable answer about it (${NOREAD:-no usable row in its output}), so it counts as working" ;;
        esac
        echo "BUSY: the coordinator is already \"$HNAME\" — $why."
        if [ -n "$NOLOG" ]; then
          echo "  the log it reads: $SESSION_LOG   (set another path with sessionLog via /middle-management-setup)"
          echo "  who writes it   : the middle-management:wrap skill — ONE wrap in \"$HNAME\" files the entry, and this claim works"
          echo "  session is dead : bash $SELF release $HID   (only when your user says that tab is gone)"
        fi
        case "$W" in yes|no) echo "  expires  : once nothing of it moves for ${EXPIRED_MIN} min (MM_EXPIRED_SEAT_MIN) — then claim takes the seat and backfills its wrap" ;; esac
        echo "Release it there (bash $SELF release) or ask your user, then claim again here."
        exit 1
      fi
    fi
    take_marker; TOOK=$?
    if [ "$TOOK" -eq 3 ]; then
      RACE_LOST=1
      echo "RACE LOST: another session claimed the seat while this one was deciding — the marker"
      echo "now names $(held_id), not this session (\"$MY_NAME\"). This session is NOT the coordinator."
      echo "Check with 'bash $SELF status' and only claim again if your user still wants it here."
      exit 1
    fi
    if [ "$TOOK" -ne 0 ]; then
      echo "FAILED: could not write the marker $MARKER — this session is NOT the coordinator."
      echo "Is that path a directory, or the filesystem full or read-only? The seat is unchanged."
      exit 1
    fi
    echo "OK: this session (\"$MY_NAME\") is the coordinator from now on."
    # The old binding goes only now that the marker is won, so a lost race leaves it untouched. A
    # predecessor note from an earlier morning claim that never bound is dropped by any later claim
    # of another session (this session's own note survives its re-claim).
    [ "$(jq -r '.by // empty' "$PREVF" 2>/dev/null)" = "$MY_ID" ] || rm -f "$PREVF"
    if [ -n "${DROP_SIDE:-}" ] && [ "$(side_id)" = "$HID" ]; then
      [ "$DROP_SIDE" = morning ] && [ -n "${PREV_NOTE:-}" ] && { ( umask 077; printf '%s\n' "$PREV_NOTE" > "$PREVF" ) 2>/dev/null || rm -f "$PREVF"; }
      rm -f "$SIDE"
      if [ "$DROP_SIDE" = morning ]; then
        echo "SETTLE the predecessor: delete_scheduled_task $OLD_TASK (its report task, bound to thread $OLD_THREAD),"
        echo "  then settle that thread$([ -z "$REVIVE" ] && echo " (morning-ritual step 3)"). Never t3_thread_send it: that re-pays its whole context."
      else
        echo "OVERRIDE (--t3-asleep-ok): the sidecar of the asleep coordinator is deleted. Delete its old report"
        echo "  task too: delete_scheduled_task $OLD_TASK (bound to thread $OLD_THREAD)."
      fi
    fi
    # Only the winner of the marker writes the backfill, so a lost race never files a second one.
    if [ -n "${BACKFILL:-}" ]; then
      if backfill 2>/dev/null; then
        echo "BACKFILLED: wrap entry for \"${BF_NAME:-$HNAME}\" appended to $SESSION_LOG (- Session: closed · $HID)."
      else
        echo "WARNING: the seat is yours, but the backfill could not be appended to $SESSION_LOG —"
        echo "  write the holder's wrap entry by hand (middle-management:wrap, step 4) with: - Session: closed · $HID"
      fi
    fi
    # NB: an `[ … ] && echo` chain here would make a successful claim exit 1.
    if [ -n "$HID" ] && [ -z "$HNAME" ]; then
      if [ -n "$HSCOPE" ]; then moved_note
      else echo "(The previous holder is no longer running — marker taken over.)"; fi
    fi
    # Issue #2, changed in 0.20.4 (the user: "ritual only on my word"): the morning thread (--morning)
    # runs the ritual itself; a plain claim only OFFERS it, on the user's word, when the headless run
    # did not deliver it. The window is the epoch of the last delivered ritual.
    # With scopes the window is this seat's scope's (<scope state dir>/morning-ritual/window); for
    # the default scope that is <config dir>/state/morning-ritual/window, as without scopes.
    WIN="$(cat "$(dirname "$MARKER")/morning-ritual/window" 2>/dev/null)"; case "$WIN" in ''|*[!0-9]*) WIN=0 ;; esac
    MIDNIGHT=$(( $(date +%s) - 10#$(date +%H) * 3600 - 10#$(date +%M) * 60 - 10#$(date +%S) ))
    if [ "$WIN" -lt "$MIDNIGHT" ] && [ -z "$REVIVE" ]; then   # --revive: no ritual, the answers first
      if [ -n "$MORNING" ]; then
        echo "No morning ritual was delivered today — run middle-management:morning-ritual now (step 6, your user's to-do list, at least)."
      else
        echo "No morning ritual was delivered today: offer it to your user (middle-management:morning-ritual, or step 6 alone for the to-do list); run it on their word."
      fi
    fi
    # 0.18.0, default since 0.19.0 (README, configuration list): the rule for the coordinator's
    # model, on every claim. Absent/null = the shipped default; "" or blank = off (like handoverTokens 0).
    RULE_DEFAULT="the highest model available"
    CFGF=$(bash "$DIR/config-check.sh" file 2>/dev/null)
    if [ -r "$CFGF" ]; then
      RULE=$(jq -r --arg d "$RULE_DEFAULT" '.coordinatorModelRule // $d | strings | select(test("\\S"))' "$CFGF" 2>/dev/null) || RULE=$RULE_DEFAULT
    else RULE=$RULE_DEFAULT; fi
    if [ -n "$RULE" ]; then
      echo "Coordinator model: $RULE. Compare your model with the list of available models (in T3 Code: orchestrator_capabilities); a better match is listed: say so in your first line and hand the seat to a session on that model (in T3 Code: t3_thread_launch, then t3-handover; /orchestrator \"T3 Code\" item 5). Your successor and the scheduled morning coordinator get that model too."
    fi
    if rc_off; then
      echo ""
      echo "Remote Control is disabled at startup on this machine — coordinator sessions"
      echo "usually want it ON so your user can follow along remotely. If so, type"
      echo "/remote-control in THIS session (no script can do that for you)."
      echo "A fresh coordinator session can start with it on: claude --rc -n orchestrator"
    fi
    ;;
  release)
    # Invariant: only the holder gives up the seat. The one exception: the holder is not
    # visibly alive AND the calling session names its sessionId (printed by 'status') — nobody
    # types that by accident, and a coordinator in the middle of a reconnect looks dead for a
    # moment. This is also how the regime is switched OFF after the coordinator's process ended.
    if [ -z "$HID" ]; then echo "There is no coordinator — nothing to release."; exit 0; fi
    RTASK=""; [ "$(side_id)" = "$HID" ] && RTASK=$(side '.reportTaskId // empty')
    if [ "$HID" != "$MY_ID" ] && [ -z "$HNAME" ] && [ "${2:-}" = "$HID" ] && [ "$(side_id)" = "$HID" ] && [ -z "$ASLEEP_OK" ]; then
      echo "REFUSED: $HID is asleep in T3 thread \"$(side '.title // "?"')\" ($(side '.threadId // "?"')), not gone."
      echo "Wake it: t3_thread_send $(side '.threadId // "?"'). Only on your user's explicit word:"
      echo "  bash $SELF release $HID --t3-asleep-ok"
      exit 1
    fi
    if [ "$HID" != "$MY_ID" ]; then
      if [ -n "$HNAME" ]; then
        echo "REFUSED: the coordinator is \"$HNAME\", not this session (\"$MY_NAME\")."
        echo "Only the holder gives up the seat — have it run release there (bash $SELF release)."
        exit 1
      fi
      if [ "${2:-}" != "$HID" ]; then
        echo "REFUSED: the marker points at $HID — this session is not the holder, and the holder"
        echo "is not visibly alive right now (ended OR in the middle of a reconnect)."
        moved_note
        echo "Only if your user says the coordinator session is gone:"
        echo "  bash $SELF release $HID"
        exit 1
      fi
    fi
    rm -f "$MARKER" "$PREVF"
    [ "$(side_id)" = "$HID" ] && rm -f "$SIDE"
    [ -n "$RTASK" ] && echo "T3: the sidecar is deleted. Delete the report task now: delete_scheduled_task $RTASK"
    if [ "$HID" = "$MY_ID" ]; then
      echo "OK: seat released. There is no coordinator now — the role regime is OFF."
    else
      echo "OK: the marker pointing at the no longer visible session $HID is removed."
      echo "There is no coordinator now — the role regime is OFF."
    fi
    ;;
  status)
    echo "This session: \"$MY_NAME\" ($MY_ID)"
    if [ -f "$PREVF" ] && [ "$(jq -r '.by // empty' "$PREVF" 2>/dev/null)" = "$HID" ]; then
      echo "Predecessor:  $(jq -r '"thread \(.threadId // "?") \"\(.title // "?")\", session \(.sessionId // "?"), report task \(.reportTaskId // "?") (morning takeover; settle it)"' "$PREVF" 2>/dev/null)"
    fi
    if [ -f "$SIDE" ]; then   # never the URL
      echo "T3 sidecar:   $(side '"thread \(.threadId // "?") \"\(.title // "?")\", session \(.sessionId // "?"), model \(.model // "?"), report task \(.reportTaskId // "?")"')"
      [ -n "$(side '.handover // empty')" ] && echo "              handover open to $(side '"\(.handover.toTitle // "?") (thread \(.handover.toThreadId // "?")) since \(.handover.since // 0 | todate)"')"
      [ -n "$(side '.previous // empty')" ] && echo "              previous holder $(side '"\(.previous.title // "?") (thread \(.previous.threadId // "?"), session \(.previous.sessionId // "?"))"')"
    fi
    if [ -z "$HID" ];      then echo "Coordinator:  none — the role regime is OFF."
    elif [ -z "$HNAME" ];  then echo "Coordinator:  the marker points at a session that is not visibly alive ($HID) — 'claim' takes it over, 'release $HID' clears it."
      moved_note
    elif [ "$HID" = "$MY_ID" ]; then echo "Coordinator:  this session."
    else
      echo "Coordinator:  \"$HNAME\""
      # Same disk read as claim: "appeal or take it" should be answerable without a second command.
      read_peer "$HID"
      if [ -n "$W" ]; then
        echo "              idle $IDLE, wrapped $W, session log completed $LOGOK, ctx $CTX tokens"
        echo "              'claim' takes the seat when BOTH read finished and it has been idle over ${STALE_MIN} min,"
        echo "              or once nothing of it moved for ${EXPIRED_MIN} min (expired: its wrap is backfilled)."
      fi
    fi
    ;;
  t3-bind)
    # Plan 1.2 step 3: the holder binds its T3 thread and report task. The webhook URL comes on stdin.
    [ "$HID" = "$MY_ID" ] || { echo "REFUSED: this session does not hold the seat (claim first)."; exit 1; }
    [ -n "$F_THREAD" ] && [ -n "$F_TITLE" ] && [ -n "$F_TASK" ] && [ -n "$F_MODEL" ] \
      || { echo "Usage: orchestrator.sh t3-bind --thread <id> --title <t> --task <taskId> --model <m>   (report URL on stdin)"; exit 64; }
    URL=$(head -c 4096 | tr -d '[:space:]')
    # Trust boundary: the same shape t3-wake.sh accepts (it lands in a curl config line).
    printf '%s' "$URL" | grep -Eq '^https?://[^"\\[:space:]]+$' \
      || { echo "REFUSED: stdin carries no usable http(s) report URL. Nothing changed."; exit 1; }
    OLD_SID=$(side_id); PREV='null'; OLD_RT=""
    if [ -n "$OLD_SID" ] && [ "$OLD_SID" != "$MY_ID" ]; then
      PREV=$(jq -c '{sessionId, threadId, title, reportTaskId}' "$SIDE" 2>/dev/null) || PREV='null'
      # The takeover wake goes to the PREVIOUS report address, so it is sent before the overwrite.
      # --notice: the old holder is a worker from this message on, so no line for the coordinator.
      TXT=$(umask 077; mktemp) && printf 'seat taken over by %s (thread %s)\n' "$F_TITLE" "$F_THREAD" > "$TXT"
      MM_SCOPE="${SCOPE:-default}" MM_SESSION_ID="$MY_ID" bash "$DIR/t3-wake.sh" "$F_TITLE" --notice "$TXT" >/dev/null 2>&1; WRC=$?
      rm -f "$TXT"
      if [ "$WRC" -eq 0 ]; then echo "Woke the previous holder $(side '.title // "?"') ($(side '.threadId // "?"')): seat taken over."
      else echo "WARNING: the previous holder was NOT woken (t3-wake rc $WRC). Send it yourself: t3_thread_send $(side '.threadId // "?"') \"seat taken over by $F_TITLE (thread $F_THREAD)\""; fi
    elif [ "$OLD_SID" = "$MY_ID" ]; then
      PREV=$(jq -c '.previous // null' "$SIDE" 2>/dev/null) || PREV='null'   # a re-bind keeps it
      OLD_RT=$(side '.reportTaskId // empty')   # read before the overwrite; a takeover's old task is its holder's to delete
    elif [ -z "$OLD_SID" ] && [ -f "$PREVF" ] && [ "$(jq -r '.by // empty' "$PREVF" 2>/dev/null)" = "$MY_ID" ]; then
      PREV=$(jq -c '{sessionId, threadId, title, reportTaskId}' "$PREVF" 2>/dev/null) || PREV='null'   # morning takeover: no wake
    fi
    # The URL reaches jq through a process substitution (printf is a builtin: in no argv).
    side_write '{sessionId: $s, threadId: $t, title: $ti, model: $m, reportTaskId: $k, reportUrl: ($u | rtrimstr("\n")), previous: $p}
                | if .previous == null then del(.previous) else . end' \
      --arg s "$MY_ID" --arg t "$F_THREAD" --arg ti "$F_TITLE" --arg m "$F_MODEL" --arg k "$F_TASK" \
      --rawfile u <(printf '%s\n' "$URL") --argjson p "$PREV" \
      || { echo "FAILED: could not write $SIDE. Nothing is bound; delete the report task or retry."; exit 1; }
    rm -f "$PREVF"
    echo "OK: T3 thread $F_THREAD (\"$F_TITLE\") bound to the seat, report task $F_TASK, model $F_MODEL."
    [ -n "$OLD_RT" ] && [ "$OLD_RT" != "$F_TASK" ] && echo "Delete the old report task now: delete_scheduled_task $OLD_RT"
    echo "After a model or effort change: a new report task from the thread on the new model, t3-bind it; this line then names the old task to delete."
    ;;
  t3-handover)
    # The outgoing holder names its successor right after launching its thread (wake-flow.md step 1).
    if [ -n "$CANCEL" ] && [ -n "$HID" ] && [ "$HID" != "$MY_ID" ]; then
      echo "REFUSED: the seat belongs to ${HNAME:+\"$HNAME\" }(session $HID), not this session — only the holder withdraws a handover (a successor that already claimed has the seat; nothing to cancel)."; exit 1
    fi
    [ "$HID" = "$MY_ID" ] && [ "$(side_id)" = "$MY_ID" ] || { echo "REFUSED: only the bound seat holder hands over (claim + t3-bind first)."; exit 1; }
    if [ -n "$CANCEL" ]; then
      # Withdraws the open handover through side_write (mode 600); never edit the sidecar by hand.
      [ -z "$F_TO_THREAD$F_TO_TITLE" ] || { echo "Usage: orchestrator.sh t3-handover --cancel   (takes no --to-thread/--to-title)"; exit 64; }
      if [ -z "$(side '.handover // empty')" ]; then echo "No handover is open — nothing to cancel."; exit 0; fi
      C_THREAD=$(side '.handover.toThreadId // "?"'); C_TITLE=$(side '.handover.toTitle // "?"')
      side_write 'del(.handover)' || { echo "FAILED: could not write $SIDE. The handover is still open."; exit 1; }
      echo "OK: handover to \"$C_TITLE\" ($C_THREAD) withdrawn. You keep the seat and the report task."
      echo "Tell that thread it will not get the seat (it may be running already): t3_thread_send $C_THREAD \"handover cancelled — do not claim the seat\""
      exit 0
    fi
    [ -n "$F_TO_THREAD" ] && [ -n "$F_TO_TITLE" ] || { echo "Usage: orchestrator.sh t3-handover --to-thread <id> --to-title <t> | t3-handover --cancel"; exit 64; }
    side_write '.handover = {toThreadId: $t, toTitle: $ti, since: now | floor}' --arg t "$F_TO_THREAD" --arg ti "$F_TO_TITLE" \
      || { echo "FAILED: could not write $SIDE."; exit 1; }
    echo "OK: handover to \"$F_TO_TITLE\" ($F_TO_THREAD) recorded. You keep the seat and the report task until it claims."
    ;;
  *) echo "Usage: orchestrator.sh [claim [--thread <id>] [--t3-asleep-ok|--morning|--revive]|release [<sessionId of the not visibly alive holder>] [--t3-asleep-ok]|status|t3-bind --thread <id> --title <t> --task <taskId> --model <m>|t3-handover --to-thread <id> --to-title <t>|t3-handover --cancel]"; exit 1 ;;
esac
