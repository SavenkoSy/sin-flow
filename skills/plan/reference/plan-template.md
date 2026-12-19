# Plan template

`sin-flow:plan` Step 6 writes `~/.claude/sin-flow/work/<key>/<id>/plan.md` in exactly this order, in English.
`<unit>` is a ticket (`GH-N`, `<PREFIX>-N`, `#N`) or a story (`N-M`), as the tracker names it.
A section with nothing in it says so on its own line. Never drop a section.

```markdown
# <id>: <one-line title>

status: verified, ready to execute · <date> · <model>
profile: <key>
repo: <slug>
base: <branch> @ <real sha>

exit: <carried from the seed: plan | epic>
branch: <branch per profile convention> (new | resume)
worktree: <path>

source: <carried from the seed, one line for each source>
ticket: <carried from the seed>

spec: <carried from the seed, when present>
after: <carried from the seed, when present>
check: <carried from the seed, when present>
measure: <measure.doc path | none> · sources used: <names | none>

RULING_NEEDED: measure before exec, <units>          ← only for a claim that Step 4 did not measure
RULING_NEEDED: owner UI, <units>                     ← only when a UI row waits for the user

## Decisions (locked with the user, <date>)
<the seed's locked decisions, verbatim, with the date. If none: "none: thin seed">

## Open UI questions                                  ← only when the header has RULING_NEEDED: owner UI
- <unit>: <what the user of the page sees> · options: <2 or 3, each with what changes for the user> · pick: <one, why> · shots: <before and after, 390 and 1280>

## What the measurement changed
| unit | seed assumed | measured |
<only the units that moved. If no unit moved, write "nothing moved". The reader doubts that line.>

## Verdicts
| unit | verdict | layer | wave | builder | audit | files owned | depends on | UI |
verdict ∈ ✅ CONFIRMED · ⚠️ CONFIRMED, root cause re-attributed · ⚠️ PARTIALLY, scope shrinks.
Or: ❌ NOT REPRODUCIBLE · 🔴 NOT OURS, upstream · 🆕 STORY (an intake story, nothing to reproduce).
builder ∈ cheap · mid · hard · strong. A forcing-list hit names its trigger in the row.
`strong` also names the check that is missing.

## Waves
| wave | units | why one wave |

## Measurement
Route: <measure.doc>, preflight <result>.

Browser route: harness `work/<key>/<id>/verify-<id>.mjs`, the exact commands, env from the doc.
Data route: evidence files `evidence/<unit>.md`.
Each probe that the plan uses: query or request · numbers · filter set, or the evidence path.

## <unit>: <title>                                      ← one section per unit, in wave order

### Decisions
<the locked decisions this unit implements, or "none">

### ✅ Verified: <how>
<the raw measurement, pasted as it came. Seed evidence that you use again: its path and the spot-check number.
A route that was down: "not measured: <reason>", and the bounded query is exec step 1.>

### Change
<the exact before and after at file:line in the worktree. The analogue that you copy. Each new file with its path.
The alternatives, and why each one loses.>

### Every copy
$ <exact grep command>
<each hit at file:line → in scope | out of scope, <one reason>. Or: "1 hit, the file that this unit changes">

### Every writer
<for each column that the change writes or reads in a new way: each other writer at file:line, its guard, carried yes | no.
Or: "no column touched">

### Traps
<what the change walks into. Examples: a fix that ships a new bug, a hazard in the plan shape, a redirect that
eats a stream, a stale cassette.
A trap that puts back a file that a tool changed names `sin-flow-restore <workspace> <path>`, never a `git checkout`>

### ↻ Re-verify after the change
<the exact probe command or query, and a before → after table.
It asserts the symptoms of the ticket 1:1 at the rendered layer.>

### Tests
<the test files that exist and what they assert now. What to add. What breaks.
One discriminating test for each named trap. Each new test fails when you revert its hunk.>

### UI checklist                                        ← only when the profile has ui.visual_check
1. <URL> → <what must be visible> (on <ui.device> first when set)

### Not in scope
<what the ticket does not ask for, with the reason.
A defect that you find on the way is its own unit, not a row here. Only a fix in the repo of another team is a row, as prose.>

## Gates
The shipper of exec runs: <gates.commands, or the `gates:` line of `## Inferred`>, cadence <final | wave>.
In upstream mode, it runs the commands that `upstream.md` § Rules to read names.
This plan adds: <for example gates.prepare after the migration in wave N | nothing>.

## Commit plan
One branch `<branch>` off `<base>`, one PR into `<base>`.
Commits, in order: <unit → subject per profile convention>. Migrations come last.
If a schema changed: the restart and migrate steps.

## PR title
<each id that ships code, in ascending order, per profile convention. A no-code ticket is not in the title.>

## Finish line — standing authorization
Exec checks four things: each unit in this plan has its code, its own tests pass, its audit is clean
and the final review is clean. Then `sin-flow:exec` sends the `sin-flow:shipper` agent to push
`<branch>` and open the PR against `<base>`. Exec does this in the same session and does not stop.
This section is standing authorization. The user approved it already.

The executing agent does not ask. It does not offer to commit. It does not end its turn with a
finished diff in the working tree or with a branch that it did not push. Blocked units and units that
exec cannot verify do not hold the PR. Ship the units that passed, and write the rest into the final
chat message.

If the units that shipped code are not the same as the list in this plan, make the PR title again.
Use the units that shipped. Plan, evidence and harness stay in `~/.claude/sin-flow/work/`. Do not
commit them.

## Dispositions
| unit | no code because | action (comment link, status) |

## Found while verifying
<only a fix in the repo of another team, as prose with its owner. All other finds are units above.>

## Rulings
- Ruling: <what>. Why: <why>. Cost if wrong: <cost>.
- Stale decision: <the locked decision> · newer: <the comment, its date> · call: <what the plan does> · evidence: <number and filter, or file:line>
ingest-miss: <quoted seed line that leaves it open> → <the call> (rejected: <alternative>)
```
