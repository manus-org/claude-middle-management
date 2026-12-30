# Changelog

## 0.20.7 - 2026-12-30

**The role hook repeats less.** After the full text, a message gets one line: the role, for a worker also where the
coordinator is, and where the rules stand. The worker list and the open-items count follow only when they differ from
what this session was sent last; the worker list is sorted, so a new order is no change. Until now both and a hint of
three to five lines went out on every message, about 1k tokens each time for a coordinator. Unchanged: the full text at
the first message, after a role or text change, after a compaction or `/clear` and with `MM_ROLE_FULL=1`; the token line.
An inbox that empties is said once ("0 unfiled"), and an item swapped for another at the same count is a change.
Fixed on the way: a session that compacted while no coordinator was alive never got its full rules again.
The stamp under `state/session-role/` keeps the checksum in line 1 and the lines sent last below it.

## 0.20.6 - 2026-12-09

**`orchestrator.sh t3-handover --cancel` withdraws an open handover.** Until now an open `.handover` in the seat
sidecar could only be removed by hand, and a plain `jq ... && mv` left the file at mode 664, which the report
hook and your user's channel poller reject (the seat looked empty for 15 minutes). `--cancel` removes the key through the
same mode-600 write as the other subcommands, for the bound seat holder only; with none open it says so and exits 0;
combined with `--to-thread`/`--to-title` it is a usage error (64). It prints the thread to tell that it will not get
the seat. `t3-watch.py` and `t3-inbox.py` return to normal behaviour. Docs and the test matrix (section A) cover it.

## 0.20.5 - 2026-12-08

**The PR gate follows the repo's own pull request template, and the PR body carries no internal links.**
`templates/pr-gate.md` and review-loop step 7 no longer ask for a `## Details` section: what the
boxes want in the body (rules walked, every new public method, export and published field, the
written reason for an untested async path, open points and questions, one line each) goes into the
review section of the repo's own template, found where GitHub reads it; without a template or
section, `## Review notes`. CUSTOMIZE: that heading. The body carries no link to a review report or
review page and no internal host; the report path stays in the local `pr-gate.md`. Still seven boxes.

## 0.20.4 - 2026-12-01

**The morning trigger stands down on a day whose ritual already ran or whose seat is taken.** `scripts/morning-t3.sh`
checks the ritual stamp (`<seat dir>/morning-ritual/window`, written by ritual step 7 and by
`morning-headless.sh`) after its config checks: stamped today -> status `skipped`, exit 0, no limit
probe, no POST, no notify. The same check runs after a usage-limit wait, there with one notify
(the user already got the "waits" notice). `--revive` is not affected. `MM_MORNING_FORCE=1`
(any value) skips both checks, for a by-hand test on a day whose ritual ran. The watchdog (`--check`)
is quiet on `skipped` and now whenever the ritual is stamped today, whoever holds the seat (before:
also needed a seat marker written today); its alarm still names what is missing. README, ritual
step 7 and `tests/morning-t3.sh` follow.

The ritual runs only on the user's word, so a coordinator that took the seat this morning (marker
written at or after the new config key `morningSeatFrom`, `HH:MM`, default `05:00`; a night
coordinator's claim before it does not count, nor does one since it by a thread this chain started,
the morning thread's or a daytime takeover's: the holder named `claimed` in `morning-t3/status` or
`revive-t3/status`) stands the trigger down too, ritual stamp or not; a
re-claim by the holder rewrites the marker and counts. The watchdog is quiet then as well, unless the
trigger posted today (the morning thread's own claim writes the marker). A plain `claim` now offers
the ritual on the user's word instead of telling the session to run it (`claim --morning` still runs
it). The test seam `MM_MORNING_FORCE=1` skips both stand-down conditions.

## 0.20.3 - 2026-11-29

**Each question once, the full list once a day, one fact per line.** The topics reminder sent the
whole list of open questions every `remindAfterHours` (2 h) all day long; with 40 open topics that
was the same long block up to seven times a day, question and recommendation run together.
`scripts/topics.py tick` now announces every wait on the user once, on the first tick after it has
waited `remindAfterHours` (no more `last_digest` gate, so a new one is not held back by the last
message); a question asked again (a new `--waits-on`) is announced again. The full list of
everything waiting goes out once a day, together with the stale and done-without-OK topics the
daily digest already carried. Layout per line: headline with the count first, `🤖` the sending
machine (so a reminder from an unknown machine says where it came from), `🖥️` the project,
`❓ <topic>: <question>`, `👉 <recommendation>`, `🔗` the page link, `💤` stalled, `✅` done without
an OK. Inline messages are cut to 3900 chars (Telegram stops at 4096) with a `📎 N more` line.
Pages (`pageCommand`, more than three) work as before. Review round 1 (Opus): the daily list with a page keeps its other lines, the first tick of the day sends one message, every line counts against the cut. tests/topics.sh: 143 checks.

## 0.20.2 - 2026-11-27

**The result review reads the new files and catches weakened tests.** Two lines in the review loop's
lenses for a result: the new files the deliverable created are read in full, because a diff range
does not show untracked files (in a shared tree only the files the deliverable created, not other
sessions' files); and a test the deliverable weakened, skipped or deleted to make the suite
pass is a finding of its own.

## 0.20.1 - 2026-11-27

**Your user's answer always finds a coordinator.** A channel that carries your user's own answer
(a decision page, a phone poller; a sender that is no session) now goes through the inbox as class
`user`: `MM_SESSION_ID="" scripts/t3-inbox.py deliver <marker dir> user <from> <file>`. The item is
written first, also without a sidecar and with `quietReports` off, never handed back, and wakes the
coordinator at once (no debounce, no fallback wait) unless it is busy. Exit 0 delivered, 9 queued
(last stderr line `t3-inbox: queued: <reason>`: `usage limit until HH:MM` / `morning coordinator
pending` / `a fresh coordinator is needed` / `wake failed, the watcher retries`), 4 queued but no
watcher tick for 30 min or the inbox could not take it (the caller alarms). A user item woken with HTTP 202 is kept as a receipt until the woken
session's transcript moves; unmoved after 15 min it goes back into the queue, no further wake goes
into that session, and your user gets one notice. While the coordinator is usage-limited the
watcher sends one line per limit episode: "Your answer is saved: it reaches the coordinator after
HH:MM". A failed wake of a user item is named as your answer that stays queued, one line per
failure episode, not as a worker report "still in that session".

**A fresh coordinator by day (off unless `reviveTakeover` is set).** When an answer or an important
report waits and the seat needs a fresh coordinator (no seat; the holder asleep and wrapped; or
asleep, quiet for `MM_STALE_SEAT_MIN` and at or over `handoverWarnTokens`, or past a missed
receipt; read off disk with `peer-state.py`; never during an open `t3-handover`, and only in the
scope the takeover task serves, `morningRoot`'s: every other scope wakes as before), nothing wakes
the old one: the watcher's new revive
step runs `scripts/morning-t3.sh --revive` (one probe, no wait; status `<seat dir>/revive-t3/status`;
POST to the T3 webhook task in `reviveTaskUrlFile`, default `~/.config/t3-threads/revive-task-url`)
and tells your user why in one line. Guards: not usage-limited, no morning or revive post younger
than 30 min, the morning chain first (its trigger waiting out a limit, or `orch-morning-t3.timer`
due within `MM_STALE_SEAT_MIN` plus an hour), one start per seat episode (kept until the takeover's `t3-bind`), at most 3 a
day; a failed start, a refused claim or no claim within 30 min is one red notice and no
retry until the seat changes hands. The thread claims with `orchestrator.sh claim --revive` (the
`--morning` route with its own word `reviveTakeover` and status file, no morning-ritual line; a
holder whose wrap closed its session needs no quiet hour). `hooks/t3-report.sh` holds its turns
like the morning thread's: none goes into the old coordinator before the claim, none from a refused
takeover thread for 24 h; the watcher holds its own wakes the same way while the post is under 30
min old and the sidecar still names the old holder ("limit over", `Keepalive` and "other failure"
go to you as a notify instead). Both holds are told by the post's age, not its date, so a takeover
posted shortly before midnight is still held after it. `t3-inbox.py deliver` wakes through the
given marker dir's scope (`MM_SCOPE` for `t3-wake.sh`), never through the caller's directory's.
Setup: item 16c and step 8b (the
"Takeover coordinator" webhook task and its exact prompt). `config-check.sh` validates
`reviveTakeover` and `reviveTaskUrlFile`; the watcher's copy set now carries `morning-t3.sh` (it
is refreshed at the next session start).

**Local twin from `t3Url`.** `scripts/t3-wake.sh` builds the local twin of a relay webhook URL from
config `t3Url` (else `127.0.0.1:${T3CODE_PORT:-8470}`), as `morning-t3.sh` already did: a caller
without `T3CODE_PORT` no longer goes through the cloud relay.

## 0.20.0 - 2026-11-25

**Workers report only when it matters.** The T3 Stop hook (`hooks/t3-report.sh`) no longer sends the
last text of every worker turn. A turn is a report only when a line starts with `For your user:` and says more than `nothing`
or `nichts` (any case; markdown prefixes `**`, `*`, `_`, `>`, `-`, `#`, a list number and backticks allowed) or the text carries an
always-send token, case-sensitive so prose does not fire: `READY`, `LIVE`, `BLOCKED`, `FERTIG`,
`CRITICAL`, `SECURITY`, `BUG`, `ERROR`, `PROBLEM`, `FAILED`, `FAILING`, `Question:`, `Frage:`,
`wartet auf`, `Close this tab.` or a line ending in `?`. Any other turn is not sent and leaves no
trace (the morning-takeover hold runs before this test and still logs its one "held" notice); lowercase "ready", "live" and "question" in prose no longer count. The interim hold while a
sub-agent runs is gone (`<sid>.pending`, `held.log`, `T3_REPORT_INTERIM_MAX`): an unmarked turn is
never sent, a marked one goes at once; a text 0.19.3 still holds is dropped. `For your user: nothing` alone, today's habit
line of most turns, is no report. With `quietReports` on every report is `important`. The worker banner (`hooks/session-role.sh`, full text and short hint,
in T3 Code and outside it) says what a report is and what to report: READY, LIVE, BLOCKED, a
question, the wrap, an ERROR, a BUG, a CRITICAL or SECURITY finding (in capitals) and every answer
to the coordinator's `t3_thread_send`; never interim status; a turn the user holds directly with
the worker in its thread is answered there without the line unless the coordinator must act. The
coordinator's quiet-mode line says which reports wake it. Known limit (README, "What a report is"):
a report with neither the line nor a token is not sent. Delivery failures are handled as before.

## 0.19.3 - 2026-11-17

**No wake into a usage-limited coordinator.** With `quietReports` on, worker reports no longer wake
a coordinator whose thread is in a usage-limit episode: each wake started a run that failed at
once. `scripts/t3-inbox.py` reads the watcher's state file `<config-dir>/state/t3-watch/<scope>.json`
and holds the digest while `limit.runs` names the sidecar's thread; the items wait in the inbox.
After the reset the inbox tick sends one digest with what waited: the watcher's tick runs after
its thread check, so the tick that ends the episode sends it, at the latest the first tick past the
coordinator's reset time (new field `limit.resets`, T3's `usageLimitResetAt`); when the `Keepalive`
retry gets through first, its Stop hook hands them in. Fail open: a missing or unreadable file, or
one the watcher has not checked for 30 min (new field `checked`, written by `scripts/t3-watch.py`
on every check), wakes as before. The `Keepalive` retry, the takeover notice, the watcher's other
wakes and reports with `quietReports` off are not held. An inbox item dropped after 24 h now also
writes a `failures.log` line, so the watcher tells your user (a weekly limit can outlast the 24 h).

## 0.19.2 - 2026-11-17

**Worker reports say what matters to your user.** Every head that hands worker reports to a T3
coordinator now has one line directly under it: "For the coordinator, not for your user: take these
reports in and book them. In a turn a worker report or a wake started, write to your user only what
matters to them: nothing if nothing does, one short line if something is new, never an earlier
answer again." That is the single report from `scripts/t3-wake.sh` ("Report from <from> (thread
<id>):"), the quiet digest and the "Worker reports (quiet)" hook text (`scripts/t3-inbox.py`,
constant `FOR_COORDINATOR` in both). A sender that is no session (`MM_SESSION_ID` empty: the
watcher, your user's channel poller), a bare `Keepalive` and the takeover wake "seat taken over by
..." of `orchestrator.sh t3-bind` (new `t3-wake.sh <from> --notice <file>`: its reader is a worker
from that message on) stay without it. The worker banner of a T3 coordinator's workers
(`hooks/session-role.sh`, full text and short hint, in T3 Code and outside it) asks that a report's
first line say what in it matters to your user:
`For your user: <one line>` or `For your user: nothing`. The coordinator's rule from 0.19.1 is
narrowed: the full answer is repeated only in a turn your user started; in a turn a report or a
wake started, the coordinator writes only what matters to them (banner, skill, the "Worker reports
(quiet)" text). Cause: a coordinator answered every worker report by repeating its whole last
answer to its user, 2026-11-17.

## 0.19.1 - 2026-11-16

**The coordinator's last text is the answer.** Under T3 Code your user sees only the last text of a
turn they started; text before a later tool call is folded away. The "Worker reports (quiet)" text
that the hooks hand in (`scripts/t3-inbox.py`, also at the coordinator's own Stop) now adds: if your
user started this turn, its last text is the full answer to them again, the new point added, never
a one-line addendum. The T3 coordinator banner (`hooks/session-role.sh`, full text and short hint)
and the skill (`middle-management`, "T3 Code mode", new bullet "Coordinator -> your user") say:
bookkeeping first, answer last; what arises in a turn a worker report or a wake started is restated
in your user's next turn. Cause: reports handed in at Stop made the turn go on after the answer, and
the answer disappeared behind a one-line addendum, 2026-11-16.

## 0.19.0 - 2026-11-13

**The role hook prints the full rules once, then a short hint.** The full WORKER / ORCHESTRATOR
text goes out at a session's first message, again when it changes (a claim or a release switches
the role, a plugin update or a config change rewrites it) and again after a compaction or `/clear`
(new SessionStart registration of `hooks/session-role.sh`, matcher `compact|clear`). Every other
message gets three to five lines: the role and where the seat is, the coordinator's event duties
in one line ("a lane reports done and wrapped → settle it" under T3 Code, "a lane's pull request is
merged → clean up its lane", "a task starts → check your tokens"), the report channel, a pointer
to the `middle-management` skill and the write-now habit, plus the lines whose content changes per
message (the token line, the open-items count, the worker list). A stamp per session under
`<config dir>/state/session-role/` holds the checksum of the full text; an unreadable or
unwritable stamp, or `MM_ROLE_FULL=1` in the environment, prints the full text as before. Per
later message: coordinator 4,391 → 585 characters (T3 Code 6,148 → 869), worker 1,661 → 576
(T3 Code 2,301 → 725). The skill gains the few rules only the banner carried. Cause: the role
rules were sent with every single message, about 6,000 characters each, 2026-11-13.

- **The coordinator checks its tokens when a task starts** (`hooks/session-role.sh`, new optional
  config key `handoverWarnTokens`, default 250000, `0` = off, ignored unless below
  `handoverTokens`): from the warn mark the banner opens with "CONTEXT <N>k of <mark>k. Before you
  start this task: a big one ... → hand over first; a very small one ... → do it here."; past the
  mark the hand-over line keeps room for a very small task, past twice the mark it still says
  "Start nothing else first."; a prompt that is exactly `Keepalive` gets no token line. The skill
  states the rule once and drops "hand over at three quarters". Cause: hand-over decided mid-task
  instead of at its start, 2026-10-22 and 2026-11-13.
- **The coordinator-model line ships a default** (`scripts/orchestrator.sh`,
  `coordinatorModelRule` default `"the highest model available"`, `""` = off): every claim tells
  the coordinator to compare its model with the available ones (in T3 Code:
  `orchestrator_capabilities`), to say so in its first line when a better one is listed and to hand
  the seat to a session on that model; its successor and the scheduled morning coordinator get
  that model too. A user's own rule still replaces the default. Cause: coordinators kept running on
  a lower model than available, 2026-11-10 and 2026-11-13.
- **The coordinator starts ordered lanes itself** (`hooks/session-role.sh`, `skills/middle-management`,
  morning ritual day plan, README): in T3 Code with `t3_thread_launch`, elsewhere where the host
  lets it; only where it cannot start a session (a plain terminal) does it ask the user to open
  one. Cause: the banner told coordinators on every message to ask the user, so they kept asking
  although they could launch the thread, 2026-11-09.
- **Settling happens at the event** (`hooks/session-role.sh` under T3 Code, `skills/middle-management`
  "Resource hygiene is yours", README "Settle, not archive"): a lane that reports done and wrapped
  gets its thread and its sub-agent threads settled in the same turn after the completeness check,
  and the coordinator sweeps for finished, unsettled threads when it takes the seat, after every
  wrap and before it hands over. Cause: settling mostly waited for the next morning ritual,
  2026-11-13.
- **Lane cleanup is tied to the merge** (`hooks/session-role.sh`, `skills/middle-management` "Where
  the line runs"): when a lane's pull request is merged, the coordinator in the same turn stops its
  unit, removes its worktree (`/wt <name> done <topic>`, squash merges included; a T3 worktree once
  its thread is settled), deletes its branch and puts the `/wt list` line into its report; dirty or
  unpushed work stays and goes to the user. Cause: merged worktrees waited for the reaper or the
  next morning, 2026-11-13.
- **Review loop by weight** (`skills/review-loop`, review gate text, worker section, wrap 7b, PR
  gate checklist, lane-brief template): every finding carries a weight (low / medium / heavy) and
  what breaks for whom; one or two rounds are normal, another round only after a medium or heavy
  finding, low findings become open points and never cause a round; hard cap 3 rounds, 4 for access
  and security, data loss, published interfaces and code the team does not own. CLEAN now means no
  medium or heavy finding. Cause: loops ran to the 4-round cap almost every time, 2026-11-13.
- **Read the current state first** (`skills/review-loop` reviewer rules, lane-brief template):
  "Before you review or change anything, fetch and read its current state; findings from an older
  state are re-checked against the new one before they are built or posted." Asked for on
  2026-11-13.
- **Decision cards and pages as an approval channel** (`skills/middle-management`): an explicit
  written decision or go on a card or page counts like the user's word in the tab and is booked
  verbatim; a bare option click or an untouched pre-ticked option is a choice between options, not
  a go for an outward action; click and comment disagree means say so and wait. Cause: card
  decisions were not recognised as the user's word, 2026-11-12.
- **`open-items.py list` no longer calls cleanly wrapped sessions "died unwrapped"**
  (`scripts/open-items.py`): the wrap skill's `Session: closed · <id>` marker now counts as wrapped
  next to the drop's `- WRAPPED` line, so a wrap that skipped `add --wrapped` is no longer routed
  to a backfill. Cause: wrapped sessions listed as crashed in a morning run, 2026-11-13.
- **Squash-merged lanes are found by content** (`scripts/wt`, `scripts/lane-reaper.sh`): when every
  file a lane changed since its merge-base has the same content on the base, `wt list` reads it
  `merged yes` instead of `unpushed`, `wt done` removes it and deletes its branch, and the reaper
  cleans it up without `gh`. A dirty tree still blocks; a lane whose files the base changed again
  after the merge stays listed. Cause: a squash-merged lane reported as unpushed work and never
  cleaned up, 2026-11-13.
- **A lane brief already copied into a project is not refreshed:** copy the new
  `templates/docs/docs/handoffs/lane-brief.md` over your project's copy if you keep one
  (`pr-gate.md` is copied from the plugin per pull request, so it is current).

## 0.18.0 - 2026-11-10

**Settling is the coordinator's step, with a check right before it.** A worker no longer settles
its sub-agent threads or itself at the end of its wrap; its closing lines (the literal
`Close this tab.` stays, `peer-state.py --wrapped` reads it unchanged) now mean "ready for the
coordinator's settle". The coordinator settles a finished thread only after three checks: it did
what its brief asked, every open point of its wrap sweep is on the board by key, and no pending
request or dirty or unpushed worktree of it lacks a board line; then its idle sub-agent children and
the thread itself. A thread with a gap stays unsettled and gets a board line. The definition lives
in morning-ritual step 3; the other skills and `/orchestrator` point there. New
`scripts/t3-settle.py` (`--children-of <threadId>` or `<threadId>...`, dry run unless `--apply`)
settles over the T3 server's own API with the `t3TokenFile` token, so it works from a background sub-agent too (it settles other threads' children; for the children of your own live thread use MCP `t3_thread_organize` in your own turn), where MCP `t3_thread_organize` fails with `parent_not_active`
(one thread per call, own turn or foreground sub-agent only). New optional config key
`coordinatorModelRule`: every successful `claim` (also `--morning`) prints it in one line telling
the coordinator to compare its model with it. Correction: `update_scheduled_task` does not change a
task's model; after a model change the coordinator creates a new report task from the thread on the
new model, `t3-bind`s it and deletes the old one (`/orchestrator`, the `t3-bind` output and the T3
coordinator banner say so), and the morning task's model is set in the T3 web UI. Cause: on
2026-11-10 about 76 idle sub-agent threads stayed unsettled after a background sweep, and a
re-saved report task kept its old model.

- **Hand-over line in the coordinator banner** (new optional config key `handoverTokens`, default
  300000, `0` = off): once the coordinator's own context passes the mark, read from the hook
  input's transcript tail (new `peer-state.py --ctx <transcript>`, about 0.07 s), the banner's
  first line reads `CONTEXT <N>k tokens, past the hand-over mark of <T>k: hand over now` with the
  hand-over steps; past twice the mark it adds `Start nothing else first.` No figure, no line.
  Cause: a coordinator ran on to 726k tokens on 2026-11-10.
- **Integration run before a pull-request wave** (middle-management skill, before the landing-wave
  check): with two or more lanes READY or with open pull requests, the coordinator has all those
  branches merged onto one integration branch, the full suite and E2E run there, and records it.

## 0.17.0 - 2026-11-10

**Notify messages read like a note from a colleague.** Every text the plugin sends through
`notifyCommand` (T3 watcher, topics reminders and digest, heartbeat, unit-failure alarm, lane
reaper, morning ritual, guard canary, refused claim, copy refresh, self-wakeup nudge) was rewritten
for a person reading it on a phone, coming from another topic: an emoji and what happened on line 1,
then one fact per line, the one action or command last, raw error text only as a last `Detail:`
line. Gone from the texts: the `<script> <host>, scope <scope>:` prefix, thread and session ids,
model ids, ISO timestamps, and file paths outside a command to copy or the last `Detail:` line.
Sessions are named by their title (cut at 45 characters), times are local ("23:30", "tomorrow
07:00", "Thu 07:00"), a repeating alarm says since when, and a claim about what happens next is made
only where the code does it (a limited coordinator, for example, does not resume its own task by
itself, and the message says so). Small behaviour changes: a lane-reaper run whose only action is a
marker clean-up sends nothing; the unit-failure alarm ships the last two lines the unit's own
process logged instead of the last eight journal lines; and a session without a registry name is
written as "an unnamed session" instead of `session <8 hex>` (in `failures.log` and in the sender of
a wake). Cause: a usage-limit message full of thread ids, model ids and an ISO reset time that told
its reader nothing on a phone. No config or unit change.

## 0.16.1 - 2026-11-09

**Inbound phone replies under T3, documented.** A team's inbound phone poller (outside the plugin)
may wake a T3 coordinator through `scripts/t3-wake.sh <from> <file>` with `MM_SESSION_ID=` empty,
because a peer-message poke cannot reach a thread whose process has ended after T3's idle timeout;
it counts as delivered only on HTTP 202. The `t3-wake.sh` header lists it as a caller, the README's
T3 wake paths name it as path (4), and the `middle-management` skill says how such a reply arrives
(`Report from <from> (thread unknown): ...`). The skill also says a button pressed on the message
you sent counts as your user's word like a reply-to, when what arrives names the question. Docs only, no behaviour change.

## 0.16.0 - 2026-11-03

**Review lenses for the maintainer and the async paths.** The review loop's plan lenses grow from ten
to twelve. Lens 11 (maintainer) asks of every new file, job, public method, export, published field
and config key whether the change needs it and what the smaller version is, quotes standing maintainer
rules, and from round 2 on asks what the last round of fixes added. Lens 12 (async paths) walks races
on a shared key, replays, retries after a partial commit and per-call timeouts; each path gets a test
before the PR or a written reason. The result lenses name both. Cause: a pull request whose own review
had passed drew thirteen maintainer notes: four on correctness and races, three on retries and
timeouts, two on an unrecorded API policy, two on pieces the change did not need, two on repo
rules nobody had walked.

**Non-leading reviewer briefs.** Step 3 now says the brief carries the acceptance criteria and the
files, never the expected verdict, with a leading and an open example. The quoted reviewer rules add
one sentence: a builder's deviation list is read only after the reviewer's own walk is in its report
file. Step 4: every confirmed finding is fixed or decided by the user, none is left to the maintainer
as "if you prefer".

**Step 7: before the pull request.** A diff bound for a PR gets a fresh repo-rules walk: the diff and
every `AGENTS.md` above a touched file, one row per applicable rule, zero `broken` before the PR. The
PR body lists the rules walked and the new public surface, and `pr-gate.md` sits beside the body file.

**Templates.** `templates/pr-gate.md`: the seven-box checklist with a `Branch:` line.
`templates/docs/docs/handoffs/lane-brief.md`: a lane's kickoff brief (goal, acceptance criteria, repo
rules, async tests, sequential capped checks, review, before the PR); the coordinator part of the
`middle-management` skill and the handoffs README point to it.

**PR gate (optional).** New hook `hooks/require-pr-gate.sh` and config key `prGate` (default `false`,
validated by `config-check.sh`, setup step 12b). With it on, `gh pr create` in command position is
denied until `pr-gate.md` in the folder of the `--body-file` names the head branch and has every box
ticked; `-` or a `$VAR` body path is denied. The head branch comes from `--head`, else from a
`cd <path>` earlier in the same command, else from the tool call's cwd; when none gives one, the
denial says to pass `--head`, and a relative body path after a `cd` the gate cannot follow is denied
with "give an absolute path". `MM_PR_GATE=off` overrides one PR on the user's word, as an assignment
directly in front of that `gh pr create` or in the hook's environment; a quoted mention, such as a
commit message or a title, is not matched. Without jq, awk or a valid config the hook stays out of
the way. Known bypasses (`gh api`, a script, `bash -lc`, a `<<` inside a quoted string) are listed
in its header. Tests: the "PR gate" block in `tests/run.sh`.

## 0.15.0 - 2026-11-02

**Quiet reports (optional, config `quietReports`, default off).** Every worker turn became a turn of
the T3 coordinator's thread, and an awake coordinator answered each one, so the user's chat filled
with status chatter. With `"quietReports": {"enabled": true}` (optional `fallbackMin` 20,
`debounceMin` 10) a worker's report goes into its scope's inbox `<marker dir>/t3-inbox/` (new
`scripts/t3-inbox.py`). Only an important report (READY, LIVE, BLOCKED, FERTIG, question; the Stop
hook's one marker pattern) wakes the coordinator, with one digest of every pending item: when it is
asleep, after `fallbackMin`, while it is idle at most once per `debounceMin`, and as before when its
registry entry has no `status` field or the watcher has not ticked for 30 min. A status report never
wakes it. Everything else reaches the coordinator inside its own turn: the new hook
`hooks/t3-inbox.sh` on PostToolUse (every tool, no status message; other sessions pay one `cat`
per tool call while reports wait, Python runs only in the coordinator) and UserPromptSubmit hands it
in as "Worker reports (quiet)", never in a sub-agent and never into a `Keepalive` prompt, and the
coordinator's own Stop hands in what still waits with one block. If the inbox cannot be written, the
report goes out as before (also a status report). `t3-watch.py` runs the
inbox tick (fallback, debounce window, 24-h drop; nothing while the morning claim is pending, also
while the T3 API is down). A failed digest wake gives the worker its own report back, as before
("report NOT delivered"), and writes one `failures.log` line per failure episode. `t3-wake.sh`
gains `--digest <file>` and `--thread`; `config-check.sh` validates the key; the coordinator banner
says how reports arrive. Off = the behaviour of 0.13.2, except one banner line for a worker
outside T3: "Peer messages are not the report channel to a T3 thread" (was "do not reach").

**A report written while a sub-agent runs is never lost (a58212a2-W6).** The Stop hook dropped the
whole turn while one of the session's sub-agents still ran, so a READY written in the same turn as a
reviewer launch never reached the coordinator. Now only a short interim text (at most 500 chars, no
report marker) is held, in `state/t3-report/<sid>.pending` (0600), and sent first with the next turn
that sends; a report goes at once. One `held.log` line and one notice per hold.

**A delivered notice no longer counts as failed.** Under `pipefail`, the text piped into a
`notifyCommand` that exits without reading stdin could kill the writer with SIGPIPE, so a delivered
message was reported as not sent (the morning ritual then failed its run; the alarm tried the
fallback). `unit-failure-alarm.sh`, `orch-heartbeat.sh`, `morning-headless.sh`, `morning-t3.sh` and
`lane-reaper.sh` pass the text as a here-string; `tests/run.sh` checks that no `pipefail` script pipes
into `sh -c "$notifyCommand"` again. Setup now offers `quietReports` (step 16) and lists it in its
schema.

Hosts: nothing to re-run. The first session start on 0.15.0 copies `t3-inbox.py` into the
watcher's copy dir (`hooks/refresh-copies.sh`). To turn quiet reports on, add `quietReports` to
`<config dir>/middle-management.json`, but only once every coordinator runs 0.15.0: a process
started before the update keeps its old hooks until it restarts (T3's 30-min idle end, or a new
claim). Without the T3 watcher (setup step 8) important reports wake the coordinator directly, as
before.

## 0.13.2 - 2026-10-27

**Morning coordinator in T3: two launch failures fixed.** `peer-state.py` runs its grep over T3's
provider logs with `LC_ALL=C`: under a UTF-8 locale GNU grep took ~12 s over 394 MB of logs, past
the `timeout 10` that `orchestrator.sh` wraps around it, so `claim --morning` against an asleep
coordinator failed closed ("could not be read off disk"); now the whole script takes 1.6 s, with
identical results (the pattern is ASCII). Docs: a webhook task created over MCP gets a worktree
workspace that fails before the agent starts on a project folder that is not a git repo, while the
webhook answers 202 and the task shows "succeeded"; README and setup step 7b now say to set the
task's Workspace to "Use the project checkout" in the T3 web UI, and that 202 means created, not
prepared. Hosts that already run the morning task: change its Workspace once, as setup step 7b says.

## 0.13.1 - 2026-10-24

**Guard canary: the daily end-to-end probe works again.** The probe meant to run `claude -p` with
`CLAUDE_CONFIG_DIR` unset when the config dir is the default `~/.claude`, but it set the variable
to an empty string. Claude Code 2.1.306 treats an empty `CLAUDE_CONFIG_DIR` as a config dir of its
own, finds no login there and answers "Not logged in", so the probe never reached the guard and the
canary alarmed every hour (the day's latch is only written on success). The probe now exports the
variable when it has a value and unsets it otherwise.

## 0.13.0 - 2026-10-22

**The PR review runner left the plugin.** Reviewing and merging is up to each repository's
maintainer; a generic plugin ships no reviewer of its own. Gone: `scripts/pr-review-watch.sh`,
`templates/systemd/mm-pr-review.{service,timer}`, the copy set `middle-management-prreview`, setup
step 10 and interview item 20 (now the central maintainer, below), the `prReview` validation and
`tests/pr-review-watch.sh`. An old `prReview` key stays valid (`config-check.sh` rejects no unknown
key) and does nothing in the plugin.

**Central maintainer (optional).** New config key `centralMaintainer`: `name`, `repos` (`owner/name`,
at least one) and `reviewer` (a GitHub login, optional), validated by `config-check.sh`. With it, a
coordinator or worker whose change belongs in one of those repos opens a pull request there from a
branch, with `--reviewer` when set, names the maintainer in its text, fixes what the maintainer
finds and never merges it itself (skill `middle-management`, README "Contributing and releases").
Without the key the plugin says nothing about it.

**Hosts that run the runner.** The refresh hook only walks the sets of `scripts/copy-sets.json`, so
`<config dir>/middle-management-prreview/` and `mm-pr-review.timer` stay as they are and keep
running the 0.12.1 copy, which reads `prReview` (setup keeps that key on a re-run). One check now:
`grep middle-management-prreview ~/.config/systemd/user/unit-failure-alarm@.service`. A hit means
every unit's alarm runs from that dir, which no refresh updates any more: point it at another copy
dir that `ls -d <config dir>/middle-management-*` shows (every set carries the alarm script; with
none, create one with the plugin's `scripts/copy-set.sh middle-management-canary`), e.g.
`sed -i 's|/middle-management-prreview/|/middle-management-canary/|' ~/.config/systemd/user/unit-failure-alarm@.service && systemctl --user daemon-reload`.
Once the maintainer's own runner replaces it: `systemctl --user disable --now mm-pr-review.timer &&
systemctl --user stop mm-pr-review.service; systemctl --user reset-failed mm-pr-review.service` (a
tick stopped mid-run may alarm once), remove `~/.config/systemd/user/mm-pr-review.*`, the dir
and `<config dir>/state/pr-review/`, then `systemctl --user daemon-reload`. Keep the alarm unit:
other units may point `OnFailure=` at it.

## 0.12.1 - 2026-10-22

**The review runner checks placement first.** Before correctness, the headless review asks whether
the change belongs in this repository and at this place, whether personal or user-specific content
would go into a public repository, and whether the pull request says it waits for the user's own
review. Any of these ends in the new verdict `VERDICT: ASK`: no merge, one review comment, one
"needs <userName>" notice with the reason and the suggested place. That head counts as reviewed,
and a new push starts over. The prompt names the repository's visibility (`gh repo view`; unknown
is treated as public). New optional config key `prReview.placementGuide`: the path of a local file
on the reviewing machine that says which content belongs in which repository. It is read there,
never from the pull request, and goes into the prompt as the user's guidance. An unreadable guide
is an error, so there is no review without it. Cause: #8 put one user's reply-style preferences into
this public repository and was merged as CLEAN, although its text said the user would review it.

## 0.12.0 - 2026-10-21

**Release path.** Changes go through a pull request on a protected `main`, with a version bump and
a CHANGELOG entry; README "Contributing and releases" describes the flow, the per-host rollout
(`extraKnownMarketplaces["dr-bopp"].autoUpdate: true`, active from the second session start after a
merge; headless-only hosts update with `claude plugin marketplace update` + `claude plugin update`)
and the review runner. The repository moved to `manus-org/claude-middle-management` (`plugin.json`
`homepage` / `repository` and the install lines follow; GitHub redirects the old name). The README
no longer claims that hooks auto-update by default: for a third-party marketplace that is off.

**One copy manifest.** `scripts/copy-sets.json` lists the files of every copy dir the timers run
(`middle-management-{heartbeat,reaper,morning,t3watch,canary,prreview}`; the morning dir is the union
of steps 7 and 7b; `orch-heartbeat-poke.md` is never overwritten). `scripts/copy-set.sh <dir>` installs
one set (`<file>.tmp` + `mv`, a new inode, so a running timer script keeps its old file). Setup steps
5-10 call it instead of their own `cp` lists.

**Copies refresh themselves.** New SessionStart hook `hooks/refresh-copies.sh`: when the plugin's
version differs from `<config dir>/state/plugin-version`, it refreshes every copy dir that exists
(under `flock`, the full set, so new helpers arrive too), then writes the stamp. It touches no unit
and restarts nothing; a matching stamp exits at once. A failure is a systemMessage in the session,
one notify per version through `notifyCommand` (or `notifyFallbackCommand`), and a retry at the next
session start; the session is never blocked. "After every plugin update re-run setup steps 5-9" is
gone from README, setup and skill: a release that changes a unit template starts a line of its
entry with "Re-run setup step N".

**PR review runner.** New `scripts/pr-review-watch.sh` with `templates/systemd/mm-pr-review.{service,timer}`
(every 15 minutes, OnFailure alarm), setup step 10 and the config key `prReview` (`repos`, `authors`,
`model`, `securityModel`, `approve`, `reviewerName`, `maxRounds`, `base` (default `main`: a PR into
any other branch is not reviewed); validated by `config-check.sh`).
Each new head of an open pull request by an allowlisted author gets a version gate (a touched
`plugins/<p>/` needs a higher `plugin.json` version than the base branch), `tests/run.sh` under a
timeout in a scrubbed environment, and a headless `claude -p` in safe and restricted mode with
Read/Grep/Glob only, whose last line must be `VERDICT: CLEAN` or `VERDICT: FINDINGS` (anything else
is an error: notify, nothing posted, retry, give up after 3 per head). One review per head
(`--comment` while `approve` is false, else `--approve` / `--request-changes`); clean + green + gate
ok merges with `--match-head-commit` and sends a notice with the version and the CHANGELOG lines
that start with "Re-run setup step"; findings notify the user; `maxRounds` rounds with findings
ask `userName` and stop until the PR's state file is removed. Forks and other authors get one "not
reviewed" notice per head and are never reviewed or merged. New matrices `tests/refresh-copies.sh`,
`tests/pr-review-watch.sh`.

**Review fixes.** The stamp is written through its own tmp name (two sessions starting at once on a
host without copy dirs reported a false failure). The runner keys its scratch dir by repo and number,
does not version-gate a deleted plugin dir, moves an unreadable state file aside (notify) instead of
re-reviewing every tick, reads `maxRounds` as a whole number, sends a PR without a usable number or
head sha to the alarm, stamps a clean head reviewed only after the merge attempt (a tick killed in
between reviews it again), and starts no new head after `MM_PR_REVIEW_BUDGET_MIN` (80) minutes.

**Upgrade.** No setup re-run is needed for 0.12.0: no existing unit template changed, and the first
session start on 0.12.0 refreshes every installed copy, also ones left by an older release. A host
that skipped an older release whose entry asked for a setup re-run still owes that re-run once.

## 0.11.1 - 2026-10-21

**Morning coordinator in T3 Code.** A weekday timer starts a fresh, visible coordinator thread
that takes over from the night's coordinator without waking it. New `scripts/morning-t3.sh` with
`templates/systemd/orch-morning-t3.{service,timer}` (07:30): waits out a usage limit (probe every
10 min until `morningWaitUntil`, default 09:30, one notify each for wait, free, cancel; a seat that
changed hands meanwhile cancels), then POSTs to a T3 webhook task (`schedule_task {type: webhook}`,
`bindToCurrentThread: false`, created once by a T3 thread, setup step 7b) whose URL sits in
`morningTaskUrlFile` (mode 600, never printed; local twin first). A non-202 answer fails the unit
with its cause on file. `morning-t3.sh --check` with `orch-morning-watchdog.{service,timer}` (08:15)
alarms when no coordinator claimed the seat and stamped the ritual today.

**Morning takeover.** `orchestrator.sh claim --morning`, honoured only with the user's standing
word in the new config key `morningTakeover: {"allowed": true, "okBy": "<who, date>"}`: takes the
seat of a holder asleep in T3 and quiet for `MM_STALE_SEAT_MIN`, backfills its wrap when it has no
closed marker and its log entry is not completed, keeps its thread and report task in
`orchestrator.t3.previous.json` (shown by `status`, filed as `previous` by `t3-bind`, no wake) and
prints the settle step. `commands/orchestrator.md` and the `morning-ritual` skill name the
exception to the `--t3-asleep-ok` rule and the morning thread's order: claim, bind, settle, ritual,
wait for the user.

**No wake into the night coordinator.** While the morning thread has not bound the seat,
`t3-watch.py` notifies the user instead of waking the sidecar's thread ("limit over", "other
failure") and skips the `Keepalive` retry; `hooks/t3-report.sh` does not send the turns of a session
started after the morning post.

**Alarm fallback.** New config key `notifyFallbackCommand`: `unit-failure-alarm.sh` runs it when
`notifyCommand` is missing or fails. New config keys validated by `config-check.sh`:
`notifyFallbackCommand`, `morningTakeover`, `morningTaskUrlFile`, `morningWaitUntil`, `morningRoot`.
New test matrix `tests/morning-t3.sh`; `tests/t3-seat.sh` section G, `tests/t3-watch.sh` section N.

**Guard canary.** New `scripts/guard-canary.sh` + `templates/systemd/mm-guard-canary.{service,timer}`
(hourly, setup step 9): config, plugin enabled, hooks registered and not wired twice, direct deny
probes; a daily end-to-end `claude -p` probe whose prompt states that the denial is the expected
result, retried once on the next model when the first made no call.

**Morning ritual fill file.** The `morning-ritual` skill reads `<config dir>/morning-ritual.local.md`
(`## Step <n>`, `## Extra steps`, `## Never`) for the machine's CUSTOMIZE answers, so the skill
ships unchanged; README "Morning ritual: the local fill file".

**Review loop: the ten plan lenses verbatim.** `review-loop` carries the completeness gate's ten
lenses word for word, the second walkthrough reviewer for multi-repo or contract changes, the
"question the human would have asked" line, the CONFIRMED / PARTIAL / REFUTED / OPEN QUESTION
verification table, "two rounds with nothing new" as a second end, and the delta report. The
4-round cap stays. The gate also accepts the older `state/plan-review/<sessionId>.json` marker.

**Optional prompt hooks.** `hooks/reply-timestamp.sh` (`replyTimestamp`) and `hooks/intent-check.sh`
(`intentCheck`, `intentCheckVerbs`), both off by default.

**self-wakeup skill.** Waiting on the user in escalating stages; nudges go through `notifyCommand`.
New test matrices `tests/guard-canary.sh`, `tests/prompt-hooks.sh`.

**Review fixes.** Every exit of `claim --morning` records `claimed` / `refused` in the morning status
(a refusal also notifies the user), and the hold on reports into the night coordinator ends with it or
30 min after the post; a held turn is a `failures.log` line the watcher sends, never silent. The old
binding and the predecessor note change only after the marker is won; the note names its claimer, is
consumed only by that claimer's `t3-bind`, and is dropped by any other claim and by `release`.
`morning-t3.sh` checks `morningTakeover` before it probes or posts, tries the relay only when the local
twin was unreachable, and names a later-deadline manual run in its cancel notice. `review-loop`: the
"nothing new" stop is never clean.

**Review round 2.** A refused `claim --morning` names its session in the status line; only that
morning thread stays held for the day, so a refusal never wakes the night coordinator. The trigger
also tries the relay when the local twin answers 404/405. A lost marker race records no outcome;
a held session logs one "report lost" line per post, not one per turn.

## 0.11.0 - 2026-10-20

**T3 Code mode.** Under T3 Code (`T3CODE_HOME` set) a thread's process ends after 30 minutes idle,
peer messages do not reach it, and a sleeping coordinator read as dead. Now the coordinator binds
its seat to its thread: `/orchestrator` (T3 branch) creates a webhook report task bound to the
thread and runs the new `orchestrator.sh t3-bind` with the URL on stdin, which writes the sidecar
`<marker dir>/orchestrator.t3.json` (0600; the URL is never printed, logged or put in argv). The
new Stop hook `hooks/t3-report.sh` sends the last text of every turn of every other session in the
scope through the new `scripts/t3-wake.sh` (delivered only on HTTP 202, else the session is told
once and the failure is logged), skipping interim turns while its sub-agents run, repeats and a
bare `OK`. A holder whose process ended but whose sidecar names it is "asleep in T3", not stale:
the banner, `peer-state.py` (new `asleep (T3)` state and thread column) and `open-items.py` say so,
and `claim` / `release <id>` refuse unless `--t3-asleep-ok` (only on the user's word). Handover:
`t3-handover --to-thread --to-title`, `claim --thread` for the named successor, one "seat taken
over" wake to the old holder. The single keep-alive text is `Keepalive`, answered with exactly
`OK`. The heartbeat skips a coordinator with a sidecar. Wraps settle their sub-agent threads and
then themselves, never archive; T3 worktrees are left to the coordinator's morning ritual (merged
and settled only).

**T3 watcher.** `scripts/t3-watch.py` plus `templates/systemd/t3-watch.{service,timer}` (every
10 min, no model, setup step 8): usage limits (notify once, `onLimitCommand` once, a `Keepalive`
retry into a limited coordinator or a one-call probe for limited workers every 30 min, then one
"limit over" wake), clicks pending >10 min, runs stuck >3 h, other failures, lost reports, a
handover open >30 min, a folder without coordinator; `--dry-run`, `--stats`. Token kept or minted
by the new `scripts/t3-token.sh` (config `t3TokenFile`), ported from the retired `t3t` installer.
Both talk to the T3 server in the new config key `t3Url` (setup writes it; default
`http://127.0.0.1:$T3CODE_PORT`, port 8470 when unset).

**Follow-through.** New `scripts/topics.py`: `entry` is the one writer of a topic (session-log
entry with the new optional lines Topic / Stage / Waits on / Answered / Case / Case closed /
Review / OK / Next, plus the state file `<config-dir>/state/topics/<scope>.json`); the table
`<board>.topics.md`, a reminder digest per `remindAfterHours` inside `remindWindow` (inline up to
three, else a page via `pageCommand`), the ledger shared with the morning ritual's to-do list, a
daily digest of stale and un-OK'd topics; `answer`, `lint`, `stats`, `migrate`. The wrap writes its
closing entry with `topics.py entry ... --review ... --closed` after its review loop.
`open-items.py add` stamps new lines with ` · added: <time>`. New config keys `userName`, `okBy`,
`remindAfterHours`, `remindWindow`, `pageCommand`.

**Per-root scopes.** `scopeMode: "per-root"`: every project root (the main checkout of its git
repo) is its own scope with its own seat, sidecar, topics file and watcher pass, named
`<basename>-<6 hex>`; no catch-all, a session outside every root is standalone (scope `none`).
Explicit `scopes` roots still win.

**Sub-agents.** New skill `middle-management:work-packages` (report file first, results appended
at once, resume with `SendMessage` before a respawn), the PreToolUse hook
`hooks/require-work-packages.sh` (refuses an `Agent` prompt without a `Report file:` line) and
the SubagentStop hook `hooks/subagent-report-check.sh` (holds a sub-agent once that did not touch
its report). `workPackagesGate: false` turns both off.

**Upgrade.** Without `T3CODE_HOME`, a sidecar or the new keys, every banner and file stays as in
0.10.0, apart from the work-packages gate, which is on by default. `config-check.sh validate`
checks the shapes of the new keys. Under T3 the coordinator re-claims once (report task +
`t3-bind`). Running sessions need `/reload-plugins` or a restart; re-run setup steps 5-8 where
installed, so the copies are refreshed.

## 0.10.0 - 2026-10-14

**Scopes: an independent coordinator per project root.** One config dir used to mean one seat,
one board and one worker list for every session on the machine. The new optional `scopes` key
lists further project roots, each with a `name` and its own `board`; a session belongs to the
scope of the directory it was started in (its registry entry; the longest root wins, a linked git
worktree counts as the same subpath of its main checkout), everything else is the implicit scope
`default` with today's keys and paths. Per scope: the seat marker
(`<config-dir>/state/scopes/<name>/orchestrator`; `default` keeps `<config-dir>/state/orchestrator`),
the board, the role banners (`ORCHESTRATOR of scope <name>`, `WORKER of scope <name>`), the
coordinator's worker list and `orch*` name route, `/orchestrator claim|release|status` (it prints
`Scope:`), the tab list (`peer-state.py --scope <name>`), the open-items inbox and `done` (a drop
file belongs to the scope of the cwd in its header line), and the heartbeat, which runs one child
tick per named scope with its own state dir, tags its alarms `scope <name>` and hands the poked
coordinator its scope's roster and board. A holder whose start dir now resolves to another scope
no longer holds its old seat. Machine-wide as before: the session registry, one session log for
all scopes (no per-scope `sessionLog` in 0.10.0), the open-items drop dir, `notifyCommand`,
`surgicalStaging`, protected checkouts with `/wt` and the reaper, keep-warm and the heartbeat
timer. Workers message only their own scope's coordinator; the coordinators of two scopes may
message each other directly. New `scripts/scope.py` is the one resolver; with a `scopes` key the
role hook, `/orchestrator` (`status` and `release` included) and the heartbeat need `python3`.
With 0.9.0's seat expiry and to-do list: `claim`'s stale and expired takeover (and its wrap
backfill) only look at the holder of the caller's scope's marker, a holder alive in another scope
simply no longer holds the seat and is never backfilled; `open-items.py todo` reads the caller's
scope's board and drop files; the ritual's `window` (and `claim`'s "no morning ritual" line) is per
scope; the headless runner and its timer serve the default scope only. `config-check.sh validate` learns the shape (name, absolute root other than `/`, absolute board,
no duplicate name or root). `/middle-management-setup` can add a scope.

**Upgrade.** No `scopes` key = identical behaviour and files: the same banners byte for byte, the
same marker path, no `state/scopes/` directory, and no python3 start on the new paths. Running
sessions keep the old hooks until they are restarted. Where the heartbeat or the headless ritual
is installed, re-run step 5 or step 7 of `/middle-management-setup` so the copy gets `scope.py`
(the new `open-items.py` imports it).

## 0.9.0 - 2026-10-13

**An expired coordinator seat is taken without waking its holder (#1).** Observed: the previous
coordinator idle 12h26m, its session-log entry completed, no closing line in its transcript, so
`claim` answered BUSY and the only ways out were waking it (about 500k tokens of context re-paid)
or deleting the marker by hand. Past `MM_EXPIRED_SEAT_MIN` (default 360 minutes) a holder whose
transcript and session folder (`<sessionId>/`, where sub-agents write) have not moved has an
expired seat, whether its log entry reads completed or it did nothing at all. `claim` prints
`EXPIRED SEAT` with the idle age, the log state, the signals and the holder's last line, takes the
marker, and the winner of the marker appends the holder's wrap entry to the session log in the
documented shape, `- Session: closed · <id> — backfilled by <name> at <time>` included, so the tab
list reads it as finished; its open-items drop gets a `WRAPPED` line, so `list` does not route the
next ritual to resume it. The holder is never messaged. An expiry below `MM_STALE_SEAT_MIN` is
refused. A successful claim on a day without a delivered ritual says to run it (step 6 at least).
Below the threshold the two-signal rule is unchanged; a reader answering `unknown`, no transcript, or an unreadable session folder still means
no takeover. `status` and the BUSY refusal name the expiry route.

**Your user's to-do list (#2).** `open-items.py todo` lists every open item owned by `user`
(`user+lane…` too) from the board (a line `- <key> · owner: <owner> · <text>` wins) and the drop
files, closed by the drop's done line (also when the board carries the item) or by `<key> done` /
closed / answered / decided / resolved on the board, only the ones not delivered yet
(`--all` for every one); `todo --delivered <keys>` records the delivery in
`<config dir>/state/morning-ritual/delivered`. The `morning-ritual` skill gains step 6: group them
decide / click / run / read, one line of context each with its link or command on the same line,
then mark delivered only the keys the message carries. It also runs alone on "todo list", "my open to-dos", "meine offenen
To-Dos", and when a coordinator takes the seat on a morning the headless run did not deliver. The
day plan becomes step 7 and stamps `<config dir>/state/morning-ritual/window`, the window step 1
reads.

**A headless morning ritual that fails fast and says why (#3).** Observed on one machine on two
mornings: `claude -p` met `429 rate_limit_error` on an exhausted subscription, the CLI retried with
backoff, and the unit died after 40 minutes with 60 journal lines as its alarm. The plugin now ships
a portable runner, `scripts/morning-headless.sh`, with `templates/systemd/orch-morning-ritual.{service,timer}`
(weekdays 07:30, `OnFailure=unit-failure-alarm@%n.service`) and setup step 7. Nothing moved since the
last delivered ritual (session log, board, drops, protected-checkout commits, `MM_MORNING_WATCH`) →
one "no progress since <date>" line and no model run. Otherwise a 25-second probe; a 429, a 401 or no
answer loads `ANTHROPIC_API_KEY` / `CLAUDE_CODE_OAUTH_TOKEN` from the file `MM_MORNING_FALLBACK_ENV`
names (read only then, never executed, never printed; a missing last newline and CRLF are fine) and
probes once more. The probe uses the run's model and two retries, and the CLI's own limit and expiry
texts classify as 429 / 401. The ritual runs read-only as the coordinator's stand-in under
`--max-budget-usd` and a hard `timeout`; its final message is the day plan, which the runner checks
for secret-looking strings and sends (cut on a line boundary), marking delivered only the to-do keys
the sent text carries, then stamps the window. The default `~/.claude` config dir is not exported
to `claude`. A failure writes headline + cause (`429`, `401`,
`timeout`, `budget`, `other`) + the one fix command to `<config dir>/state/unit-failure-alarm/<unit>.cause`;
`unit-failure-alarm.sh` sends that instead of the journal tail when it exists, and consumes it. The
README carries the mechanical port of an existing site-local runner (config keys, fallback file, env
names, unit lines). Tests: `tests/morning-headless.sh` against a stub `claude`.

## 0.8.0 - 2026-10-09

**Open items never get dropped.** A to-do said mid-session lived in that transcript only until the
wrap, and a session that died before its wrap took it along; what the wrap did write sat in a
session-log entry or a handoff that only the morning ritual read, by hand, once a day. A 7-day
audit on one machine found 77 of 296 items still open and 104 unclear. New `scripts/open-items.py`:
every session, the coordinator included, appends each item the moment it appears to its own file
`<config-dir>/open-items/<sid8>-session-notes.md` (`add`, `add --done W<n>`, `add --wrapped`). The
script numbers `W<n>` itself, from the file and the board, so a compaction or a second wrap never
reuses a key. The coordinator files an item by putting its key `<sid8>-W<n>` anywhere on the board
(whole-key match: `-W1` is not filed by `-W10`); its banner counts the unfiled items on every
message, one python run, silent at zero; it names an unreadable drop file instead of going quiet
about the others, prints one fallback line when the count itself fails, and says so when no
`board` is configured. Keys go on the board in full, never as ranges; a rotated board needs the
still-open keys carried over. `list` shows what is unfiled per file and marks sessions gone without a
`WRAPPED` line as "died unwrapped" for the morning backfill. `done <file>` deletes only when every
open key is on the board and the session is gone, by `peer-state.py`'s liveness with its PID-reuse
guard; a live tab's file stays even after its wrap, because wrapped tabs get reused. Both banners
carry one write-now line naming the `add` command; the wrap's completeness sweep (step 5) writes
the file, `--wrapped` included, also when nothing is open; the morning ritual starts its board
sweep with `list` and names the drop file in every backfill prompt. No change to `peer-state.py`,
the session-log format or the board's format.

**Opus 5.5 is the Opus standard.** The session-log example in the README names it (`[name / Opus 5.5, WORKER]`); the review-loop skill already did. No behaviour change, docs only.

## 0.7.2 — 2026-09-23

**The tab list now shows which sessions are waiting on their user.** `peer-state.py` gains a
`waiting` field, a WAITING column and a `--waiting` filter, read from the same bounded transcript
tail as everything else, so the target pays nothing. `permission`: the session's last own record
is a tool call with no result and it has been quiet for three minutes, which is what a session
parked on a permission dialog looks like; the heartbeat reads exactly that as healthy. `question`:
an AskUserQuestion is open, or the last text ends in a question mark or asks in so many words.
Only live, unwrapped sessions qualify. A finished concept once sat 40 minutes unnoticed in a worker
tab; the coordinator now has a cheap look instead of a guess, and the banner tells it the one
thing to do with the answer: such a session is alive but will not move until its user acts, so
do not message it, tell the user. The reading is a "may be" on purpose: a tool that simply runs
long reads `permission` too, and nothing is ever sent on it.

**A ready claim is bound to the commit it was tested on.** The report names the tip SHA the tests
and the blocker check ran on; a rebase or a new commit voids it until re-run on the new tip, and
the landing refuses when the branch no longer points at the reported SHA. A rebase that leaves
the tree byte-identical keeps the claim, so nobody re-runs a suite on the same bytes. The
autonomous merge in the skill, the worker section and the wrap's report step all say it now,
because one lane was rebased twice before landing and the hold had to be written by hand into a
handover.

**Workers tick off their own success criteria before they call a package ready.** Kickoffs have
always carried criteria; nothing made anyone read them again. The worker now re-reads its kickoff
and marks each criterion met or not met with its evidence (test number, link, screenshot path),
and a criterion without evidence is not met. The coordinator checks a list against the kickoff
instead of re-deriving it from prose.

**Open questions live in one ledger.** One row per question: who was asked, where, when it was
sent, what waits on it, and the default with the time it applies. The coordinator walks it on
every pass and the morning ritual walks it in step 1; an answered row is acted on and deleted in
the same pass. A handover once listed eight open asks with no send time and no default, and two
answers sat unread on pages nobody looked at again. The ledger is the same list the user already
hears, not a second one.

**A landing wave ends with a check of the coordinator itself.** Re-read the lane rules and the
head of the latest handover, count lanes against the cap, re-scan the queue for what the landing
unblocked, tell lanes whose base moved to rebase (by message only when live and idle under an
hour, otherwise on the board), and hand over at three quarters of context. The banner keeps the
plugin's rules in view on every message; it never kept the long project rules in view, and that
is where the day's slips came from. The morning ritual runs the same check over the night's
landings.

**Every deliverable goes through a review loop, with a hard end.** New skill `review-loop`: before
a plan or handoff is sent, and before a result is reported done or "geprüft", a fresh-context
reviewer checks it against its acceptance criteria and must prove each finding against the code or
doc; a finding without evidence is dropped. The session fixes what was confirmed and a NEW
reviewer runs on the revised version, until a round finds nothing. Four rounds per deliverable at
most, then the open findings go to the coordinator or the user and nothing is called clean. Opus
at xhigh reviews by default; Fable reviews money, security, data and the customer path from the
first round, and takes over when Opus still finds something after two, both inside the cap. The
rule existed as one sentence and a diagram edge; the only loop anyone ran lived in a skill on
another machine and covered plans only. Both wraps now run it before the recap unless it already
ran on the final state, the worker section names it beside the criteria tick-off, and an
optional gate (`reviewLoopGate`, off by default) holds a real plan or a handoff doc until the loop
ran in the same session within the hour.

**Sessions waiting on their user stay warm.** The heartbeat tick now also looks at every live
session: one that has not wrapped, has been idle 45 to 55 minutes, and ends on an open question
(or carries a hold file `<config dir>/state/keep-warm/<sessionId>`) gets one peer message from
`keepwarm` asking it to reply `ok`. That turn reads the prompt cache for a tenth of its price and
keeps it for another hour; a cold wake costs the whole context again. At most 3 pings per wait phase, about 2.5 hours, then it goes cold;
the count starts over when the session moves. Never on a session parked on a permission prompt,
where a queued message starts no turn. `<config dir>/state/keep-warm/off` turns it off for the
machine. The wake-cost rule gains its one exception: this ping is the only message that may go
to a waiting session, and its user still answers the question. The units run copies, so re-run
setup step 5 after the update; it now copies `peer-state.py` too.

## 0.7.1 — 2026-09-23

**The closing line is one fixed string again: `Close this tab.`, alone on the last line, in every
language.** 0.6.1 let the line follow the chat's language, and the reader accepted both, so
sessions ended on `Diesen Tab kannst du schließen.`, `You can close this tab.`, or the sentence
folded into a paragraph — correct for the tab list, useless for the user, who scans a row of tabs
for one string and now had to read each ending. The two lines above it (session name, topic) still
follow the chat. Changed in both skills, the role banner and the README; `peer-state.py` needs no
change, its `close … tab` branch already matches the literal.

## 0.7.0 — 2026-09-22

**The plugin now ships the wrap it has always depended on.** Since 0.6.1 the tab list decides
whether a session is finished by reading a session-log line that no file in this repo produced:
`peer-state.py` parsed the marker, the `middle-management` skill described it in prose, and the
routine that actually writes it lived on the author's machine. `middle-management:wrap` closes
that gap — nine steps from resolving your own name and sessionId to the three closing lines,
with the log format quoted as the frozen contract it is, including the `## YYYY-MM-DD` day
heading a marker needs in order to be checkable for staleness at all: the one part of the
contract no previous text stated, and the easiest way to file a perfectly formed marker that is
then discarded in silence. A personal `~/.claude/skills/wrap` still wins the bare `/wrap`.

**Reading the tab list and writing it are one dependency, and it is now declared.** The wrap says
which of its output the coordinator reads and why both halves must come from the same session: a
closing phrase whose entry says anything but `Status: completed` reads as a coordinator writing
about someone else's tab, and a display name is never the machine identity — that stays the
sessionId. Everything the routine needs beyond this plugin — a knowledge-graph server, a ticket
tracker, a formatter — is optional and names its fallback in the step itself, so a stranger
without any of them gets a complete wrap and one line saying what was skipped.

**The session log has a path a reader can look up, and a format it can be held to.**
`~/logs/session-log.md` was hard-coded in one python file and mentioned in no README section, no
skill, no setup step and no config key. It resolves in three steps now — `$MM_SESSION_LOG`, the
new `sessionLog` config key (`~` expanded), then that default — implemented once in
`scripts/config-check.sh session-log` for shell callers and once in `peer-state.py` for itself,
with the same fallbacks on both sides down to what a non-string value does. README §"The session
log" carries the shape the reader accepts — the day heading `## YYYY-MM-DD`, the entry header
`### HH:MM – [name] – topic`, a `Status:` line, the marker `- Session: closed · <sessionId>` —
as a worked example with who writes it, who reads it, and why a marker under no day heading is
ignored: its age cannot be checked. Anything else parses as zero entries, which is
indistinguishable from an absent file. The parser did not change; it was described. Setup now
asks about the path and writes the key **only** when you name a different one, so a config
without it behaves exactly as before, byte for byte.

**A `sessionLog` must be an absolute path, and a relative one is rejected instead of silently
meaning two different files.** The value was taken as any string and handed to `open()` on one
side and `[ -f ]` on the other, so `"logs/session-log.md"` resolved against whatever directory
the caller happened to run in — and the coordinator sits in the checkout root, a worker in its
lane worktree, a wrap somewhere else again. Proven on one machine with one config: from one
directory `/orchestrator claim` took the seat over, from another it refused with "this machine
has no session log at all" — two coordinators at once is the exact failure the reader exists to
prevent. A value that is not absolute (after `~` expansion) now makes the config invalid, which
the role hook announces like every other shape error, and both resolvers answer with the
built-in default instead of naming a file that depends on a cwd.

**The stale-seat takeover could never fire on a machine that had no session log — and now it
says so instead.** `claim` needs two agreeing signals, and the second one is the holder's session
log entry. With no log anywhere `peer-state.py` reports `log_completed: null`, which the seat read
as "no entry under its name" — the same message whether the holder had simply not wrapped yet or
the machine had no such file at all. The two states are told apart now: an absent log still
refuses the takeover (the two-signal rule is untouched), but the refusal names the resolved path,
names `middle-management:wrap` as the thing that files the entry, and names `release <id>` for the
case where that tab is simply gone. Proven in a fake HOME: no log → refusal, one entry in the
documented shape → the seat moves.

**And the banner stops asking for something a session cannot file.** `Your wrap entry in the
session log ends with one line: - Session: closed · <id>` fired in every session on every message,
for both roles, on machines that had no session log and no way to learn where one goes. It now
prints where a log exists or a path was configured, and where neither is true a single line takes
its place: `No session log yet — the middle-management:wrap skill creates it at <path> (or set
sessionLog via /middle-management-setup).` Beside it the banner carries one half-sentence for the
sessions that never open a skill — *When finished: name yourself, your topic, then the closing
line (middle-management:wrap).* — outside both role branches, because the tab list reads
coordinator and worker tabs with the same regex.

**And a documentation structure to wrap into.** `templates/docs/` holds the skeletons a fresh
project is missing on its first wrap: a `CLAUDE.md` with the pointer table and the session ritual,
`docs/architecture.md`, `docs/lessons.md`, and README conventions for `docs/runbooks/` and
`docs/handoffs/`. Step 1 of the wrap scaffolds from them when a project has no `docs/` at all,
which turns "the log does not exist yet" from a dead end into a first entry. The session log is
the one file that is not per project: its skeleton sits beside them as `templates/session-log.md`
and belongs at the machine-wide path.

**Fixes from an audit read on a machine that is not the author's.** *macOS*: `peer-state.py` falls
back to `kill(pid, 0)` where there is no `/proc`, so the session table reads live sessions as live
instead of silently showing nothing; the morning ritual's `ss -ltnp` and `free -m` carry CUSTOMIZE
markers with their macOS equivalents, so the machine-cleanup step no longer dies mid-ritual.
*The staging guard* matches in command position now, like the long-runner hook: `echo "git add
-A"` or a commit message about it no longer trips the plugin's own guard, while `git add -A`,
`cd x && git add .` and `git commit -a` still deny — and the awk that strips the command drops
heredoc bodies without mistaking a `<<<` herestring for one, which used to swallow every following
line of a command unseen. *GNU `date`*: `/wt <name> hold` and the lane reaper detect a non-GNU
`date` once and refuse with the fix, instead of quietly computing ages from timestamps they could
not parse (`/wt list` degrades its date columns to `-`); Requirements now says `python3` and GNU
`date` are core, not heartbeat-only, because `peer-state.py` runs on every coordinator message.
*And the README says what is true*: with no config file the roles **and** the staging guard are
on — only the worktree part is silent — and a "First five minutes" smoke test (two tabs, claim,
banner, status, release) says what a working install looks like. `plugin.json` carries `homepage`
and `repository`, so an installed plugin points at its issue tracker, and the session-name
examples in the `middle-management` skill are neutral placeholders instead of the author's own.

**The pictures show what the plugin does today.** New `docs/journey.svg` draws a day from your
side of the table: you appoint one session as today's coordinator, it reports once with what the
day looks like and which sessions it needs, you open those tabs, and you act when it reports
back — close these, open one more, decide this one thing. Between the second step and the fourth
there is nothing for you to do; the one thing a coordinator cannot do is open a tab. `docs/flow.svg`
was redrawn for 0.4–0.6 behaviour — the wrap and the session log, the tab list read off disk
instead of messaged into existence, a worker running its own lane through sub-agents, and peer
messaging marked as the thing you spend on live sessions only; `docs/overview.svg` got the
clearance pass that goes with it.

tests/run.sh 313 passed, tests/peer-state.sh 118 passed, tests/heartbeat.sh 110 passed, 0 failed.

## 0.6.2 — 2026-09-22

**A closing session says which session it is.** Two editor tabs, both holding a session named
`hyperreel-68`, both ending on the identical prescribed sentence: their user could not tell which
of the two was finished. The rule prescribed the closing *sentence* and never asked the session to
say its own name — and the tab list built on that sentence (`peer-state.py --wrapped`, which
prints each session's last line so the tab can be found by what is on screen in it) inherited the
same blind spot. A wrap now ends on three lines and nothing after them: the session's own name,
its topic in a handful of words, then the closing line. Names are derived and recycled, so this is
a human-facing label only — the machine identity stays the sessionId in the session-log line, and
the skill says so, so nobody harmonises the two.

**And exactly one closing line, in the language of the chat.** The skill demanded the English
sentence *verbatim*; a session whose chat ran in German read that as a requirement it could only
satisfy twice and emitted both variants. It never had to: `CLOSING` in `peer-state.py` carries the
German alternative (`Tab … schließen`) right beside the English one and has since 0.6.0 — the
instruction was stricter than its own reader. It now points at both branches, so the next reader
can check rather than trust. What still does not match is a near-variant of one's own invention;
the example the old text used for that ("you can close it now") had meanwhile been added to the
pattern, so it is replaced with two that genuinely miss.

Documentation only — no script, hook or command changed. tests/run.sh 271 passed,
tests/peer-state.sh 106 passed, tests/heartbeat.sh 110 passed, 0 failed.

## 0.6.1 — 2026-09-22

**A finishing session says so, instead of leaving the next one to infer it.** 0.6.0 reads whether a
session has wrapped out of its transcript — a closing phrase in the last assistant text block. That
works, but its recall rests on a phrase list, and a phrase list always has a tail: a session that
ends with "Diese Session ist zu" rather than naming a tab was missed until the wording was added,
and a miss is paid for in that session's whole context.

The session log is already the table of every session, and the wrap routine already writes into it.
So the wrap now appends one line to its entry:

```
- Session: closed · <sessionId> — <optional free text>
```

`peer-state.py` looks that up and reports the session as finished **authoritatively**, with no phrase
matching at all. The transcript heuristic stays as the fallback for sessions that never get to wrap —
a freeze, a crash, a closed tab — which is what it was built for.

Two details are load-bearing, and both come from measurements rather than taste. The marker is keyed
by **sessionId**, not by the session's display name: names are not stable across a resume
(`hyperreel-9b` became `hyperreel-0b`) and they get recycled (`hyperreel-bc` was worn by two
different sessions on one day; following the rename chain misclassified four sessions). And it is a
**separate line**, not a `Status:` value: `Status:` describes the entry's work, not the session's
life — a session filing `Status: completed` for one task and then working for hours is normal.

A marker is **not** believed forever. A session can be resumed after it wrapped, and then the marker
sits in the log while the session is alive again — believing it would let `claim` take the seat from
a working coordinator, the very failure this line of work exists to prevent. So a marker whose
session has a transcript turn more than `CLOSED_MARK_STALE_AFTER` (30 minutes) later is stale: it is
ignored, the evidence says so, and the transcript decides instead.

Rotated logs under the session log's `archive/` are read too, and `closed_marker` in the JSON is
non-null only when the marker actually decided the verdict, so a caller can tell "declared finished"
from "inferred finished" in one check.

tests/peer-state.sh 86 -> 106 passed; tests/run.sh 270 passed (1 pre-existing failure,
`lane reaper: the first run of a new day sends a digest anyway`, which fails identically on the
untouched 0.5.0 tree — a date-dependent test, not from this work).

## 0.6.0 — 2026-09-21

**Nobody is woken to be told they are finished.** A cross-session peer message to a session whose
prompt cache has gone cold makes that session re-read its entire conversation as fresh input.
Measured on one machine on 2026-09-21: eight sessions idle 15.5-17.3 h, messaged once each,
**2,369,094 fresh input tokens — 144,750 to 726,003 per session, 92-99 % of each one's own
context**. Seven of those messages said nothing but "close this tab"; the eighth asked a
coordinator that had wrapped the night before to hand over the seat. A second message to the same
session within the hour cost nothing extra — the cache was still warm. So the rule of thumb is:
**a message to a session idle for more than about an hour costs that session its whole context;
under an hour it is cheap.**

This reverses the part of 0.5.0 that told the coordinator to send each closable session its own
peer message. The reason behind that rule stands — users cannot map peer names to editor tabs and
have closed the wrong ones — but the answer is not a model turn in every tab. **A session's state
is on disk.** New `scripts/peer-state.py` (stdlib only, read-only) reports for every session its
name, sessionId, liveness, idle age, rough context size, whether it has **wrapped**, its topic and
**its own last line** — at zero cost to the session it describes. `--wrapped` prints the list the
coordinator now hands to its user instead of messaging anyone: each entry carries the last line
that session wrote, which is the text visible at the bottom of that tab, so the tab is found by
what is on screen in it.

What the detection had to learn: grepping a transcript for the closing phrase does **not** work,
because the coordinator instruction containing that phrase is injected into every transcript by
the role hook — every working session matches. Only the **last assistant text block** counts, and
only its last 200 characters (a live session was caught *quoting* a closing line out of a test).
Idle time on its own proves nothing either: sessions idle mid-work look identical from outside,
and `unknown` always means "may be messaged" — the reader never suppresses a message it is not
sure about.

`orchestrator.sh claim` gains the case that cost the 726,003 tokens. A holder whose **process is
gone** was already taken over; a holder that is **still running but has wrapped** could only be
appealed to, and the appeal is the wake. `claim` now takes the seat when the holder reads as
wrapped on disk, **its session-log entry agrees**, and it has been idle past `MM_STALE_SEAT_MIN`
(default 60 minutes — the regular prompt-cache TTL, not a politeness delay: below it the appeal is
cheap, above it the appeal costs the holder everything; under usage overage the TTL drops to five
minutes, so the threshold is an upper bound on "cheap", which is why it is configurable).

**The tab list runs on one signal, the seat needs two**, and the reason is a case the review
caught: a closing phrase cannot tell "I am finished" from "you are finished". A live coordinator
writing "Lane W1 ist gelandet — den Tab kannst du schließen" about a *worker's* tab reads as
wrapped by phrase alone — and the banner tells it to write exactly that after every wrap. Its
session log still says `in-progress`, so a disagreement between the two signals now counts as
**not** wrapped, everywhere, and the seat additionally requires the log entry to exist and say
completed. The takeover prints the evidence it used, and **fails closed** on every uncertainty: no
reader, a reader error, a timeout, unparseable output, `wrapped` anything but `yes`, a missing or
disagreeing log entry, an unusable idle age, or a threshold that is not a sane number all keep the
old refusal. Two coordinators are worse than one expensive wake. When it does refuse, it now says
whether the holder is live and working or merely warm enough to appeal to cheaply, and `status`
shows the holder's idle age and wrapped state.

The wrap side moves the cost to zero rather than reducing it: a session releases the seat **at
wrap time, while it is still warm**, and writes its own "this tab can close" line then, instead of
being woken hours later to be told. An empty marker is a perfectly good state — the successor
simply claims it.

## 0.5.0 — 2026-09-11

Synced from the master setup (2026-09-11, round 4): **a lane runs itself and ends clean**. The
WORKER banner and the skill now say that a worker is the **sub-orchestrator of its own lane** —
plan review, build, diff review, screenshots and report writing run in sub-agents with fresh
context, each prompt naming model and effort; every sub-agent writes long output to a file and
returns at most ten lines, twenty when the report carries a decision the worker must make; the
worker reads reports, not whole files or diffs; and every status to the coordinator ends with the
worker's rough context fill. The ten-line and model-choice rules were coordinator-only until now.
For the coordinator: **one lane = one session** (a new lane gets a fresh session, asked for with
the model named, never a second lane stacked silently into a running one — exception only after
around half an hour of user silence and only for safe, reversible work); **a wrapped session is
closed for good**, so after every wrap the coordinator says unprompted which tabs can go and
sends each of those sessions its own peer message so it answers in its own tab with "close this
tab" (users cannot map peer names to editor tabs and have closed the wrong ones); and every
**waiting item carries its link or command line in the SAME line, at every repetition**. The
skill's off-keyboard section gains the rule for teams whose channel has an inbound leg: an answer
arriving there is the user's word when it references the concrete question (reply-to, or the item
named), and a loose "yes" is not.

`poke-session.py` now declares the RECEIVER's permission mode in the envelope
(`from-mode`, mirrored from the target's `--permission-mode` or the config dir's
`permissions.defaultMode`; `POKE_FROM_MODE` overrides). Without it a session running in
bypassPermissions HOLDS every peer message that does not declare the same mode — parked for
approval, never queued, no log line anywhere — so heartbeat pokes and off-keyboard replies were
silently swallowed. The attribute order in the envelope is load-bearing.

`wt done` deletes the branch of work that is merged into the base instead of hinting at it,
using `git update-ref -d refs/heads/<branch> <tip>` after recording the tip SHA and checking no
other worktree still has the branch checked out (`git branch -D` is deny-listed in careful setups
and `branch -d` refuses squash-merged branches); an unmerged branch is kept with that same
update-ref line as the hint. `done` also refuses when the calling shell's cwd is inside the
worktree, and exits 0 with "already removed" when the worktree is gone, so cleanup routines can
call it blind. Seventeen new test cases (108 + 101).

**Resource management for lanes.** A lane is no longer only a directory: `wt <name> run <topic>
[-- <cmd>]` starts its dev server — the command passed in, or the checkout's new `serve` key — as
a memory-capped transient systemd user unit `wt-<name>-<topic>`, `stop` takes it down and waits
for the cgroup to be empty instead of believing systemd's "inactive", `hold <topic> <hours>` keeps
the reaper off a lane that must stay up, and `wt cap -- <cmd>` caps one heavy build or test run in
the foreground. At most `maxUnits` (default 2) lane units run at once. `wt list` becomes the one
view: a documented, whitespace-separated row per lane (checkout, worktree, branch, unit, owner,
alive, started, memory, hold, git state, merged, pull request) that a cleanup routine can parse.
`done` stops the lane's unit first and now refuses while ANY live process has its cwd inside the
worktree, not just the calling shell.

An OPTIONAL PreToolUse hook, off unless `longRunningAsUnit: true`, rewrites hand-started dev
servers and heavy one-shots into those capped units — in command position only, so prose about a
command is left alone — and refuses a dev server inside a compound command with the replacement
line to copy.

A lane that has produced nothing is never mistaken for a merged one: `wt new` branches off the
base and git sets the new branch's upstream to the base, so an untouched lane used to read
`merged yes` and could be removed — worktree, branch and everything gitignored inside it —
within half an hour of being created. `merged` now also requires that the lane tracks a branch
of its own and has moved since it was created. `wt list` also gained honest pull-request
semantics: `-` where there is no information to be had (no `gh`, no GitHub remote, `gh` never
logged in), `none` only for gh's own "no pull requests found", and `error` — which the reaper
alarms about — for everything else. `wt done` refuses with exit 3 while a live process sits in
the worktree, which the reaper reports as a busy lane with the pids instead of alarming every
half hour, and `wt chown <topic> <owner>` hands a lane over so it does not go ownerless when
the session that started it ends. `run` keeps the caller's cwd when it is inside the lane,
`stop` keeps a valid hold, and `list` fails loudly on a checkout whose root it cannot read.

An OPTIONAL lane reaper, installed like the heartbeat by the new setup step 6 into
`<config dir>/middle-management-reaper/`, runs every 30 minutes: it stops lane units that ran past
`reaperMaxHours` or whose owning session has been gone for `reaperOwnerlessMinutes` (confirmed on
a second sighting), removes the worktree of a merged, clean, pushed lane through `wt done`, and
lists everything else — dirty, unpushed, not merged, unknown owner — with its reason instead of
touching it. It never kills a process by pid and never deletes a ref. It reports through
`notifyCommand` when something happened, when the listed set changed, and once a day from
`reaperDigestHour` (default 7), so a dead timer cannot look like a quiet machine. It ships
without the master's idle rule — deciding a lane is idle means reading request lines out of its
server's log, which no plugin can know the shape of; `reaperMaxHours` catches those units
later instead. It also ships without the master's lock around `wt`'s verbs and without its
free-memory check: two racing `run` calls can exceed `maxUnits`, which `MemoryMax` per unit
bounds anyway.

Both role banners carry the rule this exists for: a lane ends with its unit stopped and its
worktree removed, proven by the `wt list` line in the wrap, and `wt hold` is how a slot stays.
Stopping a lane unit and removing a merged, clean, pushed worktree is housekeeping, done unasked;
anything dirty, unpushed or unmerged stays and goes to the user. Morning-ritual step 5 reads the
reaper's listing and works only its list-only rows, by verified PID lineage.

`wt done` took the branch name from `rev-parse --abbrev-ref HEAD`, which shortens to the shortest
UNAMBIGUOUS name: a tag sharing the branch name yielded `heads/<name>`, and the delete then
targeted `refs/heads/heads/<name>` and failed after the worktree was already gone. The tip SHA had
the mirror bug — resolved in the root checkout, where tags outrank heads and a detached worktree
reported the root's HEAD. Both now come from the worktree, from the full ref. Ninety-one new test
cases (199 + 110), including a real `wt new` followed by a real reaper run that has to leave
the lane standing.

The marketplace is renamed from `bopp-plugins` to `dr-bopp`. Nothing migrates automatically:
uninstall, `/plugin marketplace remove bopp-plugins`, re-add, install from `dr-bopp` — the README
carries the four commands.

## 0.4.0 — 2026-09-08

Synced from the master setup (2026-09-08, round 3): **what a coordinator does when nobody is
watching**. The `middle-management` skill gained four sections and the ORCHESTRATOR banner three
lines. *The autonomous loop (optional)*: merge into the integration branch on the coordinator's
own word when the pull request is green, carries the team's review artifact and a fresh-context
review sub-agent found no blocker; take the next items from a written queue of decision-free
packages, one lane per worktree; the gates that stay human (promotion to production, taste,
data-loss migrations, outward communication, secrets, deletions, anything a concept calls a
decision); and the reporting that makes the first three safe — plus the failure mode where a
pushing sub-agent stalls invisibly on a permission prompt. *Reaching your user off-keyboard*:
`notifyCommand` is now the ONE sender on the machine — the heartbeat, the unit-failure alarm and
the coordinator all call it, callers pass plain text, decoration and the plain fallback live
inside that one command, output is discarded because a failing command can echo a token, and a
non-zero rc means "not delivered, say so in the tab". README and `/middle-management-setup` say
the same; the plugin still ships the outbound leg only. *Fresh sessions*: an unbriefed living
session is free for the coordinator to take for a lane, a session that already ran one is not.
Sub-agents write long results to a FILE and return the coordinator at most ten lines; every
sub-agent the coordinator announces names its model and whether the strongest was needed, with
the escalation ladder (cheapest plausible first, escalate after two failed attempts). A review
sub-agent gets its OWN temporary worktree, never the worker's. Before an outbound draft, a cheap
sub-agent reads the channels one to two weeks back; before a question to the user, check what is
already decided. Gotcha: a peer message to a session that holds inbound for approval expires
after a few minutes. `poke exit 0` is a hand-over, not a delivery — persist first, then poke, and
`POKE_FROM_NAME` now names the sender the receiving session sees. The morning ritual reads the
off-keyboard inbox too, if the team runs one. Five new banner tests (91 + 101 cases).

Heartbeat note: an installed heartbeat runs a COPY of `poke-session.py` under
`<config-dir>/middle-management-heartbeat/` — re-run `/middle-management-setup` step 5 after this
update to refresh it.

## 0.3.0 — 2026-09-04

Synced from the master setup (2026-09-04, round 2): **the stuck-coordinator heartbeat** — a
systemd user timer (Linux) that alarms through the new config key `notifyCommand` when the
coordinator's last turn got no answer for 45 minutes and pokes the session over its own
socket (`scripts/orch-heartbeat.sh`, `poke-session.py`, `unit-failure-alarm.sh`, unit
templates, the poke prompt with CUSTOMIZE marks; setup step 5 installs a copy under
`<config-dir>/middle-management-heartbeat/`; 96 test cases in `tests/heartbeat.sh`). Liveness
is now decided by sessionId and `kind == "interactive"` in both the role hook and
`orchestrator.sh` (a nameless coordinator no longer reads as a stale marker); a nameless
session keeps its id (tab-IFS row shape); a non-holder clears an orphaned marker only with
`release <id>`; the stale-marker hint names both exits, the marker id and the worker conduct
while the coordinator is dead; the ORCHESTRATOR banner and the skill carry "RE-WAKE checklist
first"; the override-marker nag tests `-e` like the guard and fires before the jq check; the
morning ritual's wrap audit skips non-interactive registry entries; `tests/run.sh` mirrors the
master matrix's behaviour cases and cleans up its fake HOMEs. Skill: section "Recovery after
a kill".

Added the end-user overview picture (`docs/overview.svg`: boss, middle manager, workers,
the manager's duties) at the top of the README; the detailed flow diagram stays under
"How the roles work".

Synced from the master setup (2026-09-03): `wt done` names the real branch in its
delete hint (the topic may be the directory name); the ORCHESTRATOR banner carries the
explicit allowed/not-yourself split, the "user starts worker sessions" rule, the
proceed-with-the-default fallback and resource hygiene; `morning-ritual` gained step 5
"Machine cleanup"; the `middle-management` skill gained Remote Control for coordinators,
"surface every waiting session to your user, one line each", resource hygiene and the
wrap-in-one-motion rule; the checkout-guard deny text says "one lane = one branch = one
pull request"; the `claim` reminder names `claude --rc -n orchestrator`; README lists the
recommended `settings.json` entries (retry watchdog, Remote Control off by default).

## 0.2.0 — 2026-09-02

Added the `morning-ritual` skill (coordinator day-opener with CUSTOMIZE markers),
the conditional Remote Control reminder after `claim`, and the session-role flow
diagram (README + docs/flow.svg). License changed from MIT to the Unlicense
(public domain).

## 0.1.0 — 2026-09-01

Initial release: coordinator/worker session roles (UserPromptSubmit hook +
`/orchestrator`), per-topic worktree discipline (PreToolUse guard + `/wt` +
`/middle-management-setup`), surgical git staging guard, `middle-management` reference skill.
