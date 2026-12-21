# sin-flow:sync — steps 5 and 6: take a batch

## 5. Dispatch take mode

```
Agent(subagent_type: "sin-flow:board", model: "<model>", effort: "<effort>", description: "Take <batch> on <key>",
      prompt: "key: <key>\nmode: take <batch name>\ntickets: <numbers, when the user narrowed the batch>\n
               resolved: <line>\nwrites: light=<on|off> assign=<on|off|own> status=<on|off>\ngroup_by: <mode>\nskip_milestones: <list | none>\n\n
               Run the take pass in ${CLAUDE_PLUGIN_ROOT}/skills/sync/reference/board-pass.md and return
               the TAKE DIGEST template, nothing else.")
```

The agent runs board-pass steps 11 to 13 (`board-pass-take.md`). It does not launch anything.

Report: tickets taken, **every teammate displaced by name and ticket**, and with `assign=own` every ticket left out
because a teammate holds it.

## 6. Run `sin-flow:ingest` on the batch, in this session

Phase 2 does not end with a question. The user already chose the batch. "Shall I ingest it now?" is
a stop the user did not ask for. Answer every part of the user's current message first.

Invoke the skill in this session, with the taken tickets as its sources:

```
Skill(skill: "sin-flow:ingest", args: "<key> <prefix><n> <prefix><n> …")
```

From here `sin-flow:ingest` runs as written. It reads and measures each ticket, asks only the
questions it asks anyway, makes the worktree, writes the seed and hands off to `sin-flow:plan`. Let it
run every step itself, in the tab of this session.

**Several batches.** When the user takes more than one batch at once, or asks to split the work over two accounts,
the split is part of the take. The user says "take" once for all batches, and this session runs every command itself. Dispatch
one take pass for the tickets of every batch. Run the `Skill` call above on the first batch only. Open
each other batch in its own worktree, on the account the user names for it. The analysts of another
batch start in the session of that batch:

```
sin-flow-worktree --repo <repo.path> --name <id>-<slug> --branch <branch> --base origin/<base>
FLOW_CONFIG_DIR=<other config dir> sin-flow-handoff --cwd <worktree path> --name ingest-<id> \
  sin-flow:ingest "<key> <prefix><n> <prefix><n> …"
```

`<id>`, `<slug>` and `<branch>` follow `sin-flow:ingest` (`skills/ingest/reference/key-and-ids.md`,
`skills/ingest/reference/exits.md` § Worktree). Set the `<id>` of every batch in one pass, before the first hand-off. The first `batch-<M>` id takes
`<M>` by the ingest rule, and each next one takes the next number: `<M+1>`, `<M+2>` and so on. The other config dir is the one the user names. When the user names none, drop the
`FLOW_CONFIG_DIR=` prefix: the batch opens on the account of this session. Open each other batch in its own worktree.

**`CTX GUARD` in a tool result before the invocation:** finish the in-flight dispatch. Then say in one line
that the talk continues in a new session: `/sin-flow:ingest <key> <tickets>` for a batch already taken, else
`/sin-flow:sync <key>` (`board/digest.md` and `tickets.md` carry it). Stop.
