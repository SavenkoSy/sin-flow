---
name: plan
description: 'Plan stage of the flow (sync / ingest → plan → exec), for any repo that has a flow profile. Autonomous, runs on the strong tier in its own tab, never asks the user. Takes a seed or an epic intake from ~/.claude/sin-flow/work/<key>/<id>/, reads every ticket (latest comment first), fans out read-only source analysis, measures each claim through the profile''s measurement route, reconciles the two, and rewrites plan.md in place in English — one block per ticket or story with the measured evidence, the exact change, every copy and every writer, re-verify, tests, waves, builder/audit, gates from the profile, and a Finish line that is standing authorization for exec. Mirrors the plan to the GitHub issue when the profile says so (never in upstream mode), dispositions no-code tickets, then hands off to sin-flow:exec in a new tab. Use when invoked as "/sin-flow:plan [id|path]", or asked to verify/plan a batch, an epic or a ticket before coding.'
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
  reference/harness-template.mjs   browser probe harness; every repo value comes from env (Step 4)
```

Chat with the user in the `chat_language` option (`sin-flow-profile user chat_language`), or in the language the user writes in when it is absent. Headings and fixed phrases defined here are rendered in that language. Files, commits, PRs and issues are always English.

**Cloud session.** `CLAUDE_CODE_REMOTE` is `true` and the `handoff` option is `cloud` → read
`${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/cloud.md` first and follow it. In each other session, skip this line.

**Under a coordinator.** The brief of this session names a front and a unit → read `${CLAUDE_PLUGIN_ROOT}/skills/coordinator/reference/worker.md` first and follow it. In each other session, skip this line.

## Arguments

| Invocation | Meaning |
|---|---|
| `/sin-flow:plan` | the newest `plan.md` under `~/.claude/sin-flow/work/<key>/`, `<key>` resolved from the cwd |
| `/sin-flow:plan <id>` | `~/.claude/sin-flow/work/<key>/<id>/` — `<id>` is whatever the folder is named (`gh-<N>`, `batch-<N>`, `epic-<N>`, `<N-M>`); carry it unchanged into branch, tab and progress lines, never parse it as a number |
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

**Never ask the user anything.** Every question belongs to ingest. A point the seed left open is
yours: decide it, write it into the plan's Rulings (Step 6), move on.

**The one exception: a UI row is the user's call.** It applies when the profile sets `ui.visual_check`.
A UI row adds a visible element or control to a page, or changes the look of a component that more than
one page renders. The user's own decision covers it: a line in the seed's `## Decisions (locked with the
user, <date>)`, or ticket text that names that element. A line that an agent wrote never covers it, also
when it is called locked: a Ruling, an `ingest-miss:`, a plan decision, a note that says the agent decided.
Any other UI row is never a Ruling. It gets a drawing and waits for the user (Step 6, **UI rows**).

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
guesses the mechanism — believe the symptom, never its root-cause section. **A reopened ticket** may
describe a defect that no longer exists: the body is the original complaint, the last comment is a
different defect in the same code, and the reopen itself may be a stale deploy.

---

## Step 1 — Base, worktree, seed

`git fetch origin`. Base = the seed header's `base:`, else the profile's base (`repo.base` or
`## Inferred`). Record the real SHA of `origin/<base>` — the seed's recorded base is usually stale and
the header must not lie. When a unit depends on an unmerged branch or PR in this repo, that branch is the base.
The unit's PR is a draft against it. GitHub moves the PR to the profile base when a person deletes that branch
after its merge. Never write "start after the merge". The header `after:` and the spec `## Map` row give that
branch: the `plan` cell, then its `branch:` line. Write it in the header as `base: <that branch> @ <sha>`. If
the branch is only local, use the local ref, not `origin/`.

**A unit that waits for another unit never waits before its work.** In this repo, its branch is the base (above),
also when it has no commit yet. Its `work/<key>/<first id>/plan.md` is the contract: each Step 3 brief reads it.
**In another repo** (the `after:` row names it), do Steps 2 to 9 the same way, with the base of this repo. Then, before
Step 10, find its PR: `sin-flow-gh pr list -R <its repo> --head <its branch> --state all --json url,state -q '.[0]'`.
`CLOSED` and not merged: one line to the user, and stop. No PR: write one line to the user, `Plan <id> is ready and waits
for the PR of <first id> in <its repo>. It stops after 24 h.` Then start one background Bash with
`run_in_background`, and end the turn:
`deadline=$(( $(date +%s) + 86400 )); until [ -n "$(sin-flow-gh pr list -R <its repo> --head <its branch> --state all --json state -q '.[0].state')" ] || [ $(date +%s) -gt $deadline ]; do sleep 60; done`.
The notification wakes the session. Run the lookup again. No PR: write `Plan <id> stopped: no PR of <first id> in 24 h.`
and end. `OPEN` or `MERGED`: write `sin-flow-gh pr diff <url>` to `<work>/first-pr.diff` and `sin-flow-gh pr view <url> --json
headRefName,headRefOid,files` to `<work>/first-pr.json`. One `plan-audit` reads `first-pr.diff` in full against the
plan and names each line that the diff breaks. Fix each hit, then go to Step 10.

**Own checkout.** A seed whose `worktree:` line names a checkout keeps it, on its branch. Otherwise
remove this repo's `.claude/worktrees/*` whose PR is merged or closed and whose tree is clean
(`git worktree remove`, never `--force`), then
`sin-flow-worktree --repo <repo> --name <id>-<slug> --branch <branch> --base origin/<base>` with the branch from the
profile's convention (`git.branch`, else `<prefix>/<type>/<id>/<slug>`) and write its `path:` into the
plan's `worktree:` line. It makes an Orca workspace or a git worktree as the `workspace` option says; `state: resume` → note
`resume`. When it prints `mode: orca`, keep its `shell:` and close it as `skills/ingest/reference/exits.md` says once the hand-off prints `opened:`. When it must
sit on an unmerged branch or PR, `git merge --no-edit <that head>` in the worktree moves it there (`origin/<that head>` only when the branch is on `origin`); never
`git reset --hard`. Every
analyst and the auditor read code in that worktree, never in the shared checkout.

**Read the seed.** It always carries the header (`profile:`, `repo:`, `base:`, `exit:`, `status:`, `branch:`,
`source:`, `ticket:`, `worktree:`),
the units and file clusters. A seed from ingest or an epic intake may also carry `## Problem`,
`## Root cause (measured)`, `## Evidence`, `## Decisions (locked with the user, <date>)`,
`## Open decisions`, `## Not in scope`; an epic seed (`exit: epic`) adds `## File ownership` and
`## Dependencies`, which seed the waves:

- **Locked decisions are binding.** Copied verbatim into the plan, cited where a change follows from
  one, never reopened.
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
decision is stale. Do not ask the user. Decide which of the two the measurement supports. Write one
`Stale decision:` line in the plan's Rulings with the decision, the comment, your call and its evidence.
Exec reports that line in its final message.

**For a reopen, the last comment is the ticket.** Note per ticket: the layer, any question QA left
explicitly unverified (those are yours), and what would *disprove* it — that is the probe.

**A suggested fix may not be buildable** — one probe settles it before the plan builds on it.
**Look for a teammate's fix first**: `sin-flow-gh pr list -R <repo.slug> --search <N>` and the new branches from the fetch;
a teammate already carrying it → the ticket is dropped and the measurement goes on the issue — in upstream mode the measurement stays in `work/` and the plan row names the other PR.

## Step 3 — Source analysis fan-out, one message

One `sin-flow:read-only-analyst` per ticket or story (or tight pair), all in one message so they run
concurrently. Give each the text you already fetched — never make agents re-fetch. A brief carries:

- the defect or story as measured or decided, quoted, with numbers and the owned-files row;
- the files to read **in full**, in the worktree;
- **competing hypotheses named** — an agent given a list argues, one given none confirms the ticket;
  and an explicit instruction to say when the ticket's root cause is wrong;
- the repo's constraints from its `CLAUDE.md` and the profile's `## Never`; in upstream mode also the files of `upstream.md` § Rules to read;
- the required reply, ≤ 60 lines with `file:line` and quoted code: verdict; mechanism; exact
  insertion points and **the existing analogue to copy** (a new pattern is a finding, not a default), the analogue checked against each `## Never` line, and an analogue that breaks one is a finding, never the pattern to copy;
  new files with full paths; the minimal change as before/after; migration shape if any; a re-verify
  assertion with expected before→after values; tests — which files, what they assert now, what to
  add, what breaks; i18n keys when the repo has locales;
- **every instance of the defect class**, not the one QA found;
- when the change touches a query, a list endpoint, a job or a loop over rows: the new query as SQL
  (`.to_sql` or literal) and the tables and filters it hits — you EXPLAIN it (Step 4);
- a perf note against the repo's page budget for any user-facing surface, when its `CLAUDE.md` has one.

Upstream § AI ban found → the plan header `status: blocked — <quoted line>`, no hand-off.

**Agents never drive a browser or run probes.** Source analysis fans out; measurement stays with you.

## Step 4 — The measurement route

The route is the profile's `measure.doc` and `sources.*`, its `extends` profile included. Nothing else.
If the `extends` profile has a different `measure.doc`, read that doc in full too. Read the doc **in full**
before the first probe and measure only the ways it prescribes; never print a credential, a
connection string or an env file, and never a value the doc marks private. Read
`reference/probe-traps.md` before writing any probe.

**Preflight: check.** Run `measure.preflight` (or each source's `preflight`) before
Step 3. Down and the source has `tunnel` → run the `tunnel` string verbatim as its own Bash call,
nothing chained to it, then the preflight again. Still down → one status line `<source> down —
measuring when it is up`, start `until <preflight> >/dev/null 2>&1; do sleep 15; done` with
`run_in_background`, and keep going with Steps 2–3 and the draft. If it fires before Step 6, measure. If not, every claim that needed it is
`not measured — <source> unavailable (<reason>)`, stays `inferred`, gets its bounded query written
as that unit's first exec step, and the header carries `RULING_NEEDED: measure before exec`.
A probe the auto-mode classifier denies is the same path, with the reason `classifier denied`: do not
retry it and never hand the user a `!` command; write its inbox row (Step 10) and go on
with code reads and `work/` notes.

**`measure.doc: none`** → every number is `not measured — no route`; claims stay `inferred`; numbers
are never invented and never taken from a local or dev database as a volume claim.

**Data routes (SQL, HTTP API).** Read-only queries and requests run by you; no runner scripts, no
writes. Every probe's query or request, the numbers, and the filter set go verbatim into
`evidence/<unit>.md` and the unit's VERIFIED block. A number without its query and filter set does
not count. Dev data is not prod data: never a volume or coverage claim from dev.

**Measure the change's query too.** When the change touches a query, a list endpoint, a job or a loop
over rows: `EXPLAIN (ANALYZE, BUFFERS)` of the NEW query on the route (a write: plain `EXPLAIN`, or
`BEGIN … ROLLBACK` only when the doc allows it); paste query, top plan nodes, rows, timing and filter
set. A local or test DB does not count. If it shows the change needs an index (concurrent), a schema
change or work moved into a job, that is part of this unit — never a separate ticket.

**Browser route** (the measure doc names a browser harness). Copy `reference/harness-template.mjs`
to `work/<key>/<id>/verify-<id>.mjs` and run it there, set its env from the doc (`probe-traps.md` § Browser harness),
sign in **as the account the ticket names**, and write the `deploy` probe first. The script is never
committed. The plan cites that path, and exec runs it from there to re-verify. A probe that mutates shared state captures a baseline
first and restores it last, printing both. One probe per ticket, named for it; keep the variants.

**Deploy state.** Before believing a reopen, establish what the environment is running by whatever
the doc offers; if it offers nothing, write that down instead of assuming.

## Step 5 — Measure and reconcile

Run the probes yourself. **The measurement wins over the agents.** An agent report is a hypothesis
with citations; the probe is the referee. When a probe contradicts an agent, send that agent the
trace with `SendMessage` and make it close the gap — "recommend ONE, say what each alternative
breaks" — never spawn a new one or resolve it yourself. When a probe contradicts the ticket, that is
the finding, written in the ticket's own terms.

**A matching or linking rule** (names, addresses, people, dedup) is measured on the whole set that it runs on, not
on a sample. Print its precision (linked pairs that are wrong) and its recall (true pairs that it misses, also under
another spelling), with ten examples of each, against the rate that the ticket or the user names. No route for the
whole set → write the bound, and the unit gets `builder: hard`.

**A probe that produced one sample and stopped has measured nothing** — treat a suspiciously clean
result as a broken probe until proven otherwise. ≥ 5 reps for anything intermittent, every rep
printed. The layer you measured is part of the claim: "the API returns X" is not "the page shows X".

**Seed evidence is reused, not redone.** Per `## Evidence` entry: run one of its queries, compare one
number. Agrees and the base has not moved past its files → cite it by path with the spot-check number.
Disagrees or the base moved → re-measure in full and say which line went stale. An entry missing
query, numbers, date or base SHA is a claim and is measured as today.

## Step 6 — Write the plan in place

Same folder: `work/<key>/<id>/plan.md`. **English.**
Shape and order: `reference/plan-template.md` — follow it literally. The parts that carry judgement:

**Verdicts — `builder` and `audit`** are the two fields exec reads before dispatching. You assign them
because you measured and wrote the change; exec may raise either with a logged reason, never lower.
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
after a migration. Exec's shipper runs them — the plan names only what a unit adds. Never a command
that resets, drops or seeds a dev database. Upstream mode: the commands
`upstream.md` § Rules to read finds replace the `gates:` line and are written into `## Gates` — exec passes them to every gate.

**Commit plan and PR title** follow the profile's convention (`git.commit_subject`,
`git.commit_unit`, `tracker.id_prefix`; else `[<ID>] <title>`); upstream mode: the format `upstream.md` § Rules to
read names, else plain `<title>`. The PR title lists every id that
**ships code**, ascending — a no-code ticket never enters it. Migrations commit last.

**Rulings** — every point you decided, one list item each in the template's shape. An open decision
the seed left: `ingest-miss: <quoted line> → <the call> (rejected: <alternative>)`, reversible option
taken. Exec never halts on either.

**UI rows** — each UI row that no decision of the user covers (§ Never ask). Start the app from the worktree as
`${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/visual-check.md` § Where and § How say. Open the real page on that
server. Change only the asked part in the page, with the repo's own classes, never a redraw. Take the page
before and after, at 390 and at 1280 wide, into `work/<key>/<id>/drawings/`. Read each shot. Write one entry for
each row under `## Open UI questions`: what the user of the page sees, two or three options, your pick and
why, and the shot paths. The header carries `RULING_NEEDED: owner UI — <units>`. The Finish line does not
cover such a unit until the user's answer is a line in `## Decisions (locked with the user, <date>)`.
No server or no data for that page → the entry says so, and the unit still waits. A folder that the app needs has no
`node_modules` → run its CI install step there first, as exec Setup 4 names it.

**Every unit that changes what a page shows** (the profile has `ui.visual_check`). A design file or mock that the seed
or the ticket names is the contract: keep its layout, place and style. A change to it is a UI row. Before the `Change`
block, read two or three sources of the same pattern: the profile's `## UI library`, the nearest page of the app with
that pattern, one published guideline. Name each in `Change` with the rule it gives.

**Finish line** — copy the section from the template verbatim, filling branch and base. It is
standing authorization; a plan that ends at "ready to commit" is unfinished.

**Mirror.** The local `plan.md` is the truth. `sin-flow-profile <key> mirror` prints the route; never mirror in upstream
mode. `off` → no mirror. A script path and a `ticket:` other than `none` → `sin-flow-mirror plan.md > mirror.md`, then `<script> put <ticket> mirror.md`,
and `<script> add <ticket> <file>` for each new evidence file from its own `sin-flow-mirror` copy, never split
(`skills/setup/reference/user-scripts.md`). `github`: one comment on the issue, created once and edited in place
(`gh api -X PATCH repos/<slug>/issues/comments/<id> -F body=@mirror.md`). Never write the plan over an issue body, also
not on the user's own issue: the body is the ticket text. `sin-flow-mirror --comment plan.md >
mirror.md` writes its first line `<!-- sin-flow:plan <id> -->`: never add it by hand. The comment to edit has that
same first line. Else a comment with the first line `<!-- sin-flow:plan -->` and the same second line as `mirror.md`.
Else create one. Never take a `sin-flow:plan` comment of another plan. Over 60 000 bytes → `sin-flow-mirror --comment plan.md
<dir>` writes and prints `<dir>/plan-mirror-<n>.md`: part 1 goes where `mirror.md` goes, each next part is the comment
with its own first line `<!-- sin-flow:plan <id> part <n> -->`, edited in place the same way. Never split by hand. Each new evidence file → one
`sin-flow-gh issue comment --body-file`, from its own `sin-flow-mirror` copy without `--comment`. The script strips every local path.
`sin-flow-gh issue comment` fails with a `GraphQL:` error → post the same file once through REST:
`gh api repos/<slug>/issues/<N>/comments -F body=@<file>`.
A multi-ticket plan goes to every ticket's issue.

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

**Do it** — only when the tracker is GitHub issues and not in upstream mode — there the disposition is the unit's row in the plan. Per no-code ticket:

- **comment the evidence** — the measurement verbatim, the mechanism, an executable re-verify, and
  any by-design behaviour that looks like a bug. Unproven reason it no longer reproduces → say it is
  unproven and list the candidates. Never a comment that reads as "QA was wrong".
- with `tracker.board` and `tracker.write.status: on`: if verified fixed or verified not-reproducible,
  move Status to the board's QA column by name, one command per ticket with literal values:
  `sin-flow-gh project item-edit <number> --owner <owner> --url <issue url> --field Status --value <QA column>`.
  `tracker.board` is `<owner>#<number>`. The column name, and the field and option ids for a `gh` older
  than 2.97 (no `--field`), are in `~/.claude/sin-flow/profiles/<key>/board/rules.md`. The Bash shell can
  be zsh, which does not split an unquoted `$var`: never pass ids or ticket pairs through `set -- $var`.
  Every other no-code verdict (a person or a product decision blocks it, the fix is in another repo
  or an environment value, the behaviour is by design): move Status back to `claims[<n>].from` in
  `~/.claude/sin-flow/profiles/<key>/board/state.json`, else to the first entry of `scope.statuses`.
  With `tracker.write.assign: on` or `own`, also set the assignees back to `claims[<n>].was`. A person blocks it:
  also write an `ingest-miss:` line. In each case, name the blocker and what unblocks it. A switch that is off or absent: no board write, and the
  plan row says `board: not written (switch off)`. **Never `Blocked`. Never close** — the close is not ours.

A local tracker: the disposition is the unit's row in the plan (`no code — <why>`).

## Step 9 — Report, in the chat language

≤ 12 lines, lead with **what the measurement changed**: verdict per ticket one line each; every
re-attributed root cause and to what; every ticket that left and where; traps found (a fix that
would have shipped a new bug); dispositions with links; each stale locked decision with the call
you made; branch, PR title, and the `RULING_NEEDED` units if any. Calls you made are one
line each ("GH-N: BE gate goes too — FE-only measured as a 409"), never a question. The report asks nothing,
except the `owner UI` entries: each one as a question with its options, your pick and its shot paths.

## Step 10 — Hand off to sin-flow:exec and end the turn

The coding stage starts **immediately** — no "shall I start?". **The launch is the last write to the
plan file.** A later change goes into the file, and one line tells the user to pass it to the running exec.

**An old ledger.** `work/<key>/<id>/progress.md` that already holds `Plan <id>: shipped` or `Plan <id>: blocked` is
the ledger of an earlier plan in this folder. Before the launch, `mv` it to `progress-<YYYYMMDD-HHMM>.md`.

**The model grid sets the model and the effort of `sin-flow:exec`**, never this session's model. `<level>` is the
highest `builder:` of the plan, in the order cheap, mid, hard, strong:

```
sin-flow-handoff --cwd <worktree> --name exec-<id> --level <level> \
  --goal 'work/<key>/<id>/progress.md has "Plan <id>: shipped <PR-URL>", or "Plan <id>: blocked", or "handoff written".' \
  sin-flow:exec <absolute plan path>
```

**Read the output and the exit code.** `opened: …` — relay it: exec runs in a new tab; never start a second one.
`paste into a new terminal tab …` — no tab: relay the printed command in one line.
`continue in this session: …` — the user chose one session: invoke `sin-flow:exec` with that path here.
Non-zero — nothing started: `1` bad path, `2` bad option or `handoff:` setting, any other code is the
launcher's own (the command is printed after it) → give the user the exact command in one line; never
run `sin-flow:exec` in this session. Never diagnose a subprocess from an empty log: check `git status`, `git branch` and the child transcript first.

This stage writes no auto-memory: what the next run needs is in the plan and its evidence. A tool,
script, hook or hand-off that fails and needs a workaround is a flow defect: in the same turn run
`sin-flow-inbox add plan "<exact error>; <workaround>" "<file:line or ->"`.

## What this skill never does

- File follow-up issues or write a deferred-work file.
- Write a change for a ticket it did not measure.
- Let an agent's report stand where a probe contradicts it.
