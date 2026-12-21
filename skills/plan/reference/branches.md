# Plan Step 1 — a waiting unit and the own checkout

**A unit that waits for another unit starts its work at once.** In this repo, its branch is the base (above),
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
(`git worktree remove`), then
`sin-flow-worktree --repo <repo> --name <id>-<slug> --branch <branch> --base origin/<base>` with the branch from the
profile's convention (`git.branch`, else `<prefix>/<type>/<id>/<slug>`) and write its `path:` into the
plan's `worktree:` line. It makes an Orca workspace or a git worktree as the `workspace` option says; `state: resume` → note
`resume`. When it prints `mode: orca`, keep its `shell:` and close it as `skills/ingest/reference/exits.md` says once the hand-off prints `opened:`. When it must
sit on an unmerged branch or PR, `git merge --no-edit <that head>` in the worktree moves it there (`origin/<that head>` only when the branch is on `origin`). Every
analyst and the auditor read code only in that worktree.
