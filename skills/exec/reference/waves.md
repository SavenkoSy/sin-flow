# Exec per wave: briefs, dispatch, audit, fix loop, gates, canary

**Briefs first.** One `briefs/unit-<u>.md` per unit, written before the dispatch message; the exec hook denies an
implementer dispatch whose brief file does not exist. First line: read `<workspace>/global-constraints.md`
before anything. Then: files it owns and files it must not touch (the plan's `### Every copy` split in two — no such
block is a plan defect, ledger it), the interfaces earlier units froze, `builder:` / `audit:` verbatim, your rulings
that override plan text, the spec files it runs, its definition of done, and the sibling note — other implementers
may be editing other files right now; run only the specs and files the brief names. Exact values live only in the
brief; a subagent works from its brief alone.

**Dispatch the wave in one message** (parallel when files are disjoint), at most `max_live_agents`
(`sin-flow-profile user max_live_agents`) live at a time, audits included. Each dispatch carries one line on where the
unit fits, the brief path, the report path `briefs/unit-<u>-report.md`, the branch, its model and effort. Same-shape
small edits in different files → one implementer, the highest `builder:` / `audit:` of the merged rows. Keep the
files of each live implementer apart from the files of the others.

**Return block** `TASK / STATUS / FILES / TESTS / DEFERRED / RULING_NEEDED` (`${CLAUDE_PLUGIN_ROOT}/agents/implementer.md`).
Ledger it. A step that the plan orders is work for the flow: when an implementer returns it as not done, do
it yourself with the flow CLI for it (`sin-flow-restore <workspace> <path>` puts back a tracked file that a tool
changed) or through the shipper, and go on. Such a step leaves the plan unblocked.
A `DEFERRED` line is this PR's work: it enters that unit's fix loop as a finding. A `RULING_NEEDED` line is
yours: `Ruling: …` in the ledger; if it changes the unit, resume that implementer with the ruling. A block that does
not parse → re-dispatch once to a fresh implementer (the unit's level) with the schema restated and the report path
it already wrote; malformed again → ledger it and hand the unit to the final review as unverified. Spend fix rounds on failed checks only.

**Coverage audit**, when the plan says `audit: run` (`skip → run` with a reason; `run` stays `run`). Write
`git diff --no-textconv <base> -- <its files, plus each path of its FILES> > briefs/unit-<u>-diff.txt`, check `grep -c '^diff --git'` against the file list,
dispatch one `sin-flow:read-only-analyst` with the brief, the report and the diff. One question: **what did the brief
require that no test asserts?** Findings only: a requirement with no covering test; a test that passes with the code
it names deleted (only without `gates.spec_cmd`; with it, the canary measures this); a test asserting a constant
production also uses; a listed file the diff never touches; a spec deleted where retargeting kept coverage. ≤ 30
lines. The audits of wave N, any re-review and any adversarial check go out **in the same message** as wave N+1.

**Fix loop, 3 rounds max, per unit.** Round 1 resumes the original implementer with the findings verbatim. Rounds 2
and 3 follow the grid rows `implementer fix-2` / `fix-3`: `same` resumes the original, any other row starts a fresh
implementer on it, at or above the level the unit ran on. Only a failed check counts as a round (a red gate, a failed
spec, an audit finding); a timeout, a tool failure or an unparsable block is a retry on the same row. Each round ends
in a scoped re-review of the fix diff: ADDRESSED / NOT ADDRESSED per finding, plus
`${CLAUDE_PLUGIN_ROOT}/skills/review/reference/lenses/paths.md` on that diff. At the cap, rule on each open finding
and ledger it.

**Wave gate** — only when `gates.cadence: wave`. When the wave's implementers returned and every fix loop closed:
`sin-flow:shipper` mode `gate`, `label: wave-<k>`. It returns `STATUS: green | red` and, on red, `TAIL:`. Red →
attribute by the failing paths to a unit and run one fix round there (the tail is the finding). A failing spec no unit
touches → one `sin-flow:implementer` (grid role `fix`) runs it alone 3 times on `origin/<base>` in a scratch copy
(`git clone -q --shared . <scratchpad>/base`, then check out that SHA there; Orca lists each git worktree). Red on the base → `Ruling: base red — <spec>`; green on the base → the same
implementer runs it alone 3 times on this branch: green → `Ruling: flaky under load — <spec>`, red → one fix round for
the unit whose files the spec imports. A ruled spec is left out of the next gate's `commands` (the last
`gate-<label>.commands`) through the runner's own exclude option, written as `**/<file name>` (`()[]` are glob syntax),
and the final message names it. Every later gate of this plan, also after a rebase, passes the last green
`gate-<label>.commands` as `commands`, verbatim: its Node path, test DB and flags are rulings that the bare profile list lacks.

**`sin-flow:shipper` prompt**, every mode: `mode`, `profile: <key>`, `id: <id>`, `work_dir: <workspace>`, plus the
mode's fields (`${CLAUDE_PLUGIN_ROOT}/agents/shipper.md` § Prompt). Its return block (`MODE / STATUS / PROFILE /
BRANCH / COMMITS / LOG / TAIL / PR / MERGE / NOTE`) is all you read. `STATUS: blocked` → its `NOTE` is a finding: rule
or fix, and clear the block by its cause.

**Commit unit** — `git.commit_unit` set → after the wave, `sin-flow:shipper` mode `local` per unit in wave order:
the unit id, its title in English, its `FILES` (one per line), one paragraph on what changed and why. Unset → nothing
is committed until the final review.

**Canary** — when `gates.spec_cmd` is set. After the wave returned, before the next dispatch: one `sin-flow:shipper`
`gate`, `label: canary-<k>`, `commands: true` (the shell `true`: no other gate runs before the canary) and `canary:`
one line per unit (its id, then its `FILES`). `CANARY reverted: green` → that unit's specs pass without its code: a
finding for its fix loop. Then `sin-flow-gate verdict <workspace> <u> <sha | uncommitted> <clean | skipped>` per unit;
append its line to the ledger as printed. `Unit <u>: complete (…)` → move on. `Unit <u>: not proven: …` → a finding
for that unit's fix loop, then the canary again. Go from wave to wave, and decide each point yourself.
