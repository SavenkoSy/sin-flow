---
name: plan
description: 'Plan stage of the flow (sync / ingest → plan → exec), for any repo that has a flow profile. Autonomous, runs on the strong tier in its own tab, decides each open point itself. Takes a seed or an epic intake from ~/.claude/sin-flow/work/<key>/<id>/, reads every ticket (latest comment first), fans out read-only source analysis, measures each claim through the profile''s measurement route, reconciles the two, and rewrites plan.md in place in English — one block per ticket or story with the measured evidence, the exact change, every copy and every writer, re-verify, tests, waves, builder/audit, gates from the profile, and a Finish line that is standing authorization for exec. Mirrors the plan to the GitHub issue when the profile says so (outside upstream mode), dispositions no-code tickets, then hands off to sin-flow:exec in a new tab. Use when invoked as "/sin-flow:plan [id|path]", or asked to verify/plan a batch, an epic or a ticket before coding.'
---

# sin-flow:plan — from seed to a plan a coder can follow literally

Stage 3 of the flow: **sync / ingest → *plan* → exec → review**. It ships no application code and
writes one file, `plan.md`, plus evidence beside it. Every line of the plan is backed by a
measurement, a `file:line`, or is tagged `inferred`.

```
${CLAUDE_PLUGIN_ROOT}/skills/plan/
  SKILL.md                         this file
  reference/plan-template.md       the exact shape of the written plan (Step 6)
  reference/probe-traps.md         measurement traps that bind on every repo, and the browser harness
  reference/harness-template.mjs   browser probe harness; every repo value comes from env (Step 4)```

Chat with the user in the `chat_language` option (`sin-flow-profile user chat_language`), or in the language the user writes in when it is absent. Headings and fixed phrases defined here are rendered in that language. Files, commits, PRs and issues are always English.

**Cloud session.** `CLAUDE_CODE_REMOTE` is `true` and the `handoff` option is `cloud` → read
`${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/cloud.md` first and follow it. In each other session, skip this line.

**Under a coordinator.** The brief of this session names a front and a unit → read `${CLAUDE_PLUGIN_ROOT}/skills/coordinator/reference/worker.md` first and follow it. In each other session, skip this line.

## Arguments

| Invocation | Meaning |
|---|---|
| `/sin-flow:plan` | the newest `plan.md` under `~/.claude/sin-flow/work/<key>/`, `<key>` resolved from the cwd |
| `/sin-flow:plan <id>` | `~/.claude/sin-flow/work/<key>/<id>/` — `<id>` is whatever the folder is named (`gh-<N>`, `batch-<N>`, `epic-<N>`, `<N-M>`); carry it unchanged into branch, tab and progress lines, as plain text |
| `/sin-flow:plan <path>` | that file |

Nothing found → one line naming the newest seed under that key, so one word or a path settles it.

## Step 0 — Profile, silently

Run `sin-flow-profile validate` (resolves the profile from `git remote get-url origin`; fallback the
`profile:` line in the seed header). All green prints nothing. On a failure act as the setup design
says: no profile → run `/sin-flow:setup` onboarding in this session, then continue; `gh` not logged in or
`jq` missing → stop on one line with the fix; a gate not runnable → continue (plan does not run
gates).

The model grid gives the model and the effort of each dispatch. `sin-flow-profile model <role> [level] <worktree>`
prints both, for example `sonnet medium`. Pass the first word as `model` and the second word as `effort`.
An effort of `-` means: pass no effort.

Read once and keep for the whole run: the profile frontmatter (`sin-flow-profile <key> fields`),
`## Inferred` (base, gates, tracker, team, notes, sensitive), `## Measure`, `## Run`, `## Never`.
Read each section with `sin-flow-profile <key> section <heading>`. Read via `sin-flow-profile <key> get <k>` for
a single key.

**Upstream mode** ⇔ `sin-flow-profile <key> get repo.fork` prints a slug: read
`${CLAUDE_PLUGIN_ROOT}/skills/ingest/reference/upstream.md` once; every `gh` call carries `-R <repo.slug>`.

**Decide every open point yourself.** Every question belongs to ingest. A point the seed left open is
yours: decide it, write it into the plan's Rulings (Step 6), move on.

**The one exception: a UI row is the user's call.** It applies when the profile sets `ui.visual_check`.
A UI row adds a visible element or control to a page, or changes the look of a component that more than
one page renders. The user's own decision covers it: a line in the seed's `## Decisions (locked with the
user, <date>)`, or ticket text that names that element. Only the words of the user cover it, also
when it is called locked: a Ruling, an `ingest-miss:`, a plan decision, a note that says the agent decided.
Any other UI row goes to the user. It gets a drawing and waits for the user (Step 6, **UI rows**).

Models: source analysts are `sin-flow:read-only-analyst` on the grid role `analyst`. Use the level `hard`
only for a unit that adds a table, a migration or an abstraction other units build on.

---

## The doctrine — why this stage exists

**A plan written from source reading is not trustworthy enough to code from.** In past batches a third
to two thirds of the tickets changed once measured. A pass that confirms every ticket exactly as filed
is a sign nothing was measured. The causes that made
reopens ship no code, each with its fix:

| Cause | Fix |
|---|---|
| merged, not deployed | a `deploy` probe first (`probe-traps.md` § stale deploy) and a marker in every fix comment |
| a test-harness artifact read as a user symptom | drive the real gesture, print before/after |
| a coverage gap with no defect | accept source confirmation; a comment, not a status flip |

Two failure modes, opposite directions. **A fresh ticket** describes a real defect and usually
guesses the mechanism — believe the symptom and read its root-cause section as a guess. **A reopened ticket** may
describe a defect that no longer exists: the body is the original complaint, the last comment is a
different defect in the same code, and the reopen itself may be a stale deploy.

---

## Step 1 — Base, worktree, seed

`git fetch origin`. Base = the seed header's `base:`, else the profile's base (`repo.base` or
`## Inferred`). Record the real SHA of `origin/<base>` — the seed's recorded base is usually stale and
the header must not lie. When a unit depends on an unmerged branch or PR in this repo, that branch is the base.
The unit's PR is a draft against it. GitHub moves the PR to the profile base when a person deletes that branch
after its merge. Write the base branch in the header in place of "start after the merge". The header `after:` and the spec `## Map` row give that
branch: the `plan` cell, then its `branch:` line. Write it in the header as `base: <that branch> @ <sha>`. If
the branch is only local, use the local ref, not `origin/`.

**Waiting unit and own checkout.** A unit that waits for a PR of another repo, or a run with no named worktree: read `${CLAUDE_PLUGIN_ROOT}/skills/plan/reference/branches.md` and follow it.

**Read the seed.** It always carries the header (`profile:`, `repo:`, `base:`, `exit:`, `status:`, `branch:`,
`source:`, `ticket:`, `worktree:`),
the units and file clusters. A seed from ingest or an epic intake may also carry `## Problem`,
`## Root cause (measured)`, `## Evidence`, `## Decisions (locked with the user, <date>)`,
`## Open decisions`, `## Not in scope`; an epic seed (`exit: epic`) adds `## File ownership` and
`## Dependencies`, which seed the waves:

- **Locked decisions are binding.** Copied verbatim into the plan, cited where a change follows from
  one. Each stays final.
- **An `## Evidence` entry with query text, numbers, date and base SHA is a measurement.** Spot-check
  one number (Step 5); re-measure in full only if it disagrees or the base moved past its files.
- **`## Open decisions`** become Rulings lines (Step 6).

An epic seed is the user's word; read it once. Check whether an adjacent batch the seed names has
started (`git branch -r --list`, `sin-flow-gh pr list -R <repo.slug>`) — a sequencing constraint is only real if it has.

## Step 2 — Read every ticket, latest comment first

When the tracker is GitHub issues, one pass over every ticket, bodies **and** comments:

```bash
for n in <numbers>; do
  sin-flow-gh issue view $n -R <repo.slug> --json number,title,state,labels,body,comments \
    --jq '"STATE: \(.state)\nTITLE: \(.title)\n\n--- BODY ---\n\(.body)\n\n--- COMMENTS ---\n"
          + ([.comments[] | "[\(.createdAt) \(.author.login)]\n\(.body)"] | join("\n···\n"))'
done
```

A local tracker (`tracker.kind: local`) has its story text in the intake; read that slice of the
repo's own artifacts the intake names. A rich seed does not skip this read — a comment may be newer
than the ingest session. If a newer comment contradicts a locked decision, that
decision is stale. Decide which of the two the measurement supports. Write one
`Stale decision:` line in the plan's Rulings with the decision, the comment, your call and its evidence.
Exec reports that line in its final message.

**For a reopen, the last comment is the ticket.** Note per ticket: the layer, any question QA left
explicitly unverified (those are yours), and what would *disprove* it — that is the probe.

**A suggested fix may not be buildable** — one probe settles it before the plan builds on it.
**Look for a teammate's fix first**: `sin-flow-gh pr list -R <repo.slug> --search <N>` and the new branches from the fetch;
a teammate already carrying it → the ticket is dropped and the measurement goes on the issue — in upstream mode the measurement stays in `work/` and the plan row names the other PR.

## Step 3 — Source analysis fan-out, one message

One `sin-flow:read-only-analyst` per ticket or story (or tight pair), all in one message so they run
concurrently. Give each the text you already fetched: each agent starts from it.

The brief of each analyst: read `${CLAUDE_PLUGIN_ROOT}/skills/plan/reference/rows.md` § Step 3 brief list and follow it.

Upstream § AI ban found → the plan header `status: blocked — <quoted line>`, no hand-off.

**Agents read source only.** Source analysis fans out; you drive the browser and run the probes.

## Step 4 — The measurement route

Read `${CLAUDE_PLUGIN_ROOT}/skills/plan/reference/measure.md` § Step 4 and follow it.

## Step 5 — Measure and reconcile

Read `${CLAUDE_PLUGIN_ROOT}/skills/plan/reference/measure.md` § Step 5 and follow it.

## Step 6 — Write the plan in place

Same folder: `work/<key>/<id>/plan.md`. **English.**
Shape and order: `reference/plan-template.md` — follow it literally. The parts that carry judgement:

**Verdicts — `builder` and `audit`** are the two fields exec reads before dispatching. You assign them
because you measured and wrote the change; exec may only raise either, with a logged reason.
`builder` is the level of the unit: `cheap`, `mid`, `hard` or `strong`. The model grid turns it into a model and an effort.
- `builder: cheap` only when the change alters no behaviour (docs, comments, a rename with no
  call-site semantics) — even when the exact code is written out (measured: 4 of 5 haiku (cheap) rows on
  behaviour changes came back for a fix round). `mid` otherwise. `hard` and `strong` only from the forcing list.
- `audit: skip` only for the same no-behaviour set. `run` for everything else.
- **Forcing list → `builder: hard` + `audit: run`**, whatever the size: a path in the repo's
  sensitive list (`.claude/sensitive-paths.txt` or the profile's `sensitive_paths`); without one,
  authorization or roles, money or billing, a migration or the persistence schema, dedup/matching
  constants, an abstraction other units build on. Name the trigger in the row.
  If no gate, spec or probe can check the result of that unit, write `builder: strong` and name the missing check.
- Unsure `mid`/`hard` → `mid` unless the forcing list clearly hits; unsure `skip`/`run` → `run`.

**Waves** from the ownership table: no two units in one wave share a file or an interface; schema
files, routes, locale files and layout/nav components count as shared; **a unit with a migration sits
alone in its wave**; a consumer sits after its producer. One line per wave saying why it is a wave.

**Per unit, every block is required** — `Verified`, `Change`, `Every copy`, `Every writer`, `Traps`,
`Re-verify`, `Tests`, `Not in scope`, and `UI checklist` when the profile has `ui.visual_check`:
- `Every copy` is **the grep and what it found** — the exact command over the symbol, prop,
  predicate or literal the change touches, every hit at `file:line` with in scope / out of scope and
  one reason; a copy with the same defect is always in scope. A fix that leaves an identical sibling
  broken is a recurring QA failure: a required section is a gate, prose is not.
- `Every writer` — for each column the change writes or starts reading differently, every other
  writer (jobs, callbacks, services, raw SQL, merges) at `file:line` with the guard it applies and
  whether the change carries it (measured: would have caught 4 of 17 post-PR defects).
- A trap the plan names gets a discriminating test that ships; every new test fails with its hunk
  reverted; re-verify asserts the ticket's symptoms 1:1 at the rendered layer.
- A unit that must keep behaviour (a refactor, a data or API migration, a replaced library) names a differential
  test in `Tests`: the old code and the new code get the same inputs and must give the same output. A unit with an
  invariant over many inputs names a property test when the repo already has a property library.
- `UI checklist` — numbered, each item `URL → what must be visible`, on the profile's `ui.device`
  first when set; exec turns each into one browser check, so each item is checkable or says why not.

**Gates** come from the profile: `gates.commands` when set, else the `gates:` line of `## Inferred`
(what CI runs); `gates.cadence` (`wave` = full gates after every wave; default final); `gates.prepare`
after a migration. Exec's shipper runs them — the plan names only what a unit adds. Name only a command
that leaves a dev database as it is. Upstream mode: the commands
`upstream.md` § Rules to read finds replace the `gates:` line and are written into `## Gates` — exec passes them to every gate.

**Commit plan and PR title** follow the profile's convention (`git.commit_subject`,
`git.commit_unit`, `tracker.id_prefix`; else `[<ID>] <title>`); upstream mode: the format `upstream.md` § Rules to
read names, else plain `<title>`. The PR title lists every id that
**ships code**, ascending — only a ticket that ships code enters it. Migrations commit last.

**Rulings** — every point you decided, one list item each in the template's shape. An open decision
the seed left: `ingest-miss: <quoted line> → <the call> (rejected: <alternative>)`, reversible option
taken. Exec goes on with either.

**UI rows.** The profile has `ui.visual_check`: read `${CLAUDE_PLUGIN_ROOT}/skills/plan/reference/rows.md` § Step 6 — UI rows and follow it.

**Finish line** — copy the section from the template verbatim, filling branch and base. It is
standing authorization; a plan that ends at "ready to commit" is unfinished.

**Mirror.** The local `plan.md` is the truth. The route is not `off` and the mode is not upstream: read `${CLAUDE_PLUGIN_ROOT}/skills/plan/reference/finish.md` § Mirror and follow it.

## Step 7 — Plan audit before hand-off

One `sin-flow:read-only-analyst` (grid role `plan-audit`) reads the written plan against the code in the worktree and
returns, with `file:line`: every seed unit without a section or a verdicts row; every row without
`builder`/`audit`; every owned file two units claim and neither flags shared; every wave that breaks
a dependency; every method, constant, keyword or i18n key a `Change` calls but neither creates nor
finds defined; every file a change touches that is not in its owned row; every value two sections
state differently; every unit missing `Every copy` or `Every writer`; every claim about existing
behaviour or data with no `file:line`, query or evidence path behind it; every analogue that a `Change` copies and that breaks a `## Never` line. Fix each hit in the plan,
not in the check. Re-mirror if the plan changed.

## Step 8 — Disposition the no-code tickets, now

GitHub tracker, not upstream mode: read `${CLAUDE_PLUGIN_ROOT}/skills/plan/reference/finish.md` § Step 8 and follow it.

A local tracker: the disposition is the unit's row in the plan (`no code — <why>`).

## Step 9 — Report, in the chat language

≤ 12 lines, lead with **what the measurement changed**: verdict per ticket one line each; every
re-attributed root cause and to what; every ticket that left and where; traps found (a fix that
would have shipped a new bug); dispositions with links; each stale locked decision with the call
you made; branch, PR title, and the `RULING_NEEDED` units if any. Calls you made are one
line each ("GH-N: BE gate goes too — FE-only measured as a 409"), as a statement. The report asks nothing,
except the `owner UI` entries: each one as a question with its options, your pick and its shot paths.

## Step 10 — Hand off to sin-flow:exec and end the turn

Read `${CLAUDE_PLUGIN_ROOT}/skills/plan/reference/finish.md` § Step 10 and follow it. The launch is the last write to the plan file.

## What this skill never does

- File follow-up issues or write a deferred-work file.
- Write a change for a ticket it did not measure.
- Let an agent's report stand where a probe contradicts it.
