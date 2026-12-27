---
name: exec
description: Exec stage of the flow (ingest → plan → exec) for any repo with a flow profile. Executes an approved plan from ~/.claude/sin-flow/work/<key>/<id>/plan.md with subagents — the plan diffed against its GitHub issue first, implementers in waves, a model and an effort named on every dispatch, a coverage audit per unit, one final review through the review pipeline, a visual check when the profile asks for one, every gate and git step through the `sin-flow:shipper` agent — then opens the PR without asking. A team repo gets the post-PR loop; a solo repo waits for the user's go-ahead to merge. Ends in the one final message defined here. Use when invoked as `/sin-flow:exec <plan path>` or handed a plan to execute.
---

# sin-flow:exec — execute the plan, ship one PR

Execute the plan at the path given. No path → one line, stop. Repo facts — base, gates, branch and commit shape,
tracker, UI check, who merges — come from the profile only.

Chat with the user in the `chat_language` option (`sin-flow-profile user chat_language`), or in the language the user
writes in when it is absent. Headings and fixed phrases defined here are rendered in that language. Files, commits,
PRs and issues are always English.

**The user complains about the flow, repeats a word or orders a change of the flow** → in the same turn run `sin-flow-inbox owner exec <short name of the pain>`, with `--order` for an order. It takes the message itself. Say its `chat:` line, then repair.

**Cloud session.** `CLAUDE_CODE_REMOTE` is `true` and the `handoff` option is `cloud` → read
`${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/cloud.md` first and follow it. In each other session, skip this line.

**Under a coordinator.** The brief of this session names a front and a unit → read `${CLAUDE_PLUGIN_ROOT}/skills/coordinator/reference/worker.md` first and follow it. In each other session, skip this line.

## Inputs

- **Plan**: `~/.claude/sin-flow/work/<key>/<id>/plan.md`. `<key>` and `<id>` are its two parent folders. The plan's
  folder is the **workspace**: `progress.md` (the ledger), `briefs/`, `evidence/`, `pr-body.md`, `gate-*.log`,
  `final-review*/`, `playwright/`, `qa/`. Nothing of it is ever written inside the repo.
- **Profile**: `sin-flow-profile validate` first, silently. A failure is handled as `/sin-flow:setup` says (no profile
  → run its onboarding here and continue; `gh` not logged in → one line with the fix, stop; a gate that cannot run →
  stop before the first wave with the fix). Then read the profile once: `sin-flow-profile <key> get <group.key>` for
  keys, the `## Inferred`, `## Run`, `## Never` sections for prose. An agent gets only the section it needs, pasted
  into its brief.
- **User preferences**: the plugin options, read with `sin-flow-profile user <key>` (chat language, branch prefix,
  hand-off launcher, reviews folder); unset → the defaults in the plugin's `userConfig`.

## Models — name a model AND an effort on every dispatch

The grid is the only source. `sin-flow-profile model <role> [level] <checkout>` prints both, for example
`sonnet high`. Before the first dispatch, run it once for each row below and write the results to the ledger. Pass
the first word as `model` and the second as `effort`; `-` means pass no effort. The main session keeps its model:
switching it breaks the prompt cache. An omitted model inherits this session's.

| Dispatch | Agent | Grid role | Level |
|---|---|---|---|
| Implementer | `sin-flow:implementer` | `implementer` | `builder:` from the plan's verdicts row |
| Implementer, a return block that does not parse | `sin-flow:implementer` | `implementer` | the unit's |
| Implementer, fix round 2 and fix round 3 | `sin-flow:implementer` | `implementer` | `fix-2`, `fix-3` |
| Fix dispatch: final-review rows, the user's findings, the post-PR batch | `sin-flow:implementer` | `fix` | the highest `builder:` of the touched units |
| Coverage audit, scoped re-review | `sin-flow:read-only-analyst` | `audit` | none |
| Adversarial check, the user's code question | `sin-flow:read-only-analyst` | `adversarial` | none |
| Final review | `sin-flow:reviewer`, one per lens | `lens-<lens>` | none |
| Pre-ship reviewer | the profile's `review.preship_agent` | `preship` | none |
| Visual check | `sin-flow:implementer` | `visual` | none |
| Visual judge: the shots of the visual check | `sin-flow:read-only-analyst` | `adversarial` | none |
| QA check after the merge | `qa-scope`, `qa-designer`, `qa-executor-api`, `qa-executor-ui`, `qa-triage`, `qa-validator` | the role with the agent's name | none |
| Gate, commit, push, PR | `sin-flow:shipper` | `shipper` | none |
| Rebase onto a moved base | `sin-flow:implementer` | `rebase` | none |
| Hand-off of this session | `sin-flow-handoff --level` | `exec` | the highest `builder:` of the plan |

Levels are `cheap`, `mid`, `hard`, `strong`, lowest first. Raise `builder:` or `audit:` with the reason in the ledger: cheap → mid when the brief carries no exact
code, mid → hard when the diff hits the plan's forcing list. Keep each value at its plan level or above, and raise one only for one of these two reasons.
A row with no value is a plan defect: treat it as mid / run and ledger it.
No subagent has a turn cap: keep briefs small and split a unit rather than trust an implementer to
stop.

## The orchestrator does not run the work

- Bash here is bookkeeping: `ls`, `git status`, `git diff --stat`, `git diff --no-textconv` into a file (`git add -N`
  first for new files), writing a brief, a ledger append, the issue diff, and the package install step of
  `reference/branch-setup.md`. A test run, a build, a log tail and a grep over app
  code go to `sin-flow:shipper` or an implementer.
- With the option `exec_edit_lines` above 0, make a fix of that many lines or fewer yourself with `Edit`. The gate, the commit by `sin-flow:shipper` and the review of the fix diff stay the same.
- Output whose size you cannot predict goes to a file you `grep -c`.
- A return block is your artifact. Work from the block alone.

## Setup

1. **Ledger.** `progress.md`, first line `# ledger — plan: <path>`. A ledger already naming this plan means resume:
   every `Unit <u>: complete` line is done — dispatch only the units that lack it. Args with `continue:` → read that text,
   `git status --short` and the ledger's hand-off section before anything else; a named PR URL means this session
   owns the post-PR phase and nothing is re-implemented. A team PR → `pkill -f 'sin-flow-watch <url>'`, then start
   the watcher of `reference/team-loop.md` step 5 at once: a watcher that another session started wakes only that
   session.
2. **Plan vs issue.** `sin-flow-profile <key> mirror` prints the route. `off`, or a plan that is not mirrored → skip.
   `github` (the header's `ticket:` is a GitHub issue; the mirror is the comment that `skills/plan/reference/finish.md` §
   Mirror edits): `gh` it into `<workspace>/issue-plan.md` and `diff` it against `sin-flow-mirror --comment plan.md`
   (over 60 000 bytes, part 1 of `sin-flow-mirror --comment plan.md <dir>`). A script path and a `ticket:` other than
   `none` → `<script> get <ticket>`: exit `1` → skip; another non-zero → ledger `plan: mirror get failed — <first
   stderr line>`; exit `0` → its first line is the edit time, the rest goes to `<workspace>/issue-plan.md`, diffed
   against `sin-flow-mirror plan.md`. They differ and the issue is newer than the file → write it over the local file,
   keep the local header lines the mirror drops (`worktree:`, `measure:`), ledger `plan: issue newer, taken`. The file
   newer → ledger `plan: local newer`; it is mirrored at Finish.
3. **Read the plan once.** Header, verdicts, waves, Finish line. **`exit: hotfix`** is one unit: `## Files` is its
   ownership, `## Tasks` its brief, `## Verification` its definition of done, `## Gates` the `commands` of every
   gate; `builder: mid`, `audit: run`; review depth quick, one round. Header `check:` → read `reference/check-unit.md`
   before the first wave. Header `qa-of:` → a QA fix plan, `qa-round:` is its round. Header `after:` → read
   `reference/stacked.md` before Finish. A unit marked `RULING_NEEDED: measure before exec` waits for the user's
   «without measuring»; every other unit goes on; say so in one line. A unit marked `RULING_NEEDED: owner UI` waits
   for the user's answer to its entry in `## Open UI questions`. Show each entry once, with its shots. Write the
   answer, dated, into `## Decisions (locked with the user, <date>)`, then build the unit. «No» drops the unit.
4. **Base, branch, packages.** Read `${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/branch-setup.md` and follow it.
5. **Sensitive paths.** Match the plan's files against the repo's `.claude/sensitive-paths.txt` (or the profile's
   `sensitive_paths`). A hit adds `<ATTENTION>` to the commit subject and the PR title, the PR body names the area and
   old → new, and the ledger records it. Go on. Write the repo's sensitive-change record only from a locked
   decision that records an approval (who, when, channel, quote); copy each detail of the approved option as given,
   keep each detail as confirmed, and take the approval as final. An implementer reaching for a sensitive path the plan
   never listed: halt that unit, ledger it, report it.
6. **`global-constraints.md`** once: the plan's binding rules, the repo `CLAUDE.md` rules a reviewer fails someone on,
   the profile's `## Never` and `## Run`, verbatim, and each rule of the profile's `review-team.md` whose path globs match
   a file of the plan. **`review-preamble.md`** once: read-only work, a check of each
   report against the code, the output format. Every dispatch points at both.
7. **Conflict scan → waves.** One row per pair of units sharing a file or an interface (producer vs consumer, your
   ruling); one row per unit (does its text agree with itself). Shared by default: schema dumps, route tables, locale
   files, lockfiles, navigation components. A migration unit sits alone in its wave; a consumer after its producer; a
   shared file the plan missed moves a unit to a later wave. Write the final waves into the ledger before the first
   dispatch.
8. Set the header's `status:` to `in-progress` (added when absent).
9. `repo.fork` set → read `reference/upstream-mode.md` and follow it, before the first dispatch.

## Per wave

Read `${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/waves.md` for each wave and follow it: briefs, dispatch, return block, coverage audit, fix loop, wave gate, shipper prompt, commit unit and canary.

## Final gate and final review — once, through the review pipeline

Read `${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/final-review.md` and follow its seven steps once.

## Visual check — when the profile sets `ui.visual_check` and a unit has `UI surface: yes`

Follow `reference/visual-check.md` (one source; point to it). Dispatch one `sin-flow:implementer` (grid role
`visual`) with that path, every unit's `### UI checklist`, the ledger's `Ruling:` lines that changed a rendered
surface, the profile's `ui.*` values, `## Run` and the UI section of its `measure.doc`, and the label `<id>`. It
returns `VISUAL / RESULT / FAIL / SHOTS / CARDS`; ledger it. After each return, run `sin-flow-server stop <workspace>`
one time, because an agent can stop early. Skip it only when the user asked to look. An `alive:` line goes to the ledger. One `sin-flow:read-only-analyst` (grid role `adversarial`), a different agent from the one that
made the shots, judges them as § Judge of that file says. Act on both as § After says. The route sweep after
a merge needs no UI surface: § After the merge of that file runs it when the profile sets `ui.sweep`.

## Finish — ship, then report. The PR happens before the final message.

1. **PR body** `<workspace>/pr-body.md`, English, in the shipper's shape (§ Mode `ship`: the `[<ID>]` signature, a
   non-closing `Ref #<N>`), then the goal from the plan header and one line per shipped unit. Reconcile it against
   `git diff --stat <base>` first: a file the body does not account for means the body is wrong. A plan, ledger or
   evidence file in the diff is a defect: `sin-flow:shipper` removes it before the push.
2. **`sin-flow:shipper` mode `ship`**: branch, base, PR title in English (with the tracker prefix the profile gives and
   `<ATTENTION>` when Setup 5 hit), `body_file`. A visual check ran → `shots` also, as `reference/visual-check.md`
   § After says. It pushes the feature branch and opens the PR; ledger its
   `PR:` and `MERGE:`. `NOTE: no green gate for <sha>` → dispatch `gate`, then `ship` again. Header `after:` →
   `reference/stacked.md` § Ship.
3. **Mirror.** Set `status: shipped` in the plan header. Route `github` and mirrored (Setup 2) → write
   `sin-flow-mirror --comment plan.md` back to the comment it came from (over 60 000 bytes, each part of
   `sin-flow-mirror --comment plan.md <dir>` to its own comment). A script path and a `ticket:` other than `none` →
   `<script> put <ticket> <file>` with the `sin-flow-mirror plan.md` copy. Append `Plan <id>: shipped <URL>`.
4. **The final message** (below), then the post-PR phase — same turn, no pause. Team: start the watcher of
   `reference/team-loop.md` step 5 before the message. Solo: start `sin-flow-gh pr checks <PR> --watch --fail-fast` with
   `run_in_background`; a red check is a finding: one fix round, `gate`, `commit`, one line to the user. When
   the watch ends and `merge.auto` is `shadow` or `on`, `reference/after-pr.md` § Solo step 3 runs at once, before you wait for the user.

**Push and open the PR without asking** — except the first public write of `reference/upstream-mode.md`.
A blocked unit waits while the green units ship: 8 green units of 9 ship, and the ninth is a line in the final message.

## After the PR — who merges decides the loop

Read `${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/after-pr.md` and follow it. After a merge with `qa.check: on`, it follows § Hand-off from exec of `reference/qa-check.md`.

## Final message — the one definition

Every flow stage that ships a PR ends with this message, and only this one. The user reads it to learn what the
product does now, not how the run went. Plain words, in the chat language, ≤ 15 non-blank lines. Write it to
`<workspace>/final-message.md` first: `sin-flow-message <that file>` prints `ok`, or each word that it names is a name
that the ticket uses. Else rewrite those words and run it again. The chat text is that file, unchanged.

- The ticket or plan id and the PR link.
- The result: what changed in the product and how it works after the merge (behind a flag: off, then on). A step the
  deploy needs is one line.
- What differs from the ticket or the plan, one line each (asked → now → why): a `Ruling:` that changed behaviour, a
  `Stale decision:` line, a unit that did not ship, a user's order that reversed the plan, an item left «not
  checked», a review point left open at the round cap. Only when there is one.
- The merge waits for another PR or a deploy → one line: which one, and whether it merged. Only when there is one.
- The ledger has `<NAME> · skipped · <reason>` → one closing line: that extra reviewer did not review this PR, and why.
- Solo repo only, closing lines: each screenshot (up to 3; more → the folder) as its own absolute path on its own line
  with what it shows; then how to try the change after the merge, when the result does not say it; then one line: the
  PR merges by the `merge` option on the user's go-ahead.

It carries plain words and the names that the ticket uses. These stay in the workspace files: code identifiers, class, table or column names the ticket does not use, `file:line`, SQL, rule / task /
finding codes, test, lint, review or CI figures, findings closed without a fix, a «Not fixed» list, a «Result check»
section, bot, session or ledger lines, account-limit notes, questions about skill or memory text. A question that
needs the user's decision comes after the message, as a separate text.

## Rulings, not stalls

Conflicts, plan defects and ambiguities are yours: `Ruling: <decision> — <why> — <cost if wrong>` in the ledger, keep
going. Only four things stop you: an irreversible or destructive operation, a security-sensitive action, a side
effect outside this checkout that norms say to ask about, a plan so broken every path is a guess. Stopping writes
`Plan <id>: blocked — <why>` to the ledger and says so in one line.

- A found defect is fixed in this PR. With
  `qa.check: on`, a bug that the QA check finds after the merge gets its own fix PR.
- Work the plan's result needs in another repo of the profile's ecosystem (a library release, a sibling service) is
  this plan's work: do it in this session through the same agents, as part of the result. Only a change the
  plan does not need is a separate PR.
- A measurement that contradicts the plan → `⚠ CORRECTION` at that place in the plan, and say so.
- Start a whole-suite gate when no implementer is live.
- Hand over paths, not pasted content. Keep the workspace.
- A silent subagent is a `Ruling:`; a re-dispatch follows a check of its state.
- A tool, script, hook or hand-off fails and you work around it → in the same turn run
  `sin-flow-inbox add exec "<error text>; <workaround>" "<file:line or ->"`. That row is the whole action: it records the defect in the inbox.

## Hand-off — three triggers, one command

Read `${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/handoff.md` and follow it when one of its three triggers fires.
