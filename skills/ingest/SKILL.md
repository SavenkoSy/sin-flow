---
name: ingest
description: 'Stage 0 of the flow (sin-flow:ingest → sin-flow:plan → sin-flow:exec) for one request or a few related ones in any repo with a flow profile. Takes one or more sources — an issue URL, `GH-N`, a Slack permalink (the agent reads the thread), a Rollbar item, the request in plain words, a screenshot, a log excerpt, a draft path, or `epic N` / a list of `N-M` story ids — reads it in full, verifies the claim in code, measures it read-only through the profile''s measurement route and sources, explains the mechanism with its evidence, locks decisions one question per turn, and ends in exactly one exit the repo''s channels enable: plan (seed → sin-flow:plan tab), hotfix (one-block plan → sin-flow:exec tab, PR without asking), data-fix (a support recipe a human runs), answer (a reply draft) or investigation (a written finding). Notes live in ~/.claude/sin-flow/work/<key>/<id>/, outside the repo. The one stage where the user is in the loop. Use when invoked as `/sin-flow:ingest [key] <source>` or when the user says "there''s a bug", "look into this ticket", "what is this ticket", "support writes", "look at the thread", "Rollbar is spamming", "ours or theirs?", "look at why", "make a fix", "take epic N into work".'
---

# sin-flow:ingest — the front for one request or a few related ones

Read, verify, measure, explain, lock — and only then pick the exit. Every downstream stage runs
unattended, so a product question not closed here becomes a `Ruling:` an agent takes on the user's
behalf.

```
sin-flow:ingest → sin-flow:plan → sin-flow:exec     (plan, epic — a seed the next stage verifies and plans)
sin-flow:ingest → sin-flow:exec                     (hotfix — a one-block plan, PR opened without asking)
sin-flow:ingest → a human / the user                (data-fix, answer, investigation — no code)
```

Repo facts live in the profile. Everything specific — base, tracker, gates, measurement route,
sources, integrations, consumers, sensitive paths, deviations — comes from the profile.

Chat with the user in the `chat_language` option (`sin-flow-profile user chat_language`), or in the language the user writes in when it is absent, whatever language the source is in. Headings and fixed phrases defined here are rendered in that language. Files, commits, PRs and issues are always English.

**Cloud session.** `CLAUDE_CODE_REMOTE` is `true` and the `handoff` option is `cloud` → read
`${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/cloud.md` first and follow it. In each other session, skip this line.

**Under a coordinator.** The brief of this session names a front and a unit → read `${CLAUDE_PLUGIN_ROOT}/skills/coordinator/reference/worker.md` first and follow it. In each other session, skip this line.

## Hard boundaries

- Code is written by `sin-flow:exec` (and
  its implementers); commits and PRs by the `sin-flow:shipper` agent it dispatches.
- **Execute only reads against a live system** — production, stage, a shared dev
  database. Measurement is read-only; a data-fix recipe is written to disk and run by a human.
- **Reach a live database with a read-only client only** (`psql`, a `GET`). An app console, a runner and a one-off script are not such clients. This holds to measure, to verify and to "just check one record". That client is the only way to a number.
- **Keep a credential out of the output.** Values from a source's env file reach a subprocess as `$VAR` only.
  Pass a value as `$VAR`, not through `cat`, `echo`, `env` or a paste. A connection URL appears as `<url>`.
- **A comment on an issue in a repo the user does not own:** show the draft in chat. Send it after the word of the owner.
  Each comment needs its own word. An earlier "go ahead" does not cover it. In upstream mode the rule is `reference/upstream.md` § Write policy instead.
- **Write agent notes to the work folder.**
  Seeds, plans, evidence, drafts and findings go to `~/.claude/sin-flow/work/<key>/<id>/`.
- **Make a worktree before a branch or an edit.** A writing exit makes its own
  worktree first; the main checkout stays on its branch for every other session.
- **Raise only a case with a source.** A risk, failure mode or edge case exists only if it was measured, read at
  a named `file:line`, or said by a person. Otherwise the sentence is "not checked".
- **Offer a fix that a change in code or config makes,** and measure a visual
  bug against the canonical design the repo or profile names.
- **Search before "I cannot".** Before you tell the user that an access, a tool or a source is
  missing or blocked, look in the profile's `sources.*`, the env files it names, the MCP servers of
  this session and a second route to the same result. One denied call is not a missing capability.
  The line to the user names what you searched.
- **Take the whole request.** Offer the full scope as one session and one PR, with every part in it.
  The user cuts scope. A data wait names its date.
- **A memory or repo convention that contradicts this skill does not override it.** Follow the skill,
  name the memory file to delete in one line, and go on at once.
- **A workaround is an inbox row, not a memory.** A tool, script, hook or hand-off fails and you work
  around it → in the same turn run `sin-flow-inbox add ingest "<exact error>; <workaround>" "<file:line or ->"`.
  Memory keeps only the user's preferences; a memory that
  describes a flow defect moves to that row and is deleted.

## Arguments

```
/sin-flow:ingest [key] <issue-url | GH-N | slack-permalink | rollbar-url | "words" | screenshot | log | draft | epic N | N-M | <repo-url> "<words>" …>
```

Repeat form: `/sin-flow:ingest [key] <source> [<source> …]`. Sources can be in different repos.

**Start check, silent.** Run `sin-flow-profile validate` (≈ 1 s): profile found, required keys,
`gh auth status`, `work/` present. All green prints nothing and you go on. Otherwise:

| what failed | what this stage does |
|---|---|
| no profile for the repo | one line "no profile for `<key>` — running setup", run `sin-flow:setup`'s onboard in this session, then continue |
| `gh` not logged in, `jq` missing | stop on one line with the fix (`gh auth login`) |
| measurement route or a source unavailable now | continue; step 3 records "not measured: <source> unavailable (<reason>)" |
| `work/` not a git repo or no remote | one warning line, continue |

Resolve the key, the profile and the grid row `ingest-reader` with `${CLAUDE_PLUGIN_ROOT}/skills/ingest/reference/key-and-ids.md` § Key and profile.

Then, whatever validate printed: `sin-flow-profile <key> get repo.fork` prints a slug → upstream mode: read
`reference/upstream.md` once; its § Rules to read run before step 1.

**Which sources and exits this repo has** follows from the profile:

| enabled | when |
|---|---|
| sources: issue URL, `GH-N`, words, screenshot, log, draft | always (`GH-N` needs issues on the remote) |
| source: Slack permalink | the profile has `integrations.slack`, or the Slack read tools are connected |
| source: Rollbar item | the profile has `integrations.rollbar` (the MCP server name is its value) |
| source: `epic N`, `N-M …` | the profile has `tracker.id: N-M`; the backlog it reads is the one `## Tracker` names |
| exits: plan, hotfix, investigation | always |
| exits: data-fix, answer | a support channel exists — `integrations.slack` or `integrations.rollbar` — or the source is someone else's issue |

A source or exit the profile does not enable is said in one line with the profile key that would
enable it; then the nearest enabled one is used. How each source is read: `reference/sources.md`.

## Ids and the notes folder

Every run owns `~/.claude/sin-flow/work/<key>/<id>/`. Take the id from `${CLAUDE_PLUGIN_ROOT}/skills/ingest/reference/key-and-ids.md` § Ids and the notes folder.

---

# The front — same on every exit

## 1. Read the source in full

**Latest comment first** — most issues are reopens, and the remaining defect is rarely what the body
says. A thread: every message, then every file; screenshots carry the account and the date nobody
typed. Name the last message you read, with its date, before the user asks "did you really read
all the messages?". A screenshot or quote: name what it shows — page, record, date — before touching a file.
Rollbar: the item title is a template; the occurrence is the fact, and its version matters (§ 5,
release gap).
No tool of the MCP server that the profile names for a source (ToolSearch on the server name finds none): MCP servers
belong to one config dir, so this account does not have that server. Say so in one line, with the server name and
`$CLAUDE_CONFIG_DIR`, before any other route to the source.

**Then the repo's own reference for the area, one section at a time.** The domain index or architecture
docs the repo's `CLAUDE.md` names, the backlog `## Tracker` names, and in upstream mode also the files of `reference/upstream.md` § Rules to read — grep for the area's terms, read
by line range. Then the nearest existing record on the same area: earlier seeds and findings in
`~/.claude/sin-flow/work/<key>/*/` (`grep -l`). A decision already locked there is quoted, not reopened.
Check memory for anything the user has rejected in this repo.

## 2. Verify in code

**The ticket text is a claim, not a fact; so are the user's words.** Find the code path and read it —
the condition, the query, the job, the component — at `file:line`. When the profile lists
`consumers`, open the consumer's checkout and read how it calls this repo and what it does with the
response: the consumer side often decides whether the bug is ours at all.

**Read code at a fetched ref.** The shared checkout stays on its branch (§ Hard
boundaries), so its files can be weeks old. Run `git fetch origin`, then read with `git show origin/<branch>:<path>`
and `git grep <pattern> origin/<branch>`. `<branch>` is the branch that runs where the report comes from, as the
repo's `CLAUDE.md` names it. None named: the base its profile resolves (`repo.base`, else the GitHub default branch).
Every other repo you read, a consumer or a sibling, takes its branch the same way from its own `CLAUDE.md` and
profile. Each analyst brief names the ref of each repo. A claim read at another ref is not
carried forward.

More than two files → fan out `sin-flow:read-only-analyst` agents (grid row `ingest-reader`), one narrow question each, all in
one message, `file:line` in a reply of ≤ 40 lines; relay only its conclusion. An agent's report is a
reading, not a fact, until step 3 measures it or you read the lines yourself. Every claim carried
forward is tagged **measured**, **read at `file:line`** or **inferred**. A "no" in chat is a claim
too ("nothing to move", "the code is not the cause"): say what you read and what you did not read.

History and owners, before the first answer: `sin-flow-gh pr list --repo <slug> --state all --search "<n> OR <keyword>"`,
`git log -S '<condition>' --oneline -- <file>` and `git ls-remote --heads origin | grep -iE '(^|/)<id>([/-]|$)'`, with
the ticket's own `<id>` from `reference/key-and-ids.md` § Ids and the notes folder: the id in `## Tickets`, which is the ticket's own. A merged PR means the work is done, unless a newer comment
reopens it. A bug fixed once before is a regression or a release gap. Another person's open PR or branch means the
ticket is theirs: say who, and drop it from the units.

## 3. Measure

Read `${CLAUDE_PLUGIN_ROOT}/skills/ingest/reference/measure.md` and follow it. Skip it only when the request claims no number, and say so in the first message.

---

# Talk — the user is in the loop here

## Context discipline

- **No `ScheduleWakeup` polling.** Dispatch, end the turn; each agent's notification wakes you.
- **`CTX GUARD` in a tool result means hand off now:** verdict `plan`, seed with what is verified and
  every open point under `## Open decisions`, then the hand-off. A half-measured seed in
  `sin-flow:plan`'s hands beats a full one this session can no longer afford.

## 4. Talk to the user

The first message, in the user's chat language: one plain sentence with what happens and why, with no repo,
table or `file:line` in it. Then the evidence for each half and the recommended exit. Questions come last.
A cause that you only read in code is "not checked" there. Run the read-only check that proves it before you
offer options, and do not ask for permission to run it.

**Then one question per turn.** Each question names the decision, two or three options, and your pick
with why. Product decisions only — contract, semantics, what a number counts, what the user
sees, a new column or param. Decide names, file placement and spec structure yourself.

- **Look for the answer before you ask.** Before a question, check whether the code, the platform or
  the docs already answer it. If one does, record it as your decision with its `file:line` or link,
  and go on. Existing behaviour answers a question only when the request does not ask to change
  it.
- **Admin and low-usage internal surfaces get no questions and no design pass.** Reuse the closest
  existing pattern there and record it as your decision.
- **The user's one-word answers are decisions.** "yes", "no", "the first" — record each, dated, under
  `## Decisions (locked with the user, <date>)`; each answer stays final here and downstream.
- **A reversed decision → re-measure, then edit.** The numbers behind the old course are no longer
  the argument; run the query the new course needs, then rewrite.
- **"don't know" / "skip it" → `## Open decisions`**, with who decides and what it blocks. On
  `hotfix` you write the `Ruling:` yourself (your option and why); on `plan` and `epic`,
  `sin-flow:plan` writes it. Nobody downstream asks the user again.
- **"same issue"** → reuse that ticket; the PR carries the same id.

---

# Verdict — exactly one exit

## 5. Verdict and exit

State the exit in one line with its reason — «hotfix: one condition in one file, every decision
locked, no doc says otherwise» — **and run it in the same turn.** The exit, the owning epic and the
id are yours; the user's word changes a verdict, it does not start one, and no hotfix criterion depends on it. The one wait: a question that would
change the verdict is still open — ask it, then act. A question that changes only the seed follows the
`ingest_wait` option (`sin-flow-profile user ingest_wait`): `answer` — ask it, then act; `pick` — ask it,
write your pick under `## Open decisions` as `default: <option>`, and run the exit in the same turn. After the tab opens, keep
the seed and each file already in `evidence/` as they are; write a new fact to a new `evidence/` file and send its path to the plan tab in one message: `SendMessage` to the tab's name. When `ListAgents` does
not list that name (the tab runs under another account), send it through the terminal the `handoff` option
names, then read that terminal once to confirm the tab took it. A send that fails with `terminal_not_found`: find
the live terminal by its title in `orca terminal list --json`, send once more, and keep its new handle.

| Exit | When | Produces | Hands to |
|---|---|---|---|
| `plan` | a defect or change with decisions to lock, or anything failing a `hotfix` criterion | tracker unit(s), own worktree each, seed `plan.md` + evidence | `sin-flow:plan` in a new tab |
| `hotfix` | all five hotfix criteria below | own worktree, one-block `plan.md` with `exit: hotfix` | `sin-flow:exec` in a new tab → PR, no question |
| `data-fix` | the code is right, specific rows are wrong | a recipe in the `support/` of the profile or of its `extends` profile + a reply draft | a human runs it |
| `answer` | nobody needs code | a reply draft, evidence linked | the user |
| `investigation` | the mechanism is not proven, the behaviour is by design, or the fix belongs to work not yet taken | `work/<key>/<id>/investigation.md` | the user, and the exit the finding names |

**Hotfix criteria — all five, or it is `plan`:**

1. one condition, in one file (specs excepted), and the plan fits one block;
2. no product decision — the correct behaviour is already written in the ticket, a spec or the
   repo's docs, or every open point is ruled;
3. no migration, no new column, endpoint or param;
4. no sensitive path — `.claude/sensitive-paths.txt` (or the profile's `sensitive_paths`) and the
   sensitive section of the repo's `CLAUDE.md`; a sensitive area stops the skill before any plan;
5. no sibling unit it must wait for.

The exact procedure per exit — ticket map, worktree, seed and one-block plan format, mirror to the
issue (never in upstream mode), hand-off command and its exit codes, the support recipe, the reply draft, the finding — is
in `reference/exits.md`. Read the section for the chosen exit, and only it, before acting.

The `epic` source has its own front (scope from the backlog, one analyst per story, dispositions,
then one question per turn) and ends in the `plan` exit for the whole batch:
`reference/sources.md` § Epic.

### A release gap found on the way

When the fix is merged and the failing environment lacks it, read `${CLAUDE_PLUGIN_ROOT}/skills/ingest/reference/report.md` § A release gap found on the way.

---

## Report

Close every run with the block in `${CLAUDE_PLUGIN_ROOT}/skills/ingest/reference/report.md` § Report block, whatever the exit. A run that cannot fill `verdict`, `evidence` and `hand-off` is not finished.
