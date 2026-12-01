#!/usr/bin/env bash
# middle-management plugin: the morning chain under T3 Code: start a FRESH, visible coordinator
# thread every weekday morning (README "Morning coordinator in T3 Code"); with --revive the same
# start during the day, for an answer or report that waits for a fresh coordinator.
# Consumers: templates/systemd/orch-morning-t3.service (the trigger, started by orch-morning-t3.timer),
#   templates/systemd/orch-morning-watchdog.service (--check, started by orch-morning-watchdog.timer),
#   scripts/t3-watch.py (--revive, its revive step), manual runs, tests/morning-t3.sh,
#   tests/t3-watch.sh. /middle-management-setup step 7b copies it next to config-check.sh, scope.py
#   and unit-failure-alarm.sh (copy set middle-management-morning); step 8 copies it beside
#   t3-watch.py (copy set middle-management-t3watch).
#   Calls config-check.sh (paths), scope.py (only with "scopes" or "scopeMode": the seat dir of
#   morningRoot), `claude -p` (the limit probe), curl (the POST), the notifyCommand config key.
#   Writes <seat dir>/morning-t3/status, read by scripts/t3-watch.py and scripts/t3-inbox.py (a
#   morning thread that has not claimed yet must never cause a wake of the old coordinator) and by
#   --check; with --revive <seat dir>/revive-t3/status (read by the same two). Leaves the cause
#   file scripts/unit-failure-alarm.sh sends on failure (with MM_MORNING_UNIT set).
#
# Usage: morning-t3.sh            the trigger
#        morning-t3.sh --check    the watchdog
#        morning-t3.sh --revive   the daytime start (README "Quiet reports", "A fresh coordinator"):
#                                 config reviveTakeover instead of morningTakeover, reviveTaskUrlFile
#                                 (default ~/.config/t3-threads/revive-task-url) instead of
#                                 morningTaskUrlFile, status revive-t3/status, ONE probe and no wait:
#                                 limited -> status "limited <epoch>", exit 0, no POST (the watcher
#                                 retries on a later tick); no watchdog.
#
# Trigger, in order:
#  0. Stand-down (morning only, never --revive): the ritual stamp <seat dir>/morning-ritual/window is
#     from today (the ritual or morning-headless.sh ran), OR a coordinator took the seat this morning
#     (marker written at or after morningSeatFrom, config HH:MM, default 05:00: the user starts the
#     ritual on their word; a night coordinator's claim before the cut does not count) -> status
#     "skipped", exit 0: no probe, no POST, no notify. Checked after the config checks (a broken setup still alarms) and once more
#     after a usage-limit wait (then with one notify, as the user got the "waits" notice).
#  1. Limit wait. Probe `claude -p ok` (no tools, no MCP, no settings). Limited (429 text, or no answer
#     within MM_MORNING_PROBE_SEC: a limited login retries and hangs) -> one notify, probe again every
#     MM_MORNING_RETRY_SEC until morningWaitUntil (config, default 09:30); still limited then -> one
#     "cancelled" notify and exit 0 (exit 1 when that notify failed: the unit alarm is the fallback).
#     Free after a wait -> one notify. Unclear (another error) -> go on: the thread tells for itself.
#     After a wait, a seat that changed hands meanwhile cancels: the ritual runs at the new holder.
#  2. POST {"from":"morning-t3","date":"<today>"} to the T3 webhook task whose URL sits in
#     morningTaskUrlFile (mode 600; default ~/.config/t3-threads/morning-task-url). The local twin of a
#     relay URL first, as in t3-wake.sh. HTTP 202 = the thread is started: status "posted <epoch>".
#     Anything else -> cause file, exit 1 -> OnFailure=unit-failure-alarm@%n.service.
# Watchdog (--check): quiet when today's ritual window is stamped (whoever holds the seat), or when
#   the marker was written since morningSeatFrom and the trigger did not post today (a morning thread
#   that claimed but did not finish its ritual must still alarm), or when the trigger cancelled itself
#   or stood down today ("cancelled", "skipped"), or when it is still waiting (its pid is alive). Otherwise cause file + exit 1 -> the alarm, naming what is missing.
#
# Env (optional): T3W_NOW (epoch for the status stamp; t3-watch.py's test seam, handed on by its tick),
#   MM_MORNING_UNIT (this unit's name, for the cause file; unset = a manual run, no
#   cause file), MM_MORNING_WAIT_UNTIL (HH:MM, wins over the config key: a late manual run),
#   MM_MORNING_FORCE (any value: skip both stand-down conditions, so a by-hand test on a day
#   whose ritual ran or whose seat is taken still opens a thread), MM_MORNING_RETRY_SEC (600), MM_MORNING_PROBE_SEC (60), MM_MORNING_MODEL (the probe's model).
# The webhook URL is a capability into a full-access thread: it never reaches argv, stdout, stderr,
# the status file or a log line. curl reads it from a process substitution.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
CFG_DIR="$(bash "$HERE/config-check.sh" dir)"
CFG_FILE="$(bash "$HERE/config-check.sh" file)"
cfg() { jq -r "$1" "$CFG_FILE" 2>/dev/null; }
UNIT="${MM_MORNING_UNIT:-}"
REVIVE=""; [ "${1:-}" = --revive ] && REVIVE=1
CAUSE=""
[ -n "$UNIT" ] && CAUSE="$CFG_DIR/state/unit-failure-alarm/$(printf '%s' "$UNIT" | tr -c 'A-Za-z0-9._-' '_').cause"
RERUN="systemctl --user start orch-morning-t3.service"
[ -n "$REVIVE" ] && RERUN="bash $HERE/morning-t3.sh --revive"
LATE="MM_MORNING_WAIT_UNTIL=<HH:MM> bash $HERE/morning-t3.sh"   # a manual run with a later deadline
TODAY="$(date +%F)"

fail() {  # $1 = headline (after "No morning coordinator today: "), $2 = what to do (ends with ":"
          # before a command), $3 = the command (optional), $4 = detail (raw, one line, optional).
          # The watchdog passes its own full headline and lines (CHECK set). Written for a phone:
          # emoji + headline, a blank line, one fact per line, the command last, at most one Detail.
  local head="🔴 No morning coordinator today: $1" body="Nothing else changed: whoever holds the coordinator seat keeps it.
$2"
  [ -n "$REVIVE" ] && { head="🔴 No fresh coordinator: $1"; body="Nothing else changed: what waits for it stays queued.
$2"; }
  [ -n "${CHECK:-}" ] && { head="🔴 $1"; body=$2; }
  local text="$head

$body${3:+
$3}${4:+
Detail: $4}"
  printf '%s\n' "$text" >&2
  if [ -n "$CAUSE" ]; then mkdir -p "$(dirname "$CAUSE")" && printf '%s\n' "$text" > "$CAUSE"; fi
  [ -n "${STATUS:-}" ] && [ -z "${CHECK:-}" ] && setstatus failed
  exit 1
}
notify() {  # $1 = text; the contract of unit-failure-alarm.sh and morning-headless.sh
  local cmd; cmd="$(cfg '.notifyCommand // ""')"
  [ -n "$cmd" ] || return 2
  sh -c "$cmd" notify "$1" <<<"$1" >/dev/null 2>&1   # output dropped: may carry a token; <<<: see unit-failure-alarm.sh
}

command -v jq >/dev/null || fail "jq is not installed" "Install jq, then start it again:" "$RERUN"

# The seat this chain serves: the default seat, or with scopes the one of morningRoot (the folder of
# the T3 project the morning task runs in). Resolved exactly as orchestrator.sh resolves the marker.
SDIR="$CFG_DIR/state"
if [ "$(cfg '([.scopes | arrays | .[]] | length > 0) or (.scopeMode == "per-root")')" = true ]; then
  MR="$(cfg '.morningRoot // ""')"
  S="$(python3 "$HERE/scope.py" of "$MR" 2>/dev/null)" || S=""
  IFS=$'\t' read -r SNAME SDIR _ <<<"$S"
  [ -n "$S" ] && [ "${SNAME:-none}" != none ] \
    || fail "its project folder matches no coordinator seat" \
            "Set morningRoot to the folder of the T3 project the morning task runs in:" "/middle-management-setup" "morningRoot \"$MR\" resolves to no seat"
fi
MARKER="$SDIR/orchestrator"
KIND=morning; [ -n "$REVIVE" ] && KIND=revive
STATE="$SDIR/$KIND-t3"
STATUS="$STATE/status"
mkdir -p "$STATE" || fail "it cannot create its state folder" "Check the folder's permissions, then start it again:" "$RERUN" "cannot create $STATE"
# One line: date, state, epoch, pid. Read by t3-watch.py and --check; never carries the URL.
setstatus() { printf '%s\t%s\t%s\t%s\n' "$TODAY" "$1" "${T3W_NOW:-$(date +%s)}" "$$" > "$STATUS.tmp" && mv -f "$STATUS.tmp" "$STATUS"; }
midnight() { echo $(( $(date +%s) - 10#$(date +%H) * 3600 - 10#$(date +%M) * 60 - 10#$(date +%S) )); }
# The seat cut: a coordinator who took the seat since morningSeatFrom (HH:MM, default 05:00) today is
# working already; a claim before it (a night coordinator handing over at 01:00) does not count.
# Called where the config is read, never in a subshell (fail exits).
seat_cut() {
  SEAT_FROM="$(cfg '.morningSeatFrom // "05:00"')"
  SEAT_CUT="$(date -d "$TODAY $SEAT_FROM" +%s 2>/dev/null)" \
    || fail "the seat cut in the config is no time of day" "Set morningSeatFrom to HH:MM, then start it again:" "$RERUN" "morningSeatFrom \"$SEAT_FROM\""
}
seat_marker_fresh() { local mt=0; [ -s "$MARKER" ] && mt="$(stat -c %Y "$MARKER" 2>/dev/null || echo 0)"; [ "$mt" -ge "$SEAT_CUT" ]; }
# A coordinator took the seat this morning: a fresh marker, unless its holder is a thread this chain
# started and that only claimed today (the morning thread's claim --morning, a daytime takeover's
# claim --revive: column 5 of a "claimed" status line, orchestrator.sh): neither means "working".
# CLAIMERS: holders of "claimed" status lines claimed since the cut (column 3 = the claim time; a revive
# post keeps its own date in column 1). Read once before the probe loop: the trigger rewrites its status.
read_claimers() {
  local f d st at _b id; CLAIMERS=""
  for f in "$SDIR/revive-t3/status" "$SDIR/morning-t3/status"; do
    [ -f "$f" ] || continue
    IFS=$'\t' read -r d st at _b id < "$f"
    case "$at" in ''|*[!0-9]*) at=0 ;; esac
    [ "$st" = claimed ] && [ "$at" -ge "$SEAT_CUT" ] && CLAIMERS="$CLAIMERS $id "
  done
}
seat_taken_today() {
  local h; h="$(head -1 "$MARKER" 2>/dev/null)"
  seat_marker_fresh || return 1
  case "$CLAIMERS" in *" $h "*) [ -n "$h" ] && return 1 ;; esac
  return 0
}
# Why the morning start has nothing to do: SKIP_NOW (trigger line), SKIP_WAIT (after-wait notice).
skip_why() {
  if ritual_ran_today; then SKIP_NOW="the morning ritual already ran today"; SKIP_WAIT="the morning ritual ran"
  else SKIP_NOW="a coordinator already took the seat this morning"; SKIP_WAIT="a coordinator took the seat"; fi
}
# The ritual stamp (morning-ritual step 7, morning-headless.sh): true when it was written today.
ritual_ran_today() { local w; w="$(cat "$SDIR/morning-ritual/window" 2>/dev/null)"; case "$w" in ''|*[!0-9]*) w=0 ;; esac; [ "$w" -ge "$(midnight)" ]; }

# --------------------------------------------------------------------------------- watchdog --
if [ "${1:-}" = --check ]; then
  CHECK=1; RERUN_T="systemctl --user start orch-morning-t3.service"
  IFS=$'\t' read -r SD SS _ SP < "$STATUS" 2>/dev/null || { SD=""; SS=""; SP=""; }
  if [ "$SD" = "$TODAY" ]; then
    case "$SS" in
      cancelled) echo "morning-t3 --check: the trigger cancelled itself today; it said why"; exit 0 ;;
      skipped)   echo "morning-t3 --check: the trigger stood down today; it said why"; exit 0 ;;
      waiting)   kill -0 "$SP" 2>/dev/null && { echo "morning-t3 --check: the trigger still waits for the usage limit"; exit 0; } ;;
    esac
  fi
  ritual_ran_today && { echo "morning-t3 --check: the morning ritual ran today"; exit 0; }
  seat_cut; read_claimers
  # A coordinator working since the cut is enough, unless it is the morning thread itself (the
  # trigger posted today: its own claim writes the marker, and that thread must finish its ritual).
  POSTED=""; [ "$SD" = "$TODAY" ] && case "$SS" in posted|claimed|refused) POSTED=1 ;; esac
  [ -z "$POSTED" ] && seat_taken_today && { echo "morning-t3 --check: a coordinator took the seat this morning"; exit 0; }
  MISSING="the morning ritual has not run today"
  seat_marker_fresh || MISSING="no coordinator has taken the seat since $SEAT_FROM, and $MISSING"
  if [ "$SD" = "$TODAY" ]; then
    case "$SS" in
      posted)  TRIG="The morning start sent its request, but the morning thread did not take the seat." ;;
      waiting) TRIG="The morning start was waiting for the usage limit, but it no longer runs." ;;
      failed)  TRIG="The morning start failed (its own alarm said why)." ;;
      refused) TRIG="The morning thread's takeover was refused." ;;
      claimed) TRIG="The morning thread took the seat but has not finished its ritual." ;;
      *)       TRIG="The morning start's state today: $SS." ;;
    esac
  else TRIG="The morning start did not run today."; fi
  fail "Morning check: $MISSING" "$TRIG
A usage limit or a refused takeover stops the morning thread; look for it in T3.
To start a new one:" "$RERUN_T"
fi

# ---------------------------------------------------------------------------------- trigger --
[ -n "$CAUSE" ] && rm -f "$CAUSE"        # a cause left from an earlier failure is not this run's
command -v curl >/dev/null || fail "it cannot find the curl command" "Add its folder to Environment=PATH= in the unit, then:" "$RERUN"
command -v claude >/dev/null || fail "it cannot find the claude command (the limit check)" "Add its folder to Environment=PATH= in the unit, then:" "$RERUN"
command -v timeout >/dev/null || fail "it cannot find the timeout command (coreutils)" "Add its folder to Environment=PATH= in the unit, then:" "$RERUN"

TASK=morning; [ -n "$REVIVE" ] && TASK=takeover
UF="$(cfg ".${KIND}TaskUrlFile // \"~/.config/t3-threads/$KIND-task-url\"")"
case "$UF" in "~/"*) UF="$HOME/${UF#\~/}" ;; esac
[ -f "$UF" ] || fail "the address of the T3 $TASK task is not stored" \
  "Create the T3 webhook task and store its URL in a mode-600 file (step $([ -n "$REVIVE" ] && echo 8b || echo 7b)):" "/middle-management-setup" "no webhook URL file $UF"
case "$(stat -c %a "$UF" 2>/dev/null)" in 600|400) ;; *)
  fail "the address of the T3 $TASK task is readable by others" "That address opens a thread with full access. Lock the file down, then start it again ($RERUN):" "chmod 600 $UF" ;;
esac
URL="$(head -c 4096 "$UF" | tr -d '[:space:]')"
printf '%s' "$URL" | grep -Eq '^https?://[^"\\[:space:]]+$' \
  || fail "the stored address of the T3 $TASK task is no usable URL" "Store the task's webhook URL in that file, then start it again:" "$RERUN" "$UF holds no usable http(s) URL"

# The standing word first: without it the thread could only be refused (and sit there all morning).
[ -z "$REVIVE" ] || [ "$(cfg 'if (.reviveTakeover | type) == "object" and .reviveTakeover.allowed == true then "yes" else "no" end')" = yes ] \
  || fail "the daytime takeover is not allowed in the config" "Without your standing word its thread could not take the seat, so it was not started.
Give the word with /middle-management-setup (item 16c):" "/middle-management-setup" "reviveTakeover.allowed is not true"
[ -n "$REVIVE" ] || [ "$(cfg 'if (.morningTakeover | type) == "object" and .morningTakeover.allowed == true then "yes" else "no" end')" = yes ] \
  || fail "the takeover is not allowed in the config" "The morning start is on, but without your standing word its thread could not take the seat, so it was not started.
Give the word with /middle-management-setup (item 16b), or switch the morning start off:" \
          "systemctl --user disable --now orch-morning-t3.timer orch-morning-watchdog.timer" "morningTakeover.allowed is not true"

WAIT_UNTIL="${MM_MORNING_WAIT_UNTIL:-$(cfg '.morningWaitUntil // "09:30"')}"
DEADLINE="$(date -d "$TODAY $WAIT_UNTIL" +%s 2>/dev/null)" \
  || fail "the wait deadline in the config is no time of day" "Set morningWaitUntil to HH:MM, then start it again:" "$RERUN" "morningWaitUntil \"$WAIT_UNTIL\""
RETRY="${MM_MORNING_RETRY_SEC:-600}"; PROBE_SEC="${MM_MORNING_PROBE_SEC:-60}"
HOLDER0="$(head -1 "$MARKER" 2>/dev/null)"

[ -n "$REVIVE" ] || { seat_cut; read_claimers; }
# Step 0: a day whose ritual already ran, or whose seat a coordinator took this morning, needs no new
# coordinator (morning only; --revive is for an answer that waits). Another reason: one more || here.
if [ -z "$REVIVE" ] && [ -z "${MM_MORNING_FORCE:-}" ] && { ritual_ran_today || seat_taken_today; }; then
  skip_why; setstatus skipped
  echo "morning-t3: $SKIP_NOW, nothing to start"
  exit 0
fi

probe() {  # PROBE = free | limited | unclear (+ WHY)
  local out rc
  # The CLI reads ~/.claude.json only while CLAUDE_CONFIG_DIR is unset (morning-headless.sh, same fix).
  out="$(cd "$STATE" && { [ "${CLAUDE_CONFIG_DIR:-}" = "$HOME/.claude" ] && unset CLAUDE_CONFIG_DIR; :; } \
         && CLAUDE_CODE_MAX_RETRIES=2 timeout -k 5 "$PROBE_SEC" claude -p ok --output-format json \
            --no-session-persistence --strict-mcp-config --tools "" --setting-sources "" \
            ${MM_MORNING_MODEL:+--model "$MM_MORNING_MODEL"} </dev/null 2>&1)"; rc=$?
  WHY=""
  if [ "$rc" -eq 0 ] && [ "$(jq -r '.is_error | tostring' <<<"$out" 2>/dev/null)" = false ]; then PROBE=free
  elif [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then PROBE=limited; WHY="no answer within ${PROBE_SEC}s"
  elif grep -qiE 'usage limit|hit your ([a-z]+ )?limit|limit reached|out of (extra )?usage|"api_error_status": ?429|rate_limit' <<<"$out"; then
    PROBE=limited; WHY="usage limit"
  else PROBE=unclear; WHY="$(head -c 160 <<<"$out" | tr '\n' ' ')"; fi
}

WAITED=""; SLEEPER=""
trap '[ -n "$SLEEPER" ] && kill "$SLEEPER" 2>/dev/null; setstatus cancelled; echo "morning-t3: stopped by hand" >&2; exit 1' TERM
while :; do
  probe
  [ "$PROBE" = limited ] || break
  if [ -n "$REVIVE" ]; then       # no wait loop by day: the watcher retries on a later tick
    setstatus limited
    echo "morning-t3 --revive: usage limit ($WHY), not started; the watcher tries again later"
    exit 0
  fi
  NOW="$(date +%s)"
  if [ "$NOW" -ge "$DEADLINE" ]; then
    setstatus cancelled
    notify "🔴 No morning coordinator today: the account is still at its usage limit at $WAIT_UNTIL

The morning thread was not started; whoever holds the coordinator seat keeps it.
Once the limit is over, start it by hand with a later deadline:
$LATE$([ "$WHY" = "usage limit" ] || printf '\nDetail: %s' "$WHY")" \
      || fail "the account was still at its usage limit at $WAIT_UNTIL" "Once the limit is over, start it by hand with a later deadline:" "$LATE" "the usual notice could not be sent"
    echo "morning-t3: cancelled, usage limit until the deadline $WAIT_UNTIL"
    exit 0
  fi
  if [ -z "$WAITED" ]; then
    WAITED=1
    notify "🔴 Usage limit: the morning coordinator waits

It checks again every $((RETRY / 60)) min until $WAIT_UNTIL and starts as soon as the limit is over.
Nothing to do.$([ "$WHY" = "usage limit" ] || printf '\nDetail: %s' "$WHY")" \
      || echo "morning-t3: the wait notice could not be sent" >&2
  fi
  setstatus waiting
  S=$RETRY; [ "$S" -gt $((DEADLINE - NOW)) ] && S=$((DEADLINE - NOW)); [ "$S" -lt 1 ] && S=1
  echo "morning-t3: usage limit ($WHY), next probe in ${S}s"
  sleep "$S" & SLEEPER=$!; wait "$SLEEPER"; SLEEPER=""
done
trap - TERM
if [ -n "$WAITED" ]; then
  H1="$(head -1 "$MARKER" 2>/dev/null)"
  if [ "$H1" != "$HOLDER0" ] && [ -n "$H1" ]; then
    setstatus cancelled
    notify "🟡 No new morning coordinator needed: another session took the seat while it waited, so the morning ritual is up to that one." \
      || fail "another session took the seat while it waited" "Nothing to do: the morning ritual is up to that session." "" "the usual notice could not be sent"
    echo "morning-t3: cancelled, the seat changed hands during the wait"
    exit 0
  fi
  if [ -z "$REVIVE" ] && [ -z "${MM_MORNING_FORCE:-}" ] && { ritual_ran_today || seat_taken_today; }; then
    skip_why; setstatus skipped
    notify "🟡 No new morning coordinator needed: $SKIP_WAIT while it waited." \
      || fail "$SKIP_WAIT while it waited" "Nothing to do: no new morning coordinator is needed." "" "the usual notice could not be sent"
    echo "morning-t3: skipped, $SKIP_WAIT during the wait"
    exit 0
  fi
  if [ "$PROBE" = free ]; then
    notify "🟡 Limit over at $(date +%H:%M): starting the morning coordinator." || true
  else
    notify "⚠️ Starting the morning coordinator anyway: the limit check gave no clear answer

If the account is still limited, the thread shows it in T3.
Detail: $WHY" || true
  fi
fi
[ "$PROBE" = unclear ] && echo "morning-t3: limit probe unclear ($WHY), starting anyway" >&2

# The POST. Local before cloud: the relay URL https://relay.t3.codes/v1/hooks/<env>/<task>/<token>
# has the local twin <t3Url>/api/hooks/<task>/<token> (t3-wake.sh, proven 2026-10-20).
BASE="$(cfg '.t3Url // ""')"; [ -n "$BASE" ] || BASE="http://127.0.0.1:${T3CODE_PORT:-8470}"
LOCAL=""
RELAY="${MM_MORNING_RELAY_PREFIX:-https://relay.t3.codes/v1/hooks/}"   # test seam: a local stand-in for the relay
case $URL in
  "$RELAY"*/*/*) R=${URL#"$RELAY"}; LOCAL="${BASE%/}/api/hooks/${R#*/}" ;;
esac
BODY="$(jq -cn --arg f "$KIND-t3" --arg d "$TODAY" '{from: $f, date: $d}')"
post() {  # $1 = url; prints "<HTTP code> <connect seconds>"; the URL is in no argv (printf is a builtin)
  curl -sS --connect-timeout 5 -m "${MM_MORNING_POST_TIMEOUT:-20}" -o /dev/null -w '%{http_code} %{time_connect}' \
    -K <(printf 'url = "%s"\n' "$1") -H 'content-type: application/json' --data-binary @- <<<"$BODY" 2>/dev/null
}
# The relay after the local twin only when the twin cannot have started a thread: it could not be
# reached at all, or it answered 404/405 (no such route here; the twin path is not verified live).
# Any other answer from a reached twin (5xx, a read timeout) may have started one already, and a
# second POST would start a second thread.
CODE=""; WHERE=configured
if [ -n "$LOCAL" ]; then
  read -r CODE TC <<<"$(post "$LOCAL")"; WHERE=local
  if [ "$CODE" = 404 ] || [ "$CODE" = 405 ] \
     || { [ "$CODE" != 202 ] && awk -v t="${TC:-0}" 'BEGIN { exit !(t + 0 == 0) }'; }; then LOCAL=""; fi
fi
[ -z "$LOCAL" ] && { read -r CODE _ <<<"$(post "$URL")"; WHERE=configured; }
[ "$CODE" = 202 ] || fail "T3 did not start the $TASK thread" \
  "Check that T3 Code runs and the $TASK task still exists (list_scheduled_tasks), then:" "$RERUN" \
  "the T3 webhook task answered HTTP ${CODE:-000} via the $WHERE URL (expected 202)"
# Fail closed: a status that still said "limited" after this 202 would make the watcher post again.
setstatus posted || fail "it could not record the start (the $TASK thread was started)" \
  "Check the folder's permissions:" "ls -ld $STATE" "cannot write $STATUS"
echo "morning-t3: $TASK thread started (HTTP 202)${WAITED:+ after a usage-limit wait}"
