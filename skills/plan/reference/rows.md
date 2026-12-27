# Plan Steps 3 and 6 — the analyst brief and the UI rows

## Step 3 brief list

- the defect or story as measured or decided, quoted, with numbers and the owned-files row;
- the files to read **in full**, in the worktree;
- **competing hypotheses named** — an agent given a list argues, one given none confirms the ticket;
  and an explicit instruction to say when the ticket's root cause is wrong;
- the repo's constraints from its `CLAUDE.md` and the profile's `## Never`; in upstream mode also the files of `upstream.md` § Rules to read;
- the required reply, ≤ 60 lines with `file:line` and quoted code: verdict; mechanism; exact
  insertion points and **the existing analogue to copy** (a new pattern is a finding, not a default), the analogue checked against each `## Never` line, and an analogue that breaks one is a finding and the plan copies another pattern;
  new files with full paths; the minimal change as before/after; migration shape if any; a re-verify
  assertion with expected before→after values; tests — which files, what they assert now, what to
  add, what breaks; i18n keys when the repo has locales;
- **every instance of the defect class**, not the one QA found;
- when the change touches a query, a list endpoint, a job or a loop over rows: the new query as SQL
  (`.to_sql` or literal) and the tables and filters it hits — you EXPLAIN it (Step 4);
- a perf note against the repo's page budget for any user-facing surface, when its `CLAUDE.md` has one.

## Step 6 — UI rows

**UI rows** — each UI row that no decision of the user covers (§ The one exception). Start the app from the worktree as
`${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/visual-check.md` § Where and § How say. Open the real page on that
server. Change only the asked part in the page, with the repo's own classes, as an edit in place. Take the page
before and after, at 390 and at 1280 wide, into `work/<key>/<id>/drawings/`. Read each shot. Write one entry for
each row under `## Open UI questions`: what the user of the page sees, two or three options, your pick and
why, and the shot paths. The header carries `RULING_NEEDED: owner UI — <units>`. The Finish line does not
cover such a unit until the user's answer is a line in `## Decisions (locked with the user, <date>)`.
Send no question and hand off: exec shows the entries first, and builds the other units.
No server or no data for that page → the entry says so, and the unit still waits. A folder that the app needs has no
`node_modules` → run its CI install step there first, as exec Setup 4 names it.

**Every unit that changes what a page shows** (the profile has `ui.visual_check`). A design file or mock that the seed
or the ticket names is the contract: keep its layout, place and style. A change to it is a UI row. Before the `Change`
block, read two or three sources of the same pattern: the profile's `## UI library`, the nearest page of the app with
that pattern, one published guideline. Name each in `Change` with the rule it gives.
