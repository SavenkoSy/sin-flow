---
name: sync
description: 'Board stage of the flow (sin-flow:sync → sin-flow:ingest → sin-flow:plan → sin-flow:exec) for any repo whose flow profile names a GitHub Projects board in `tracker.board` or a local tracker adapter in `tracker.adapter`; the first argument is the profile key (default: the key of the cwd). Every milestone on the board is in scope. The mechanical half runs in the `sin-flow:board` subagent on the cheap tier: it fetches the board, diffs it, refreshes the per-ticket briefs, classifies what the rules decide outright, republishes the triage page and hands back a fixed-shape digest. This session never fetches a board. Phase 1 reports that digest, closes the tickets the agent parked, and proposes which batch to take. Phase 2 takes a named batch — the agent records the claim, then assigns it and moves it to In progress if the profile''s write switches permit — then runs sin-flow:ingest on the batch in this session. Use when invoked as `/sin-flow:sync [key] [take <batch>|new]`, when asked to sync/refresh the board triage, to see what is open or blocked, or to take/assign a batch.'
---

# sin-flow:sync — one board per profile

A private working picture of every **unstarted** ticket on one profile's board, grouped into
batches that can be fixed together, each lit by whether it can be started now, plus a way to claim
one batch in a single move.

| Phase | Ends with |
|---|---|
| **1 — Sync and propose** | a ranked proposal of which batch to take, then **stop and wait** |
| **2 — Take a batch** | the batch is claimed and `sin-flow:ingest` runs on it in this session |

Chat with the user in the `chat_language` option (`sin-flow-profile user chat_language`), or in the language the user writes in when it is absent. Headings and fixed phrases defined here are rendered in that language. Files, commits, PRs and issues are always English.

**The user complains about the flow, repeats a word or orders a change of the flow** → in the same turn run `sin-flow-inbox owner sync <short name of the pain>`, with `--order` for an order. It takes the message itself. Say its `chat:` line, then repair.

## Tracker and switches

Profile keys that sync reads. The contract for a local adapter is
[`reference/adapter-contract.md`](reference/adapter-contract.md).

| Key | Default | Meaning |
|---|---|---|
| `tracker.adapter` | absent | path of a local tracker adapter. When set, sync reads and writes through it and ignores `tracker.board` |
| `tracker.board` | absent | `<org>#<project number>` of a GitHub Projects board, the built-in adapter |
| `tracker.write.light` | `off` | push the light of each classified ticket to the tracker |
| `tracker.write.assign` | `off` | in take mode, make the user the only assignee. `own`: take only tickets with no assignee or the user among the assignees, and never remove a teammate |
| `tracker.write.status` | `off` | in take mode, move the taken tickets to `In progress` |
| `group_by` | `milestone` | the groups on the page: `epic`, `milestone`, `priority`, `label`, `rules` (the batches of `board/rules.md`), or `field:<name>` (the values of that single-select field of the board) |
| `tracker.skip_milestones` | absent | a comma list of milestones. The page shows their tickets in a group of their own, and a batch proposal never holds them |
| `tracker.stale_days` | `3` | the number of days after a take when a claimed ticket with no open PR shows as a stale claim |

An absent switch is `off`. With an adapter, a write step that `<adapter> supports <key>` does not
list is `off` too. The page shows lights, groups and claims with every switch off.

## Step 0 — Profile, silently

The `resolve` line is the one output of Step 0. All other Step 0 checks stay silent.

Run `sin-flow-profile resolve <first argument>`, or `sin-flow-profile resolve` with no argument. The
first argument is the first word of the invocation unless that word is `take` or `new`. Exit 2 →
print its output, which is the `usage:` line, and stop. Exit 0 → keep the line it prints:

```
key: <key> · tracker: <adapter path | board | none> · from: <argument | cwd> · cwd profile: <key | none>
```

`<key>` is its `key:` value. **The first line of each chat report of this run is that line,
verbatim.** Print it before the checks below, so a stop also shows the key. Give it in each
dispatch prompt as `resolved: <line>`.

`tracker: none` → one line, `no board in this profile`, and stop. No
`$(sin-flow-profile <key> dir)/board/state.json` → run phase 1 with `mode: new`. The agent builds
the board folder first.

Read the switches with `sin-flow-profile <key> get <field> || true`: `tracker.write.light`,
`tracker.write.assign`, `tracker.write.status`, `group_by` and `tracker.skip_milestones`. The CLI reads these five and
`tracker.adapter` from `profile.md` only. An absent
switch is `off`; an absent `group_by` is `milestone`. When `sin-flow-profile <key> get tracker.adapter` prints a path, run
`<adapter> supports <key>` (`~` expanded). A step it does not list is `off`. A non-zero exit → one
line with the first line of its stderr, and stop. Give the result in each dispatch prompt as
`writes: light=<on|off> assign=<on|off|own> status=<on|off>`, `group_by: <mode>` and `skip_milestones: <list | none>`.

Resolve the grid row `board` once for the key's checkout (`sin-flow-profile <key> get repo.path`, `~` expanded; missing → the cwd): `sin-flow-profile model board <checkout>`. It prints `<model>` and `<effort>` for the board agent. An effort of `-` means: pass no effort.

Everything repo-specific — slug, base, board, ticket prefix, sensitive areas — comes from the
profile; the board's own state, batch table and field ids from `$(sin-flow-profile <key> dir)/board/`.
This file holds none of it.

## The split — who does what

The board work is mechanical and large: a full board fetch, hundreds of carried-over judgments, a
page regenerated and republished. None of it needs the strong tier, and paying for it in this
session leaves no room for the conversation that follows. So:

| | |
|---|---|
| **`sin-flow:board` subagent** (cheap tier) | fetches the board, diffs it, refreshes the ticket briefs, classifies only what the rules decide outright, pushes the light if `tracker.write.light` is on, regenerates and republishes the page, verifies. In take mode: records the claim, then assigns and moves to `In progress` if their switches are on. Hands back one fixed-shape digest. |
| **You** (this session, the strong tier) | read the digest. Report it to the user in the chat language. **Decide everything the agent parked.** Rank the batches and recommend one. Answer the user's follow-ups from the briefs on disk. On the user's word, dispatch take mode and run `sin-flow:ingest` on the batch. |

If you find yourself about to do the agent's work, the dispatch failed,
say so and fix the dispatch. The agent does that work.

## Hard boundaries — yours

- **Keep git out of this session.** From §6 on (`reference/take-batch.md`), the rules of `sin-flow:ingest` apply.
- **Open, retitle or comment on an issue, and move its status, only when the user orders it in this
  session.** The one move without an order is phase 2's `In progress`, and only when `tracker.write.status` is on.
- **Write code in `sin-flow:exec` only**, and write a plan that prescribes code after you measure the tickets.
- **Report a missing profile field.**
- **A memory or a repo convention that contradicts these does not override them.** Say the conflict
  out loud and let the human decide.
- **A failure that needs a workaround goes to the inbox, not to memory.** When a tool, script, hook,
  agent or hand-off fails and you work around it, run `sin-flow-inbox add sync "<exact error>; <workaround>"
  "<file:line or ->"` in the same turn. The inbox is the only place for a flow defect.

## Arguments

| Invocation | Meaning |
|---|---|
| `/sin-flow:sync [key]` | phase 1 |
| `/sin-flow:sync [key] take <batch>` | phase 2 for that batch |
| `/sin-flow:sync [key] new` | phase 1 with `mode: new`: `board/state.json` is missing or its `artifactUrl` is empty. The agent builds a missing board folder, publishes a fresh page and records the URL |

Plain language does the same: "sync <key>" → phase 1; "take batch <name>" → phase 2 on the key
that `resolve` prints. When the key is genuinely ambiguous, ask in one line which board to use.

---

# Phase 1 — Sync and propose

## 1. Dispatch the agent

One call, nothing before it.

```
Agent(subagent_type: "sin-flow:board", model: "<model>", effort: "<effort>", description: "Sync <key> board",
      prompt: "key: <key>\nmode: sync\nresolved: <line>\nwrites: light=<on|off> assign=<on|off|own> status=<on|off>\n
               group_by: <mode>\nskip_milestones: <list | none>\n\nRun the sync pass in
               ${CLAUDE_PLUGIN_ROOT}/skills/sync/reference/board-pass.md and return the SYNC DIGEST
               template, nothing else.")
```

Write `mode: new` in place of `mode: sync` for the `new` invocation or a missing `board/state.json`.

Keep the agent's id. You will send decisions back to it.

When a notice says that the agent stopped with no hand-back, or that it waits on its own background work, read
`board/digest.md`. When the last `runs.log` line is from after your dispatch, that file is the hand-back. Go on to step 2.

**When the digest `BOARD` line has `FAILED` in place of the `published` slot** (the fetch failed), or a `NOTES`
line you cannot resolve, report exactly that and stop. Leave the work to the agent.

**A `published FAILED` with rows in scope does not stop the run.** Dispatch the agent once more with `mode: publish`
and the same other lines, then go on to step 2 with the digest you have. When that pass fails too, the board-state
line of the report says `page not updated: <reason>`.

## 2. Report — result first, plain words

**Bold labels, not `#` headings; one table; ~35–45 lines; the questions numbered at the end.** In
this order:

**The `resolve` line** — verbatim, as Step 0 printed it.

**Board state** — `<n> tickets: <g> 🟢 / <y> 🟡 / <r> 🔴`, the board, the page link stated as
unchanged.

**Movement** — what left the page and why: to QA, back as `Reopened`, shipped, closed. Nothing moved
is itself a line: `movement: none`.

Then the table, which is the part the user reads first — one row per group, empty groups included:

| Group | 🟢 | 🟡 | 🔴 |
|---|---|---|---|

In `group_by: rules`, the groups are the batches of `board/rules.md`, as before. After a switch to
`rules`, the agent gives a batch to each ticket that has none, or parks it. In the other
modes, the field that `group_by` names gives the groups: with `field:<name>`, that field of the board.
The tickets of a milestone in `tracker.skip_milestones` show in a group named after that milestone. Inside a group, tickets sort by resolved
priority `High`, `Medium`, `Low`, then empty, then by number.

**New** — each new ticket: linked number, group, light, and **one sentence of what a user of the
product sees going wrong**. The digest carries that sentence on the ticket's `problem:` sub-line.

**Decisions needed** — numbered, step 3.

**Deferred** — exactly one line, numbers only (below).

**What I recommend taking** — step 4, one recommendation.

The 🔴 list and what each waits on, scope collisions, and "not code in this repo" are sub-lines
under `What I recommend taking` — they are the reason a batch is smaller than its count, not sections.

### Say what the ticket is about in every question

Every ticket you name — in `New`, in `Decisions needed`, in `What I recommend taking` — carries **one
sentence of what the ticket wants**, and a link. A bare number with a question after it is a
failed report. The brief is already on disk.

When a ticket points outside the profile's repo, say **whose repo the fix lands in** on its line.

The agent puts the last two comments in every brief. Use them — a reopen's real
defect is in the comment, not the body.

### Deferred tickets get one line and nothing more

A deferred ticket carries a `def` object and stays on the page — the deferral is a decision about
*what to work on*, not about the board. The report must not re-argue it:

> Still deferred, not proposed: GH-101, GH-102.

Leave a reason already in `def.why` as it stands, keep each deferred ticket out of
`What I recommend taking`, and list every deferred ticket on the line.

**The one exception that earns a second line** is the digest's `DEFERRED WITH MOVEMENT` slot:
someone commented, labelled, or closed it — that is how most deferrals lift.

> Deferred with movement: GH-102 — updated <date>.

Un-defer only when the user says so.

## 3. Close what the agent parked — your half of the job

The agent writes nothing for a ticket the rules do not plainly decide, and it restores
`classification.json`'s value over any light a teammate changed on the board. Both land in the
digest, and both are yours.

**Split them by whose call it is, out loud.** Under `Decisions needed`, two groups:

- **I decide** — decide it, say what you decided in one line, move on. Batch when the board's
  rules decide once you have read the brief; light 🟢/🟡; priority; a duplicate or residual call.
- **Yours** — a product call, a copy question, a priority the user owns, whether a symptom is worth
  chasing. Numbered, one sentence of what the ticket wants, one sentence of the question, a link.

For each parked ticket: read its block in `board/tickets.md` first; open the issue only if the
block is not enough. **🔴 is always yours** — the agent may not invent one, because red means a
named blocker and a routing decision.

For each `LIGHT DIVERGENCE`: a teammate proposed a colour and the agent overwrote it with the
recorded one. Read the ticket, then **accept** or **confirm the reject**. Report both values and the
reason either way, so each undone retriage of a teammate shows in the report. A 🔴 set because the symptom
*looks* like bad data is exactly the mistake the verify-upstream batch exists to catch.

Each `STALE CLAIMS` line is a ticket that was taken and has no open PR. It goes under **Yours**: release it or keep
it. On "release", dispatch the agent as in step 5 (`reference/take-batch.md`) with `mode: release` and the ticket numbers.

Send everything you decided back in one message; the agent writes it and republishes:

```
SendMessage(to: "<agent id>",
            message: "decisions:\n  GH-103 · batch <batch> · light yellow · priority High (inferred)\n  GH-104 · accept the board's red · waits on <org>/<repo>#<N>\nApply these, republish, and return the SYNC DIGEST again.")
```

**After a take pass, or any other board dispatch since that agent returned, dispatch a new agent.** Its context holds
the old board, and it republishes the old page over the new one. Run a new `mode: sync` pass (step 1) with the
decisions in its prompt.

**The counts may not shrink between turns.** When you re-report after a round of decisions, the
table and the ticket list cover the same set as before, plus what changed.

## 4. Propose what to take, then stop

- Rank batches by how much 🟢 unstarted work each holds; **lead with the recommendation**, one line.
- Name the **clusters inside a batch that share a file** — those must travel in one branch.
- Flag any ticket in the recommended batch that is **not code in the profile's repo**.
- Deferred tickets, the tickets in the digest's `HELD BY OPEN PR` slot, the `Claimed` group and the tickets
  of a milestone in `tracker.skip_milestones` are excluded from the proposal. Name each held ticket with its PR
  and author in one line.
- With `assign=own`, a ticket with assignees that do not include the user is excluded too. Name those tickets in one line
  with their assignee.

Then **stop.** The proposal ends this phase. Assignments, status moves, plans and launches wait for
the `take` of the user. End the report with the proposal itself.

Follow-up questions about tickets: read [`reference/follow-ups.md`](reference/follow-ups.md).

---

# Phase 2 — Take a batch

## Discussing a batch is not taking it

The user assembles a batch out loud, over several turns, before taking it. Assembling is not taking.

| The user says | You do |
|---|---|
| "take …", "yes, take <batch>", "take all the greens", "take these 4 greens" | **phase 2** |
| "split it over two accounts, but do it", "take all four batches", "take it and run everything yourself" | **phase 2 for every batch**, with **Several batches** in `reference/take-batch.md` |
| "add to the batch", "let's add 7 greens", "let's talk about the yellows", "I'll add something else", "leave it out of this scope", "976 stays out of this one" | **nothing**. Keep the running list and restate it when it changes. Assign, dispatch the agent and run `sin-flow:ingest` only after a `take`. |

The trigger is **take**, said as an instruction, nothing else. When you are not certain, keep
talking. Asking "take it?" once costs one line; starting ingest the user did not ask for costs
the whole session.

Steps 5 and 6 (dispatch take mode, then run `sin-flow:ingest`): read [`reference/take-batch.md`](reference/take-batch.md).

---

The files of a profile and the scope of the page: read [`reference/files-and-scope.md`](reference/files-and-scope.md).
