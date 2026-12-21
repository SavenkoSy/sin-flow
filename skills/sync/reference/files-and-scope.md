# sin-flow:sync — files and scope

## Files

Everything lives outside any repo, so a sync never shows up in a project's `git status`.

```
${CLAUDE_PLUGIN_ROOT}/skills/sync/
  SKILL.md                    the chat side. Thin on purpose.
  reference/board-pass.md     the agent's playbook: every mechanical step, boundaries, templates
  reference/board-pass-new.md     new mode and publish mode of the playbook
  reference/board-pass-briefs.md  step 4 of the playbook, the ticket briefs
  reference/board-pass-page.md    steps 6 to 9 of the playbook, the light, the page, the publish, the checks
  reference/board-pass-take.md    release mode, take mode and the TAKE DIGEST of the playbook
  reference/take-batch.md     steps 5 and 6, take a batch
  reference/follow-ups.md     answers to follow-up questions
  reference/files-and-scope.md  this file
  reference/triage-rules.md   the light vocabulary, the priority order, the two checks
  reference/fetch-board.sh    paginated board fetch → normalized JSON on stdout; takes the key
  reference/adapter-contract.md  the contract for a local tracker adapter: commands, ticket shape
~/.claude/sin-flow/profiles/<key>/board/
  state.json                  board state only — repo, base and measurement are profile facts
  rules.md                    the board's batch table, classification keys, Status field ids
  board-triage.html           the published page
  classification.json         the judgment per issue. Irreplaceable. Authoritative for the light.
  tickets.md                  one short brief per in-scope ticket. Your drill-down.
  digest.md                   the agent's last hand-back, verbatim. Survives a compaction.
  runs.log                    one appended line per pass
```

## Scope

**No milestone filter.** Every open issue on the board is in scope; each row carries its milestone
so the split stays *visible*. `tracker.skip_milestones` filters the batch proposal only. The page keeps every milestone.

**The status filter must not widen beyond `scope.statuses` in `board/state.json`.** Statuses that
mean someone is holding the ticket — QA, In progress, In review, Blocked — are out on every board:
the page answers *"what can I pick up next"*, not *"what is the team holding"*. `Reopened` stays
filtered to the user (`scope.assigneeFilter`): someone else's regression is not the user's to
re-fix. If `tracker.write.status` is off, a claimed ticket stays in scope and shows in the
`Claimed` group. A claimed ticket that leaves scope and comes back, for example as a reopen after
QA, loses its claim and goes back to its own group.
Movement belongs in the chat report only. A status outside `scope.statuses` appears
nowhere: not in the digest, the table, `Movement`, `Decisions needed` or a follow-up answer.
