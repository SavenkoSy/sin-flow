# Stacked plan: a plan header with `after:`

Read by `skills/exec/SKILL.md` at Finish 2 and at `reference/after-pr.md` § Solo step 4, only when the plan header has `after:`.

## Ship (Finish 2)

Pass `draft: true` to `sin-flow:shipper` mode `ship`. Read the `repo` cell of the `after:` row in the spec. It tells
same repo from other repo. At this point the header `base:` is the first branch.

Same repo: first start one background Bash with `run_in_background`, and end the turn:
`deadline=$(( $(date +%s) + 86400 )); until git ls-remote --exit-code origin <base> >/dev/null 2>&1 || [ $(date +%s) -gt $deadline ]; do sleep 60; done`.
The notification of the finished background Bash wakes the session. Then dispatch one `sin-flow:implementer` (grid
role `rebase`) to run `git rebase <base>` in the worktree, as the rebase round does. Then run `ship`. If the remote
base is still absent after the loop, hold the ship dispatch. Write one line to the user. The plan stays `status: verified`.

## Merge (`reference/after-pr.md` § Solo step 4)

Run `sin-flow-gh pr list -R <first repo> --head <first branch> --state merged --json url -q '.[0].url'`. Find the first repo
and branch as `skills/plan/reference/branches.md` says. If the output is empty, stop and write one line: the first unit merges
first. If the first PR is merged, the repo is the same, and `baseRefName` is still the first branch, run
`sin-flow-gh pr edit <PR> --base <profile base>`, then the rebase round (`reference/team-loop.md` step 1). Then go on with
`reference/after-pr.md` § Solo step 4.
