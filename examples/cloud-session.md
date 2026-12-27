## Cloud session
This section applies only when `CLAUDE_CODE_REMOTE` is `true`. On a local machine, ignore it.
- This machine runs no other session. Run the commands of `gates.commands` one after the other with `sin-flow-gate`, and use no queue script.
- Work in the product clone of the session, and not in a new worktree.
- The base branch can be newer than the base of this plan. Compare the files of the plan with it first.
- Do each step that needs no key. Write each check that needs a key, a database, or the merged code on the test environment into `progress.md`. Use the heading `## After the merge` and one list item for each check: the command, and what it must show. A local session runs that list after the merge.
- Open no next plan. End when the PR is open, its checks are green and its review is clean.
- Write into `progress.md`: the start, the end, the time of each gate, and each thing that this machine did not have.
