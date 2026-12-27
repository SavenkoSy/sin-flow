# Exec final gate and final review, once, through the review pipeline

1. **Gate.** Cadence not `wave` → `sin-flow:shipper` `gate`, `label: final`; red handled as the wave gate.
2. **Commit.** `sin-flow:shipper` `local`: branch and commit, no push.
3. **Package.** `bash ${CLAUDE_PLUGIN_ROOT}/skills/review/reference/build-package.sh exec <base> <workspace>/final-review
   --intent <plan path> --notes <workspace>/progress.md --depth <thorough when the profile folder has review-team.md,
   else quick>`. It prints only `<pkg>`; exit 3 is the round cap of step 6, any other non-zero exit is a broken call — fix it, and build each package with this script. Check
   `grep -c '^diff --git' <pkg>/diff.patch` against the union of all `FILES`, then `cat
   <workspace>/global-constraints.md >> <pkg>/rules.md`.
4. **Run** `${CLAUDE_PLUGIN_ROOT}/skills/review/reference/pipeline.md` as written, every lens as `subagent_type:
   sin-flow:reviewer` on its `lens-<lens>` grid row. Ledger each return line and each `reviewers.sh` line. Read
   `<pkg>/verdict.md` only. Render the review file into the reviews folder as
   `<key>-<branch>.md` (`-<sha8>` added when that file holds another commit's review).
5. **Rows → one fix dispatch.** `reproduces` and `possible` rows of every severity go into ONE fix dispatch (grid role
   `fix`), every K block verbatim, plus the ledger's `Ruling:` lines; a fix that reverses a ruling is a regression. A
   `possible` row is fixed the way it proposes, with a spec asserting the fixed behaviour. Two exceptions only: the
   plan's text already accepts this exact risk, or the measurement the row's `settle` names was run and refutes it —
   ledger `final-review settled: K<n> — plan:<line> «<quote>»` or `— measured: <number, filter>`. «Reopens a plan
   decision» without a quoted line, «a new mechanism», «outside this ticket», «a separate PR» are not exceptions.
   Rejected rows → one ledger line `final-review rejected: <n> (<reason> <count>, …)`.
6. **After the fix**: `sin-flow:shipper` `gate` (the shipper pushes only a tree a gate ran green
   on), then `local` (`commit` once a PR exists) — a new commit. With `review-team.md` in the profile folder or
   `merge.auto` `shadow` or `on`, review until clean before the ship: steps 3–5 again on the fix commits only (`build-package.sh exec <SHA= of the previous round's
   manifest.env> …-<round> --depth quick --round <round>`), no extra reviewers; stop when verify keeps no row step 5
   does not settle, at most 3 rounds: ledger `final-review round <k>` before each package. Exit 3 with `round cap:`
   is the end of the loop, not a stop of the run: ledger each row still open as `final-review open: K<n> — <claim>`,
   then go on to step 7 and the ship. With neither → one scoped re-review before the gate.
7. **Pre-ship reviewer** — when `review.preship_agent` is set: after step 6, dispatch that `subagent_type` once (grid
   role `preship`) with `<pkg>/diff.patch`, the plan path and one ask: review this diff as you review this team's PRs.
   Its points go through step 5, then step 6. The type is not available → ledger `preship: <type> not available`.
