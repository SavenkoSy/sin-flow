# QA check after the merge — when the profile sets `qa.check: on` or `manual`

Read by `skills/exec/SKILL.md` after the ledger line `Plan <id>: merged <sha>`, when the key is `on`. Read by
`skills/qa/SKILL.md` for each item that it takes, when the key is `on` or `manual`. That skill gives the `<id>`, the
`<sha>`, the PR url and the ledger of each item. With the key absent, nothing here runs.

Six agents do the work, one role each: `sin-flow:qa-scope`, `sin-flow:qa-designer`, `sin-flow:qa-executor-api`,
`sin-flow:qa-executor-ui`, `sin-flow:qa-triage`, `sin-flow:qa-validator`. The grid role of each is the name of the agent
(`qa-scope`, `qa-designer`, `qa-executor-api`, `qa-executor-ui`, `qa-triage`, `qa-validator`). Name the grid model and
the effort on each dispatch. `sin-flow-qa` decides each format, each tier and the verdict. This session decides none
of them and edits no QA file by hand. Exit 2 of `sin-flow-qa` is a usage or format error: paste its lines and stop.

No QA agent gets the plan path, a brief path or the ledger path. Each dispatch carries `QA`, the round `<k>`, the
profile key and the paths that its step names.

## Names

- `ROOT`: the `qa-of:` of the plan header, or the id of this plan when the header has none.
- `QA`: the absolute path `~/.claude/sin-flow/work/<key>/<ROOT>/qa`. Each round uses this one folder.
- `<k>`: the `qa-round:` of the plan header plus 1, or 1 when the header has none.
- `CHECKOUT`: this checkout. When the merge removed it, the `repo.path` of the profile.
- `PROFILE`: the line that `sin-flow-profile <key> dir` prints. `MAP`: the line of `sin-flow-map path <key>`, when it exits 0.

## Order

1. **Live.** `mkdir -p QA`, then `sin-flow-qa live <key> <sha> CHECKOUT > QA/live.txt`. Exit 4 → ledger `QA r<k>: not deployed`, one
   line to the user with the `NOT DEPLOYED` reason, stop. No test runs.
2. **Scope, round 1 only.** Save three files. `QA/ticket.md` is the text of the unit in the header `ticket:`, read
   from the tracker (a GitHub issue → `gh issue view <n> --json title,body`), never from the plan text. With
   `ticket: none` it is the request that the header `source:` lines name, word for word. `QA/diff.patch` is
   `gh pr diff <the PR: url of the ledger>`. `QA/files.txt` is the same command with `--name-only`. Dispatch
   `qa-scope` with `CHECKOUT`, `PROFILE` and `MAP`. Run `sin-flow-qa scope QA`. A `SCOPE` problem line → one more
   dispatch with the lines. Run `sin-flow-qa size QA <key>` and ledger its line.
3. **Conditions, round 1 only.** Dispatch `qa-designer` with `MAP` and the path of `qa-risk.md`. Run
   `sin-flow-qa conditions QA`. A failure → one more dispatch with the script lines. A second failure → ledger the
   lines, tell the user, stop.
4. **Run.** `mkdir -p QA/r<k>`. Dispatch `qa-executor-api` and `qa-executor-ui` in one message, each only when its
   surface has a row with `run` `yes`. The API server is `qa.api_server`, then `ui.after_merge`, then `ui.server`.
   The UI server is `ui.after_merge`, then `ui.server`. The UI dispatch carries the path of `visual-check.md` and the
   values of `ui.console_allow` and `qa.http_allow` when the profile has them.
5. **Failures.** A `fail` row in a results file → dispatch `qa-triage` with `PROFILE`. Then dispatch one
   `qa-validator` for each `B<n>` of `triage.tsv`, all in one message.
6. **Verdict.** `sin-flow-qa verdict QA <k> <key> <id> <PR url>`. Ledger its first line as `QA r<k>: <line>`.
7. **Gap round: round 1 only, one time, only when the size line is `GAP yes`.** Dispatch `qa-designer` with
   `mode: gap`. Then, for each reproduced bug, dispatch it with `mode: siblings B<n>`, one after the other. Run
   `sin-flow-qa conditions QA`. Run steps 4 to 6 a second time with the new row ids in each dispatch. Each agent
   adds its rows to the files of the round. The steps below act on the last verdict.
8. **Map.** `MAP` exists → dispatch `qa-scope` with `mode: close`, `MAP` and `CHECKOUT`.
9. **PASS** (exit 0) → one line to the user, with each `ruled` row. **PARTIAL** (exit 3) → first, for each row
   blocked by a missing input (an account, a record, a state on the test environment), dispatch its executor once
   with the ask to find that input through the profile's sources and run the row, then steps 5 and 6 again. Then one line
   with each reason still blocked and each `GUARD` line of `QA/r<k>/verdict.md`.
10. **FAIL** (exit 1) in round 1 or 2 → a fix PR at once. Write no comment and no `Reopened` status. Write the plan
    `~/.claude/sin-flow/work/<key>/<ROOT>-qa<k>/plan.md` as `skills/ingest/reference/exits.md` § Exit `hotfix` says:
    the header of this plan with `exit: hotfix`, a new `branch:`, `qa-of: <ROOT>` and `qa-round: <k>`, then its one
    block. `## Tasks` names each `QA/r<k>/bugs/B<n>.md` as the case to reproduce. `## Boundaries` says: never change
    `QA/conditions.tsv`. Open it as § After the merge of `visual-check.md` opens its fix: the § Hand-off command of
    the exec skill with `--cwd CHECKOUT`. This hand-off is allowed. After its `opened:` line, with
    `tracker.write.status: on`, move the ticket to `In progress` as `exits.md` § Board status says. Then one line
    to the user with the bugs and each `GUARD` line.
11. **FAIL in round 3** → no third fix. Ledger `QA: stopped after two fix rounds`. Tell the user which bugs stay
    open, with each `bugs/B<n>.md` path and each `GUARD` line.

A `GUARD` line means that a fix round made a condition weaker. It is a finding, and the user gets it in each case.
