---
name: qa
description: 'QA stage of the flow, for any repo whose flow profile sets `qa.check` to `on` or `manual`. Runs the QA check after the merge in its own session, when the user starts it or when exec hands it off. It takes each merged plan of the waiting list, the rows with the named ids, or a merged PR by its url, also when no plan of the flow made that PR. It checks each item on the test environment with the six QA agents, opens a fix plan for a bug, and ends in a short report in plain words. Must run inside the product repo. Use when invoked as "/sin-flow:qa [key] [<id>... | <PR url>... | all]", or when the user says "run the QA check", "check what waits for QA", "QA this PR".'
argument-hint: "[key] [<id>... | <PR url>... | all]"
---

# sin-flow:qa — the QA check, started by the user

```
/sin-flow:qa [key] [<id>... | <PR url>... | all]
```

Chat with the user in the `chat_language` option (`sin-flow-profile user chat_language`), or in the language the user writes in when it is absent. Headings and fixed phrases defined here are rendered in that language. Files, commits, PRs and issues are always English.

`CHECK=${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/qa-check.md` is the one definition of the QA check. This skill
selects the items and gives each item its values. It does not hold a second copy of the Order.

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

`sin-flow-qa waiting <KEY>` prints the waiting list. Each row has four columns: the id, the merge SHA, the PR url
and the date. A fifth column, when present, is the count of blocked rounds that `sin-flow-qa hold` keeps. An item
with that column and a `QA/r<k>/verdict.md` keeps its scope and its conditions: run step 1 of § Order, then
`sin-flow-qa rerun QA <k> blocked`, then step 4 with the ids of its `RERUN` lines, and go on from step 5.

- **No argument, or `all`**: each row of the list. No row → say that no plan waits for the QA check, and stop.
- **An id**: the row with that id. No such row → the final message names the id with `not in the waiting list`.
- **A PR url**: the row with that PR url, when the list has one. Otherwise run
  `sin-flow-gh pr view <url> --json number,state,title,body,mergeCommit,closingIssuesReferences`. A `state` that is not
  `MERGED` → the final message names the PR with `not merged`, and no check runs. The id is `pr-<number>`. The
  merge SHA is `mergeCommit.oid`.

## Each item, one after the other

Give the names of `CHECK` these values. Then run § Order of `CHECK` for the item, from step 1 to its last step.

- **The plan** is `~/.claude/sin-flow/work/<KEY>/<id>/plan.md`. Read only the header lines `ticket:`, `source:`,
  `qa-of:` and `qa-round:`, and the `## Decisions` sections that step 3 copies. Read no other part of the plan. No QA
  agent gets the plan path.
- **An item with no plan** (a PR url that no row holds): `ROOT` is `pr-<number>` and the round is 1. The ticket is
  the first issue of `closingIssuesReferences`, else the first `Closes #<n>`, `Fixes #<n>` or `Resolves #<n>` of the
  PR body (a workflow that reopens the issue empties that list), read from the tracker. When the PR names no issue,
  `QA/ticket.md` is the title and the body of the PR, word for word.
- **`<sha>` and the PR url** are the values of the row. Step 2 reads the diff of this PR url.
- **`CHECKOUT`** is this checkout.
- **The ledger** is `~/.claude/sin-flow/work/<KEY>/<id>/progress.md`. Add each ledger line to its end. Make the
  file when it is absent.
- **The model and the effort** of each dispatch are the two words that
  `sin-flow-profile model <role> CHECKOUT` prints. An effort of `-` means: pass no effort.

A `stop` in `CHECK` stops the item, not this session. Go to the next item.

| result of the item | what to do with its row |
|---|---|
| `NOT DEPLOYED` (step 1, exit 4) | keep the row |
| a stop in step 3 or 4, or exit 2 of `sin-flow-qa` | keep the row |
| nothing to check (exit 5 in step 2 or 3) | `sin-flow-qa done <KEY> <id>` |
| `PARTIAL` where a `P0` row, or each row, of `verdict.md` is `blocked` with a note that names a missing input or an environment fault | `sin-flow-qa hold <KEY> <id>`. Exit 1 means it removed the row after the third blocked round |
| `PASS` or another `PARTIAL` | `sin-flow-qa done <KEY> <id>` |
| `FAIL` in round 1 or 2 | step 10 of `CHECK` to its end, then `sin-flow-qa done <KEY> <id>` |
| `FAIL` in round 3 | step 11 of `CHECK`, then `sin-flow-qa done <KEY> <id>` |

The fix plan of step 10 keeps `qa-of: <ROOT>` and `qa-round: <k>`. Exec merges the fix PR and puts it in the
waiting list with `sin-flow-qa wait`. The next `/sin-flow:qa` takes that row as round `<k>` plus 1, thus the limit
of two fix rounds holds. With `qa.check: manual`, the user starts that `/sin-flow:qa`. With `qa.check: on`, exec
opens it in a new tab `qa-<id>` after the merge, as § Hand-off from exec of `CHECK` says.

A note that names a missing input or an environment fault is `environment: <reason>` (also a source that
`sin-flow-qa ready` prints as `off:`), `not run`, or a note of the
executor that names an absent account, record or state, or a failed network call. Other notes, for example
`no evidence` or `not reproduced`, do not change in a new round. Thus `sin-flow-qa done` removes such a row.

For an item with no plan, step 10 has no header to copy. Write the header lines that
`${CLAUDE_PLUGIN_ROOT}/skills/ingest/reference/exits.md` shows: `profile:`, `repo:` and `base:` from the profile,
`exit: hotfix`, `status: ready-for-dev`, a new `branch:`, `source: <PR url>`, `ticket:` as the issue that the PR
closes or `none`, `qa-of: pr-<number>` and `qa-round: 1`.

## Final message

One block for each item, in the order of the run. An item that got no verdict gets this one line:

```
<id> · <PR url> · <what the PR changes, in plain words> · <NOT DEPLOYED: <reason>, the row stays | NOT READY: <reason>, the row stays | nothing to check: <only tests, docs or CI, or the reason of step 3> | not in the waiting list | not merged | stopped: <reason>, the row stays>
```

An item that got a verdict has no such line. It gets the lines that `CHECK` § The lines for the user defines, and
nothing else. A `FAIL` item also names the tab of the fix plan. An item that `sin-flow-qa hold` removed also gets the
line `<id> · <PR url> · blocked in 3 rounds, removed from the waiting list`.
