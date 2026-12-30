# middle-management — a Claude Code plugin for many parallel sessions on one machine

*It doesn't do the work. It makes sure the work gets done.*

Run several Claude Code sessions side by side without them stepping on each other:
exactly **one coordinator** session plans and routes, every other session works and
reports back; implementation happens in **per-topic git worktrees** instead of a shared
checkout; and **blanket git staging** (`git add -A`) is blocked so sessions cannot
commit each other's work. The regime was extracted from a production multi-session
setup; this plugin packages it so installing it is two commands and requires **no
edits to your `settings.json` or `CLAUDE.md`**.

## The picture

![One boss, one middle manager, many workers: you appoint one tab and plan with it; it hands out one task sheet per job; workers do the job in their own copy of the code, report back, and never talk sideways; you can still step in on any worker directly; a hook reminds every tab of its role on every message](docs/overview.svg)

The picture says *middle manager*; the commands say `orchestrator` (`/orchestrator claim`).
Same tab. How the plugin knows who is who (marker file, session registry, hand-over) is
drawn in detail under [How the roles work](#how-the-roles-work).

## Your day with it

![A day with the coordinator, in two lanes: you open one session and appoint today's coordinator, it reports once what today looks like and which sessions it needs, you open those tabs, and your next move only comes when it reports back. The top lane is empty in the second column — between step two and step four there is nothing for you to do.](docs/journey.svg)

*solid grey = you act · solid blue = the coordinator reports to you · dashed outline = nothing for you to do*

1. You open one session and say: "You are today's coordinator. Run the morning ritual."
2. It reports **once**: what today looks like, what it wants to run, and which sessions it needs you to open.
3. You open those tabs — one lane per session. From there it runs by itself: workers build in their own worktrees, review themselves, and report to the coordinator, not to you.
4. Your next move only comes when it reports back: which tabs to close, whether it needs another session, and the one or two things only you can decide.

The empty cell in the top lane is the point: in a terminal the coordinator cannot open a tab,
and that is the only thing it needs you for. Under T3 Code it can, so it starts the lanes you
ordered itself (`t3_thread_launch`) and step 3 is gone.

**Not every job needs a worker tab.** The coordinator can also run work through its own
sub-agents (the Agent tool), and you can tell it to: "do that with sub-agents, no new session".
Interactive worker sessions are for the bigger jobs, where you want to talk to the session
directly while it works, or where the job is large enough that the session should call its
own sub-agents for plan, build, review and report and keep its context for reading their
results. Small, well-specified tasks stay with the coordinator and its sub-agents; a tab is
what you open when a lane is worth a conversation of its own.

## Install

```
/plugin marketplace add manus-org/claude-middle-management
/plugin install middle-management@dr-bopp
```

Then start a new session (or run `/reload-plugins`) so the hooks arm, and run
`/middle-management-setup` once to configure the optional worktree part. Updates are not
automatic for this marketplace unless you switch them on: see
[Contributing and releases](#contributing-and-releases). The repository moved from
`manuel-bopp/` to `manus-org/` on 2026-10-21; GitHub redirects the old name, so an install
from the old source keeps working. **Do not** point only an `extraKnownMarketplaces["dr-bopp"]`
settings entry at the new name. If it no longer matches the source recorded in
`~/.claude/plugins/known_marketplaces.json`, Claude Code ignores the marketplace and the plugin fails
to load ("added but ignored"). Change both or neither.

**Installed from `bopp-plugins` before?** The marketplace is now called `dr-bopp`, and a
rename migrates nothing — re-register it once:

```
/plugin uninstall middle-management@bopp-plugins
/plugin marketplace remove bopp-plugins
/plugin marketplace add manus-org/claude-middle-management
/plugin install middle-management@dr-bopp
```

**Updates reach the timers by themselves (0.12.0).** The units of setup steps 5-9 run a copy of
the scripts under `<config-dir>/middle-management-*/`, because the plugin's own cache path is
versioned and goes stale with each update. The SessionStart hook `hooks/refresh-copies.sh` refreshes
every installed copy at the first session start on a new version (see
[Contributing and releases](#contributing-and-releases)). Re-run a setup step only when the
CHANGELOG of a release says so (a changed unit template).

### First five minutes

1. Open two Claude Code tabs.
2. First tab: `/orchestrator claim` — it answers `OK: this session (…) is the coordinator`.
3. Second tab: send any message. It now starts with `Session role: WORKER` and the contract
   that goes with it; the first tab's next message starts with `Session role: ORCHESTRATOR`.
4. `/orchestrator status` in either tab names the holder and this session's own id.
5. `/orchestrator release` in the first tab ends the regime — after it both tabs are silent again.

No banner in step 3? The role hook is never silent about a problem (missing `jq`, no session
registry) — if it says nothing at all, the hooks are not armed yet: restart the tab.

## What you get

| Piece | Kind | What it does |
|---|---|---|
| Session roles | UserPromptSubmit hook (+ SessionStart after a compaction) | Tells every session, on every message, whether it is the ORCHESTRATOR or a WORKER. The operative rules for that role come in full at the first message, after a role change and after a compaction; every other message gets one role line, plus the worker list and the open-items count when they changed. Silent when no coordinator exists. |
| `/orchestrator claim\|release\|status` | command | Appoints this session as coordinator (marker file), hands the seat back, or shows who holds it. |
| Worktree guard | PreToolUse hook | Denies direct edits inside configured main checkouts and points to the worktree workflow instead. Dormant until you configure repos. |
| `/wt <name> new\|list\|run\|stop\|hold\|done` | command | Creates/lists/removes per-topic worktrees with the branch based on your configured base branch, deps installed. `done` refuses while the worktree is dirty, unpushed or any live process sits inside it, and deletes the branch (via `update-ref`, recording the tip) once it is merged into the base. A squash-merged branch counts as merged when every file it changed has the same content on the base (ancestry proves nothing there); if the base changed those files again afterwards it reads unpushed and is kept. |
| `/wt <name> run\|stop <topic>`, `/wt cap` | command (Linux) | Starts the lane's dev server as a memory-capped systemd user unit `wt-<name>-<topic>` and stops it again, waiting for the cgroup to be empty rather than believing "inactive"; `cap` caps one heavy build or test run in the foreground. At most `maxUnits` lane units at a time. |
| `/wt <name> hold\|chown <topic>`, `/wt list` | command | `hold` keeps the reaper off a lane that has to stay up; `chown` hands a lane to another session so it does not go ownerless. `list` is the one view: one parseable row per lane with its unit, owner, uptime, memory, hold, git state and pull-request state. |
| Long-runners as units | PreToolUse hook (optional, Linux) | Rewrites a hand-started `next dev`, `vite`, `<pm> run dev` into `wt run`, and `bun test`, `next build`, `playwright test`, `<pm> run build` into `wt cap`; refuses a dev server inside a compound command with the line to copy. Off unless `longRunningAsUnit: true`. |
| Lane reaper | systemd user timer (optional, Linux) | Every 30 minutes: stops lane units past `reaperMaxHours` or whose owning session is gone, removes the worktree of a merged, clean, pushed lane, and lists everything else with its reason — never killing a process by pid, and never touching a lane that has produced nothing yet. Alarms go through your `notifyCommand`, plus one digest a day so silence cannot mean a dead timer. Installed by setup step 6. |
| Staging guard | PreToolUse hook | Blocks `git add -A` / `git add .` / `git commit -a` so parallel sessions stage only their own files. Off-switch for solo users: `surgicalStaging: false`. |
| `/middle-management-setup` | command | Shows the current config, then interviews you and writes/edits it — with validation. |
| `middle-management` skill | skill | Extended reference: appointment, handover between sessions, troubleshooting. |
| `wrap` skill | skill | The end-of-session routine: touched docs, the session-log entry with its `Session: closed · <id>` marker, open items, the closing lines. The tab list and the stale-seat takeover both read what it writes — see [The session log](#the-session-log). Addressed `/middle-management:wrap`; a personal `~/.claude/skills/wrap` wins the bare `/wrap`. |
| `review-loop` skill | skill | The loop every deliverable goes through before it is handed on as finished: a fresh-context reviewer checks it against its acceptance criteria and must prove each finding against the code or doc, the session fixes what was confirmed, a new reviewer runs again only after a medium or heavy finding. Every finding carries a weight (low, medium, heavy) and what breaks for whom; one or two rounds are normal, low findings never cause another round and are listed as open points. Hard cap 3 rounds (4 for access and security, data loss, published interfaces and code your team does not own), then the open findings are reported and nothing is called clean. Opus at xhigh by default, Fable for money, security, data and the customer path. |
| Review gate | PreToolUse hook (optional) | Holds ExitPlanMode on a real plan and a Write to any `<date>_handoff-*.md` until the review loop ran in this session within the hour. Off unless `reviewLoopGate: true`. |
| PR gate | PreToolUse hook (optional) | Holds `gh pr create` until `pr-gate.md` beside the `--body-file` has every box ticked; `MM_PR_GATE=off` overrides. Off unless `prGate: true`. |
| Open-items drop | script + banner line | Every session writes each "for later" item the moment it appears, with `scripts/open-items.py add`, to its own file under `<config-dir>/open-items/`; the coordinator's banner counts what is not on the board yet, `list` shows it, and `done` deletes a file only once every key is on the board and the session is gone. A to-do no longer dies with a session that never wrapped, or with a coordinator hand-over. |
| `morning-ritual` skill | skill | The coordinator’s day-opener: messages delta, repo state, wrap audit, board sweep, machine cleanup, your user’s to-do list, day plan. The to-do list also runs alone ("todo list", "meine offenen To-Dos"): every open `owner: user` item from the board and the drops, grouped decide / click / run / read, only what was not delivered yet (`open-items.py todo`). Coordinator sessions only; carries CUSTOMIZE markers for your team’s stack. |
| Headless morning ritual | systemd user timer (optional, Linux) | Weekdays 07:30: nothing moved since the last delivered ritual → one short "Nothing new since <time>" note, no model run. Otherwise a 25-second login probe (429/401/no answer → a second credential from a file the unit names), the `morning-ritual` skill under `--max-budget-usd` and a hard timeout, and the day plan through your `notifyCommand`. A failure arrives in words: what failed, what still works, the one command that fixes it, the raw cause as a last `Detail:` line, not journal lines. Installed by setup step 7; see [Headless morning ritual](#headless-morning-ritual). |
| T3 report hook | Stop hook (T3 Code only) | In a T3 Code thread whose scope's coordinator is bound to a thread: sends the last text of a worker turn that is a report (a line starting with `For your user:`, or an always-send token such as READY, BLOCKED, ERROR or a question; see "What a report is" under [T3 Code](#t3-code)) to the coordinator's report task, which wakes it, also when it is asleep. Any other turn is not sent; skips repeats and a bare `OK`; a failed send is told to the session once. With `quietReports` on, reports go into an inbox and only an important one wakes the coordinator; the rest reaches it inside its own turn (PostToolUse / UserPromptSubmit hook `hooks/t3-inbox.sh`). See [T3 Code](#t3-code), [Quiet reports](#quiet-reports). |
| T3 watcher | systemd user timer (optional, Linux) | Every 10 minutes, no model: usage limits (with a retry), clicks pending, stuck runs, lost reports, an open handover, a folder without coordinator, and the topics tick. Installed by setup step 8. |
| Follow-through | script + timer tick | `scripts/topics.py` is the one writer of a topic's state: it appends the session-log entry and keeps a table `<board>.topics.md`, a reminder digest and a daily digest, so no topic drops out of sight before it is done, reviewed and OK'd. See [Follow-through](#follow-through). |
| `work-packages` skill + two hooks | skill, PreToolUse + SubagentStop hooks | Every sub-agent writes its package list into a report file first and appends each result at once, so a sub-agent that dies at 99 % leaves its work behind. A prompt without a `Report file:` line is refused; a sub-agent that ends without touching its report is held once. See [Sub-agents](#sub-agents). |
| Morning coordinator (T3) | systemd user timers (optional, Linux, T3 Code) | Weekdays 07:30: waits out a usage limit, then starts a fresh, visible coordinator thread through a T3 webhook task; the thread takes the seat with `claim --morning` (allowed by the user's standing word in `morningTakeover`), settles the night's coordinator without waking it, runs the ritual and waits for you. A day whose ritual already ran, or whose seat a coordinator took, is skipped. A watchdog at 08:15 alarms when the ritual has not run (and nobody works at the seat). Setup step 7b; see [Morning coordinator in T3 Code](#morning-coordinator-in-t3-code). |
| Guard canary | systemd user timer (optional, Linux) | Hourly: the config is valid, the plugin enabled, its guard hooks registered and not wired twice, and the direct deny probes deny; once a day a headless model probe proves the CLI still loads the hooks. Alarms through the failure alarm. Setup step 9; see [Guard canary](#guard-canary). |
| Reply timestamp, intent check | UserPromptSubmit hooks (optional) | `replyTimestamp`: the literal `[HH:MM]` prefix for every reply. `intentCheck`: an intent reminder in front of prompts that read like a work order. Both off by default; see [Optional prompt hooks](#optional-prompt-hooks). |
| `self-wakeup` skill | skill | Waiting on the user without stalling: escalating self-wakeups, one nudge through `notifyCommand`, and proceeding alone only on a safe, reversible default it is at least 75 % sure of. |
| Copy refresh | SessionStart hook | The timers of setup steps 5-9 run copies of the scripts; at the first session start on a new plugin version, every installed copy dir gets its full file set from `scripts/copy-sets.json` again (atomic, the user's poke prompt kept), then a version stamp. No unit is touched; a failure says so in the session and once through `notifyCommand`. |
| Heartbeat | systemd user timer (optional, Linux) | Watches the coordinator session: a turn with no answer for 45 minutes → one alarm through your `notifyCommand` and a poke written into the session's own socket (no model call), hourly, giving up after 24 h. The same tick keeps waiting sessions warm: a live, unwrapped session idle 45 to 55 minutes on an open question (or a hold file) gets one "reply ok" ping, at most 3 per wait phase, so the answer does not cost it its whole context again. Installed by setup step 5. |

## How the roles work

![The session-role flow: one orchestrator claims a marker, the human starts workers manually, work routes through the middle lane, a worker runs its lane through sub-agents and then wraps itself — the wrap writes a three-line closing block and a `- Session: closed · <sessionId>` line into the session log, which peer-state.py --wrapped reads back as the coordinator's tab list; four hooks announce each session's role, and the seat is handed over or released](docs/flow.svg)

<details>
<summary>Key to the numbered badges 1–15 in the picture</summary>

*solid grey = an action · dashed blue = a file read or written · fine dashes = read-only ·
thick = you, by hand · gold = what a finishing session writes down · orange = the seat
changing hands · red = never.*

1. You tell one session it is the coordinator.
2. `claim` writes that session's id into the marker.
3. Four hooks announce the role in every session, on every message (the full rules once, one line after) — or say nothing when no seat is taken.
4. Every lane gets its own fresh session with the model named: under T3 Code the coordinator starts the ones you ordered (`t3_thread_launch`), in a plain terminal you start them.
5. The coordinator plans with you and writes a handoff doc.
6. It sends the worker the doc's *path*, never the content — and only to live sessions: a session idle for an hour re-pays its whole context when you wake it.
7. The worker reads the doc off disk.
8. Workers never message each other; anything Worker B needs arrives via the middle lane.
9. The worker reports done or blocked, unprompted — its lane runs through its own sub-agents (plan, build, review, report) and it reads their reports, not their diffs.
10. The coordinator is the sole writer of the board; workers read it.
11. The lane ends with its unit stopped and its worktree gone, and the session wraps itself.
12. The seat is handed over to a fresh tab, or `release`d — best at wrap time, while still warm. An empty marker is a good state.
13. The wrap ends on three lines and nothing after them: the session's name, its topic (both in the chat's language), and the literal `Close this tab.` alone on the last line in every language — never a translation, never both languages, never a near-variant.
14. The same wrap appends `- Session: closed · <sessionId>` to its session-log entry — keyed by id, because session names get recycled.
15. The coordinator runs `peer-state.py --wrapped` and gets the tab list, each row carrying that session's own last line so you find the tab by what is on screen in it. Nobody is woken. The same JSON is what lets `claim` take a stale seat off disk (wrapped **and** the log says completed **and** idle past `MM_STALE_SEAT_MIN`), or an expired one (nothing of the holder moved for `MM_EXPIRED_SEAT_MIN`, default 6 h: its wrap entry is backfilled for it).

</details>

1. Your user tells one session "you are the coordinator"; that session runs
   `/orchestrator claim`, which records its session id in
   `<config-dir>/state/orchestrator` (one marker per scope, see [Scopes](#scopes)).
2. On every user message, the role hook reads that marker plus Claude Code's live
   session registry and announces the session's role: the full contract at the session's
   first message, after a role change and after a compaction (a SessionStart hook), one role
   line on every other message, plus the worker list and the open-items count when they
   changed. A stamp per session under
   `<config dir>/state/session-role/` remembers what was printed; if it cannot be read or
   written, or with `MM_ROLE_FULL=1` set, every message gets the full contract. Workers talk
   ONLY to the coordinator; the coordinator plans, routes, and does not build.
3. `release` (in the coordinating session) turns the regime off; with no living
   coordinator the hook is silent and every session works standalone. When the
   coordinating session is gone, any session clears the orphaned marker with
   `release <id>` (the id from `status`) — never without it.
4. Terminal fallback without the marker: start a session named `orchestrator`
   (`claude -n orchestrator`) — a living session whose name starts with `orch` counts.
5. Finishing is written down, not asked about: each session's wrap ends on a three-line
   closing block and appends `- Session: closed · <sessionId>` to the session log,
   and the coordinator reads both back with `scripts/peer-state.py --wrapped` to tell you
   which tabs to close — nobody is messaged, and those same two signals are what let
   `claim` take over a seat whose holder wrapped last night. A holder quiet past
   `MM_EXPIRED_SEAT_MIN` (default 360 minutes; transcript and session folder both still) has an
   expired seat even without its closing line: `claim` takes it, prints what it read, and
   appends the holder's wrap entry with its closed marker ("backfilled by …"), never messaging it. The plugin ships that wrap as
   the `middle-management:wrap` skill; a personal `~/.claude/skills/wrap` still wins on `/wrap`.
6. Waiting is read off disk the same way: `scripts/peer-state.py --waiting` lists the live
   sessions that MAY be parked on a permission prompt (a long-running tool reads the same; a
   pending sub-agent call never counts) or that end on a question. Such a session is alive but
   will not move until someone acts in that tab, so the coordinator checks the tab's last line
   and tells you which tab, instead of messaging it.
7. Open items go to disk, not into prose: every session appends them with
   `scripts/open-items.py add` to `<config-dir>/open-items/<sid8>-session-notes.md`, each under a
   key `<sid8>-W<n>`. The coordinator files a key by writing it anywhere on the board; its banner
   says how many are still unfiled whenever that changed. `open-items.py todo` is the user's
   side of the same records: every open `owner: user` item, new since the last delivery
   (morning ritual, step 6). Details: the middle-management skill, section "Open items".

Solo user with a single session? You do not need `claim` at all — install, configure
the worktree part if you like it, and ignore the roles.

## Configuration

One user-global file, `<config-dir>/middle-management.json` (config dir =
`$CLAUDE_CONFIG_DIR` or `~/.claude`), written for you by `/middle-management-setup`:

```json
{
  "board": "/abs/path/to/your-status-board.md",
  "surgicalStaging": true,
  "notifyCommand": ". ~/.claude/secrets/telegram.env && curl -sS -m 15 -X POST \"https://api.telegram.org/bot$BOT_TOKEN/sendMessage\" --data-urlencode \"chat_id=$CHAT_ID\" --data-urlencode \"text=$1\"",
  "sessionLog": "/home/you/logs/session-log.md",
  "longRunningAsUnit": false,
  "unitMemoryMax": "3G",
  "capMemoryMax": "5G",
  "maxUnits": 2,
  "reaperMaxHours": 10,
  "reaperOwnerlessMinutes": 30,
  "reaperDigestHour": 7,
  "userName": "Alex",
  "pageCommand": "/home/you/bin/questions-page.sh",
  "workPackagesGate": true,
  "protectedCheckouts": [
    { "name": "app",
      "root": "/home/you/code/app",
      "base": "origin/dev",
      "install": "npm install",
      "serve": "npm run dev",
      "worktreeDir": "/home/you/code/.worktrees-app" }
  ]
}
```

- `board` (optional): a status/waiting board only the coordinator writes; workers read. Open
  items count as filed once their key is in it, so without it the open-items inbox never empties.
  A symlink works (it is followed), which keeps the path stable while the board itself rotates;
  carry the keys of still-open items over to the new board, or the inbox lists them again. Keys go
  on the board in full (`b42d7700-W2`), never as ranges (`-W1..W3`).
- `notifyCommand` (optional): a shell command that reaches you when you are away from the
  keyboard — the ONE sender on the machine. The heartbeat, the unit-failure alarm and the
  coordinator itself run it with the message as `$1` and on stdin. Callers always pass plain
  text; any decoration (a bold first line, a parse mode, the fallback to plain when the rich
  form is rejected) lives inside this one command, so an alarm never dies of formatting. Keep
  tokens in a mode-600 env file the command sources — setup prints this file back to you.
- `notifyFallbackCommand` (optional, 0.11.1): the second alarm route, same contract as
  `notifyCommand`. `scripts/unit-failure-alarm.sh` runs it only when `notifyCommand` is missing or
  fails, with the last line `(Sent the backup way: the usual message channel failed. Please check
  it.)` added under the text. Every unit that
  fails loudly ends in that alarm (the watcher and the heartbeat exit 1 when their own notify
  fails), so one fallback covers them all. Set it before installing any unit (setup steps 5-9).
- `sessionLog` (optional, default `~/logs/session-log.md`): the machine's session log — see
  [The session log](#the-session-log). Must be absolute (`~` is expanded); a relative path makes
  the config invalid, because it would name a different file per caller. `$MM_SESSION_LOG`
  overrides it.
- `longRunningAsUnit` (optional, default `false`): arms the hook that rewrites hand-started
  dev servers and heavy builds into `wt run` / `wt cap`.
- `unitMemoryMax` / `capMemoryMax` / `maxUnits` (optional, defaults `3G` / `5G` / `2`): the
  memory ceiling of a lane unit, of a `wt cap` command, and how many lane units may run at once.
- `reaperMaxHours` / `reaperOwnerlessMinutes` / `reaperDigestHour` (optional, defaults `10` /
  `30` / `7`): when the lane reaper calls a unit expired, how long an owning session must be
  gone before its lane counts as ownerless (confirmed on a second sighting), and the hour from
  which its once-a-day digest goes out.
- `protectedCheckouts` (optional): repos whose main checkout is edit-protected;
  work happens in worktrees under `worktreeDir`. `base` is the branch new worktree
  branches start from — setup always writes it explicitly, and `serve` is the dev-server
  command `/wt <name> run <topic>` starts when the caller passes none.
- `scopes` (optional): a second, independent coordinator regime per project root, with its own
  seat and board. `scopeMode: "per-root"` (optional) makes every project root its own scope. See [Scopes](#scopes).
- `t3Url` (optional, default `http://127.0.0.1:$T3CODE_PORT`, port 8470 when unset; setup writes
  it), `t3TokenFile` (optional, default `~/.config/t3-threads/token`, mode 600) and
  `onLimitCommand` (optional, run once per usage-limit episode with the limited thread ids as
  arguments): the T3 watcher and `scripts/t3-token.sh`; `t3Url` is also where `t3-wake.sh` and
  `morning-t3.sh` post the local twin of a relay webhook URL (0.20.1 for `t3-wake.sh`: a caller
  without `T3CODE_PORT` no longer falls through to the cloud relay). See [T3 Code](#t3-code).
- `quietReports` (optional, 0.15.0, default off): `{"enabled": true, "fallbackMin": 20,
  "debounceMin": 10}` sends worker reports into an awake T3 coordinator without a turn each.
  Machine-wide: it switches the coordinator of every scope. See [Quiet reports](#quiet-reports).
- `coordinatorModelRule` (optional, 0.18.0, default `"the highest model available"` since 0.19.0,
  `""` = off): the model the coordinator should run on, in the user's words. Every successful
  `claim` (also `--morning`) prints it in one line that tells the session to compare its model
  with the available ones and, on a better match, to say so first and hand the seat to a session
  on that model; its successor and the scheduled morning coordinator get that model too. Absent
  prints the default; an empty or blank string prints nothing.
- `handoverTokens` (optional, 0.18.0, default 300000, `0` = off): the context size, in tokens,
  at which the coordinator's role banner opens with a hand-over line (`CONTEXT <N>k tokens, past
  the hand-over mark of <T>k: hand over now ...`, from the hook input's transcript; below twice
  the mark it allows a very small task first, past twice the mark it says `Start nothing else
  first.`). No figure, no line; a prompt that is exactly `Keepalive` gets no line; `0` also
  switches the warn line off.
- `handoverWarnTokens` (optional, 0.19.0, default 250000, `0` = off): from this context size on,
  below the mark, the coordinator's banner opens with one line `CONTEXT <N>k of <T>k. Before you
  start this task: a big one (...) → hand over first; a very small one (...) → do it here.`, the
  cue to prepare the handoff. A value at or above `handoverTokens` is ignored.
- `morningTakeover`, `morningTaskUrlFile`, `morningWaitUntil`, `morningSeatFrom` (`HH:MM`, default `05:00`, 0.20.4), `morningRoot` (optional, 0.11.1):
  the morning chain under T3 Code. See [Morning coordinator in T3 Code](#morning-coordinator-in-t3-code).
- `reviveTakeover`, `reviveTaskUrlFile` (optional, 0.20.1, default off): the same takeover by day,
  started by the T3 watcher when your user's answer or an important report waits for a coordinator
  that is gone, wrapped, or cold and large. `reviveTakeover` has the shape of `morningTakeover`
  (your user's standing word); `reviveTaskUrlFile` defaults to `~/.config/t3-threads/revive-task-url`
  (mode 600). See [A fresh coordinator by day](#a-fresh-coordinator-by-day).
- `replyTimestamp`, `intentCheck`, `intentCheckVerbs` (optional, 0.11.1, defaults `false` /
  `false` / the built-in list): the two prompt hooks. See [Optional prompt hooks](#optional-prompt-hooks).
- `userName`, `okBy`, `remindAfterHours`, `remindWindow`, `pageCommand` (optional, defaults
  `user` / the user / `2` / `08:00-22:00` / none): follow-through. See [Follow-through](#follow-through).
- `workPackagesGate` (optional, default `true`): the sub-agent report gate. See [Sub-agents](#sub-agents).
- `centralMaintainer` (optional, 0.13.0): `name`, `repos` (`owner/name`, at least one) and
  `reviewer` (a GitHub login, optional): who maintains the central stock of infrastructure, tools
  and skills, and in which repositories. See [Contributing and releases](#contributing-and-releases).
  A `prReview` key from 0.12.x stays valid and does nothing in the plugin.
- No config file = roles **plus the staging guard**: blanket staging is blocked out of the box,
  because sessions share a checkout long before anyone configures one. The worktree part is what
  stays completely silent. Working solo? `surgicalStaging: false` turns the guard off.
- User-global on purpose: protected checkouts are absolute paths independent of any one
  project, and one seat and one board per scope; without `scopes`, that is one per machine.

## Scopes

One config dir normally means one coordinator for every session on the machine. When two
projects on the same machine need independent coordinators (own seat, own board, own workers),
list the second project's root under `scopes`:

```json
{
  "board": "/home/you/handoffs/main-board.md",
  "scopes": [
    { "name": "ff", "root": "/home/you/ff-static-ads", "board": "/home/you/handoffs/ff-board.md" }
  ]
}
```

- `name`: letters, digits, `-` and `_`, not `default`, unique (it becomes a directory name).
  `root`: absolute, not `/`, unique; nesting is allowed. `board`: absolute, required.
- **Which scope a session belongs to:** the scope of the directory it was STARTED in (its entry
  in `<config-dir>/sessions/`), never where it later `cd`s. The longest root that is that
  directory or one of its parents wins, on whole path segments. A session started in a linked
  git worktree that matches no root counts as the same subpath of its main checkout, so a lane
  worktree of `ff` belongs to `ff`, but only while that worktree exists: once it is removed, a
  session still running from it and the drop file it wrote (its header names the worktree path)
  fall back to scope `default`. Everything else is the implicit scope `default`, which keeps
  today's top-level keys and today's paths.
- A scope has no coordinator until one of its sessions runs `/orchestrator claim`; until then its
  sessions get no banner, exactly like a machine without a seat.

| Per scope | Machine-wide (unchanged) |
|---|---|
| the seat marker: `default` = `<config-dir>/state/orchestrator`, a named scope = `<config-dir>/state/scopes/<name>/orchestrator` | the session registry and the session log (one log for all scopes; no per-scope `sessionLog` in 0.10.0) |
| the board (`default` = the top-level `board`) | the open-items drop dir (each file belongs to the scope of the cwd in its header line) |
| the role banners, the coordinator's worker list and the `orch*` name route | `notifyCommand`, `surgicalStaging`, `protectedCheckouts`, `/wt` and the lane reaper |
| the tab list: `peer-state.py --wrapped --scope <name>` (also `--waiting`, `--all`) | the long-runner hook, the review gate, keep-warm |
| the open-items inbox and `done` | the heartbeat timer and its installed copy |
| the heartbeat's watch of the seat (state under `<scope dir>/orch-heartbeat/`, alarms tagged `scope <name>`) and its poke's roster | override markers in `<config-dir>/state/` |

- **Messaging across scopes:** a worker messages only its own scope's coordinator; the
  coordinators of two scopes may message each other directly about anything that crosses
  scopes; nobody messages another scope's workers, stops its servers or removes its worktrees.
- **Open items:** a drop file belongs to the scope of the cwd in its header line (the writing
  session's start dir). Only that scope's coordinator counts, lists, files and deletes it, against
  its own board; a key written on another scope's board is not filed. Unreadable or headerless
  files fall to the default scope's coordinator. Adding or moving a root re-homes existing drop
  files with it, so a new scope's board must carry over the keys already filed elsewhere, as for
  a rotated board.
- **Changing scopes while seats are held:** a seat whose holder's start dir now resolves to
  another scope no longer counts as held: the old scope's sessions see it as not visibly alive
  and may `claim` it or `release <id>` it. So release the seats a change would move before you
  add, nest, remove or rename a scope (`/middle-management-setup` lists them). A removed or
  renamed scope leaves `<config-dir>/state/scopes/<old>/` behind; once its seat is released you
  may delete it (re-adding the old name would otherwise revive it).
- **Morning ritual:** the interactive ritual is per scope (its sessions, board, cleanup and
  `open-items.py todo` are the caller's scope's; its `window` file lives under the scope's state
  dir, so `claim`'s "no morning ritual was delivered today" line is per scope too). The headless
  runner and its timer serve the **default scope only**: they run in no session, so `todo`
  resolves to the default board. A named scope's coordinator runs the ritual itself. The
  delivered-keys file stays machine-wide (keys are unique per session).
- **Expired seats:** `claim`'s stale and expired takeover (and its wrap backfill) only ever look
  at the holder of the caller's own scope's marker. A holder alive in another scope is not
  expired, it simply no longer holds the seat, so it is never backfilled.
- **`scopeMode: "per-root"`** (0.11.0): every project root is its own scope, with no catch-all
  `default`. A path under a listed `scopes` root keeps that scope; any other path belongs to the
  main checkout of its git repo (for a T3 worktree under `~/.t3/worktrees/` that is the T3
  project's `workspaceRoot`). Its name is `<basename>-<6 hex of the root>`, its state dir
  `<config-dir>/state/scopes/<name>/`, created by its first claim, and it has no board (give a
  root that needs one an explicit `scopes` entry). A path in no git repo is scope `none`: a
  standalone session, no seat, no banner, no reports. `none` is reserved like `default`.
  Switching it on moves the seat of a root that is not listed out of `state/orchestrator`, so
  list that root under `scopes` to keep its seat where it is, or re-claim.
- **Requirements:** `python3` resolves scopes once a `scopes` key exists (the role hook,
  `/orchestrator` including `status` and `release`, the heartbeat); git 2.31 or newer for the
  worktree mapping (older git maps no worktree, never a wrong one). Without the key nothing of
  this runs and every file, banner and marker path stays as before.
- **Upgrade:** the default scope is untouched (no migration, the current coordinator keeps its
  seat). Sessions pick up a new scope with their next message once they run 0.10.0 hooks; older
  sessions only after a restart. Where the heartbeat or the headless ritual is installed, re-run
  step 5 or step 7 of `/middle-management-setup` so the copy gets `scope.py`; an older headless
  copy is scope-blind (its `todo` lists and marks every scope's items).

## The session log

One markdown file per machine in which **every session writes what it did** when it finishes.
It is not decoration: the coordinator's tab list and the stale-seat takeover are read out of it.

**Where it is** — resolved in three steps, by `scripts/peer-state.py` and by
`scripts/config-check.sh session-log` (the hook and `/orchestrator` use the latter), in this
order:

1. `$MM_SESSION_LOG`
2. `"sessionLog"` in `<config-dir>/middle-management.json` (`~` is expanded)
3. `~/logs/session-log.md` — the default, when neither is set, and when the value is not
   absolute: a relative path would resolve against whatever directory the reader happens to run
   in, so both resolvers refuse it (and the config counts as invalid)

Rotated days may sit beside it as `<log dir>/archive/YYYY-MM-DD.md`; those are read too, for
closed markers only.

**Who writes it** — every session, at the end of its own work: the shipped `middle-management:wrap`
skill, or your own wrap routine as long as it produces the shape below. Nothing writes this file
behind your back.

**Who reads it** — `scripts/peer-state.py`, for two things: the coordinator's tab list
(`peer-state.py --wrapped`, which sessions are finished and can be closed instead of messaged),
and `/orchestrator claim` over a seat whose holder wrapped last night — that takeover needs the
holder's own closing line **and** its log entry reading `completed`, so with no log there is no
takeover, and `claim` says so and names this path. The one write by someone else: a seat that
expired (nothing of the holder moved for `MM_EXPIRED_SEAT_MIN`) gets the holder's wrap entry
appended by the session that took it, in the shape below, marked "backfilled by <name> at <time>".

**The format is frozen** — the reader matches it literally. En dash `–` between the parts of the
entry header, middle dot `·` in the closed line:

```markdown
## 2026-01-15

### 09:12 – [session-name] – Topic in a handful of words
- What was done, one bullet per step
- Files modified: `path/to/file`
- Status: completed
- Session: closed · 0a1b2c3d-4e5f-6071-8293-a4b5c6d7e8f9
```

- `## YYYY-MM-DD` — a day heading, and nothing else on that line. Entries under no day heading
  still count as entries, but a closed marker under none is ignored: its age cannot be checked.
- `### HH:MM – [name] – topic` — the session's **display name** in brackets (anything after a
  `/` inside them, `[name / Opus 5.5, WORKER]`, is free text), then the topic. `-`, `–` and `—` all
  parse.
- `- Status: completed` — `completed`, `in-progress`, `blocked`, whatever you use; only
  `completed` corroborates a wrap. It describes **the entry's work**, not the session's life.
- `- Session: closed · <sessionId>` — written only by the entry that ends the session, keyed by
  the **sessionId** (`/orchestrator status` prints it), because display names are recycled and
  change across a resume. Free text may follow the id. This line is what makes a session
  *declared* finished rather than inferred.
- Optional lines (0.11.0, written by `scripts/topics.py entry`, see [Follow-through](#follow-through)):
  `- Topic: <key>`, `- Stage: building|ready|reviewed|live|done`, `- Waits on: <who> · <question> · rec: <r>`,
  `- Answered: <text>`, `- Case: <ref>`, `- Case closed: <ref> · <evidence>`, `- Review: <rounds, verdict>`,
  `- OK: <who time>`, `- Next: <step>`. The `Status:` values stay as they are; `peer-state.py`
  ignores the new lines.

Entries are appended, so the last entry naming a session is the one that counts; an entry whose
day heading is not the day of that session's last turn is disregarded rather than believed.
Nothing here is validated on write — a wrong shape parses as "no entry", which is
indistinguishable from an absent file, which is why it is written out here.

Until a log exists the role hook's full text says so instead of asking for the closed line,
and `plugins/middle-management/templates/session-log.md` is a skeleton to start one from — copy
it to the resolved path. One file per machine, never one per repository.

## T3 Code

T3 Code runs each Claude session as a thread and ends a thread's process after
30 minutes idle. A peer message cannot reach such a thread, and a sleeping coordinator does not
count as alive, so 0.11.0 adds a T3 mode. It is active when `T3CODE_HOME` is set (T3 sets it for
every thread, hooks included).

- **Sidecar.** On `/orchestrator claim` the coordinator creates a report task (a T3 webhook
  scheduled task bound to its own thread, prompt `{{body.prompt}}`) and runs `orchestrator.sh t3-bind`
  with the task's URL on stdin. That writes `<marker dir>/orchestrator.t3.json`, mode 0600:
  `{sessionId, threadId, title, model, reportTaskId, reportUrl}`, plus `previous` and `handover`
  during a handover. The URL is a capability into a full-access thread: never printed, logged or
  put in argv; only `scripts/t3-wake.sh` reads it.
- **Wake paths.** (1) Every session that is not the current coordinator: its Stop hook
  (`hooks/t3-report.sh`) sends the last text of a turn that is a report (see "What a report is"
  below) through `t3-wake.sh`, which counts it as
  delivered only on HTTP 202. A failure blocks the session once with "report NOT delivered ... send
  it yourself with t3_thread_send <thread>" and lands in `<config-dir>/state/t3-report/failures.log`.
  (2) The watcher, only on an anomaly. (3) The coordinator tasks a worker with `t3_thread_send`,
  which wakes it, also after settle. (4) A team's inbound phone poller (outside the plugin) hands
  the user's reply on with `MM_SESSION_ID= t3-wake.sh <from> <file>`, because a peer-message poke
  cannot reach a thread whose process has ended; exit 0 only on 202, anything else is not delivered.
  A pure retry or liveness ping is the single word `Keepalive`, never wrapped in other text; the
  answer is exactly `OK`.
- **What a report is.** The worker decides: a turn is sent only when a line starts with `For your
  user:` and says more than `nothing` or `nichts` (any case; markdown prefixes `**`, `*`, `_`, `>`, `-`, `#` allowed, also a list number `1.`
  and backticks, and bold closed before the colon as in `**For your user**:`; a marker line with
  nothing behind the colon counts as news, the news is on the next line) or the text carries an always-send token, case-sensitive so prose does not fire:
  `READY`, `LIVE`, `BLOCKED`, `FERTIG`, `CRITICAL`, `SECURITY`, `BUG`, `ERROR`, `PROBLEM`, `FAILED`,
  `FAILING` (whole words), `Question:`, `Frage:`, `wartet auf`, `Close this tab.` or a line ending
  in `?`. The `?` stays on purpose: a question is mandatory, and a needless send beats a lost
  question. Any other turn (interim status, a sub-agent finishing, a harmless result) is not sent
  and leaves no trace, except that the morning-takeover hold runs before this test and may still log
  its one "held" notice per session (see "Morning coordinator in T3 Code"). The worker banner says
  what to report: READY, LIVE, BLOCKED, a question, the wrap, an ERROR, a BUG, a CRITICAL or
  SECURITY finding (those words in capitals), and every answer to a coordinator's `t3_thread_send`
  (the coordinator does not `t3_thread_wait`; the answer reaches it only as a report, so something
  only for the coordinator goes on the line: `For your user: nothing new · <point>`). A turn the
  user holds directly with the worker in its thread is answered there without the line, unless the
  coordinator must act. Known limit: a report that should go out but has neither the line nor a
  token is not sent; the banner and the tokens are the two nets, the hook cannot see intent. A
  delivery failure is never silent (below).
- **Report format.** A worker's report carries `For your user: <one line>` or `For your user:
  nothing` on a line of its own, anywhere in the text (the worker banner asks for it). Every head
  that hands worker reports to the coordinator
  (`Report from <from> (thread <id>):`, the quiet digest and "Worker reports (quiet)") has the line
  "For the coordinator, not for your user: take these reports in and book them. ..." directly
  under it, so the coordinator writes to its user only what matters to them. A sender that is no
  session (`MM_SESSION_ID=` empty: the watcher, the user's channel poller), a bare `Keepalive` and
  the takeover wake "seat taken over by ..." (`t3-wake.sh <from> --notice <file>`: its reader is a
  worker from that message on) get no such line.
- **Asleep is not gone.** A holder whose process ended but whose sidecar names it is "asleep in T3":
  the banner says so instead of "stale", `peer-state.py` shows `asleep (T3)` and a thread column,
  and `claim` / `release <id>` refuse with "wake it: t3_thread_send <id>". `--t3-asleep-ok`
  overrides, only on the user's word.
- **Handover.** The outgoing coordinator launches the successor's thread and runs
  `orchestrator.sh t3-handover --to-thread <id> --to-title <title>`, keeping seat and report task.
  `t3-handover --cancel` withdraws an open handover (tell the successor thread); the sidecar is never
  edited by hand.
  The successor's `claim --thread <id>` takes the seat even from the living holder; its `t3-bind`
  wakes the old holder once ("seat taken over by ..."). From then on the old holder reports like
  a worker, forwards late reports, and deletes its old report task as its last wrap step.
- **Watcher.** `scripts/t3-watch.py` (user timer every 10 min, setup step 8; stdlib, read-only
  `GET /api/orchestration/shell` with the header `x-t3-orchestration-protocol: 2` and the bearer
  token from `t3TokenFile`, kept or minted by `scripts/t3-token.sh`, both against the server in
  `t3Url`). Per scope it watches the
  unsettled top-level threads of the scope's T3 projects: usage limit (notify once per episode,
  `onLimitCommand` once, every 30 min a `Keepalive` into a limited coordinator or a one-call model
  probe for limited workers, then one "limit over" wake), a click pending >10 min, a run stuck >3 h,
  other failures (one wake per run; the coordinator's own is notified), lost reports, a handover
  open >30 min, a folder without coordinator, and with `quietReports` on the inbox tick
  ([Quiet reports](#quiet-reports); it holds the digest while the coordinator is limited and sends
  it in the tick that ends the limit). API trouble is one notify per kind and day.
  `--dry-run` sends nothing, `--stats` counts posts per thread and day. State:
  `<config-dir>/state/t3-watch/`, `<config-dir>/state/t3-report/{failures.log,posts.tsv}`.
- **Settle, not archive.** Settling is the coordinator's step: a worker settles nothing, its
  wrap's closing lines mean "ready for the coordinator's settle". It settles at the event: in the
  same turn a lane reports done and wrapped (its thread and its sub-agent threads), plus a sweep
  for finished, unsettled threads when it takes the seat, after every wrap and before it hands
  over. The coordinator checks each
  finished thread right before settling it (brief done, every open point on the board, no pending
  request or unbacked worktree; morning-ritual step 3), then settles its idle sub-agent children
  and the thread with `scripts/t3-settle.py` (`--children-of <id>` / `<id>...`, dry run unless
  `--apply`; over the T3 server's API with the `t3TokenFile` token, so it works from a background sub-agent too;
  it settles other threads' children, for the children of your own live thread use MCP `t3_thread_organize` in your own turn). It re-opens a settled worker with `t3_thread_send`, and removes a
  T3 worktree only when merged and settled. Nothing archives or deletes threads. The heartbeat skips a coordinator with a sidecar; poke and keep-warm do not
  apply in T3.

### Quiet reports

Off by default. Without it every worker report is a turn of the coordinator's thread, and an awake
coordinator answers each one: while your user reads one answer, five more arrive. `"quietReports":
{"enabled": true}` (optional `fallbackMin`, default 20, and `debounceMin`, default 10, in minutes)
changes the worker side of the Stop hook; everything else stays as above.

- **The inbox.** After the usual filters (morning hold, `OK`, repeats, not a report) a
  worker's report becomes one item in `<marker dir>/t3-inbox/` (mode 0600, cut at 4000 chars),
  written by `scripts/t3-inbox.py deliver`. Every worker report is **important** (since 0.20.0 a
  turn whose `For your user:` lines all say `nothing` or `nichts` and that carries no token is not
  sent at all, so the hook no longer writes **status** items).
- **When the coordinator is woken.** Only for an important item, with ONE digest of every pending
  item that fits into 4000 chars, oldest first (`t3-wake.sh --digest`, sent unwrapped): when it is
  asleep (no live registry entry), when the oldest important item is `fallbackMin` old, when its
  registry entry has no `status` field (an older CLI: as before), when the watcher's stamp
  `<config-dir>/state/t3-inbox.tick` is older than 30 min (no fallback would run), or when it is
  idle and the last wake is `debounceMin` ago. Never within 120 s of the last wake (that turn takes
  the rest) and never while it is busy otherwise. A status item never wakes it, in no state and at
  no age: it rides along in the next digest or reaches it inside its next tool call or turn.
- **Usage limit.** While the watcher's state file `<config-dir>/state/t3-watch/<scope>.json` names
  the coordinator's thread in its usage-limit episode (`limit.runs`), no digest wake goes out, also
  not for an asleep coordinator or past `fallbackMin`: a run in a limited thread fails at once.
  Every item waits in the inbox. After the reset the inbox tick sends ONE digest with what waited
  (the usual rules: at least one important item; status items alone reach the coordinator inside
  its next turn, as always): in the tick that ends the episode (it runs after the thread check) or,
  at the latest, in the first tick past the coordinator's reset time (`limit.resets`, T3's
  `usageLimitResetAt`). When the 30-min `Keepalive` retry gets through first, the coordinator's own
  Stop hook hands the items in at its end. Fail open: a missing or unreadable file, or one the
  watcher has not checked for 30 min (its `checked` stamp; T3 API down, watcher stopped), wakes as
  before. Not held: the `Keepalive` itself (it is the retry), the takeover notice, the watcher's
  other wakes, every report with `quietReports` off (there is no inbox to hold it in), and a report
  the inbox cannot take (it goes out directly).
- **Inside the turn.** `hooks/t3-inbox.sh` (PostToolUse on every tool, UserPromptSubmit) hands
  waiting items to the coordinator as `additionalContext` headed "Worker reports (quiet)", at most
  8000 chars per call, and the coordinator's own Stop hook hands in what still waits with one block
  (never on a continuation, so no loop). Only in the session the sidecar names, never in its
  sub-agents (`agent_id`), and never into a prompt that is exactly `Keepalive` (its Stop takes them
  after the `OK`). Every other session pays one `cat` per tool call while reports wait (nothing
  when none wait); Python runs only in the coordinator. An item is claimed
  by rename, deleted once printed or on HTTP 202 and put back otherwise; a claim older than 5 min
  goes back (sent twice rather than never). `<config-dir>/state/t3-report/inbox.log` has one line
  per item event, never the text.
- **Never lost.** The watcher's inbox tick (every 10 min, per scope, also while the T3 API is down)
  sends the fallback and a debounced wake whose window has passed; while the morning claim is
  pending it wakes nobody. A failed wake started by a worker takes that worker's own item back out
  (its session is told "report NOT delivered ... send it yourself") with one `failures.log` line;
  the other items stay, and the watcher's retries write one line per failure episode. An item
  older than 24 h is dropped with an `inbox.log` line and a `failures.log` line (the watcher tells
  your user: a weekly usage limit can outlast it); one the coordinator itself sent before it held
  the seat is dropped too, with an `inbox.log` line only. An important report that lands while the
  coordinator's turn is ending (after its Stop hook, before it reads as idle, about 0.1 s) waits
  for the next watcher tick, then for the debounce window: late, not lost. If the inbox cannot be
  written, the report goes out as before, one wrapped turn, also a status report (never lost beats
  quiet).
- **Not covered.** A report sent by hand with `t3-wake.sh` (a session outside T3, pathfinder's push,
  an inbound phone poller, the watcher's own wakes) keeps its own turn. The flag is machine-wide, for every scope.
- **Your user's own answers (0.20.1, class `user`).** A channel that carries your user's answer to
  the coordinator (a decision page, a phone poller; a sender that is no session) calls
  `MM_SESSION_ID="" t3-inbox.py deliver <marker dir> user <from> <file>`, with or without
  `quietReports`; the wake goes through that marker dir's own sidecar, whatever directory the
  channel runs from. The item is always written first, also when no sidecar exists, and never handed
  back. It wakes at once (no debounce, no fallback wait) unless the coordinator is busy (its hooks
  hand it in) or a wake is under way. Exit 0 = delivered (202, under way, or busy); 9 = queued, the
  watcher acts on it, the last stderr line says why, exactly `t3-inbox: queued: <reason>` with
  `<reason>` one of `usage limit until HH:MM` (`until the reset` when T3 gave no time), `morning
  coordinator pending`, `a fresh coordinator is needed`, `wake failed, the watcher retries`; 4 =
  queued, but no watcher tick for 30 min (`t3-inbox.tick`), or the inbox could not take it: nobody
  will act, the caller alarms (last stderr line `t3-inbox: NOT delivered (<reason>; queued, but no
  watcher ran for 30 min)` or `t3-inbox: NOT delivered (the inbox could not take it)`). In the digest
  it reads "Your user's answer (via <from>, HH:MM)", under a head line telling the coordinator it is
  your user's own word, to act on and answer in that turn. With `quietReports` off the watcher's inbox
  tick still runs and handles user items only.
- **The receipt.** HTTP 202 means T3 took the request, not that the thread ran. So a user item woken
  with 202 stays as `<name>.receipt` until the woken session's transcript moves after the wake; the
  watcher checks every tick. Not moved within 15 min: it goes back into the queue, no further wake
  goes into that session (`<inbox>/.no-receipt`, cleared by its next move), and your user gets one
  notice; with the daytime takeover the seat then needs a fresh coordinator once the old one has
  been quiet for `MM_STALE_SEAT_MIN`.
- **Held by a usage limit.** A user item is held like a digest (above); the watcher sends one line
  per limit episode: "Your answer is saved: it reaches the coordinator after HH:MM" (T3's reset time,
  else "after the limit resets"). A failed wake writes one `failures.log` line per failure episode,
  which the watcher names as your answer that stays queued.
- **Switching it on.** Only once every coordinator runs 0.15.0: a process started before the
  update keeps its old hooks (no inbox hook, no Stop drain) until it restarts, e.g. after T3's
  30-min idle end or a new claim. Until then its status reports arrive only inside digests.

### A fresh coordinator by day

0.20.1, off unless `reviveTakeover` is set. Waking a coordinator that has been quiet for an hour
re-pays its whole context uncached; past `handoverWarnTokens` its own banner tells it to hand over
anyway. So when an important report or your user's answer waits and the seat needs a fresh
coordinator, nobody is woken: the watcher starts one, the way the morning chain does.

- **When.** `t3-inbox.py fresh_needed()`, read off disk with `peer-state.py --session-id <sid>
  --json` (the holder is never messaged): no seat (no sidecar, and the marker names nobody live);
  the sidecar's session asleep and wrapped (its closed marker); or asleep, quiet for
  `MM_STALE_SEAT_MIN` (60 min) AND at or over `handoverWarnTokens` (default 250000, `0` = off), or
  past a missed receipt. A live coordinator is never replaced, and an open `t3-handover` is not
  either (the old holder is woken and forwards, as before). While that holds and the takeover is
  allowed for this seat, `t3-inbox.py` sends no wake for important and user items (`queued: a fresh
  coordinator is needed`). Without `reviveTakeover`, and in every scope the takeover task does not
  serve (not `morningRoot`'s), everything wakes as before; only a user item with no seat at all gets
  one notice per seat episode ("Your answer waits: no coordinator holds the seat"), and one waiting
  30 min on a seat held by a live session without sidecar gets one too.
- **The start** (`t3-watch.py`, its revive step, every tick after the inbox tick). Guards: the item
  waits; not usage-limited; no morning or revive post younger than 30 min; the morning chain comes
  first (its trigger waits out a usage limit, or, with `morningTakeover`, `orch-morning-t3.timer`
  elapses within `MM_STALE_SEAT_MIN` plus an hour, so a takeover is quiet long enough for the
  morning claim: the answer then reaches the morning coordinator); the scope is
  `morningRoot`'s (the default scope without scopes: the takeover task runs in that T3 project);
  one start per seat episode (the sidecar's `sessionId`, or `none`; a takeover that claimed and has
  not run `t3-bind` yet keeps its episode); at most 3 a day. Then
  `morning-t3.sh --revive`: one `claude -p` probe, no wait (limited → status `limited`, no POST, one
  notice, retried on a later tick), then a POST `{"from":"revive-t3","date":…}` to the webhook task
  in `reviveTaskUrlFile` (local twin first, at `t3Url`). One notice names why: "Starting a fresh
  coordinator for your answer (old one: 412k tokens, idle 3 h)". State
  `<seat dir>/revive-t3/status` (`<date> <posted|limited|claimed|refused|failed> <epoch> <pid>`).
- **The takeover** (`orchestrator.sh claim --thread <id> --revive`): the `--morning` route with its
  own word `reviveTakeover` and its own status file; a holder whose wrap closed its session needs no
  quiet hour; it prints no morning-ritual line. The thread's prompt (setup step 8b): claim, report
  task, `t3-bind`, settle the predecessor, read the board and the predecessor, `open-items.py list`,
  then work what waits (it arrives as hook context after `t3-bind`), and stop. No morning ritual.
  The Stop hook and the watcher hold it like the morning thread (step 4 there, off
  `revive-t3/status`, told by the post's age rather than its date, so also across midnight): no
  turn of a session started after the post goes into the old coordinator before the claim (at most
  30 min; its `failures.log` line reaches you), the watcher's "limit over", `Keepalive` and "other
  failure" wakes go to you as a notify instead while the sidecar still names the old holder, and
  the refused takeover thread itself stays held for 24 h from the refusal, so it never wakes the old
  one.
- **Loud, never a loop.** A failed start, a refused claim, or no claim within 30 min of the post:
  one red notice with the command to try again, no new start until the seat changes hands.

## Morning coordinator in T3 Code

0.11.1. You work at night with a coordinator thread and go to bed; its process ends after 30
minutes idle, and it stays "asleep in T3". In the morning a systemd timer starts a FRESH, visible
coordinator thread, which takes the seat, settles the night's coordinator without waking it, runs
the morning ritual and then waits for you in that thread. The night's coordinator is never
messaged: waking it would make it re-pay its whole context for a seat it is about to lose.

1. **Trigger** (`scripts/morning-t3.sh`, `orch-morning-t3.timer`, weekdays 07:30 by default, no
   catch-up after a reboot; setup step 7b). It probes the login with one tiny `claude -p` (no
   tools, no MCP). Usage-limited → one notify, a probe every 10 minutes (`MM_MORNING_RETRY_SEC`)
   until `morningWaitUntil` (default `09:30`; `MM_MORNING_WAIT_UNTIL` wins for a late manual run),
   then one "cancelled" notify; free after the wait → one notify. A seat that changed hands during
   the wait cancels the run. A day whose ritual already ran (`<seat dir>/morning-ritual/window`
   stamped today, by the ritual or the headless run) or whose seat a coordinator took this morning
   (marker written at or after `morningSeatFrom`; the ritual runs only on your word, so a coordinator
   you work with already needs no second one; a night coordinator's claim before the cut does not
   count, nor does one since the cut by a thread this chain started, the morning thread's or a
   daytime takeover's: the holder named `claimed` in `morning-t3/status` or `revive-t3/status`)
   needs no new coordinator: after the config checks and before the probe the trigger sets the
   status `skipped` and exits 0, with no probe, POST or notify (never with `--revive`); the same
   check after a usage-limit wait ends in `skipped` with one notify. Otherwise it POSTs `{"from":"morning-t3","date":…}` to the T3 webhook task
   whose URL sits in `morningTaskUrlFile`; without `morningTakeover.allowed` it posts nothing and
   alarms instead (the thread could only be refused) (default `~/.config/t3-threads/morning-task-url`, mode 600,
   never printed; the local twin of a relay URL first, at `t3Url`). HTTP 202 = the thread was
   created, not that it got going (see the workspace note below). Anything
   else → exit 1 with a cause file (the relay is tried after the local twin only when the twin
   could not be reached or answered 404/405: any other answer may already have started the thread) → `OnFailure=unit-failure-alarm@%n.service`. State:
   `<seat dir>/morning-t3/status` (`<date> <posted|waiting|cancelled|skipped|failed> <epoch> <pid>`).
2. **The webhook task** opens the thread. A script cannot create T3 tasks, so a T3 thread creates
   it once: `schedule_task` with `{"type": "webhook"}` and `bindToCurrentThread: false` (each request
   = a fresh top-level thread), a fixed prompt (setup step 7b prints it; no `{{body…}}`
   placeholders, so the URL starts nothing but that prompt), and `maxDeliveryAgeMinutes` (e.g.
   `120`) so a request the relay held overnight does not start a thread at noon. Model and runtime
   are inherited from the creating thread; change the model later in the T3 web UI (a re-save over
   MCP with `update_scheduled_task` keeps the old one).

   **Workspace: set it to the project checkout by hand.** T3 0.1.0 stores every unbound task created
   over MCP with the workspace `{"type":"worktree","baseRef":"main","startFromOrigin":true}`, and MCP
   has no field to change it. On a project folder that is not a git repo (or has no `origin/main`)
   every run then fails in workspace preparation ("provision worktree … Failed to resolve the VCS
   driver") before the agent starts, while the webhook still answers 202 and the task still shows
   `last_run_status` "succeeded". Fix once in the T3 web UI: Settings > Scheduled tasks > edit the
   task > Workspace "Use the project checkout" (`{"type":"root"}`) > save. Saving keeps the webhook
   token; never click rotate (the stored URL would go stale). Any later `update_scheduled_task` call
   that passes `bindToCurrentThread` resets the workspace to worktree: check it again after one.
   Test: run `morning-t3.sh` by hand (on a day whose ritual already ran or whose seat was claimed this morning, with `MM_MORNING_FORCE=1`, else it stands down) with `MM_MORNING_WAIT_UNTIL` set late while a live coordinator
   holds the seat; it passes when the new thread shows "Workspace ready", `claim --morning` prints
   `BUSY` or `REFUSED`, and the status file turns `refused`.
3. **Morning takeover** (`orchestrator.sh claim --thread <id> --morning`). Allowed by the config
   key `morningTakeover: {"allowed": true, "okBy": "<who, date>"}`: the user's standing word,
   recorded once, so nobody is asked at runtime. Without it `--morning` is refused outright. It takes
   the seat of a holder that is asleep in T3 (no live process, the sidecar names it) and whose
   transcript has not moved for `MM_STALE_SEAT_MIN` (60), read off disk (an unreadable holder keeps
   the seat). It deletes the old sidecar, keeps who it named (thread, title, report task, no URL)
   in `<seat dir>/orchestrator.t3.previous.json` for `status` and the following `t3-bind` (which
   files it as `previous` and wakes nobody), backfills the holder's wrap entry when it carries no
   closed marker and its log entry is not completed (the same append-only `backfill` as an expired
   seat), and prints the settle step: `delete_scheduled_task <its report task>`, then settle its
   thread after the ritual's settle check (step 3). A gone holder outside T3 is taken as before, plus the backfill.
   A live holder is never taken by `--morning`: the stale and expired rules apply.
4. **No wake into the night coordinator while the claim is pending.** From the POST until the
   morning thread's claim (status `posted`; every exit of `claim --morning` turns it into `claimed`
   or `refused`), at most 30 minutes, and only while the sidecar is older than the post,
   `t3-watch.py` sends nothing into the sidecar's thread: "limit over" and "other failure" go to you
   as a notify ("Limit over: restart … yourself", "A session stopped with an error"), the
   `Keepalive` retry is skipped. The Stop hook (`hooks/t3-report.sh`) does not send
   the turn text of a session started after the post into that thread; the held turn becomes a line
   in `failures.log`, which the watcher sends to you ("… did not reach the coordinator"), and the
   session is told once.
   A refused claim notifies you through `notifyCommand` and ends the hold for every other session;
   the refused morning thread itself stays held for the day (it is named in the status line), so a
   refusal never wakes the night coordinator. The daytime takeover
   ([A fresh coordinator by day](#a-fresh-coordinator-by-day)) has the same two holds off
   `revive-t3/status`, told by the post's age rather than its date.
5. **Watchdog** (`morning-t3.sh --check`, `orch-morning-watchdog.timer`, weekdays 08:15 by
   default). Quiet when the ritual window was stamped today (`<seat dir>/morning-ritual/window`,
   ritual step 7), whoever holds the seat, or when the marker was written since `morningSeatFrom` and
   the trigger did not post today (the morning thread's own claim writes the marker, so a thread that
   claimed but did not finish its ritual still alarms; a daytime takeover's claim does not count
   either, as for the trigger), or when the trigger cancelled itself or stood down
   (`skipped`) today, or still waits. Otherwise exit 1 with its cause (the ritual has not run; plus
   "no coordinator has taken the seat since 05:00", with your `morningSeatFrom`, when the marker is
   older than the cut) → the same alarm.

With [scopes](#scopes), `morningRoot` names the folder of the T3 project the morning task runs in;
its seat is the one served (required with `scopeMode: "per-root"`). Holidays are not skipped:
`systemctl --user disable --now orch-morning-t3.timer orch-morning-watchdog.timer`.

**Assumptions, not verified end to end on a live T3 server:** that the local twin of the webhook
relay URL starts the task as the relay does (proven for the report task by `t3-wake.sh`), and that
a request answered with 202 has created the thread (created, not prepared: a workspace failure
comes after the 202, see step 2). The `schedule_task` tool description states
the rest: `{"type": "webhook"}` runs once per request, `bindToCurrentThread: false` creates a fresh
top-level thread per run, and the run sees the request only through prompt placeholders.

Use this OR the [headless morning ritual](#headless-morning-ritual), not both: both act at the same
time. A machine without T3 Code keeps the headless one. The same start by day, for a waiting answer
or report: [A fresh coordinator by day](#a-fresh-coordinator-by-day).

## Follow-through

`scripts/topics.py` keeps every topic in sight until it is really finished.

- **One writer.** `topics.py entry` is the only way a topic changes: under the log's lock it
  appends the session-log entry (frozen format plus the optional lines of
  [The session log](#the-session-log); `--closed` writes the closed marker), then updates
  `<config-dir>/state/topics/<scope>.json`. The wrap writes its closing entry this way after its
  review loop; workers report READY / LIVE / blocked / a question this way. Key: `--topic`, else
  the lane dir `lane-<name>` or `~/.cache/claude/wt/<name>`, else the branch `lane/<name>`; the
  coordinator always passes `--topic`; a new `--topic` key needs `--new`, a key derived from the
  lane dir or branch creates its topic on the lane's first entry. `answer` books an answer (also a
  pathfinder answers file), `lint` lists log entries without `Topic:`, `stats` counts topics
  re-opened after their wrap.
- **The table** `<board dir>/<board name>.topics.md` (topic, thread, status/stage, waits on, since,
  next), rendered on every watcher tick with or without T3. It is its own file, linked from the
  board's head, because a key anywhere in the board counts as filed for the open-items inbox.
- **Reminders.** Inside `remindWindow`, every wait on the user (`user` or `userName`) is announced
  **once**, on the first tick after it has waited `remindAfterHours`; a question asked again
  (a new `--waits-on`) counts from then and is announced again. Up to three go inline through
  `notifyCommand`, more as one page built by `pageCommand` (a pathfinder-schema `questions.json` as
  `$1`, the link as its last stdout line). Delivered items go into the morning ritual's ledger
  (`state/morning-ritual/delivered`), so the to-do list and the reminders never repeat each other.
  New open items carry a ` · added: YYYY-MM-DD HH:MM` stamp and count from then.
- **Layout.** One fact per line, the emoji is the label: the headline with the count first (a
  sender that bolds the first line, as the Telegram ones do, makes it the bold headline), then
  `🤖` the sending machine and `🖥️` the project, then per wait `❓ <topic>: <question>` and
  `👉 <recommendation>`, `🔗` for a page link. A message is cut to 3900 chars, the rest named as
  `📎 N more in the topics table`.
- **Daily list.** On the first tick of the day: the full list of everything that waits on the user
  (announced or not), plus stale topics (`💤`, 24 h without an entry, not waiting on the user) and
  done-without-OK (`✅`), in one message.
- **Removal.** A topic leaves the table only with stage `done`, a review and an OK (`okBy`), and
  its case closed when it had one.

## Sub-agents

- **The scheme** (`middle-management:work-packages` skill): every sub-agent prompt carries a
  `Report file: <absolute path>` line. The sub-agent writes its package list there first, appends
  each package's result the moment it is done, and returns at most ten lines plus the path. A
  resumed sub-agent reads its report first and goes on at the first open package.
- **The two hooks.** `hooks/require-work-packages.sh` (PreToolUse on `Agent`) refuses a prompt
  without that line and pastes the template; `Report file: none` and `Explore` agents pass.
  `hooks/subagent-report-check.sh` (SubagentStop) holds a sub-agent once when its report file is
  missing or unchanged since its run started. `workPackagesGate: false` turns both off.
- **Resume before respawn.** A dead or stopped sub-agent keeps its transcript: `SendMessage` to its
  id continues it with its whole context, which is cheaper than a fresh agent re-reading
  everything. Wait out a usage limit before either.

## Headless morning ritual

`scripts/morning-headless.sh` runs the coordinator's morning ritual with nobody at the keyboard,
from the timer `orch-morning-ritual.timer` (weekdays 07:30, no catch-up after a reboot) that setup
step 7 installs. Every path comes from the config (`sessionLog`, `board`,
`protectedCheckouts[].root`, `notifyCommand`); state lives in `<config-dir>/state/morning-ritual/`
(`window` = epoch of the last delivered ritual, `delivered` = to-do keys already sent, `runs/`).
With [scopes](#scopes) it serves the default scope only.

1. **Empty window.** No change in the session log, the board, the open-items drops, the commits of
   any protected checkout (after a best-effort fetch) or `MM_MORNING_WATCH` since `window` → one
   short note `Nothing new since <time>, so no morning report today`, no model run, the window
   keeps its date.
2. **Probe.** `claude -p OK --max-turns 1` under `timeout` (`MM_MORNING_PROBE_SEC`, 25). A 429, a
   401 or no answer — a rate-limited login retries with backoff and simply hangs — loads
   `ANTHROPIC_API_KEY` and/or `CLAUDE_CODE_OAUTH_TOKEN` from the file `MM_MORNING_FALLBACK_ENV`
   names and probes once more. The file is read only then, never executed, its values never
   printed; it is deliberately not an `EnvironmentFile=`, which would put the key in front of the
   primary login on every run.
3. **The ritual**, `middle-management:morning-ritual` with its to-do step, under
   `--max-budget-usd` (`MM_MORNING_MAX_BUDGET_USD`, 3) and `timeout` (`MM_MORNING_TIMEOUT_MIN`,
   20), as the coordinator's unattended stand-in that reads and reports only (no board write, no
   action: steps 3-5 become report lines). Its final message is the day plan; the runner checks it
   for secret-looking strings, sends it (cut on a line boundary past 3800 bytes), records as
   delivered only the to-do keys the sent text carries, and stamps the window. The probe uses the
   same model. Model and permission mode: `MM_MORNING_MODEL`, `MM_MORNING_PERMISSION_MODE` (unset =
   the CLI's defaults; the report needs no tool, the ritual's reads such as git and `open-items.py`
   need your settings' allow rules or a mode, since nothing can be approved unattended). A unit
   `CLAUDE_CONFIG_DIR` equal to `~/.claude` is not passed on to `claude`, which would otherwise read
   `~/.claude/.claude.json` instead of your `~/.claude.json`.
4. **Failure** → exit 1 with a cause file `<config-dir>/state/unit-failure-alarm/<unit>.cause`,
   in words: the headline `No morning report today: <cause>` (usage limit, login refused, too
   long, spending cap, or the cause itself), what still works, what to do with the one command on
   its own line, and the raw cause as a last `Detail:` line. The unit's
   `OnFailure=unit-failure-alarm@%n.service` sends that instead of the journal tail.

**Porting a site-local runner.** A machine that already runs its own headless ritual (a wrapper
around `claude -p` with hard-coded paths and its own sender) moves onto this one mechanically:

| What the old runner had | Where it goes |
|---|---|
| its board path, session log, the repos it fetched | config keys `board`, `sessionLog`, `protectedCheckouts[].root` |
| its own sender (a Telegram `curl`, a bot script) | config key `notifyCommand` (message as `$1` and on stdin); its token stays in the env file that command sources |
| an API key or a second account's token for bad mornings | a mode-600 file of `ANTHROPIC_API_KEY=…` / `CLAUDE_CODE_OAUTH_TOKEN=…` lines (`claude setup-token` of the second account), named by `Environment=MM_MORNING_FALLBACK_ENV=` in the unit |
| its budget, `--model`, `--permission-mode`, extra inputs, force/dry switch | `MM_MORNING_MAX_BUDGET_USD`, `MM_MORNING_MODEL`, `MM_MORNING_PERMISSION_MODE`, `MM_MORNING_WATCH`, `MM_MORNING_FORCE=1` |
| unit `ExecStart=<old script> …` | `ExecStart=<config-dir>/middle-management-morning/morning-headless.sh`, no arguments |
| unit `TimeoutStartSec=` sized for a hang | `MM_MORNING_TIMEOUT_MIN` + 10 minutes (the template's 30): the run stops itself first, with its cause; add 1 minute per protected checkout beyond a few (each fetch may take that long) |
| — | new: `Environment=MM_MORNING_UNIT=%n`, `Environment=CLAUDE_CONFIG_DIR=…`, an `Environment=PATH=` that finds `claude`, `git`, `jq`, `python3`, `timeout` |
| `OnFailure=` | `unit-failure-alarm@%n.service`, the plugin's alarm (switch to it if the old unit used a site alarm: only the plugin's reads the cause file) |
| the timer's `OnCalendar=` | unchanged |
| its pre-gather step, proxy wrap + seat release + poke of the old coordinator, a watchdog unit, a journal-dump alarm, a runs log | dropped: the skill gathers, `claim` takes an expired seat and backfills its wrap, the cause file replaces the dump |

Re-running setup step 7 writes exactly these unit lines; the old unit and its timer are disabled
by hand (`systemctl --user disable --now <old>.timer`) once the new one has delivered a morning.

## Optional prompt hooks

Two UserPromptSubmit hooks, registered by the plugin and silent until switched on in the config.

- **`replyTimestamp: true`** (`hooks/reply-timestamp.sh`): every user message gets one line of
  context, `Your reply starts literally with: [HH:MM] (copy it, never compute or estimate it; local
  time of this message: …; a wrap recap starts with [DD.MM.YYYY HH:MM])`. With many parallel
  sessions the prefix shows when a reply was written and how long something has been lying. Pair it
  with a line in your house rules ("start every reply with the prefix the hook gives").
- **`intentCheck: true`** (`hooks/intent-check.sh`): a prompt of 25+ characters that contains a
  work-order verb gets a three-line reminder: state the goal behind the wording, name the
  operations it implies that the words left out (read next to write, delete next to create, list,
  live updates, migration, the other environment), ask one question when wording and goal diverge.
  `intentCheckVerbs` (a case-insensitive extended regex) replaces the built-in English and German
  verb list. Injected system turns are skipped.

A machine that already runs its own copies of these hooks from `settings.json` removes those
entries when it switches the keys on, or both fire.

## Guard canary

`scripts/guard-canary.sh` (`mm-guard-canary.timer`, hourly; setup step 9) exits 1 with one cause
line, which the failure alarm sends, when a precondition of "the guards are live" breaks: the
config is missing or invalid (the checkout guard then fails open), the plugin is not enabled or
its `installPath` is gone, its `hooks.json` does not register the role, staging and checkout hooks,
the same hooks are also wired in `settings.json`, or a direct deny probe (no model) does not deny.
Once a day, from `MM_CANARY_E2E_HOUR` (9), a headless `claude -p` must attempt a blocked Write in
the first protected checkout and a blocked blanket staging in a throwaway repo, and get the
plugin's own deny text back. The prompt says that the denial IS the expected result (a small model
otherwise refuses to try a blocked command), and a run without the tool call is retried once on
the next model of `MM_CANARY_MODELS` ("haiku sonnet"). A probe file that got written is moved to
`<config-dir>/state/guard-canary/leftovers/` and alarms. Streams stay a week in that state dir.

## Morning ritual: the local fill file

The `morning-ritual` skill has CUSTOMIZE steps: where your team talks, which repos and branch
pairs to check, how the board block looks, how the day plan reaches the phone. Their answers live
in one optional file, `<config-dir>/morning-ritual.local.md`, so the skill itself ships unchanged
and an update never overwrites them. The skill reads it before step 1 (the coordinator, the
headless run and the T3 morning thread alike). Format:

```markdown
# Morning ritual: local fill (<machine>)

## Step 1: Messages delta
- Slack: token from the file named in <path> (variable SLACK_BOT_TOKEN, never printed);
  channels C0123 (#team), C0456 (#ops); thread replies for every watched thread in <path>.

## Step 2: Repo state
- fetch /abs/repo-a, /abs/repo-b; promotion check: origin/alpha is an ancestor of origin/dev.

## Step 4: Board
- block sections in this order: Waits on the user (numbered, link in the line), Day plan, ...

## Step 7: Day plan
- language, channel (a voice-note skill, a links message), length.

## Extra steps
### After step 5: Phone channel
- the inbound poller unit must be active; restart it once, say so in the day plan.

## Never
- never post into #team from the ritual.
```

`## Step <n>` sections fill step n (any title after the number), `### After step <n>:` entries
run right after step n, `## Never` adds limits. The file only adds: a line that contradicts a rule
of the skill loses, and the day plan names it. No secret values in it, only the names and paths of
the files that hold them. No file = the skill's defaults.

## Starting a project from the templates

`plugins/middle-management/templates/docs/` holds the minimum a project needs before its first
wrap: a `CLAUDE.md` and a `docs/` skeleton (`architecture.md`, `lessons.md`, README conventions
for `runbooks/` and `handoffs/`, and `handoffs/lane-brief.md`, the brief the coordinator copies
for each new lane). Copy what you want into a new repository and fill it in — they are a
starting point, not a framework. Two files sit beside them in `templates/` because they are not
per project: `session-log.md`, the skeleton for the machine-wide log above, and `pr-gate.md`,
the checklist a lane copies beside its PR body (review-loop step 7) and the one template read at
runtime: the optional PR gate hook counts its boxes.

## Contributing and releases

1. **Branch and pull request.** Every change goes on a branch and into a pull request against
   `main`. `main` is protected: a pull request is required, no force push, no deletion, admins
   included. Never push `main`, never merge your own pull request.
2. **Bump and log.** A pull request that touches `plugins/middle-management/` raises `version` in
   `plugins/middle-management/.claude-plugin/plugin.json` and adds a CHANGELOG entry. The version is
   what every host compares, so the same version means no rollout. A change to a unit template gets
   a line in that entry that starts with `Re-run setup step N`.
3. **Review and merge.** Reviewing and merging is up to the repository's maintainer; the plugin
   ships no reviewer of its own.
4. **Rollout.** Per host, in the user settings (`~/.claude/settings.json`):

   ```json
   "extraKnownMarketplaces": {
     "dr-bopp": {
       "source": { "source": "github", "repo": "manus-org/claude-middle-management" },
       "autoUpdate": true
     }
   }
   ```

   An interactive session then fetches a new version in the background after its first message,
   and the next launch loads it (or `/reload-plugins`): a merge is active on a host from the
   **second** session start after it. Headless runs (`claude -p`) never update; a host that only
   runs those updates with
   `claude plugin marketplace update dr-bopp && claude plugin update middle-management@dr-bopp`.
5. **Copies.** The first session start on the new version refreshes the script copies the timers run
   (`hooks/refresh-copies.sh`, see [Install](#install)). No unit is restarted, no running session is touched; a
   release that changed a unit template still needs its "re-run setup step N".

**A centrally maintained stock (optional).** Shared infrastructure, tools and skills may be
maintained centrally by a maintainer. With `centralMaintainer` in the config, a session whose
change belongs in one of its `repos` pushes a branch there (never `main` itself) and opens a pull
request from it, with
`--reviewer <reviewer>` when that is set, names the maintainer in the pull request's text, and fixes
what the maintainer finds; it never merges that pull request itself. Without the key the plugin
says nothing about it.

## Failure policy (loud, not silent)

If `jq` is missing, the session registry is absent, the config file is invalid, or an
override marker was left behind, the role hook says so **on every message** — the
plugin never degrades silently. While the config is invalid, the worktree guard and
`/wt` are disarmed (announced) and the staging guard is forced ON.

## Honesty notes

- `t3-settle.py` judges "idle" from T3's thread list. For a sub-agent child, the 120 s quiet check is the only
  guard when its parent is not in the list, or when the parent's run just finished and T3 has not yet listed the
  child; a sub-agent inside one tool call longer than 120 s can then be settled. What T3 does with a settle sent
  to a working sub-agent is untested.
- The worktree guard is a **guardrail, not a security boundary**: it intercepts the
  Edit/Write tools, not Bash-side writes (`sed -i`, redirects, `git checkout`).
- The staging guard's escape hatch: only when your user explicitly allows a direct
  main-checkout edit in the session, the deny message names an override marker;
  delete the marker right after — the role hook nags while it exists.
- Hooks change only when the plugin updates, and auto-update is **off by default** for a
  third-party marketplace like `dr-bopp`: switch it on per host (`autoUpdate: true`, see
  [Contributing and releases](#contributing-and-releases)) or update by hand. A running session
  keeps the version it started with; the new one loads at the next launch or `/reload-plugins`.
  With auto-update on, a merged `main` runs on every host at its next session start.
- Command names `/wt`, `/orchestrator` are short and generic; collision behavior with
  same-named commands from other plugins is untested.
- Uninstall (`/plugin uninstall middle-management`) removes the plugin but NOT your data:
  `<config-dir>/middle-management.json` and `<config-dir>/state/{orchestrator,allow-main-checkout-edits}`
  stay; delete them by hand if you want a clean slate. The heartbeat, if installed, keeps
  running from its copy — disarm and uninstall it per the skill.
- The heartbeat's units point at a COPY under `<config-dir>/middle-management-heartbeat/`
  (the plugin cache path is versioned and would go stale on the next update); the refresh hook
  renews that copy at the first session start after an update. `last-tick` under
  `<config-dir>/state/orch-heartbeat/` older than 15 minutes means the timer is not running.
- The lane reaper decides from `wt list` alone. The `pr` column reads `-` whenever there is no
  pull-request information to be had (no `gh`, no GitHub remote, `gh` never logged in), and
  only a gh that was supposed to answer and failed reads `error`, which alarms. Without that
  column a lane is cleaned up when its branch is an ancestor of the base or, after a squash
  merge, every file it changed has the same content on the base. A squash-merged lane whose
  files the base changed again afterwards reads unpushed and is listed instead — the safe half
  of that trade; remove it yourself once you have checked nothing is lost. The reaper never kills a process by pid, and its
  units point at a COPY under `<config-dir>/middle-management-reaper/`, which the refresh hook
  renews after a plugin update.
- **There is no idle rule.** Deciding that a lane is idle means reading request lines out of
  its server's log, and the plugin cannot know what those look like; a unit nobody uses is
  caught by `reaperMaxHours` instead — later, but without guessing.
- No lock around `wt`'s own verbs and no free-memory check before starting a unit (the master
  this was extracted from has both): two `run` calls racing each other can exceed `maxUnits`,
  which `MemoryMax` per unit bounds anyway. The unit count is machine-wide — every
  `wt-*.service` on the user's systemd counts, including ones another tool started.
- The long-runner hook is a stripper, not a shell parser. It matches in command position only
  (so `echo "bun test"` is left alone) and its blind spots are listed in its own header; a dev
  server started outside any lane is not rewritten, because there is no lane to name the unit
  after.
- The heartbeat's alarm is the proven half; the poke is a cheap bet — a socket write is
  known to re-trigger an idle session, not yet known to revive one whose turn died.

## Requirements

- Claude Code recent enough to have the session registry (`<config-dir>/sessions/`)
  and cross-session peer messaging — the substrate the roles ride on.
- `jq`, `bash`, `python3`, GNU `date` (`date -d`), POSIX `ps`/`kill`. Linux tested; macOS
  expected-compatible but untested; Windows via WSL. `python3` is not heartbeat-only: it runs
  `peer-state.py`, which the coordinator's role text points at and which
  `/orchestrator claim` needs to judge a stale seat, and it resolves [scopes](#scopes) once a
  `scopes` key exists. GNU `date` is what `/wt <name> hold
  <topic> <hours>` and the lane reaper do their timestamp and age math with — they refuse
  rather than answer wrongly where `date` is not GNU (macOS: `brew install coreutils`, then
  `gdate` on `PATH` as `date`); `/wt list` degrades its date columns to `-` instead, and
  clearing a hold (`hold <topic> 0`) formats nothing and works either way. `/wt run`,
  `/wt stop`, `/wt cap`, the long-runner hook and the
  reaper need a systemd user manager and refuse where there is none; `gh` is optional and only
  fills the `pr` column of `/wt list`.
- For the heartbeat additionally: Linux with a systemd user manager
  (`loginctl enable-linger`). macOS launchd is not supported.
- For the T3 mode additionally: T3 Code 0.1.0 or newer (the protocol-2 read and the provider-log
  names the thread lookup uses are T3 internals; both fail soft after a T3 update: thread
  `unknown`, one "T3 watcher paused: it no longer understands T3 Code" notify a day), `curl`, and
  for the watcher a systemd user manager.
- For a private marketplace repo: working git credentials for the host on every
  installing machine (`/plugin marketplace add` clones over git).

## Recommended settings (your user-scope `settings.json` — the plugin never writes it)

- `"env": { "CLAUDE_CODE_RETRY_WATCHDOG": "1" }` — long-running coordinator and worker
  sessions keep retrying on API overload (429/529) instead of giving up after ten
  attempts. Sessions started before the change keep the old behaviour until restarted.
- `"remoteControlAtStartup": false` — with many sessions on one machine, only the
  coordinator should be reachable remotely; `claim` reminds it to turn Remote Control on
  in its tab, and a fresh coordinator starts as `claude --rc -n orchestrator`.

## Why this exists

Many parallel sessions on one machine kept messaging each other crosswise, turning
the human into a context courier, committing each other's files, and editing a shared
checkout underneath a running dev server. The fix that stuck: one coordinator session
with the only pen for the board, per-topic worktrees with one branch and one small PR
per lane, and surgical staging. This plugin is that setup, made portable.

## License

Public domain ([Unlicense](https://unlicense.org)) — do whatever you want with it.
