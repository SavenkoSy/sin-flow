# sin-flow:ingest — the exits

Read only the section for the chosen exit. Paths: `<work>` = `~/.claude/sin-flow/work/<key>/<id>`;
`<repo>` = the main checkout (parent of `git rev-parse --path-format=absolute --git-common-dir`), or
`sin-flow-profile <key> get repo.path` when a URL in the source decided a key other than the cwd's;
`<base>` = the base the profile resolves (`repo.base`, else the GitHub default branch).

## Ticket map (plan, hotfix, epic)

One unit by default — fewer, bigger. Several sources are not several units. They become one unit, unless the split rule below applies. Split only when the
parts live in different repos, or one part must merge before another can start. The map is your decision, not a
question: show it in the first message (per unit: title, repo, type, `after: <id>` for the second case) and record it
under `## Decisions`. Same repo: the unit starts at once on the branch of `<id>`. Different repos: every unit starts at
once in its own plan tab, with no `after:`. The spec carries the shared contract as far as ingest knows it. The unit that
fixes the contract first sends the final contract to the other tab (`SKILL.md` § 5, a new fact). `after: <id>` across
repos only when a unit cannot start at all without the merged code of `<id>`. It waits by `skills/plan/reference/branches.md`. Then run everything below once per unit, in map order. A unit in
another repo takes everything from that repo's profile. A unit in a repo with no profile follows `sin-flow:setup`'s
Onboard step 0 (`skills/setup/reference/onboard.md`). The user's own repo that is not this checkout's `origin` → one line «run /sin-flow:setup inside
`<slug>`'s checkout», then stop this ingest with every unit of the map. Onboard that repo only in its own checkout.
Someone else's repo → onboard it in this session first, then it goes on like every other unit: its own seed,
`after: <id>` when it waits, and its tab in the same turn as the others.

## Tracker unit

- **Upstream mode:** reuse the issue the user names; otherwise title and body per `upstream.md` § Issue body — no source link, no evidence, no local path; `sin-flow-gh issue create --repo <slug> --title … --body-file <work>/issue-body.md`, no `--assignee`, no `--milestone`; `upstream.first_issue` absent → § Write policy (the first public write); a reused issue opens nothing, so the PR is the first public write.
- **Issues on the remote:** reuse the issue the user names; otherwise `sin-flow-gh issue create --repo <slug>
  --assignee @me --title "<title>" --body-file <work>/issue-body.md`. `tracker.board` set → add `--milestone "<m>"`:
  the milestone of the closest open or closed issue on the same area (`sin-flow-gh issue list --repo <slug> --state all
  --search "<area terms>" --json number,title,milestone`); none fits → drop it and say so in the report's
  `ticket:` line. English. The body names the
  source, states the problem and the measured cause in a paragraph each, carries the evidence inline;
  it does not restate the ticket you read. Someone else's ticket keeps its state and its title, and a board
  status moves only as § Hand-off says.
- **`tracker.kind: local`:** no remote unit. The id is `<N-M>` (next free in the owning epic — one
  above the highest id in the backlog and in `work/<key>/*/plan.md`, compared numerically per
  segment so `1-1` never reads as `1-10`) or `<slug>`; `status: ready-for-dev` in the plan header.
  The owning epic is the one whose stories already touch the surface; pick the closest one yourself, and
  record why.

## Worktree

Every writing exit gets its own worktree before anything else: a branch cut in the shared checkout moves
with another session's checkout and takes the uncommitted diff along.

Branch: the profile's `git.branch` deviation, else `<prefix>/<type>/<id>/<slug>` — `prefix` is the
user option `branch_prefix` (`sin-flow-profile user branch_prefix`; empty → no segment), `type` bug | task |
story. `<slug>` kebab-case from the intent.

Where the session started decides, in every repo. Primary checkout: `git
rev-parse --git-dir` equals `git rev-parse --git-common-dir`; otherwise the cwd is a linked worktree.

**A linked worktree is reused** only when the cwd's main checkout is `<repo>`. With the `workspace` option `orca` any linked worktree is the workspace the
user made for this work, whatever its name; elsewhere only one whose basename is the unit's id (`gh-<N>`,
`batch-<M>`, `<N-M>`, `epic-<N>`). It must be clean (`git status --porcelain` prints nothing). Then `git fetch origin <base>`
and, in the cwd:
- `git rev-list --count origin/<base>..HEAD` is 0: `git merge --ff-only origin/<base>`, `git branch -m <branch>`.
- the count is not 0, but the PR of the current branch is merged: `git switch -c <branch> origin/<base>`, and the old
  branch stays. A squash merge leaves the old commits outside `<base>`, so the count alone does not show it. The check:
  `sin-flow-gh pr list --head "$(git branch --show-current)" --state merged --limit 1 --json number --jq length` prints 1.
- `git rev-list --count HEAD --not --remotes=origin` is 0: the worktree has no own commit, because it started at another
  remote branch. `git switch -c <branch> origin/<base>`.
- otherwise: ask the user, and wait for the answer before any second worktree.

Only the first unit takes it; every other unit gets a new one as below.

**From the primary checkout, and for every further unit, a new worktree.** One call makes it, in Orca or in git
as the `workspace` option says (default git):

```
sin-flow-worktree --repo <repo> --name <id>-<slug> --branch <branch> --base origin/<base>
```

It prints `mode:`, `path:`, `state:` (`new` or `resume`). When `mode: orca`, it also prints `shell:`, the handle of the
plain shell Orca opens as the first terminal. Pass it to the hand-off as `--close-shell <shell>`: the hand-off closes it
after the tab opens. A non-zero exit → report `hand-off: failed` with its stderr and
append the inbox row SKILL.md § Hard boundaries names.

For a unit with `after: <id>` in the same repo, pass `--base <branch of the first unit>`: the script does not fetch a
local base. The seed `base:` names that branch.

Opening a tab in that worktree is the hand-off's job (`sin-flow-handoff --cwd <wt>`).

## Seed (plan, epic)

`<work>/plan.md`, outside every repo and worktree. English. First line `> Created: YYYY-MM-DD`, then
the header lines the next stage reads verbatim. Write them inside one `text` fence, each `key:` line at the start of
its line. The STE gate does not check fenced lines.

```
profile: <key>
repo: <slug>
base: <base, or the local branch of the first unit for a same-repo after: unit>
exit: plan | hotfix | epic
status: ready-for-dev
branch: <the branch the worktree was made on>
source: <issue URL | permalink | Rollbar item | "words" | screenshot path>   (one line for each source, in read order)
ticket: <id>
worktree: <absolute worktree path>
spec: <absolute spec path>      (only when the map has more than one unit)
after: <id>                     (only when this unit waits for another; the bare id, nothing else on the line)
```

Sections, in this order; one with nothing to say carries one line saying so:

1. `## Tickets` — the unit with link and title; the source under it; the whole map when there is one.
2. `## Problem` — what the user sees, three sentences at most.
3. `## Root cause (measured)` — the mechanism, the `file:line`, the number that proves it; or
   `RULING_NEEDED: measure before exec` with the reason no number exists.
4. `## Evidence` — one link per file in `<work>/evidence/`, each with date, base SHA, what it measures.
   An entry with query text, numbers, date and SHA **is** a measurement to `sin-flow:plan`.
5. `## Decisions (locked with the user, <date>)` — the user's answers, one line each, dated. Binding:
   `sin-flow:plan` copies them verbatim and keeps them closed.
6. `## Open decisions` — who decides, what it blocks; `sin-flow:plan` settles each as a `Ruling:` with the
   rejected alternative beside it.
7. `## Not in scope` — what the user said to leave, in their words; a defect seen on the way goes into
   the fix, not here; a unit of the map goes in the `## Map` of the spec.
8. `## File clusters` — the files the fix touches, each verified at the base commit, `NOT FOUND`
   otherwise; plus every doc section the fix makes false (heading and line range).
9. `## Branch and PR skeleton` — the branch, and the PR title by convention (`[<ID>] <title>` when the
   tracker gives an id).
10. `## Finish line` — one line: *the coding stage commits, pushes and opens the PR itself, in the same
    session, without asking.* It authorizes the downstream stages only.

**More than one unit → one spec**, `~/.claude/sin-flow/work/<key>/<first id>/spec.md`: a `## Map` table with
exactly the columns `| id | repo | title | worktree | plan | after |`, one row per unit, then the decisions every
unit shares. The `after` cell holds one bare id (`gh-12`) or `—`; `sin-flow:plan` and `sin-flow:exec` match that cell. No parent
issue on GitHub.

## Mirror to the issue

`sin-flow-profile <key> mirror` prints the route. `off` → no mirror. A script path
and a unit with a ticket → `<script> put <ticket> <file>` with the `sin-flow-mirror plan.md` copy, and `<script> add
<ticket> <file>` for each evidence file from its own copy (`skills/setup/reference/user-scripts.md`). `github` →
the rest of this section, only when the unit is an issue. Nothing from `work/` is ever `git add`ed.
Every issue body, mirror and comment is self-contained: no local path (`~/`, `/Users/`, a scratchpad),
code cited as a permalink at the base SHA, a local source or evidence file summarized in the text.

- The plan goes to one comment on the issue; the issue body stays as it is. This also applies to an issue that the user
  authored or that this skill created: the body is the ticket text. `sin-flow-mirror --comment plan.md > mirror.md`
  writes the first line `<!-- sin-flow:plan <id> -->`. Create the comment once, then edit in place the comment with
  the same first line (`gh api -X PATCH repos/<slug>/issues/comments/<id> -F body=@mirror.md`).
- Over 60 000 bytes: `sin-flow-mirror --comment plan.md <dir>` writes `<dir>/plan-mirror-<n>.md`. Part 1 is the
  plan comment, and each next part is one more comment.
- Each evidence file: one `sin-flow-gh issue comment --body-file mirror-<name>.md` (not in upstream mode), its own
  `sin-flow-mirror <file>` copy without `--comment`, apart from the plan copy.
- `sin-flow-gh issue comment` fails with a `GraphQL:` error → post the same file once through REST:
  `gh api repos/<slug>/issues/<N>/comments -F body=@<file>`.

## Hand-off (plan, epic, hotfix)

`sin-flow-handoff` takes the model and the effort of the
stage from the model grid, for `--cwd <wt>`. A `hotfix` adds `--level mid`, the level of its one unit.

```
sin-flow-handoff --cwd <wt> --name <stage>-<id> [--close-shell <shell>] <sin-flow:plan | sin-flow:exec> <work>/plan.md
```

`plan` and `epic` → `sin-flow:plan`; `hotfix` → `sin-flow:exec`. Open one tab for each unit, all in
this turn, with or without `after:`. A unit with `after:` waits by the rules of `skills/plan/reference/branches.md`. A unit with `after:` in another repo always takes exit `plan`, because its wait lives in `skills/plan/reference/branches.md`. No stage launches another unit later.

**Read the output and the exit code.** `0` — handed off: `opened: …` (a new tab, from an adapter or
the user's own script), `paste into a new terminal tab …` or `continue in this session: …` (the user
runs the printed command; relay it in one line); on `0` the one hand-off is final. Non-zero — no tab
opened: `1` bad path, `2` bad option or `handoff:` setting, anything else the launcher's own code, after
which the command is printed and copied. Any non-zero:
one line with the code and the printed command, and the inbox row SKILL.md § Hard boundaries names. Name the row in `mode:` and the first suspect: a worktree path this
account never opened stops the new tab on Claude Code's folder-trust prompt — tell the user to answer
«Yes, I trust this folder» in that tab.
Kill a started stage only with the explicit yes of the user.

**Board status.** `tracker.board` set and `tracker.write.status: on`: when the next stage is confirmed running
(`opened:` with a new transcript), move each launched unit to `In progress` — the move of `sin-flow:sync` take
mode (`skills/sync/reference/board-pass-take.md`). `tracker.adapter` → `<adapter> write status <key> <n> "In
progress"`. Otherwise the ids come from `profiles/<key>/board/rules.md` § Status field, else from `sin-flow-gh project view
<n> --owner <o> --format json` and `sin-flow-gh project field-list <n> --owner <o> --format json`; the item id from `sin-flow-gh project
item-add <n> --owner <o> --url <issue> --format json`; then `sin-flow-gh project item-edit --id <item> --project-id <project>
--field-id <Status> --single-select-option-id <In progress>`. Upstream mode moves nothing.

Put the `opened:` or printed line and the status move in the report, then stop.

## Exit `hotfix`

Tracker unit and worktree as above (the shipper refuses to invent a ticket). Then `<work>/plan.md`
with the seed header (`exit: hotfix`) and one block instead of sections 3–9:

- `## Intent` — problem and approach, one or two sentences each.
- `## Boundaries` — Always: the invariants the area already lives by, the user's decisions, your
  `Ruling:` lines. Never: out of scope and the approaches the user refused.
- `## I/O & edge cases` — only rows measured or read; none → no section.
- `## Code map` — step 2 verbatim: `path` — role, what to reuse, what not to change, the analogue.
- `## Tasks` — the failing spec reproducing the reported case on the fixture the report named; the
  fix, one task per file; each doc section the fix makes false — `-- update -- why` (the implementer
  edits it, ingest edits no doc).
- `## Files` — every path the tasks touch: the implementer's ownership and the shipper's commit list.
  The commit list also holds each new path that the implementer puts in `FILES`.
- `## Verification` — the step 3 query to re-run with the expected result after the fix; the new spec.
- `## Gates` — `gates.hotfix: full` → the full gate list (`gates.commands`, else the `gates` lines of
  `## Inferred`); absent → the touched specs plus the repo's lint (CI's gates run on the PR).
- `## Finish line` — as in the seed; plus «PR without asking; the merge is the user's».

Hand off to `sin-flow:exec`. A second occurrence of the same pattern elsewhere is a second hotfix under
the same unit.

## Exit `data-fix`

The code is right, specific rows are wrong. Recipes live in `~/.claude/sin-flow/profiles/<key>/support/` and in the `support/` of its `extends` profile.
Read each `README.md` first, every time. A profile with `extends` writes a new recipe to the
`support/` of the `extends` profile. If that folder has no `README.md`, create it from the rules below with an index table.

- `<date>_<slug>.<ext>` in the repo's stack (one statement → `.sql`) — code only: ALL-CAPS inputs at
  the top unset with a raise «fill in …», a guard on the record's owner, BEFORE / AFTER prints of the
  rows touched, the change in one transaction, `DRY_RUN` wherever a step is irreversible.
- `<date>_<slug>.md` beside it — what and why, in the reporter's words and ours; the verification
  query **before** with expected counts — run it now through the read-only route and paste the result
  with the time; the same query **after** — run it when the user says the script ran; who runs it and where
  (the person the README names, in that person's own session); rollback as a query,
  or «none» said out loud. Add the pair to the README index with a run count of 0.

Plus a support reply draft in plain English, five sentences at most: what was wrong, what will
change, when they see it, what to check. The recipe reaches the person who runs it as text in the
ticket or thread — through the user.

## Exit `answer`

A reply draft in `<work>/reply.md`: plain language, **five sentences at most**, the evidence linked,
the mechanism in one sentence, no identifier before the plain sentence that explains it. Above it in
chat, two sentences for the user: what the reply tells the reporter, and why that helps them.

- Slack thread: Slack-ready plain text — no headings, no tables, no blockquote — shown in chat as
  plain paragraphs, also saved in `reply.md`. Post only on the user's word, and post that text unchanged.
- Issue in our repo: post only on the user's word — `sin-flow-gh issue comment <N> --repo <slug> --body-file <work>/reply.md`.
- Issue in another repo: show the exact text and wait for a "yes" for that comment — except upstream mode: `upstream.md` § Write policy.
- If auto mode refuses the post, give the user that one command once, prefixed `!`, flush left in a code
  block, and nothing else in that message.

## Exit `investigation`

`<work>/investigation.md`, in this order: a three-line `## Hand-off brief` (what happened, where the
case stands, which exit next and why not now); the user's words verbatim, treated as a hypothesis;
`## Confirmed findings`, each read at `file:line` or measured with its query; only the paths someone
raised or the data suggests; `## Conclusion` with its confidence and **what would change the
verdict** — the one measurement or fact that would turn this into `hotfix` or `plan`.

No tracker unit, no worktree, no code. The last line of the chat message is the Conclusion's last
line.
