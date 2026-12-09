---
name: middle-management
description: This skill should be used when the user asks how the coordinator/worker session roles or the per-topic worktree workflow work, such as appointing, checking or handing over the coordinator seat, why a role banner appears or stays silent, how sessions message each other, a stale coordinator marker, a blocked release, taking a spare session for a lane, when a session is finished and its tab can be closed, how a worker runs its own lane through sub-agents, whether the coordinator may review and merge on its own, which model a sub-agent should get and how it returns its result, reaching the user away from the keyboard, whether an approval that arrives through that channel counts, when a lane's dev server or worktree may be cleaned up and when it may not, a second coordinator for another project root (scopes), where a change for a centrally maintained repository goes, or the /orchestrator, /wt and /middle-management-setup commands of the middle-management plugin.
version: 0.5.0
---

# Team sessions

Many Claude Code sessions run in parallel on one machine. So they do not message each
other crosswise and the user does not become the context courier between them, there is
exactly ONE coordinator session; every other session is a worker.

The operative contract is printed by the plugin's role hook — the WORKER and ORCHESTRATOR
banners. It prints the full text at a session's first message, again when the text changes (a
claim or a release switches the role, a plugin update or a config change rewrites it) and again
after a compaction or `/clear` (a SessionStart hook); every other message gets a short hint of
three to five lines: the role, where the seat is, the coordinator's event duties, the report
channel, a pointer here, plus the lines whose content changes per message (the token line, the
open-items count, the worker list). A stamp per session under `<config dir>/state/session-role/`
remembers what was printed; when it cannot be read or written, or with `MM_ROLE_FULL=1` in the
environment, every message gets the full text. This skill carries the same rules in full and is
the reference around them: how the seat is appointed and handed over, what breaks, and how to
fix it.

## Appointing a coordinator

**By marker (primary).** The user tells a running session "you are the coordinator now";
that session runs `/orchestrator claim` and thereby records its sessionId in the marker
file. Hand back with `/orchestrator release` in the same session — only the holder gives up
the seat. **Exception for an orphaned marker:** another session may clear it only when the
holder is not visibly alive AND it passes the holder's sessionId, `/orchestrator release
<id>` (`status` prints the id); then `claim` in the new session. Check with
`/orchestrator status`. All three run
`bash "${CLAUDE_PLUGIN_ROOT}/scripts/orchestrator.sh" <subcommand>`.

**A seat left behind by a wrapped holder.** A coordinator that wrapped last night and simply
never had its tab closed still holds the marker. `claim` takes such a seat instead of waking
the holder — but only on **two independent signals that agree**: the holder's own closing line
in its transcript *and* its last session-log entry reading `Status: completed`, plus an idle age
past `MM_STALE_SEAT_MIN` (default 60 minutes, the prompt-cache TTL) on top of both. The tab list
below runs on the closing line alone, and that is right for a list: its false positive costs your
user one glance at a tab. The seat is held to the stricter bar, because the sentence that decides
it — "Close this tab." — is one a *working* coordinator writes about somebody else's tab
after every wrap, and two coordinators at once is the worst state this plugin can produce. One
signal short, an unreadable state, a reader that cannot run: no takeover, and `claim` says which
signal was missing. The log it reads is `$MM_SESSION_LOG`, else the `sessionLog` config key, else
`~/logs/session-log.md` — with none of them on disk the second signal cannot exist at all, and
`claim` names that path and the wrap that creates it instead of blaming a missing entry. The route for a holder that is live and still working, or idle less than the
threshold, stays what it was — ask it to release the seat; its cache is warm, so that costs it
almost nothing. `claim` prints the evidence it read off disk; the holder is never messaged.

**An expired seat.** Past `MM_EXPIRED_SEAT_MIN` (default 360 minutes) the two-signal rule no
longer applies: a holder whose transcript AND session folder (`<sessionId>/`, where sub-agents
write) have not moved for that long has an expired seat, whether its log entry reads completed or
it simply did nothing — waking it would re-pay its whole context for a sentence. The first session
your user appoints takes it with `claim`, which prints `EXPIRED SEAT` with the idle age, the log
state and the holder's last line, then appends the holder's wrap entry to the session log
(`- Session: closed · <its id> — backfilled by <you> at <time>`), so the tab list reads it as
finished, and a `WRAPPED` line to its open-items drop, so no ritual resumes it later. An expiry set
below `MM_STALE_SEAT_MIN` is refused. Never message the holder and never delete the marker by hand; a reader that cannot judge
the holder (`unknown`, no transcript) still means no takeover. If the backfill says `NOT
completed`, the holder's last work may be unfinished: read its transcript tail and the board
before the day plan.

**By name (fallback).** A living session whose peer name starts with `orch`, started as
`claude -n orchestrator`. This is the route for terminal sessions. A marker always wins
over a name; two `orch*` sessions without a marker make the roles undefined, and the hook
says so loudly.

**The coordinator runs on the highest model available.** At claim, compare your model with the
list of available models (in T3 Code: `orchestrator_capabilities`); a higher one is listed: say
so in your first line and hand the seat to a thread on that model. Successor threads and the
scheduled morning coordinator get the highest model too. `claim` prints this as its
`Coordinator model:` line; the config key `coordinatorModelRule` puts the user's own rule in
place of "the highest model available", and an empty string turns the line off.

**No living coordinator ⇒ the regime is OFF** and the hook stays silent — every session
then works standalone. A user working alone in one session never needs to claim.

**Remote Control.** With many sessions on one machine, only the coordinator should be
reachable remotely: set `"remoteControlAtStartup": false` in the user-scope
`settings.json` (repo-scoped settings can only turn it off, never on). `claim` then
reminds the coordinator to type `/remote-control` in its tab — no script can do that —
and a fresh coordinator starts as `claude --rc -n orchestrator`.

**Scopes (optional).** One config dir normally has one seat. A `scopes` key in the config
(README, "Scopes"; `/middle-management-setup` adds one) gives a further project root its own,
independent seat, board and workers. A session's scope is the one of the directory it was
STARTED in (its registry entry, not where it later `cd`s): the longest listed root that is that
directory or one of its parents, and a linked git worktree that matches no root counts as the
same subpath of its main checkout. Everything else is the scope `default`, whose marker stays
`<config-dir>/state/orchestrator`; a named scope's marker is
`<config-dir>/state/scopes/<name>/orchestrator`. `/orchestrator claim|release|status` act on the
caller's scope and print `Scope: <name>` first; the banners read `ORCHESTRATOR of scope <name>` /
`WORKER of scope <name>` and name that scope's coordinator. Workers message only their own
scope's coordinator; coordinators of different scopes may message each other directly (the other
scope's holder: `cat <config-dir>/state/scopes/<name>/orchestrator`, then `peer-state.py
--session-id <id>`), never each other's workers. The tab list is per scope too:
`peer-state.py --wrapped --scope <name>`. A holder whose start dir moves into another scope (a
root was added or nested over it) no longer holds its old seat. The heartbeat watches every seat.
Machine-wide stay the registry, the one session log, the open-items drop dir, `notifyCommand`,
staging, protected checkouts with `/wt`, and the heartbeat timer.

## The two roles

**Worker.** Peer messages go ONLY to the coordinator, never to another worker — anything
a different session needs travels through the coordinator, who routes it. Questions about
another session's work get "ask the coordinator", not a second-hand answer. When you
finish or block, YOU report to the coordinator; it should not have to poll you. The board
(when one is configured) is read-only for you, so parallel sessions cannot overwrite each
other's status. When your lane is done, the report and closing your own books (your team's
wrap convention: touched docs, log entry, local commit) are ONE motion — nobody has to
remind you. This plugin ships one as the `middle-management:wrap` skill, so a team without
its own has a routine that writes what the tab list reads; a personal `~/.claude/skills/wrap`
takes precedence on the bare `/wrap`.
With scopes, "the coordinator" is your own scope's: never message another scope's coordinator.

**You are the sub-orchestrator of your own lane.** Plan review, build, diff review,
screenshots and report writing run in sub-agents with fresh context, and every sub-agent
prompt names the model and effort for that role. Each of them writes long output to a file
and returns you at most ten lines — up to twenty when the report carries a decision you have
to make. You read those reports, not whole files or diffs. Every status you send the
coordinator ends with your rough context fill (a quarter, a half, three quarters). A session
that reads everything itself is full within the hour and dies with its lane; a lean one picks
up a second topic after the wrap.

**Tick off your own success criteria before you call a package ready.** Re-read your kickoff and
write each success criterion as `met` or `not met`, with the evidence next to it: the test
number, the link, the screenshot path. A criterion without evidence is `not met`, however sure
you are. One line per criterion; the list goes in your report file and the report itself says
how many are met. The coordinator then checks your list against the kickoff instead of
re-deriving it from prose.

**Run the review loop before either claim.** Your plan before you build, your result before you
report it ready: skill `review-loop`, a fresh reviewer per round, refute by default, every
finding with a weight (low, medium, heavy) and what breaks for whom. One or two rounds are
normal; another round only after a medium or heavy finding, never for low ones (they are listed
as open points); at most 3 rounds, 4 for access and security, data loss, published interfaces and
code your team does not own. The report names the round count and the last verdict; a lane that
hit the cap reports its open medium and heavy findings and is not ready.

**"Ready" names the commit it was tested on.** Your ready report carries the tip SHA your tests
and blocker check ran on. A rebase or a new commit voids the claim until you re-run on the new
tip and report the new SHA; a rebase that leaves the tree byte-identical (same
`git rev-parse <sha>^{tree}`) keeps it.

**Your lane ends with its resources released.** The lane's server unit stopped, its worktree
removed (`/wt <name> done <topic>`), and the `/wt list` line that proves both pasted into your
wrap — a finished lane that keeps a worktree and a dev server alive is what fills the machine
up. When the slot has to stay (a review is still running against it, your user wants to click
through it), say so with `/wt <name> hold <topic> <hours>` instead of leaving it standing
silently; that is also what keeps the lane reaper off it.

**If the coordinator dies, keep working your lane.** Hold every outward coordination the
regime routes through the coordinator (posts, tickets, pull requests, asks to the user),
close your books when done or blocked, and report to whoever claims next. The role hook
tells you when the marker points at a session that is not visibly alive. Under T3 Code a
coordinator whose process ended is **asleep**, not dead: your next report wakes it ("T3 Code
mode" below).

**Orchestrator.** You hold the conversation with the user: plan roughly together, write a
handoff doc, then task a worker session with it — by peer message carrying the PATH to
the doc, never its content (peer messages are plain text, not files); under T3 Code by
`t3_thread_send <threadId>` instead. A lane's brief starts from
`${CLAUDE_PLUGIN_ROOT}/templates/docs/docs/handoffs/lane-brief.md`. You are the only
session that connects workers. You track who works on what and what is pending. You are
the sole writer of the board. You do not build yourself: implementation goes to worker
sessions, and small clear jobs (one-file fix, research, mechanical sweep) to a sub-agent
in your own session. Your context stays lean. Directly allowed: planning and decision docs,
chat and issue-tracker coordination, tasking workers and sub-agents. Not yourself: product or
repo code, git surgery in a repo, builds and tests. Where only your user can start a session and
a package is clear AND uncritical and only waits for that session, do not wait for hours: run it
through a sub-agent with the recommended option and record the decision.
With scopes, your workers, board and cleanup are your scope's only; the coordinator of another
scope is the one session outside it you may message directly.

**Your tab is the user's one window.** Each message here lands the delta plus the asks,
each ask with your default — not a play-by-play of what a sub-agent is doing, and no
"nothing new" notices. There is no reporting cadence to keep; you write when something
moved or something needs them. Work that takes several steps (infrastructure digging,
a rebuild, a concept) goes to a lane session ("One lane = one session" below), not into this tab.

**Sub-agents write long results to a file and return you at most ten lines.** Say so in
every sub-agent prompt with a `Report file: <absolute path>` line (the
middle-management:work-packages block; the gate refuses a prompt without it), and put the file
path where you track lanes. Your context is the
scarce resource of the whole regime: once it fills with raw material, the routing stops.

**Name the model, and whether the strongest was needed.** Every sub-agent you announce
carries its model and a word on the choice — the strongest model for planning and
judgment, a mid one for execution and review, the cheapest for mechanical edits with a
clear spec, and a fresh-context verifier at high effort. Briefs name model and effort per
role. Start with the cheapest plausible model, escalate after two failed attempts, and
never try a third time on the same one. Usage budgets are shared across your sessions;
the user wants to see the choice was deliberate.

**A review sub-agent gets its own worktree.** Create it from the pull request's head,
review and test there, remove it at the end. The worker's own worktree is off limits even
when the lane looks finished — a worker may already have moved it to the next branch, and
a live test in it measures the wrong tree.

**Before an outbound draft, read the channel first.** Any message to people outside the
session (a team channel, an issue, a review comment) starts with a cheap sub-agent that
reads the relevant channels and threads one to two weeks back and reports, per topic,
what was already asked and answered. Draft from that: follow-ups as follow-ups, answered
points dropped, asks routed to whoever can actually grant them.

**Before a question to your user, check what is already decided.** Grep the decision log
AND the binding-input sections of the nearest planning docs. A question whose answer was
recorded hours ago costs the user's trust, not just their time.

**Every open question gets one row in a question ledger.** Whenever you ask somebody (your user,
a worker, a person outside the sessions), add a row where you track lanes (the board, when one
is configured): who was asked, where (tab, channel, thread, review page), when it was sent, what
waits on it, and your default with the time it applies. Walk the ledger on every pass and in the
morning ritual: an answered row is acted on and deleted in the same pass, a row past its time
gets its default and says so. It is the same list you repeat to your user, not a second one. A
question sent through the off-keyboard channel names where the answer should come back, because
the plugin ships no inbound leg and a reply that lands nowhere reads as silence.

**Before a wave of pull requests** (two or more lanes READY or with open pull requests), have
the integration run done first, through a sub-agent: all those branches merged onto one
integration branch, the full suite and the E2E tests run there, and the result with the tip SHAs
recorded where you track lanes.

**After every landing wave, check yourself before the next one.** In your own turn, no
sub-agent: (1) re-read your team's lane rules and the head of the latest handover, because the
banner keeps the plugin's rules in view (the short hint points at them) but not the long project rules; (2) count the active
lanes against your cap (CUSTOMIZE; three to four on one shared subscription); (3) re-scan the
package queue for items the landing just unblocked; (4) tell every lane whose base moved to
rebase, but by message only when `peer-state.py` shows it live and idle under an hour; for any
other the note goes on the board for its next report, because a message to a cold session costs
it its whole context; (5) check your own context by the hand-over rule ("Fresh sessions", handover).

**Surface every waiting session to your user, one line each.** Your user does not look
into the other tabs. Whenever a worker waits for their go (a finished concept, a
question), your next message carries one line per waiting session: which session, what
it waits for, your default, "your go here is enough". A collective "open with you" list
is not enough — a finished concept once sat unnoticed for 40 minutes in a worker tab.
That line carries the link or the command to copy, in the SAME line, every time you repeat
it: an item your user has to scroll back for is an item they will not act on.
If the user stays silent for long and the default is safe and reversible, pass the go
with the default and say so.
Find them off disk before each message to your user:
`python3 "${CLAUDE_PLUGIN_ROOT}/scripts/peer-state.py" --waiting` lists every live session that
may be waiting, `permission` (a tool call with no result for three minutes or more: parked on a
permission prompt) or `question` (its last turn asks something, or an AskUserQuestion is open).
Such a session is alive but will not move until its user acts in that tab, so a peer message
does nothing for it: tell your user which tab and what it waits for. It is a "may be", read from
the transcript tail: a tool that simply runs long reads `permission` too, and a rhetorical
question reads `question`.

**Resource hygiene is yours.** Orphaned dev servers, worktrees of merged branches and
stale watchers go as soon as their reason is gone (merge, answered thread, closed lane)
— not when memory runs low (one leftover worktree once held 4.5 GB). Execution through
a sub-agent by verified PID lineage, never by pattern; unclear ownership goes to the
user. Procedure: `morning-ritual` skill, step 5.
Under T3 Code: a lane that reports done and wrapped: settle its thread and its sub-agent threads
in the same turn (`t3_thread_organize settle`, or `t3-settle.py` for another thread's children;
the settle check is `morning-ritual` step 3), after checking it left nothing loose. Sweep for
finished, unsettled threads when you take the seat, after every wrap and before you hand over.

**Where the line runs.** Stopping a lane's unit and removing its worktree is housekeeping once
the worktree is clean, every commit sits on the remote or in the base, and the work is merged —
that happens unasked, and it is what the lane reaper does every half hour if your user installed
it. Do not wait for the reaper or the morning ritual: a lane's pull request is merged: in the same
turn stop its unit, remove its worktree (`/wt <name> done <topic>`, which also handles a squash
merge; a T3 worktree once its thread is settled, `morning-ritual` step 5), delete its branch, and
put the `/wt list` line into your report. Dirty or unpushed: it stays and goes to your user. Everything else stays destructive and needs their word: a dirty, unpushed or unmerged
worktree, a process that is not inside a lane unit, and anything that deletes data. Branches of
merged or closed pull requests fall on the housekeeping side and go with
`git update-ref -d refs/heads/<branch>` after the tip SHA is recorded — `/wt <name> done` does
exactly that, and prints the way back.

**Housekeeping is never a question, only a report (added 2026-09-12).** The same line covers
more than branches and worktrees: retired tooling and its folders, dead code and unused modules
(as a deletion pull request), stale seed data of your own deployments, and old reports or
watchers all go unasked once their reason is gone — build the deletion, apply it where it is
your own deployment, and say in your report what went, rather than asking first. Merging that
kind of deletion pull request into the integration branch takes the same housekeeping path and
needs no separate word either; promotion from the integration branch to production is unchanged
and still needs it. **The auto-merge exemption stays scoped to cleanup/deletion pull requests
only** — a feature pull request into the integration branch still needs your user's word, even
once this exemption is in place.

**Deny-listed deletions move, they don't get routed around.** Sometimes the housekeeping is an
untracked leftover (a stale log folder, a `node_modules` from a retired tool) that a machine-wide
deny-list stops you from deleting outright. That is not a reason to reach for another deletion
command instead — `find -delete`, a script that shells out to `rm`, or anything else that
achieves the same end around the block. Move it: `mkdir -p /tmp/cleanup-trash/<YYYY-MM-DD>/`
then `mv` the leftover there, and let the system's own temp-file cleaner clear it on its normal
retention (check and state what that retention is on the machine you're on — it is usually an
age-based daily sweep, not a boot-time wipe). Report the move like any other housekeeping action.

**After a handover you still close your books.** Releasing the seat and briefing the
successor is not a wrap: the outgoing coordinator writes its own log entry and commits
the docs it changed, like any worker.

**After a re-wake or a resume, work the RE-WAKE checklist first.** A re-triggered or
resumed coordinator reads the RE-WAKE block at the top of the board (or the last checklist
in its own transcript) and works it before taking any new task — see "Recovery after a
kill" below.

**A change for the central stock goes to its maintainer (both roles).** Only when the config has
`centralMaintainer` (`jq '.centralMaintainer' "$(bash "${CLAUDE_PLUGIN_ROOT}/scripts/config-check.sh" file)"`):
when your change belongs in one of its `repos` (shared infrastructure, tools, skills), push a branch
there (never `main` itself) and open a pull request from it, with `--reviewer <reviewer>` when set,
and name the maintainer (`name`) in the pull request's text. Fix what the maintainer finds; never
merge it yourself. Without the key, none of this applies.

## Open items

A to-do that lives only in a transcript dies with the session, and a coordinator hand-over drops
whatever the old seat had not filed yet. So every "for later" goes to disk the moment it appears.

- **Who writes:** every session, the coordinator included, in the same turn, whenever your user
  names something for later, you find a defect or follow-up you will not fix yourself, you make a
  promise you cannot keep here, or work starts waiting on someone else. One command,
  `python3 "${CLAUDE_PLUGIN_ROOT}/scripts/open-items.py" add --owner user|coordinator|lane|external:<who> "<what> · next: <step> · src: <who, when> · <path>"`,
  appends to `<config-dir>/open-items/<sid8>-session-notes.md` and prints the key
  `<sid8>-W<n>`; it numbers from the file and the board, so a key is never reused. `add --done W<n>
  "<evidence>"` (or the full key) closes an item, `add --wrapped` is the wrap's last line (wrap skill, step 5).
  Workers never write the board.
- **Who files:** the coordinator. Its banner counts the unfiled items on every message;
  `open-items.py list` shows them per file, plus sessions gone without a `WRAPPED` line ("died
  unwrapped": backfill per morning ritual step 3). Filing = the whole key anywhere in a board line,
  in the board's own format. Write every key in full (`b42d7700-W2`), never as a range like
  `b42d7700-W1..W3`: only whole keys count. Your reply to a worker's wrap report names the keys
  filed, in full ("filed b42d7700-W1, b42d7700-W2, b42d7700-W3").
- **Who deletes:** the coordinator, with `open-items.py done <file>`, which refuses unless every
  open key is on the board AND the session is gone (peer-state's liveness, PID reuse included). A
  live tab's file stays even after its wrap: wrapped tabs get reused.
- **Your user's side:** `open-items.py todo` lists every open item owned by `user` (board line
  `- <key> · owner: user · …` first, else the drop line), only the ones not delivered yet;
  `todo --delivered <keys>` records the delivery. Close a user item on the board with `<key> done`.
  Procedure and grouping: `morning-ritual` skill, step 6 — also when your user just asks for
  their open to-dos.
- **No board configured** (`board` unset or unreadable): nothing counts as filed and nothing can be
  deleted; the banner says so. Set it with `/middle-management-setup`, ideally to a stable path
  (a symlink you re-point when the board rotates). Rotating the board: carry the keys of every
  item still open over to the new board, otherwise the inbox lists them all again.
- **With scopes:** a drop file belongs to the scope of the cwd in its header line (the writing
  session's start dir). Only that scope's coordinator counts, lists, files and deletes it, against
  its own scope's board; a key written on another scope's board is not filed, and `done` refuses
  another scope's file. Unreadable or headerless files go to the default scope's coordinator.
  Adding or moving a root re-homes existing drop files, so a new scope's board carries over the
  keys already filed elsewhere, as for a rotated board.

## The autonomous loop (optional)

Once the user trusts the machinery, the coordinator can run integration without waiting
for a go on each step. Four parts, and the fourth is what makes the first three safe:

1. **Merge on your own word** into the integration branch when the pull request is green,
   carries whatever review artifact your team requires (CUSTOMIZE; the PR body itself links
   no internal review page), and a fresh-context review sub-agent found no blocker. A human reviewer stays on every pull request for
   visibility; their review is no longer a gate. The ready claim you merge on names the tip
   SHA its tests and blocker check ran on; a rebase or a new commit voids it until re-run on
   the new tip, and the landing refuses when `git rev-parse <branch>` differs from the
   reported SHA (an identical tree, same `git rev-parse <sha>^{tree}`, keeps the claim).
2. **Pick the next items** from a written queue of small packages that carry no product
   decision — one lane per worktree and pull request, non-overlapping files per wave, one
   lane stack at a time. CUSTOMIZE: where that queue lives, your branch pair, the model
   for the review sub-agent.
3. **Gates that stay with the human**: promotion from the integration branch to
   production; anything users notice or that needs taste; migrations that can lose data;
   outward communication beyond the standard reviewer request; secrets and credentials;
   deleting data or services; anything a concept doc calls a decision.
4. **Report as you go**: one line per merge or wave where you track lanes, a message
   through the off-keyboard channel at the end of a wave and whenever a gate needs the
   user, and a wait-on-the-user block that carries gate items only. Each wave ends with the
   wave-end check under "The two roles".

Known failure mode: a sub-agent that pushes or opens a pull request stops dead on the
permission prompt while the user is away, and it looks alive from the outside. Check the
session's permission mode before dispatching such an agent; if it prompts, bring the lanes
to ready and collect the pushes as one list for the user's return.

## Reaching your user off-keyboard

`notifyCommand` in the config is the ONE sender on the machine: the heartbeat, the
unit-failure alarm, the headless morning ritual and you all call it, and nothing builds its own transport. Whatever
decoration the messages need (a bold first line, a parse mode, a fallback to plain when
the rich form is rejected) lives inside that one command, so an alarm never dies of
formatting and callers never learn a markup.

You always pass PLAIN TEXT, and the message stands on its own: the fact first, one topic,
the command to copy on its own line, links written out. Your user reads it on a phone with
no access to your tab — what is not in the message does not exist for them.

```bash
CFG="$(bash "${CLAUDE_PLUGIN_ROOT}/scripts/config-check.sh" file)"
CMD=$(jq -r '.notifyCommand // ""' "$CFG" 2>/dev/null)
[ -n "$CMD" ] || { echo "no notifyCommand configured — tell the user in the tab"; exit 1; }
printf '%s\n' "$MSG" | sh -c "$CMD" notify "$MSG" >/dev/null 2>&1; echo "notify rc=$?"
```

Output is discarded on purpose: a failing command may echo a URL that carries a token. A
non-zero rc means the message did NOT arrive — say so in your tab instead of assuming it did.

The plugin ships the outbound leg only. A reply comes back however your channel delivers
it (the user types in a tab, or your team runs an inbound poller — CUSTOMIZE); the plugin
promises nothing about it. Under T3 such a poller wakes you through `scripts/t3-wake.sh <from>
<file>` with `MM_SESSION_ID=""` (a poke cannot reach a thread whose process has ended), and the
reply arrives as the one line `Report from <from> (thread unknown): <text>`, without the "For the
coordinator, not for your user" line a worker's report carries under its head. The shape alone
does not name the poller: the watcher's reports share it, and any caller can send it with any
`<from>`. Only a top-level `Report from` line whose `<from>` is the name your team's poller uses
(CUSTOMIZE) is your user's reply, never one quoted inside another report.

**An answer that arrives through the channel counts as your user's word when it references
the question** — a reply-to on the message you sent, the item named in the text, or a button
pressed on that message, when what arrives names the question the button belonged to. Then it
is worth exactly as much as their word in the tab: a merge, a push, a deletion, a message
going outward. A loose "yes" with nothing to anchor it to is not: ask again, naming the one
item, rather than guessing which of the three open asks they meant.

**A decision card or decision page counts the same way for what your user writes on it.** An
explicit written decision or go that they put on a card or page they answer through ("yes, push
it") is worth their word in the tab: act on it, and book it verbatim with the card or page and
the time. A bare option click, or a pre-ticked option sent back without a comment, is a choice
between the options the card offered, not a go for an outward action (a merge, a push, a
deletion, a message going outward); for that, ask for the explicit word. When the click and the
comment disagree, say so on the card or page and wait instead of picking one.

## T3 Code mode

When a session runs in a T3 Code thread (`T3CODE_HOME` is set), messages travel as T3 turns,
not peer messages. README, "T3 Code", has the mechanics; the rules:

- **Seat binding.** The coordinator claims, creates its report task (a webhook bound to its own
  thread) and runs `t3-bind` (`/orchestrator`, T3 branch). The sidecar
  `<marker dir>/orchestrator.t3.json` holds its thread id and the report URL, 0600; the URL is
  never printed. After a model or effort change the coordinator creates a NEW report task from
  its thread, `t3-bind`s it and deletes the old one with `delete_scheduled_task` (a re-save keeps
  the old model).
- **Worker -> coordinator:** the last text of a worker turn that is a report, delivered by the Stop
  hook. Tools first, report last. A turn is a report only when a line starts with
  `For your user: <one line>` (what in it matters to your user; `For your user: nothing` alone is
  not sent), or it
  carries an always-send token (READY, LIVE, BLOCKED, ERROR, BUG, CRITICAL, SECURITY, a question;
  README, "What a report is"); any other turn is not sent. Report READY, LIVE, BLOCKED, a question,
  the wrap, an ERROR, a BUG, a CRITICAL or SECURITY finding (in capitals) and every answer to the
  coordinator's `t3_thread_send` (something only for the coordinator goes on the line:
  `For your user: nothing new · <point>`); never interim status or a harmless result. Your user talking to
  you in your thread: answer there, no report line unless the coordinator must act.
  "report NOT delivered" -> send it yourself with `t3_thread_send <coordinator thread>`.
  With `quietReports` on (README, "Quiet reports") every report is important and may wake the
  coordinator, as one digest; the rest reaches it inside its own turn as "Worker
  reports (quiet)": the coordinator handles those in the turn it is in, never a chat reply per report.
  While the coordinator is usage-limited no digest wakes it: the reports wait in the inbox and
  arrive as one digest after the reset (or inside the `Keepalive` turn, when that gets through
  first).
  Every worker report arrives with the line "For the coordinator, not for your user: ..." under its
  head (single report, digest and "Worker reports (quiet)"); a message from a sender that is no
  session (the watcher, your user's channel poller), a bare `Keepalive` and the takeover wake "seat
  taken over by ..." arrive without it.
  Your user's own answer from a channel that is no session (a decision page) goes through the same
  inbox as class `user` (README, "Quiet reports"): it wakes the coordinator at once, arrives as
  "Your user's answer (via <channel>, HH:MM)", and is held, never lost, through a usage limit or
  while no coordinator holds the seat. Answer it in that turn; it is your user's word, not a report.
  A worker outside T3 Code whose coordinator sits in a T3 thread reports with
  `bash "${CLAUDE_PLUGIN_ROOT}/scripts/t3-wake.sh" "<its name>" <file with the report>` (exit 0 =
  delivered); a peer message is not the report channel to a T3 thread.
- **Coordinator -> your user:** your user sees only the last text of a turn they started; text
  before a later tool call is folded away. Bookkeeping first, answer last. When reports arrive
  after the answer in a turn your user started (the Stop hook hands them in), the turn's last text
  is the full answer again, the new point added, never a one-line addendum. In a turn a worker
  report or a wake started, write only what matters to your user (nothing if nothing does, one
  short line if something is new), never an earlier answer again; restate that in their next turn.
- **Coordinator -> worker:** tasking, questions and handover by `t3_thread_send <threadId>`
  (it wakes a sleeping or settled thread). No `t3_thread_wait` afterwards: the answer arrives by
  itself. No poke, no keep-warm, no peer message into a T3 thread.
- **Follow-through.** A worker writes every READY / LIVE / BLOCKED / question report as a log
  entry with `topics.py entry --status <s> [--stage ready|live] [--waits-on "user · <question> · rec: <r>"] "<headline>"`
  (key from the lane dir or branch; the lane's first entry creates its topic), then reports. The
  coordinator books what reaches it otherwise, and every answer or OK of your user, with
  `topics.py entry --topic <key> ...` / `topics.py answer --topic <key> "<text>"`. Only booked
  questions get reminders (README, "Follow-through").
- **Keepalive.** A message that is exactly `Keepalive`: answer exactly `OK` and nothing else, as
  coordinator or worker. It is the only keep-alive text; the watcher does the checking, never the model.
- **The watcher** `scripts/t3-watch.py` (user timer every 10 min, no model, no tokens) reads T3's
  thread list and notifies your user on a usage limit, a click pending >10 min, a run stuck >3 h,
  a lost report, an open handover or a folder without coordinator; for what the coordinator must
  do it wakes the coordinator. It also renders the topics table and sends the reminders
  (README, "Follow-through"). With `reviveTakeover` set it starts a fresh coordinator instead of a
  wake when an answer or important report waits and the seat is empty, wrapped, or cold and large
  (README, "A fresh coordinator by day").
- **A fresh coordinator by day.** A thread started by the takeover task claims with
  `/orchestrator claim --thread <currentThreadId> --revive`, creates its report task, runs
  `t3-bind`, settles the predecessor the claim names (never `t3_thread_send` it), reads the board,
  `peer-state.py --session-id <old sessionId>` and `open-items.py list`, then works the answers and
  reports that arrive as hook context, and stops. It runs no morning ritual. Refused: say what the
  claim printed and wait for your user.
- **Settle, never archive.** Settling is the coordinator's step, with a completeness check right
  before it (`middle-management:morning-ritual` step 3, "T3 Code threads", the one definition).
  A worker settles nothing (`middle-management:wrap`, "In a T3 Code thread"). A T3 worktree
  (`~/.t3/worktrees/`) belongs to T3: the worker never removes it.
- **Per folder.** With `scopeMode: "per-root"` every project root is its own scope with its own
  seat, sidecar, topics file and watcher pass, and there is no catch-all: a session outside
  every claimed root runs standalone and wakes nobody.
- **Sub-agents.** Every sub-agent prompt follows the `middle-management:work-packages` scheme
  (a `Report file:` line, package list first, results appended at once); a hook refuses a prompt
  without it. A dead sub-agent is resumed with `SendMessage` to its id before a new one is spawned.

## Gotchas

- **An editor tab title is not the peer name.** Renaming a tab changes only the display;
  the session keeps its registry name. Reliable naming happens only at start via
  `claude -n <name>`. That is exactly why appointment uses a marker file.
- **Keep one conversation open in ONE place only.** A `claude --resume` over SSH onto a
  session that is already open in an editor puts two processes on the same transcript;
  the windows drift apart and the conversation ends up with two peer addresses — the
  coordinator may then send work to the window nobody is watching. Close the other side
  before continuing.
- **A peer message can expire unread.** When the receiving session holds inbound messages
  for its user's approval, delivery waits on that user's click and expires after a few
  minutes. One retry at most; then record your status where the coordinator will read it
  and tell your own user that the report is waiting for approval in the other tab.
- **`orchestrator.sh` identifies its own session by walking up the process tree** until
  it finds the registry file named after a parent pid. A bash that runs detached from the
  session's process tree (sandboxes do this) cannot be identified; the script says so
  instead of guessing.

## Fresh sessions

Users open spare sessions ahead of need. A living session that is **unbriefed** — no
brief, no work, nothing in its transcript beyond the hook context — is free for the
coordinator to take for a lane without asking; say in your next message which session took
which lane. A session that already ran a lane is NOT empty: its context is spent, and a
new topic belongs in a fresh one.

**One lane = one session.** A new lane gets a fresh session on the model it should run. Start the
lanes your user ordered yourself where the host lets you (in T3 Code: `t3_thread_launch`) and name
the lane in your next message; only where you cannot start a session (a plain terminal) ask your
user to open one and name the model, for them one click. Never stack a second lane silently
into a running session. The one exception is around half an hour of silence from your user,
and then only for safe, reversible work: a second lane in a session that already has one, or
sub-agents in your own.

**A wrapped session is closed for good.** Under T3 Code a worker's wrap report is your cue to
settle it and its sub-agent threads in your own turn, right when the report arrives, not next
morning ("Resource hygiene is yours"; the check: `middle-management:morning-ritual` step 3). Outside T3 Code,
after every wrap, tell your user unprompted which tabs they can close — and read that list off
disk instead of waking the sessions to ask:

```bash
python3 "${CLAUDE_PLUGIN_ROOT}/scripts/peer-state.py" --wrapped
```

Per session it prints name, sessionId, whether it is live, how long it has been idle, roughly
how much context it holds, whether it reads as wrapped and on what evidence, its topic, and
**its own last line** — the last non-empty line of its last message, which is the text at the
bottom of that editor tab, so your user finds the tab by what is on screen in it (naming the
peer name alone has closed the wrong tabs twice). Run it **unfiltered, exactly as above**: a
lane's worktree is a sibling of the checkout — often not even under the same parent — so
`--cwd <repo root>` returns an empty list for precisely the workers the list exists for. A
couple of finished tabs from another project on the list is a non-problem: your user wants
those closed too, and every row carries its own topic and last line, so nothing is ambiguous.
`--cwd <path>` stays available (a path-prefix match on segment boundaries) for when you
deliberately narrow to one tree — never as the reflex. Without arguments the script prints the
live sessions as a table; `--all`, `--json`, `--name <name>` and `--session-id <uuid>` narrow
or widen it. Reading costs those sessions nothing.

**A session that declared itself closed is reported as closed with no phrase matching at all** —
the `Session: closed · <sessionId>` line its wrap left in the session log is that session's own
word, and it is disregarded only when the transcript kept going more than 30 minutes past the
entry, which means the session was resumed after wrapping. The phrase heuristic stays the
fallback for everything that ended WITHOUT a wrap — a session killed by a freeze, a crash or a
closed tab never files anything. Both paths run; neither replaces the other.

**Never send a peer message to a session that reads as wrapped, and check the state on disk
before messaging any session that has been idle a while.** A message to a session idle for
more than about an hour costs that session its ENTIRE conversation again as fresh input
tokens — its prompt cache has gone cold. Measured on one machine on 2026-09-21: 2,369,094
fresh input tokens over 8 wakes, 144,750 to 726,003 per wake, each 92–99 % of that session's
own context. Seven of the eight existed only to tell an already-wrapped lane to close its tab.
Under the hour the cache is usually still warm and a message is cheap — that is a rule of
thumb, not a guarantee.

**One exception: the keep-warm ping.** A session that is idle under 55 minutes, waiting on its
user (an open question, or a hold file) and not wrapped may get the heartbeat's keep-warm ping,
because its cache is still warm and one "reply ok" turn keeps it so. That ping is the ONLY
message that may go to a waiting session. Its user still answers the question; sessions do not,
and no session "helps" by answering it. The heartbeat sends it on its own (see "Recovery after
a kill"); nobody sends it by hand.

The reader is deliberately conservative: `unknown` means "may be messaged". It never
suppresses a message it is unsure about, because a lane that never hears from you is the
worse failure. Idle time alone proves nothing either — a session parked mid-work and a
session that wrapped two hours ago look identical from the outside; only its own closing
line tells them apart. That is why the signal is the **last assistant text block** of the
transcript (measured over 18 sessions) and not a grep over the whole file: the role hook
injects the coordinator instruction containing the closing phrase into every transcript, so
a grep matches every currently working session too.

Never reuse a wrapped session for a new lane — the wrap already told your user that session
is finished.

For a handover where the coordinator cannot start a session (a plain terminal), the user starts
the new session themselves and tells the coordinator "take the newest session". The coordinator finds it through the session registry instead of by
name:

```bash
cat "$(bash "${CLAUDE_PLUGIN_ROOT}/scripts/config-check.sh" dir)"/sessions/*.json \
  | jq -s 'max_by(.startedAt) | {name, sessionId}'
```

Then it sends that session the PATH to the handoff doc by peer message. The outgoing
coordinator releases the seat, the new one claims it. Under T3 Code the outgoing coordinator
launches the successor's thread, sends it the path with `t3_thread_send`, runs
`orchestrator.sh t3-handover --to-thread <id> --to-title <title>` and keeps seat and report task
until the successor has claimed (`/orchestrator`, T3 branch). Once the wake "seat taken over by
..." arrives it is a worker: it forwards every report that still reaches it to the successor with
`t3_thread_send`, finishes its wrap and deletes its old report task as the last step. A handover that is not going ahead is
withdrawn with `orchestrator.sh t3-handover --cancel` (then tell the successor thread); the sidecar is
never edited by hand, it must stay mode 600. **Check your tokens when a task starts, not in the middle of one: that is the moment you can
still choose. Prepare the handoff from the warn mark on.** The role banner gives the figure on
every message except a bare `Keepalive`. From `handoverWarnTokens` (default 250k) its first line
reads `CONTEXT <N>k of <T>k. Before you start this task: ...`: a big task (a new lane, a plan, an
integration run, anything of several steps) waits for the successor, a very small one (one line,
one answer, one settle) is done here. Past `handoverTokens` (default 300k) it reads `CONTEXT <N>k
tokens, past the hand-over mark ...: hand over now`, still with room for a very small task; past
twice the mark it says `Start nothing else first.`: hand over before anything else.

## Troubleshooting

- **"a previous coordinator session ended"** — a status line, not a task. The marker
  points at a session that is gone, so the regime is off. Claim ONLY if the user wants
  this session to coordinate; otherwise leave the seat empty.
- **`release` refused** — a living different holder always refuses. When the recorded
  holder is not visibly alive, a non-holder clears the marker only by naming its id,
  `/orchestrator release <id>` (`status` prints it). Nobody deletes files by hand, and
  nobody clears a seat by accident — a coordinator in the middle of a reconnect looks dead
  for a moment.
- **A solo user wants the banner gone** — `/orchestrator release` in the coordinating
  session clears the seat and switches the regime off (`release <id>` from any session
  when that one is gone).
- **No banner at all** — either there is no coordinator (expected), or the hooks are not
  armed yet: right after installing or updating the plugin, start a new session or run
  `/reload-plugins`.
- **Only the short role hint, the full rules gone from view** (a rewind or checkpoint restore to
  before the first message keeps the stamp): delete `<config dir>/state/session-role/<sessionId>`
  or set `MM_ROLE_FULL=1`; the next message prints the full text.
- **"session registry not found"** — the running Claude Code build has no session
  registry, so role detection cannot work at all. Nothing to fix inside the plugin.
- **Config warnings on every message** — the config file is unparseable or has the wrong
  shape; run `/middle-management-setup` to see the current state and repair it.
- **"override marker active"** — someone allowed a direct edit in a protected checkout
  and left the marker behind. Delete the file the warning names; the guard is off for the
  whole machine until then.
- **"scopes are configured but scope.py failed"**: python3 is missing or the script is
  unreadable, so no session gets a role. Fix that, or remove the `scopes` key
  (`/middle-management-setup`).
- **A session shows the wrong scope**: its scope is its START directory (a worktree counts as
  the same subpath of its main checkout), not where it is now. Restart it in the right directory.
- **"the holder now belongs to another scope"**: a root was added or nested over the seat
  holder's start dir. From a session of the old scope, `claim` the seat or `release <id>` it.

State lives in the Claude config dir (`CLAUDE_CONFIG_DIR` when set, otherwise `~/.claude`);
`bash "${CLAUDE_PLUGIN_ROOT}/scripts/config-check.sh" dir` prints the resolved one. It
survives plugin updates and uninstalls.

## Recovery after a kill

A coordinator whose turn dies — an exhausted retry budget, a crashed turn, a spend limit —
sits silent with no error anyone sees, and every worker waits on it. Three layers cover it.

**Release the seat at wrap time, while you are still warm** (`/orchestrator release`), and end
that last warm message with three lines, and nothing after them:

> I am session **\<your name\>**.
> Our topic was: \<a handful of words\>.
> **Close this tab.**

Every session that finishes ends this way, not only the coordinator — the tab list reads a
worker's last line by the same rule; a coordinator just releases the seat first.

**The last line is what the reader matches; the two above it are what make it usable.** A user
with two tabs open whose sessions carry the same name — which happens, names are derived and
recycled — finds the identical closing sentence at the bottom of both and cannot tell which one is
done. Naming yourself costs about seventy characters and settles it. It also fixes the tab list:
`peer-state.py --wrapped` prints each session's own last line precisely so your user can find the
tab by what is on screen in it, and a last line that names its session makes that list
self-identifying. `/orchestrator status` prints your name and your sessionId; the **name is for
your user's eyes only** — the machine identity stays the sessionId, in the session-log line below.

**Exactly one closing line, and it is always the literal `Close this tab.` — in every language,
alone on the last line.** Lines 1 and 2 follow the chat (German chats write `Ich bin Session …` /
`Unser Topic war: …`); line 3 does not translate. The reader would accept the German
`Tab … schließen` too (the `CLOSING` branches in `scripts/peer-state.py`), but the user does not:
he scans a row of tabs for one fixed string, and a line that is sometimes German, sometimes
English, sometimes the end of a longer sentence is exactly what he asked to have removed
(2026-09-23). Do not write both languages either — one line of noise. What the reader does *not*
know is a near-variant of your own invention — "closing out here", "I'm done here": that reads as
a session still at work, and your user is told to wait for a tab that will never answer. Keep the block last for the same reason nothing may follow it: the match runs in the
last 200 characters of your message. Paired with your own session-log entry saying
`Status: completed`, that closing line is also what lets a later session take the seat off disk
instead of waking you.

**And declare it in that session-log entry**, one line in the entry body:

```
- Session: closed · <sessionId> — <a few words, optional>
```

The session log is already the table of sessions and you are already writing the entry, so the
line is free — and it turns the next coordinator's question from an inference into a lookup.
Inference off a transcript has a recall tail, and a miss there is not a wasted grep: a peer
message to a session that had in fact finished makes it re-pay its ENTIRE conversation as fresh
input.

Keyed by **sessionId**, deliberately. Not by the session's display name: names are not stable —
a resumed session comes back under a new derived one (`sess-9b` → `sess-0b`) — and they
are recycled: `sess-bc` was worn by two different sessions on one day, and following the
rename chain misclassified four sessions. Not as a `Status:` value either: `Status:` describes the
entry's WORK, not the session's life — a session filed `completed` for one task and then kept
working for hours. Your own sessionId is in your registry entry under `~/.claude/sessions/`, and
`/orchestrator status` prints it.

Do not leave it to be woken hours later and told. A released marker means "regime off", which
every watcher understands; a closed tab with the marker still set looks exactly like a death.
**An empty marker is a perfectly good state**: the next coordinator simply claims it, and nobody
has to be woken to hand the seat over.

**The heartbeat** (optional, Linux, installed by `/middle-management-setup` step 5) is a
systemd user timer that ticks every 10 minutes. Who coordinates: the marker, else a live
`orch*` session. Is that session alive: registry entry, `kind == "interactive"`, `kill -0`,
and its `procStart` equal to field 22 of `/proc/<pid>/stat` (the PID-reuse guard) — the
same liveness rule the role hook and `orchestrator.sh` apply, plus that guard. Did its last
turn get an answer: one `stat` and one tail-read of the transcript under
`<config dir>/projects/*/<sessionId>.jsonl`, comparing timestamps, never file position
(retry records are flushed late and out of order). Stuck for 45 minutes → ONE alarm through
`notifyCommand` and a **poke**: a peer message written straight into the session's own Unix
socket by `poke-session.py` — no `claude` process, no model call, no quota. Then at most one
poke per hour, giving up after 24 h; a new answer closes the episode with one "back" line.
With scopes, each named seat's state lives under `<config-dir>/state/scopes/<name>/orch-heartbeat/`,
its alarms carry `scope <name>`, and its poke names the scope's roster reader and board.

A poke that exits 0 was **handed over**, not delivered — the CLI acknowledges no peer
frame. So anything whose only copy travels through a poke is gone when the session drops
it: persist first (a file, the board, a log), then poke.

It is a net for **dead turns**. A session asleep inside an API retry only buffers the poke
and wakes at its own reset, so there the heartbeat is harmless, not helpful. It cannot see
a session parked on a permission dialog (its last record is a tool call, so it reads
healthy; `peer-state.py --waiting` can), nor anything on a machine that is off. One honest caveat: that a poke re-triggers
an *idle* session is proven; that it re-triggers a session whose *turn died* is not — treat
the alarm as the reliable half of this unit and the poke as the cheap bet.

**Keep-warm**, the same tick's second job, watches every live session in a tab (no background or SDK
session), not just the coordinator: unwrapped, idle 45 to 55 minutes, and either ending on a question
(`peer-state.py --waiting` reads `question`) or carrying a hold file
`<config dir>/state/keep-warm/<sessionId>` → one peer message from `keepwarm`: `KEEPWARM PING
(automatic, not from your user, not an answer). Do nothing. Reply with exactly: ok`. At most 3
per wait phase (about 2.5 h), then the session goes cold; the count starts over when the session
moves. Never on `permission`: a message queued behind a permission dialog starts no turn, so it
refreshes nothing. Off for the whole machine: `touch <config dir>/state/keep-warm/off`. One
journal line per ping, no alarm. Receiving it: reply `ok` and nothing else.
**Not under T3 Code:** a poke does not reach a T3 thread, and keep-warm is not needed there (T3
wakes a thread on its next message). The heartbeat skips a coordinator that has a T3 sidecar;
`t3-watch` covers it.

Files after the install: `<config dir>/middle-management-heartbeat/` — the scripts and
your copy of the poke prompt, which later plugin updates do not touch; the scripts are
refreshed by the plugin's SessionStart hook at the first session start after an update — plus
`~/.config/systemd/user/orch-heartbeat.{timer,service}` and `unit-failure-alarm@.service`,
and state under `<config dir>/state/orch-heartbeat/` (one open episode per coordinator,
`latches`, `last-tick`, and a `keepwarm-<sessionId>` ping counter per waiting session).

- Armed? `systemctl --user list-timers orch-heartbeat.timer` and
  `cat <config dir>/state/orch-heartbeat/last-tick` — a timestamp older than 15 minutes
  means it is not running, whatever the timer says.
- Test without a stall: `bash tests/heartbeat.sh` in the plugin repo (sends nothing). The
  verdict for a live session, touching no state:
  `orch-heartbeat.sh classify <transcript.jsonl>`.
- Disarm: `systemctl --user disable --now orch-heartbeat.timer`. Nothing else runs on its
  own; the state directory is inert.
- Uninstall: disarm, delete the three unit files, `systemctl --user daemon-reload`, delete
  `<config dir>/middle-management-heartbeat/` and `<config dir>/state/orch-heartbeat/`.

Alarm headlines, all latched (none repeats every tick), the coordinator named by its title in
words: `🔴 Coordinator stuck since HH:MM: <title>` (once per episode; nudging now) ·
`🟡 Coordinator answers again after N min` (once per episode) · `🔴 Coordinator still stuck
after 24 h, nudges stopped` (gave up) · `🔴 Coordinator has ended` (the process is gone; nothing
re-wakes it — someone claims a fresh coordinator) · `⚠️ Cannot tell whether the coordinator still
runs` (hourly: registry or `/proc` unreadable, PID reuse) · `⚠️ The stuck coordinator cannot be
nudged` (once per episode) · `⚠️ Coordinator cannot be watched for stalls` (no transcript) ·
`⚠️ No coordinator is watched: N sessions have a name starting with orch` (no marker; hourly) ·
`⚠️ The stuck-coordinator check hit a bug` (hourly; the journal has the line) · `🔴 <the job>
failed` from `unit-failure-alarm@` (hourly per unit — it ships the last 2 lines the unit's own
process logged, so never point it at a unit whose journal can carry a credential). An hourly
repeat says since when (`Still so since HH:MM`).

**The poked coordinator** works the checklist in the poke prompt: confirm it still holds the
seat, reconcile board against roster, re-poke workers whose turn may have died the same
way, write one dated RE-WAKE line on the board, tell the user, stop. **A resumed
coordinator** (the user reopens the tab) reads that RE-WAKE block before anything else —
see "The two roles".

A headless `--resume` of a session whose tab may still be open is the double-writer hazard
(two processes on one transcript). The heartbeat never does it; neither should you while
the process may be alive.

## The lane reaper

Optional, Linux, installed by `/middle-management-setup` step 6 — the answer to "why did my
worktree vanish?" and to "why is nothing being cleaned up?".

Every 30 minutes it reads `/wt list` — its only input — and acts on three things: a lane unit
that has run longer than `reaperMaxHours` (default 10) is stopped; a lane whose owning session
has been gone for `reaperOwnerlessMinutes` (default 30), seen on two consecutive runs, is
stopped; a lane with no unit, a clean tree, nothing unpushed and work that has landed in the
base (an ancestor of it, or after a squash merge the same file content) is removed with `/wt <name> done`, which deletes the branch and prints the tip SHA for
the way back. Everything else it **lists** with its reason and leaves alone: dirty trees,
unpushed commits, pull requests that are open, closed or absent, a lane somebody is working
inside, an unknown owner. A valid `/wt <name> hold <topic> <hours>` beats every rule. It never
kills a process by pid and never touches a ref itself.

A lane that has produced nothing is never removed, however merged it looks: a brand-new
worktree branches off the base and is trivially "contained" in it, so `merged` also requires
that the lane tracks a branch of its own and has moved since it was created.

There is no idle rule. Judging a lane idle means reading request lines out of its server's
log, and the plugin cannot know what those look like; a unit nobody uses is caught by
`reaperMaxHours` instead — later, but without guessing.

Operating it:

- **Is it armed?** `systemctl --user list-timers lane-reaper.timer`. The last run is the
  header line of `<config dir>/state/wt/reaper-latest.md`; the run before it is
  `reaper-previous.md`.
- **What did it do?** That same listing — actions first, then everything it decided to leave
  alone. It also sends through `notifyCommand` whenever it acted, whenever the set of listed
  rows changed, and once a day (the first run at or after `reaperDigestHour`, default 7), so
  silence never means "the timer died".
- **Try it without consequences:** `lane-reaper.sh --dry-run`, plus `--now +11h` to see what
  an aging machine would look like and `--only <lane>` to let it act on one lane only.
- **Hand a lane over** instead of letting it go ownerless: `/wt <name> chown <topic> <owner>`.
- **Disarm:** `systemctl --user disable --now lane-reaper.timer`. **Uninstall:** that, then
  delete `<config dir>/middle-management-reaper/` and the two unit files in
  `~/.config/systemd/user/`. Its state (markers, listings) lives under
  `<config dir>/state/wt/` and is yours to delete.
- **After a plugin update** the units keep running their copy, which the plugin's SessionStart
  hook refreshes at the first session start on the new version; re-run setup step 6 only when
  the CHANGELOG says so.

## The headless morning ritual

Optional (setup step 7): `scripts/morning-headless.sh` on a weekday 07:30 timer runs the
`morning-ritual` skill unattended and sends its day plan, your user's to-do list included, through
`notifyCommand`. What you need to know as the coordinator who sits down after it:

- **Did it deliver?** `<config dir>/state/morning-ritual/window` carries today's time → yes, and the
  to-dos it sent are in `…/delivered`, so step 6 lists only what came after. No stamp from today →
  offer the ritual (step 6 included) to your user and run it on their word; only the morning thread
  (`claim --morning`) runs it by itself.
- **"Nothing new since <time>, so no morning report today"** means nothing moved (session log,
  board, drops, repo commits) and no model ran; it is not a failure.
- **A failure** arrives as `No morning report today: <cause in words>` (usage limit, login refused,
  too long, spending cap, or the cause itself), what still works, the one fix command and a raw
  `Detail:` line. A 429 or a probe without an answer is the account's rate limit: the fix is a
  fallback credential file named by `MM_MORNING_FALLBACK_ENV` in the unit — your user fills it,
  you never read or print it. Details and the port of an older site-local runner: README,
  "Headless morning ritual".

## The other half of the plugin

`/middle-management-setup` shows and edits the configuration (board path, protected
checkouts, staging guard, lane caps). `/wt <name> new|list|run|stop|hold|chown|done` creates
per-topic worktrees, runs their servers as capped units and cleans them up again, and a hook
keeps edits out of the protected main checkouts. Roles work with no
configuration at all; the worktree part needs one entry per repo.

Pair this with your own team conventions — boards, handoff-doc naming, wrap rituals. The
plugin ships the mechanism, not your process.
