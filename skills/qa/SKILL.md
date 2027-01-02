---
name: qa
description: 'QA stage of the flow, for any repo whose flow profile sets `qa.check` to `on` or `manual`. Runs the QA check after the merge in its own session, when the user starts it or when exec hands it off. It takes the waiting list, the rows with the named ids, or a merged PR by its url. All merged PRs that are live get one check together. It runs the check on the test environment with the six QA agents, opens a fix plan for a bug, and ends in a short report in plain words. Must run inside the product repo. Use when invoked as "/sin-flow:qa [key] [<id>... | <PR url>... | all]", or when the user says "run the QA check", "check what waits for QA", "QA this PR".'
argument-hint: "[key] [<id>... | <PR url>... | all]"
---

# sin-flow:qa — the QA check, started by the user

```
/sin-flow:qa [key] [<id>... | <PR url>... | all]
```

Chat with the user in the `chat_language` option (`sin-flow-profile user chat_language`), or in the language the user writes in when it is absent. Headings and fixed phrases defined here are rendered in that language. Files, commits, PRs and issues are always English.

**The user complains about the flow, repeats a word or orders a change of the flow** → in the same turn run `sin-flow-inbox owner qa <short name of the pain>`, with `--order` for an order. It takes the message itself. Say its `chat:` line, then repair.

`CHECK=${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/qa-check.md` is the one definition of the QA check. This skill
selects the items and gives each item its values.

A flaw of the flow (a tool, script, hook or rule of this plugin fails, or a different rule of the user conflicts
with this skill) goes to the inbox in the same turn: `sin-flow-inbox add qa "<exact error or the two rules>; <what
you did>"`. Then go on. The inbox row is the only route for a change to the plugin, a profile or memory.

**Cloud session.** `CLAUDE_CODE_REMOTE` is `true` and the `handoff` option is `cloud` → read
`${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/cloud.md` first and follow it. In each other session, skip this line.

**Under a coordinator.** The brief of this session names a front and a unit → read `${CLAUDE_PLUGIN_ROOT}/skills/coordinator/reference/worker.md` first and follow it. In each other session, skip this line.

## Where it runs

Inside the checkout of the product repo. `git rev-parse --show-toplevel` must succeed. If it does not, say in one
line which repo the check needs and stop.

`KEY` is the first argument when `sin-flow-profile <argument> dir` exits 0. Otherwise it is the line that
`sin-flow-profile key` prints. No profile → one line that names `/sin-flow:setup`, stop.

`sin-flow-profile <KEY> get qa.check` must print `on` or `manual`. With any other result, say in one line that the
profile key `qa.check: on` or `qa.check: manual` turns on the QA check, and stop.

## Items

A PR url that no row of `sin-flow-qa waiting <KEY>` holds: read `sin-flow-gh pr view <url> --json
number,state,title,body,mergeCommit,closingIssuesReferences`. Not `MERGED` → the final message says `not merged`. `MERGED` →
`sin-flow-qa wait <KEY> pr-<number> <mergeCommit.oid> <url>`, and its id is `pr-<number>`.

Then run `sin-flow-qa set <KEY> <this checkout> [all | <id>...]` in the background, because it waits for the deployment.
It takes 8 rows or fewer, the newest first, and prints:

- `SET <set> <QA folder>`, then one `PR <url> <id>` line for each PR: one item. All its PRs get one scope, one design
  and one run.
- `ITEM <id> <sha> <PR url>`: one item. It is a single row, a fix round, or a row that `hold` kept.
- `NOTHING`, `NOT LIVE`, `HELD` or `NOT WAITING`: no item, one line in the final message. `NOTHING` removed its row. A
  `HELD` row waits for an input and runs only by its id or with `all`.
- `SET none`: nothing is left. Write the final message.

After the last item, run it again with no id. A PR that merged during the run is then the next item.

## Each item, one after the other

Give the names of `CHECK` these values. Then run § Order of `CHECK` for the item, from step 1 to its last step.

- **A set**: `ROOT` is `<set>` and the round is 1. The script wrote `QA/live.txt`, `QA/diff.patch` and `QA/files.txt`, thus
  step 1 starts at `ready` and step 2 at `QA/ticket.md`. That file holds the ticket of each PR below a line `# PR <number>`.
  In steps 2, 3 and 6, `<id>` is `<set>`, and `<sha>` and `<PR url>` are `set`.
- **A row that `hold` kept** (its fifth column in the waiting list is a number) keeps its scope and its conditions: run step 1, then
  `sin-flow-qa rerun QA <k> blocked`, then step 4 with the ids of its `RERUN` lines, and go on from step 5.
- **The plan** is `~/.claude/sin-flow/work/<KEY>/<id>/plan.md`. Read only the header lines `ticket:`, `source:`,
  `qa-of:` and `qa-round:`.
- **A PR with no plan**: the ticket is the first issue of `closingIssuesReferences`, else the first `Closes #<n>`,
  `Fixes #<n>` or `Resolves #<n>` of the PR body (a workflow that reopens the issue empties that list), read from the
  tracker. When the PR names no issue, its ticket is the title and the body of the PR, word for word.
- **`CHECKOUT`** is this checkout. **The ledger** is `progress.md` beside the plan, made when it is absent.
- **What waits for the merge**: after step 6 of `CHECK`, run each open item of `## After the merge` in the ledger of each id of
  the item, one time, and write its result beside it. With `ui.sweep` in the profile, run § After the merge of
  `skills/exec/reference/visual-check.md` one time for a set. A red item is a bug of the item.
- **The model and the effort** of each dispatch are the two words that
  `sin-flow-profile model <role> CHECKOUT` prints. An effort of `-` means: pass no effort.

A `stop` in `CHECK` stops the item, not this session. Go to the next item.

| result of the item | what to do with its row |
|---|---|
| a stop in step 1, 3 or 4, or exit 2 of `sin-flow-qa` | keep the row |
| nothing to check (exit 5 in step 2 or 3) | the command of step 2 removed it |
| `PARTIAL` where a `P0` row, or each row, of `verdict.md` is `blocked` with a note that names a missing input or an environment fault | `sin-flow-qa hold <KEY> <id>`. Exit 1 means it removed the row after the third blocked round |
| `PASS` or another `PARTIAL` | `sin-flow-qa done <KEY> <id>` |
| `FAIL` in round 1 or 2 | step 10 of `CHECK` to its end, then `sin-flow-qa done <KEY> <id>` |
| `FAIL` where an open plan already holds each bug | name that plan. A row that waits for an input or a permission → `sin-flow-qa hold <KEY> <id>`, else `sin-flow-qa done <KEY> <id>` |
| `FAIL` in round 3 | step 11 of `CHECK`, then `sin-flow-qa done <KEY> <id>` |

For a set, `<id>` is `<set>`: `done` removes the row of each PR, and `hold` keeps the set as one row.

A note that names a missing input or an environment fault is `environment: <reason>` (also a source that
`sin-flow-qa ready` prints as `off:`), `not run`, or a note of the
executor that names an absent account, record or state, or a failed network call. Other notes, for example
`no evidence` or `not reproduced`, do not change in a new round. Thus `sin-flow-qa done` removes such a row.

For a set or a PR with no plan, step 10 has no header to copy. Write the header lines that
`${CLAUDE_PLUGIN_ROOT}/skills/ingest/reference/exits.md` shows: `profile:`, `repo:` and `base:` from the profile,
`exit: hotfix`, `status: ready-for-dev`, a new `branch:`, `source: <PR url>`, `ticket:` as the issue of the PR that
has the bug or `none`, `qa-of: <ROOT>` and `qa-round: 1`.

## Final message

One block for each item, in the order of the run. A row that got no verdict gets this one line:

```
<id> · <PR url> · <what the PR changes, in plain words> · <not deployed yet | waits for an input | nothing to check | not in the waiting list | not merged | stopped>: <the reason, and "the row stays" when it does>
```

An item that got a verdict has no such line. It gets the lines that `CHECK` § The lines for the user defines, and
nothing else. A `FAIL` item also names the tab of the fix plan. An item that `sin-flow-qa hold` removed also gets the
line `<id> · <PR url> · blocked in 3 rounds, removed from the waiting list`.
