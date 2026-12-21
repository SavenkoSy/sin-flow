# Plan Steps 6, 8 and 10 — the mirror, the disposition and the hand-off

## Mirror

**Mirror.** The local `plan.md` is the truth. `sin-flow-profile <key> mirror` prints the route.
`off` → no mirror. A script path and a `ticket:` other than `none` → `sin-flow-mirror plan.md > mirror.md`, then `<script> put <ticket> mirror.md`,
and `<script> add <ticket> <file>` for each new evidence file from its own `sin-flow-mirror` copy, in one piece
(`skills/setup/reference/user-scripts.md`). `github`: one comment on the issue, created once and edited in place
(`gh api -X PATCH repos/<slug>/issues/comments/<id> -F body=@mirror.md`).
`sin-flow-mirror --comment plan.md >
mirror.md` writes its first line `<!-- sin-flow:plan <id> -->` itself. The comment to edit has that
same first line. Else a comment with the first line `<!-- sin-flow:plan -->` and the same second line as `mirror.md`.
Else create one. Take only a `sin-flow:plan` comment of this plan. Over 60 000 bytes → `sin-flow-mirror --comment plan.md
<dir>` writes and prints `<dir>/plan-mirror-<n>.md`: part 1 goes where `mirror.md` goes, each next part is the comment
with its own first line `<!-- sin-flow:plan <id> part <n> -->`, edited in place the same way. The script does the split. Each new evidence file → one
`sin-flow-gh issue comment --body-file`, from its own `sin-flow-mirror` copy without `--comment`. The script strips every local path.
`sin-flow-gh issue comment` fails with a `GraphQL:` error → post the same file once through REST:
`gh api repos/<slug>/issues/<N>/comments -F body=@<file>`.
A multi-ticket plan goes to every ticket's issue.

## Step 8 — Disposition the no-code tickets, now

**Do it** — only when the tracker is GitHub issues and not in upstream mode — there the disposition is the unit's row in the plan. Per no-code ticket:

- **comment the evidence** — the measurement verbatim, the mechanism, an executable re-verify, and
  any by-design behaviour that looks like a bug. Unproven reason it no longer reproduces → say it is
  unproven and list the candidates. Write each comment as a neutral record of the measurement.
- with `tracker.board` and `tracker.write.status: on`: if verified fixed or verified not-reproducible,
  move Status to the board's QA column by name, one command per ticket with literal values:
  `sin-flow-gh project item-edit <number> --owner <owner> --url <issue url> --field Status --value <QA column>`.
  `tracker.board` is `<owner>#<number>`. The column name, and the field and option ids for a `gh` older
  than 2.97 (no `--field`), are in `~/.claude/sin-flow/profiles/<key>/board/rules.md`. The Bash shell can
  be zsh, which does not split an unquoted `$var`: pass each id or ticket pair as a literal value.
  Every other no-code verdict (a person or a product decision blocks it, the fix is in another repo
  or an environment value, the behaviour is by design): move Status back to `claims[<n>].from` in
  `~/.claude/sin-flow/profiles/<key>/board/state.json`, else to the first entry of `scope.statuses`.
  With `tracker.write.assign: on` or `own`, also set the assignees back to `claims[<n>].was`. A person blocks it:
  also write an `ingest-miss:` line. In each case, name the blocker and what unblocks it. A switch that is off or absent: no board write, and the
  plan row says `board: not written (switch off)`.

A local tracker: the disposition is the unit's row in the plan (`no code — <why>`).

## Step 10 — Hand off to sin-flow:exec and end the turn

The coding stage starts **immediately** — no "shall I start?". **The launch is the last write to the
plan file.** A later change goes into the file, and one line tells the user to pass it to the running exec.

**An old ledger.** `work/<key>/<id>/progress.md` that already holds `Plan <id>: shipped` or `Plan <id>: blocked` is
the ledger of an earlier plan in this folder. Before the launch, `mv` it to `progress-<YYYYMMDD-HHMM>.md`.

**The model grid sets the model and the effort of `sin-flow:exec`**, whatever this session's model is. `<level>` is the
highest `builder:` of the plan, in the order cheap, mid, hard, strong:

```
sin-flow-handoff --cwd <worktree> --name exec-<id> --level <level> \
  --goal 'work/<key>/<id>/progress.md has "Plan <id>: shipped <PR-URL>", or "Plan <id>: blocked", or "handoff written".' \
  sin-flow:exec <absolute plan path>
```

**Read the output and the exit code.** `opened: …` — relay it: exec runs in a new tab, and that tab is the only exec of this plan.
`paste into a new terminal tab …` — no tab: relay the printed command in one line.
`continue in this session: …` — the user chose one session: invoke `sin-flow:exec` with that path here.
Non-zero — nothing started: `1` bad path, `2` bad option or `handoff:` setting, any other code is the
launcher's own (the command is printed after it) → give the user the exact command in one line and end the turn.
Diagnose a subprocess from `git status`, `git branch` and the child transcript, because its log can be empty.

This stage writes no auto-memory: what the next run needs is in the plan and its evidence. A tool,
script, hook or hand-off that fails and needs a workaround is a flow defect: in the same turn run
`sin-flow-inbox add plan "<exact error>; <workaround>" "<file:line or ->"`.
