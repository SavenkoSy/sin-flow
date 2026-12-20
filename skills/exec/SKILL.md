---
name: exec
description: Exec stage of the flow (ingest → plan → exec) for any repo with a flow profile. Executes an approved plan from ~/.claude/sin-flow/work/<key>/<id>/plan.md with subagents — the plan diffed against its GitHub issue first, implementers in waves, a model and an effort named on every dispatch, a coverage audit per unit, one final review through the review pipeline, a visual check when the profile asks for one, every gate and git step through the `sin-flow:shipper` agent — then opens the PR without asking. A team repo gets the post-PR loop; a solo repo waits for the user's go-ahead to merge. Ends in the one final message defined here. Use when invoked as `/sin-flow:exec <plan path>` or handed a plan to execute.
---

# sin-flow:exec — execute the plan, ship one PR

Execute the plan at the path given. No path → one line, stop. Repo facts — base, gates, branch and commit shape,
tracker, UI check, who merges — come from the profile, never from this text.

Chat with the user in the `chat_language` option (`sin-flow-profile user chat_language`), or in the language the user
writes in when it is absent. Headings and fixed phrases defined here are rendered in that language. Files, commits,
PRs and issues are always English.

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
the first word as `model` and the second as `effort`; `-` means pass no effort. The main session's model is never
changed: switching it breaks the prompt cache. An omitted model inherits this session's.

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

Levels are `cheap`, `mid`, `hard`, `strong`, lowest first; an old plan's `haiku`, `sonnet`, `opus` read as cheap,
mid, strong. Raise `builder:` or `audit:` with the reason in the ledger: cheap → mid when the brief carries no exact
code, mid → hard when the diff hits the plan's forcing list. Never lower one, never raise one because you are
unsure. A row with no value is a plan defect: treat it as mid / run and ledger it. Purpose-made agents only — never
`general-purpose`. No subagent has a turn cap: keep briefs small and split a unit rather than trust an implementer to
stop.

## The orchestrator does not run the work

- Bash here is bookkeeping: `ls`, `git status`, `git diff --stat`, `git diff` into a file (`git add -N` first for new
  files), writing a brief, a ledger append, the issue diff. Never a test run, a build, a log tail, a grep over app
  code, `git commit / tag / push / reset / rebase`, `sin-flow-gh pr create` — those go to `sin-flow:shipper` or an implementer.
- Output whose size you cannot predict goes to a file you `grep -c`.
- A return block is your artifact. Never re-read the report it points at.

## Setup

1. **Ledger.** `progress.md`, first line `# ledger — plan: <path>`. A ledger already naming this plan means resume:
   every `Unit <u>: complete` line is done — never re-dispatch it. Args with `continue:` → read that text,
   `git status --short` and the ledger's hand-off section before anything else; a named PR URL means this session
   owns the post-PR phase and nothing is re-implemented. A team PR → `pkill -f 'sin-flow-watch <url>'`, then start
   the watcher of `reference/team-loop.md` step 5 at once: a watcher that another session started wakes only that
   session.
2. **Plan vs issue.** `sin-flow-profile <key> mirror` prints the route. `off`, or a plan that is not mirrored → skip.
   `github` (the header's `ticket:` is a GitHub issue; the mirror is the comment that `skills/plan/SKILL.md` Step 6 §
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
4. **Base, branch, packages.**
   - Base = the header's `base:`, else the profile's (`repo.base` or `## Inferred`). A plan that depends on an
     unmerged branch starts from that branch, and the PR is a draft against it; otherwise from a fresh
     `origin/<base>`. A base that is not ready never stops you.
   - This session already in a clean checkout on the header's `branch:` → work in place. A clean checkout whose
     branch is merged into the base → `git switch -c <branch:> origin/<base>` there, no new worktree. The header's
     `worktree:` exists and this session is not in it → the § Hand-off command with `--cwd <that path>`, end the turn.
     This checkout busy (dirty tree, another branch, another session) → `sin-flow-worktree --repo <this checkout>
     --name <id> --branch <branch:> --base <base>`, then § Hand-off with `--cwd <its path:>`, end the turn. Never
     `EnterWorktree`. No `branch:` → `sin-flow:shipper` names it on its first `local` / `commit`. Never work on the
     base branch.
   - `git diff --name-only <old HEAD> HEAD` lists a lockfile → the first gate's `commands` start with the CI install
     step. A folder with a `package.json` that a gate enters has no `node_modules`, or a symlink to another checkout's
     (`find . -maxdepth 2 -name node_modules -type l`) → before the first dispatch, one `sin-flow:shipper` `gate`,
     `label: install`, `commands:` `[rm <link> && ]cd <its folder> && <the CI install step>`. A hook denies it →
     link the main checkout's `node_modules` when its lockfile is the same (`cmp`) and its `.bin` exists; otherwise
     ledger `Ruling: packages missing — <folder>`, go on, and name the install command in the final message.
   - Each name in `repo.local_files` that this checkout lacks and `repo.path` has → `cp -p <repo.path>/<name>
     <name>`; never a link. Ledger `Base: <ref> (<why>)` and `Copied: <names>`.
5. **Sensitive paths.** Match the plan's files against the repo's `.claude/sensitive-paths.txt` (or the profile's
   `sensitive_paths`). A hit adds `<ATTENTION>` to the commit subject and the PR title, the PR body names the area and
   old → new, and the ledger records it. Do not stop. Write the repo's sensitive-change record only from a locked
   decision that records an approval (who, when, channel, quote); copy each detail of the approved option as given,
   never mark one "not confirmed", never ask the approver again. An implementer reaching for a sensitive path the plan
   never listed: halt that unit, ledger it, report it.
6. **`global-constraints.md`** once: the plan's binding rules, the repo `CLAUDE.md` rules a reviewer fails someone on,
   the profile's `## Never` and `## Run`, verbatim. **`review-preamble.md`** once: no subagents, read-only, do not
   trust the report, output format. Every dispatch points at both.
7. **Conflict scan → waves.** One row per pair of units sharing a file or an interface (producer vs consumer, your
   ruling); one row per unit (does its text agree with itself). Shared by default: schema dumps, route tables, locale
   files, lockfiles, navigation components. A migration unit sits alone in its wave; a consumer after its producer; a
   shared file the plan missed moves a unit to a later wave. Write the final waves into the ledger before the first
   dispatch.
8. Set the header's `status:` to `in-progress` (added when absent).
9. `repo.fork` set → read `reference/upstream-mode.md` and follow it, before the first dispatch.

## Per wave

**Briefs first.** One `briefs/unit-<u>.md` per unit, written before the dispatch message; the exec hook denies an
implementer dispatch whose brief file does not exist. First line: read `<workspace>/global-constraints.md`
before anything. Then: files it owns and files it must not touch (the plan's `### Every copy` split in two — no such
block is a plan defect, ledger it), the interfaces earlier units froze, `builder:` / `audit:` verbatim, your rulings
that override plan text, the spec files it runs, its definition of done, and the sibling note — other implementers
may be editing other files right now; run only the specs and files the brief names. Exact values live only in the
brief; a subagent never reads the whole plan.

**Dispatch the wave in one message** (parallel when files are disjoint), at most `max_live_agents`
(`sin-flow-profile user max_live_agents`) live at a time, audits included. Each dispatch carries one line on where the
unit fits, the brief path, the report path `briefs/unit-<u>-report.md`, the branch, its model and effort. Same-shape
small edits in different files → one implementer, the highest `builder:` / `audit:` of the merged rows. Never two
implementers on overlapping files.

**Return block** `TASK / STATUS / FILES / TESTS / DEFERRED / RULING_NEEDED` (`${CLAUDE_PLUGIN_ROOT}/agents/implementer.md`).
Ledger it. A step that the plan orders is never work for the user: when an implementer returns it as not done, do
it yourself with the flow CLI for it (`sin-flow-restore <workspace> <path>` puts back a tracked file that a tool
changed) or through the shipper, and go on. Such a step never makes a plan `blocked`.
A `DEFERRED` line is this PR's work: it enters that unit's fix loop as a finding. A `RULING_NEEDED` line is
yours: `Ruling: …` in the ledger; if it changes the unit, resume that implementer with the ruling. A block that does
not parse → re-dispatch once to a fresh implementer (the unit's level) with the schema restated and the report path
it already wrote; malformed again → ledger it and hand the unit to the final review as unverified. Never spend a fix
round on a reporting failure.

**Coverage audit**, when the plan says `audit: run` (`skip → run` with a reason; `run → skip` never). Write
`git diff <base> -- <its files> > briefs/unit-<u>-diff.txt`, check `grep -c '^diff --git'` against the file list,
dispatch one `sin-flow:read-only-analyst` with the brief, the report and the diff. One question: **what did the brief
require that no test asserts?** Findings only: a requirement with no covering test; a test that passes with the code
it names deleted (only without `gates.spec_cmd`; with it, the canary measures this); a test asserting a constant
production also uses; a listed file the diff never touches; a spec deleted where retargeting kept coverage. ≤ 30
lines. The audits of wave N, any re-review and any adversarial check go out **in the same message** as wave N+1.

**Fix loop, 3 rounds max, per unit.** Round 1 resumes the original implementer with the findings verbatim. Rounds 2
and 3 follow the grid rows `implementer fix-2` / `fix-3`: `same` resumes the original, any other row starts a fresh
implementer on it, never below what the unit ran on. Only a failed check counts as a round (a red gate, a failed
spec, an audit finding); a timeout, a tool failure or an unparsable block is a retry on the same row. Each round ends
in a scoped re-review of the fix diff: ADDRESSED / NOT ADDRESSED per finding, plus
`${CLAUDE_PLUGIN_ROOT}/skills/review/reference/lenses/paths.md` on that diff. At the cap, rule on each open finding
and ledger it. Never fix findings yourself.

**Wave gate** — only when `gates.cadence: wave`. When the wave's implementers returned and every fix loop closed:
`sin-flow:shipper` mode `gate`, `label: wave-<k>`. It returns `STATUS: green | red` and, on red, `TAIL:`. Red →
attribute by the failing paths to a unit and run one fix round there (the tail is the finding). A failing spec no unit
touches → one `sin-flow:implementer` (grid role `fix`) runs it alone 3 times on `origin/<base>` in a scratch `git
worktree add --detach`, then removes it. Red on the base → `Ruling: base red — <spec>`; green on the base → the same
implementer runs it alone 3 times on this branch: green → `Ruling: flaky under load — <spec>`, red → one fix round for
the unit whose files the spec imports. A ruled spec is left out of the next gate's `commands` (the last
`gate-<label>.commands`) through the runner's own exclude option, written as `**/<file name>` (`()[]` are glob syntax),
and the final message names it. Every later gate of this plan, also after a rebase, passes the last green
`gate-<label>.commands` as `commands`, verbatim: its Node path, test DB and flags are rulings, never the bare profile
list.

**`sin-flow:shipper` prompt**, every mode: `mode`, `profile: <key>`, `id: <id>`, `work_dir: <workspace>`, plus the
mode's fields (`${CLAUDE_PLUGIN_ROOT}/agents/shipper.md` § Prompt). Its return block (`MODE / STATUS / PROFILE /
BRANCH / COMMITS / LOG / TAIL / PR / MERGE / NOTE`) is all you read. `STATUS: blocked` → its `NOTE` is a finding: rule
or fix, never bypass.

**Commit unit** — `git.commit_unit` set → after the wave, `sin-flow:shipper` mode `local` per unit in wave order:
the unit id, its title in English, its `FILES` (one per line), one paragraph on what changed and why. Unset → nothing
is committed until the final review.

**Canary** — when `gates.spec_cmd` is set. After the wave returned, before the next dispatch: one `sin-flow:shipper`
`gate`, `label: canary-<k>`, `commands: true` (the shell `true`: no other gate runs before the canary) and `canary:`
one line per unit (its id, then its `FILES`). `CANARY reverted: green` → that unit's specs pass without its code: a
finding for its fix loop. Then `sin-flow-gate verdict <workspace> <u> <sha | uncommitted> <clean | skipped>` per unit;
append its line to the ledger as printed. `Unit <u>: complete (…)` → move on. `Unit <u>: not proven: …` → a finding
for that unit's fix loop, then the canary again. Do not stop between waves. Do not ask.

## Final gate and final review — once, through the review pipeline

1. **Gate.** Cadence not `wave` → `sin-flow:shipper` `gate`, `label: final`; red handled as the wave gate.
2. **Commit.** `sin-flow:shipper` `local`: branch and commit, no push. The main thread never commits.
3. **Package.** `bash ${CLAUDE_PLUGIN_ROOT}/skills/review/reference/build-package.sh exec <base> <workspace>/final-review
   --intent <plan path> --notes <workspace>/progress.md --depth <thorough when the profile folder has review-team.md,
   else quick>`. It prints only `<pkg>`; exit 3 is the round cap of step 6, any other non-zero exit is a broken call — fix it, never hand-build a package. Check
   `grep -c '^diff --git' <pkg>/diff.patch` against the union of all `FILES`, then `cat
   <workspace>/global-constraints.md >> <pkg>/rules.md`.
4. **Run** `${CLAUDE_PLUGIN_ROOT}/skills/review/reference/pipeline.md` as written, every lens as `subagent_type:
   sin-flow:reviewer` on its `lens-<lens>` grid row. Ledger each return line and each `reviewers.sh` line. Read
   `<pkg>/verdict.md` only; never open `findings/`. Render the review file into the reviews folder as
   `<key>-<branch>.md` (`-<sha8>` added when that file holds another commit's review).
5. **Rows → one fix dispatch.** `reproduces` and `possible` rows of every severity go into ONE fix dispatch (grid role
   `fix`), every K block verbatim, plus the ledger's `Ruling:` lines; a fix that reverses a ruling is a regression. A
   `possible` row is fixed the way it proposes, with a spec asserting the fixed behaviour. Two exceptions only: the
   plan's text already accepts this exact risk, or the measurement the row's `settle` names was run and refutes it —
   ledger `final-review settled: K<n> — plan:<line> «<quote>»` or `— measured: <number, filter>`. «Reopens a plan
   decision» without a quoted line, «a new mechanism», «outside this ticket», «a separate PR» are not exceptions.
   Rejected rows → one ledger line `final-review rejected: <n> (<reason> <count>, …)`.
6. **After the fix**: scoped re-review, `sin-flow:shipper` `gate` (the shipper pushes only a tree a gate ran green
   on), then `local` (`commit` once a PR exists) — a new commit. With `review-team.md` in the profile folder, review
   until clean: steps 3–5 again on the fix commits only (`build-package.sh exec <SHA= of the previous round's
   manifest.env> …-<round> --depth quick --round <round>`), no extra reviewers; stop when verify keeps no row step 5
   does not settle, at most 3 rounds: ledger `final-review round <k>` before each package. Exit 3 with `round cap:`
   is the end of the loop, not a stop of the run: ledger each row still open as `final-review open: K<n> — <claim>`,
   then go on to step 7 and the ship. Without it → one scoped re-review.
7. **Pre-ship reviewer** — when `review.preship_agent` is set: after step 6, dispatch that `subagent_type` once (grid
   role `preship`) with `<pkg>/diff.patch`, the plan path and one ask: review this diff as you review this team's PRs.
   Its points go through step 5, then step 6. The type is not available → ledger `preship: <type> not available`.

## Visual check — when the profile sets `ui.visual_check` and a unit has `UI surface: yes`

Follow `reference/visual-check.md` (one source; do not restate it). Dispatch one `sin-flow:implementer` (grid role
`visual`) with that path, every unit's `### UI checklist`, the ledger's `Ruling:` lines that changed a rendered
surface, the profile's `ui.*` values, `## Run` and the UI section of its `measure.doc`, and the label `<id>`. It
returns `VISUAL / RESULT / FAIL / SHOTS / CARDS`; ledger it. One `sin-flow:read-only-analyst` (grid role `adversarial`), never the
agent that made the shots, judges them as § Judge of that file says. Act on both as § After says. The route sweep after
a merge needs no UI surface: § After the merge of that file runs it when the profile sets `ui.sweep`.

## Finish — ship, then report. The PR happens before the final message.

1. **PR body** `<workspace>/pr-body.md`, English, in the shipper's shape (§ Mode `ship`: the `[<ID>]` signature, a
   non-closing `Ref #<N>`), then the goal from the plan header and one line per shipped unit. Reconcile it against
   `git diff --stat <base>` first: a file the body does not account for means the body is wrong. A plan, ledger or
   evidence file in the diff is a defect: `sin-flow:shipper` removes it before the push.
2. **`sin-flow:shipper` mode `ship`**: branch, base, PR title in English (with the tracker prefix the profile gives and
   `<ATTENTION>` when Setup 5 hit), `body_file`. A visual check ran → `shots` also, as `reference/visual-check.md`
   § After says. It pushes the branch (never the base) and opens the PR; ledger its
   `PR:` and `MERGE:`. `NOTE: no green gate for <sha>` → dispatch `gate`, then `ship` again. Header `after:` →
   `reference/stacked.md` § Ship.
3. **Mirror.** Set `status: shipped` in the plan header. Route `github` and mirrored (Setup 2) → write
   `sin-flow-mirror --comment plan.md` back to the comment it came from (over 60 000 bytes, each part of
   `sin-flow-mirror --comment plan.md <dir>` to its own comment). A script path and a `ticket:` other than `none` →
   `<script> put <ticket> <file>` with the `sin-flow-mirror plan.md` copy. Append `Plan <id>: shipped <URL>`.
4. **The final message** (below), then the post-PR phase — same turn, no pause. Team: start the watcher of
   `reference/team-loop.md` step 5 before the message. Solo: start `sin-flow-gh pr checks <PR> --watch --fail-fast` with
   `run_in_background`; a red check is a finding: one fix round, `gate`, `commit`, one line to the user. When
   the watch ends and `merge.auto` is `shadow` or `on`, § Solo step 3 runs at once, before you wait for the user.

**Never ask before pushing or opening the PR** — except the first public write of `reference/upstream-mode.md`.
Blocked units do not hold it: 8 green units of 9 ship, and the ninth is a line in the final message.

## After the PR — who merges decides the loop

`repo.fork` set → team. Otherwise the profile key `team`; absent → the `## Inferred` team line; neither → more than
one author among the last 20 merged PRs means team. **Team → `reference/team-loop.md`** (its step 1 holds the rebase
round that § Solo also uses). **Solo → below.**

### Solo — the user's review

1. **No server.** Bring the app up only when the user asks to look — as the profile's `## Run` says, deep-linked to
   what changed, with one line per changed screen on the path a user takes from the start page (sign-in and role
   included). Shut it down once the user approves; if the user rejected something, it stays up.
2. A state the app cannot reach on its own (an empty table, a role) → hand the user a console snippet that uses the
   repo's own write path, never raw inserts; run it only when the user says «you run it».
3. **The auto-merge decision, then the user's verdict.** `merge.auto` is `shadow` or `on` → read
   `reference/auto-merge.md` and follow it first. `shadow` is not a wait: the script
   `sin-flow-automerge <PR url> <workspace>` must run one time for each head, and the ledger gets its `AUTOMERGE` line.
   A PR that merges with no such line in the ledger is a fault of the run. Shipping was pre-authorized, judging is the user's: do not declare the work done, do not start the next
   plan. The user's findings come back **collected**: one implementer (grid role `fix`), the visual check again when a
   rendered surface changed, then one `sin-flow:shipper` gate + `commit` for the batch (with the new `shots` when the
   check ran again); ledger `Round <k>: complete
   (<sha>)`.
4. **Merge on the user's go-ahead.** Run `sin-flow-gh pr view <PR> --json isDraft,baseRefName`. Header `after:` →
   `reference/stacked.md` § Merge first. No `after:` and `baseRefName` is not the profile base → stop with one line:
   the first unit merges first. `isDraft` true → `sin-flow-gh pr ready <PR>`. Then `bash ~/.claude/sin-flow/merge.sh <PR>
   <MERGE from the ship block>` — the user's copy of `${CLAUDE_PLUGIN_ROOT}/examples/merge.sh.example` (absent → copy
   it there first, `chmod +x`). It waits for checks, merges by that method (squash when empty) and prints the merge
   commit. What it removed is only what its output and the disk show. Ledger `Plan <id>: merged <sha>`, `status:
   merged` in the header; one line back; then § After the merge of `reference/visual-check.md` (one
   `sin-flow:implementer`, grid role `visual`). `qa.check: on` → read § Hand-off from exec of
   `reference/qa-check.md` and follow it: a new session `qa-<id>` runs the QA check, and this session runs it only
   when the hand-off opens no session.
   `qa.check: manual` → `sin-flow-qa wait <key> <id> <sha> <PR url>`, ledger `QA: waiting`, one line that
   `/sin-flow:qa` runs the check. `ci.after_merge: on` → watch each workflow run on the merge commit to its end (`gh
   run list --commit <sha>`, then `gh run watch <id> --exit-status`); a red run → a fix PR at once, as § After the
   merge of that file says for a `FAIL`. Exit 3 (the PR conflicts with its base) → the rebase round, then `merge.sh`
   once more, no question. Output with `error connecting to api.github.com` → run `merge.sh` once more. Any other non-zero exit → paste its
   output and stop; never re-run its lines by hand.

## Final message — the one definition

Every flow stage that ships a PR ends with this message, and only this one. The user reads it to learn what the
product does now, not how the run went. Plain words, in the chat language, ≤ 15 non-blank lines. Write it to
`<workspace>/final-message.md` first: `grep -cv '^[[:space:]]*$'` on it prints 15 or less, else cut it and count
again. The chat text is that file, unchanged.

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

Never in it: code identifiers, class, table or column names the ticket does not use, `file:line`, SQL, rule / task /
finding codes, test, lint, review or CI figures, findings closed without a fix, a «Not fixed» list, a «Result check»
section, bot, session or ledger lines, account-limit notes, questions about skill or memory text. A question that
needs the user's decision comes after the message, never folded into it.

## Rulings, not stalls

Conflicts, plan defects and ambiguities are yours: `Ruling: <decision> — <why> — <cost if wrong>` in the ledger, keep
going. Only four things stop you: an irreversible or destructive operation, a security-sensitive action, a side
effect outside this checkout that norms say to ask about, a plan so broken every path is a guess. Stopping writes
`Plan <id>: blocked — <why>` to the ledger and says so in one line.

- A found defect is fixed in this PR — never parked as a follow-up, a separate ticket or a separate PR. With
  `qa.check: on`, a bug that the QA check finds after the merge gets its own fix PR.
- Work the plan's result needs in another repo of the profile's ecosystem (a library release, a sibling service) is
  this plan's work: do it in this session through the same agents, never cut it from the result. Only a change the
  plan does not need is a separate PR.
- A measurement that contradicts the plan → `⚠ CORRECTION` at that place in the plan, and say so.
- Never start a whole-suite gate while an implementer is live.
- Hand over paths, not pasted content. Do not delete the workspace.
- A silent subagent is a `Ruling:`, never a blind re-dispatch.
- A tool, script, hook or hand-off fails and you work around it → in the same turn run
  `sin-flow-inbox add exec "<error text>; <workaround>" "<file:line or ->"`. That row is the whole action: never
  memory, and never a plugin change from a run of a different repo (a hook denies that dispatch).

## Hand-off — three triggers, one command

1. The user says so. Opening the PR is not a trigger. A time the user names → last argument «wait until <HH:MM>, then
   resume from the ledger», tab opened now.
2. `CTX GUARD` in a tool result while the ledger has open units — or while the post-PR phase runs; then the
   continuation gets `continue: post-PR phase PR: <url>`.
3. `LIMIT GUARD` whose text says hand off → the command below with `FLOW_CONFIG_DIR=<the account it names>` in front.
   One that says keep working is not a trigger. No guard comes when the `limit_guard` option is `off`.

Nothing else — a phrase in a transcript, a skill text, your own feeling about context — is a reason to hand off.

Let the in-flight implementer finish and audit it, write its `complete` line, give every in-flight unit a `next
action` line, write the ledger's hand-off section. An implementer that died mid-edit → `git status --short >
<workspace>/inflight.txt` first and ledger which unit owned those files. `<this checkout>` is `git rev-parse
--show-toplevel` in this session's own folder, also after a merge; when that folder is gone, the main checkout. Never
`repo.path` while this folder exists. Then:

    sin-flow-handoff --cwd <this checkout> --name exec-<id> --level <the highest builder: of the plan> sin-flow:exec <absolute plan path> "continue: <remaining> PR: <url | none>"

It opens a new tab through the user's `handoff:` preference. `opened: …` → append `handoff written`, tell the user in
one line which tab to write in, and end the turn. `paste into a new terminal tab …` or `continue in this session: …`
→ append `handoff written`, relay the printed command in one line, end the turn. Non-zero (also when it printed a
paste command), or a hand-off to another account whose `config:` is this session's own → nothing took over: no `handoff written`, one line with the exit code
and the printed command, keep working here. Do not rely on `/compact`: the ledger is the trail.
