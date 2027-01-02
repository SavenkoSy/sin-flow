# QA check after the merge — when the profile sets `qa.check: on` or `manual`

Read by `skills/exec/SKILL.md` after the ledger line `Plan <id>: merged <sha>`, when the key is `on`. Exec follows
§ Hand-off from exec and runs § Order only when that section says so. Read by `skills/qa/SKILL.md` for each item
that it takes, when the key is `on` or `manual`. That skill gives the `<id>`, the `<sha>`, the PR url and the ledger
of each item. With the key absent, nothing here runs.

## Hand-off from exec

With `qa.check: on`, a new session runs the check. Exec does not run § Order in its own session, because each of
its turns reads the full context of the exec session again.

One QA session of a repo checks all its merged PRs that are live, as one set.

1. `sin-flow-qa wait <key> <id> <sha> <PR url>`. A `JOINED:` line → a QA session of this repo runs and takes this PR
   next. Ledger `QA: joined`, one line to the user, and steps 2 to 5 do not run.
2. `sin-flow-handoff --cwd CHECKOUT --name qa-<key> --prompt "/sin-flow:qa <key>"`.
3. `opened: …` → ledger `QA: tab qa-<key>`. The last message of exec to the user says that the QA check runs in
   the tab `qa-<key>`. Exec runs no step of § Order.
4. `paste into a new terminal tab …` → ledger `QA: waiting`, and give the user the printed command in one line.
5. A non-zero exit, or `continue in this session: …` → no session took over. Run `sin-flow-qa done <key> <id>`.
   Ledger `QA: in this session, <the exit code or the printed line>`. Then follow § Order in this session.

A fix plan with `qa-of:` goes through the same five steps after its merge.

Six agents do the work, one role each: `sin-flow:qa-scope`, `sin-flow:qa-designer`, `sin-flow:qa-executor-api`,
`sin-flow:qa-executor-ui`, `sin-flow:qa-triage`, `sin-flow:qa-validator`. The grid role of each is its name without
`sin-flow:`. Name the grid model and the effort on each dispatch. `sin-flow-qa` decides each format, each tier and the verdict. This session decides none
of them and edits no QA file by hand. Exit 2 of `sin-flow-qa` is a usage or format error: paste its lines and stop.
Run the commands of one step in one Bash call, and add the ledger line of the step in that call.

No QA agent gets the plan path, a brief path or the ledger path. Each dispatch carries `QA`, the round `<k>`, the
profile key and the paths that its step names.

## Names

- `ROOT`: the `qa-of:` of the plan header, or the id of this plan when the header has none.
- `QA`: the absolute path `~/.claude/sin-flow/work/<key>/<ROOT>/qa`. Each round uses this one folder. Only in round 1,
  when `QA/scope.md` names another PR, move that folder to `<ROOT>/qa-pr<that PR number>` first.
- `<k>`: the `qa-round:` of the plan header plus 1, or 1 when the header has none.
- `CHECKOUT`: this checkout. When the merge removed it, the `repo.path` of the profile.
- `PROFILE`: the line that `sin-flow-profile <key> dir` prints. `MAP`: the line of `sin-flow-map path <key>`, when it exits 0.

## Order

1. **Live.** `mkdir -p QA`, then `sin-flow-qa live <key> <sha> CHECKOUT > QA/live.txt`. Exit 4 → ledger `QA r<k>: not deployed`, one
   line to the user with the `NOT DEPLOYED` reason, stop. No test runs. After a `LIVE` line, run
   `sin-flow-qa ready <key> CHECKOUT`. `NOT READY` → give the user its line at once (a VPN, a sign-in), and go on
   with steps 2 and 3, which need no test environment. Without `measure.preflight` the command checks each source on
   its own. `READY` with a line `off: <source>: <reason>` for a source that fails is not a stop.
2. **Scope, round 1 only.** Save three files. `QA/ticket.md` is the text of the unit in the header `ticket:`, read
   from the tracker as text (a GitHub issue → `sin-flow-gh issue view <n> --json title,body --jq '.title + "\n\n" + .body'`), and from nothing else.
   When it holds no criterion for this PR (a parent feature), append the `What` lines of the PR body. With
   `ticket: none` it is the request that the header `source:` lines name, word for word.
   `sin-flow-qa diff QA <sha> <the PR: url of the ledger> CHECKOUT` writes `QA/diff.patch` and `QA/files.txt`. Then
   run `sin-flow-qa surface QA`. Exit 5 → **nothing to check**: the PR changes only tests, docs or CI. Run
   `sin-flow-qa nothing <key> <id> <sha> <PR url>`, ledger `QA r<k>: nothing to check, <the line>`, one line to the user,
   and the item ends with no agent. Exit 0 → dispatch
   `qa-scope` with `CHECKOUT`, `PROFILE` and `MAP`. Run `sin-flow-qa scope QA`. A `SCOPE` problem line → one more
   dispatch with the lines. Run `sin-flow-qa size QA <key>` and ledger its line.
3. **Conditions, round 1 only.** Run `sin-flow-qa decisions QA <work folder of the plan>`, with one folder for each PR of a
   set. It copies the decisions, the rulings and the boundaries of the plan and the ledger to `QA/decisions.md`.
   Dispatch `qa-designer` with `MAP`, `QA/decisions.md` and the path of `qa-risk.md`: a locked decision wins over
   the ticket text. A row that rests on a decision has the oracle `ruling`, and its `quote` comes from that file. Run
   `sin-flow-qa conditions QA`, with the `MAP` path as the second value when `MAP` exists. The script compares the
   `quote` of each row with its oracle. Exit 5 is a file with no row and a reason in `QA/no-conditions.txt` →
   **nothing to check**, as in step 2, with the reason of that line. A failure → one more dispatch with the script
   lines. A second failure → ledger the lines, tell the user, stop. A file with no row and no reason is a failure.
4. **Run.** `mkdir -p QA/r<k>`. A row with `run` `yes` and the surface `api` or `db` → run `sin-flow-qa ready <key>
   CHECKOUT` again. Exit 4 → ledger `QA r<k>: not ready`, one line to the user with its reason, stop. Ledger each `off:` line and
   put it in each dispatch of this step, with this rule: a condition that needs a source that is off is `blocked` with the note
   `environment: <source> is off, <reason>`, and each other condition runs. Each dispatch of steps 4 and 5 names one shared
   folder in the scratchpad of this session for copies of big data. Dispatch
   `qa-executor-api` and `qa-executor-ui` in one message, each only when its surface has a row with `run` `yes`. More than 20 rows of one surface → parts of 20 rows or fewer, one
   dispatch for each with its ids and a part number `<p>`, and rows that change the same record stay in one part. The API server is `qa.api_server`, then `ui.after_merge`, then `ui.server`.
   The UI server is `ui.after_merge`, then `ui.server`. The UI dispatch carries the path of `visual-check.md` and the
   values of `ui.env_file`, `ui.signin`, `ui.signin_ready`, `ui.roles`, `ui.console_allow` and `qa.http_allow` that
   the profile has.
   Round 2 and round 3 run only a part of the rows. Run `sin-flow-qa decisions QA <work folder of the fix plan>` (what
   the user accepted between the rounds is then a ruling), `sin-flow-qa diff QA/r<k> <sha> <the PR: url of the ledger>
   CHECKOUT`, then `sin-flow-qa rerun QA <k>`. Each `RERUN` line names a surface and the row ids of
   its dispatch: the rows that did not pass, and the rows whose `source` the fix changed. A surface with no line
   gets no dispatch. The verdict keeps each `pass` and each `ruled` row of the round before.
5. **Failures.** Run `sin-flow-qa bugs QA <k>`. A `TRIAGE` line → dispatch `qa-triage` with `PROFILE`, then run the
   command again. Dispatch one `qa-validator` for each `VALIDATE` line, all in one message. `SKIP` and `BUGS none`
   are browser lines alone, and they get no agent.
6. **Verdict.** `sin-flow-qa verdict QA <k> <key> <id> <PR url>`. Ledger its first line as `QA r<k>: <line>`.
7. **Gap round: round 1 only, one time, only when the size line is `GAP yes`.** The profile key `qa.gap: off`
   gives the size line `GAP off`, and this step does not run. Dispatch `qa-designer` with
   `mode: gap` and, in the same message, with `mode: siblings B<n>` for each reproduced bug. Run
   `sin-flow-qa conditions QA`. Run steps 4 to 6 a second time with the new row ids in each dispatch. Each agent
   adds its rows to the files of the round. The steps below act on the last verdict.
8. **Map.** `MAP` exists → dispatch `qa-scope` with `mode: close`, `MAP` and `CHECKOUT`.
9. **PASS** (exit 0) → one line to the user, with each `ruled` row. **PARTIAL** (exit 3) → first, when the
   network was down (each call to several hosts failed), or a blocked row with no result has a note that names no
   search for its input (a `not reproduced` row has a result and stays as it is, and a row whose source is still off
   in a new `sin-flow-qa ready` stays blocked), run `sin-flow-qa rerun QA <k> blocked` and dispatch the executor of each `RERUN` line one time with its
   ids. Then do steps 5 and 6 again, one time. Then one line with each reason still blocked and each `GUARD` line
   of `QA/r<k>/verdict.md`. A `noted` row is a browser line that is not a bug. It does not make a round PARTIAL.
10. **FAIL** (exit 1) in round 1 or 2 → a fix PR at once, also in a sensitive path: exec marks that PR, and the
    approval waits on the PR. A bug that an open plan already holds gets no second plan: name that plan to the user.
    Write no comment and no `Reopened` status. Write the plan
    `~/.claude/sin-flow/work/<key>/<ROOT>-qa<k>/plan.md` as `skills/ingest/reference/exits.md` § Exit `hotfix` says:
    the header of this plan with `exit: hotfix`, a new `branch:`, `qa-of: <ROOT>` and `qa-round: <k>`, then its one
    block. `## Tasks` names each `QA/r<k>/bugs/B<n>.md` as the case to reproduce. `## Boundaries` says: keep
    `QA/conditions.tsv` as it is. Make its own worktree with the `sin-flow-worktree` call of `exits.md`, because this
    checkout stays with the QA session. Hand it off at once with the command of
    `skills/exec/reference/handoff.md` of the exec skill and `--cwd <that path>`. This hand-off is allowed. After its `opened:` line, with
    `tracker.write.status: on`, move the ticket to `In progress` as `exits.md` § Board status says. Then one line
    to the user with the bugs and each `GUARD` line.
11. **FAIL in round 3** → no third fix. Ledger `QA: stopped after two fix rounds`. Tell the user which bugs stay
    open, and each `GUARD` line.

A `GUARD` line means that a fix round made a condition weaker. It is a finding, and the user gets it in each case.

## The lines for the user

These rules apply to each line that § Order gives the user, in exec and in the QA session.

- Write in the chat language and in plain words. The user did not read the conditions file.
- The first line is `<id> · <PR url>`. The second line says what the PR changes for a user of the product, and
  the result: no bug, the number of bugs, or the number of conditions that did not run. A reader who did not open
  the PR understands it.
- Each bug gets one line: what a user of the product does, and what the check found. Conditions that did not run for
  one reason share one line: how many, what they cover, and the reason.
- A condition with the note `not reproduced` ran: it failed one time, and the second check did not see the failure.
  Say that, and do not count it with the conditions that did not run.
- Name each item by what a user of the product sees. Keep the condition id, the bug id, the tier count, the word `GUARD` and the `file:line` in the files. The first line of the
  verdict goes to the ledger only.
- A `GUARD` line becomes one sentence: a fix made this condition weaker. Name the condition in plain words.
- The last line says what the user must decide or do. When there is nothing, it says that.
- An item gets eight lines or fewer. A set starts with `<set> · <n> PRs` and has one more line for each PR: its url, what
  it changes for a user of the product, and its result from the `PR:` lines of the verdict. When a bug stays open, one more line gives the path of `verdict.md`.
