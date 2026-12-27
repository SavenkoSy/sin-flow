# Exec after the PR: who merges decides the loop

`repo.fork` set → team. Otherwise the profile key `team`; absent → the `## Inferred` team line; neither → more than
one author among the last 20 merged PRs means team. **Team → `reference/team-loop.md`** (its step 1 holds the rebase
round that § Solo also uses). **Solo → below.**

### The option `close_finished` is `on`

`sin-flow-profile user close_finished` prints it. Do the loop of your repo as written, and end the turn when the PR
waits only for its merge. Do not close the tab yourself, and do not stop the watcher. A hook runs
`sin-flow-front sweep`. In a front, or when another person merges, it closes the tab 5 minutes later. When the user
merges (§ Solo, or `merge.auto` is `on` or `shadow`) and no coordinator runs, the tab stays open until the merge,
because your final message holds the question and the pictures. After the merge the sweep does these steps, and you do
them only when you merge or when a `WAKE merged` comes first: the ledger line, `status: merged`, the QA row, the remote
branch, the local base and the workspace. The QA check of the set tests the result. In a repo with no `qa.check`, the
sweep opens this stage again for its checks after the merge.

A new comment, a conflict or a red check after the close opens this stage again. In a front, its coordinator opens it.
The text is `continue: <reason> PR: <url>`: run step 1 of `reference/team-loop.md`, then step 4 for a comment. For
`the checks after the merge`, run only § After the merge of `reference/visual-check.md` and `ci.after_merge`.

### Solo — the user's review

1. **No server.** Bring the app up only when the user asks to look — as the profile's `## Run` says, deep-linked to
   what changed, with one line per changed screen on the path a user takes from the start page (sign-in and role
   included). Start it with `sin-flow-server run <workspace> app "<command>"` and `run_in_background`. Once the user
   approves, run `sin-flow-server stop <workspace>`; if the user rejected something, it stays up.
2. A state the app cannot reach on its own (an empty table, a role) → hand the user a console snippet that uses the
   repo's own write path only; run it only when the user says «you run it».
3. **The auto-merge decision, then the user's verdict.** `merge.auto` is `shadow` or `on` → read
   `reference/auto-merge.md` and follow it first. `shadow` is not a wait: the script
   `sin-flow-automerge <PR url> <workspace>` must run one time for each head, and the ledger gets its `AUTOMERGE` line.
   A PR that merges with no such line in the ledger is a fault of the run. Shipping was pre-authorized, judging is the user's: the user's verdict declares the work done and starts the next
   plan. The user's findings come back **collected**: one implementer (grid role `fix`), the visual check again when a
   rendered surface changed, then one `sin-flow:shipper` gate + `commit` for the batch (with the new `shots` when the
   check ran again); ledger `Round <k>: complete
   (<sha>)`.
4. **Merge on the user's go-ahead.** Run `sin-flow-gh pr view <PR> --json isDraft,baseRefName`. Header `after:` →
   `reference/stacked.md` § Merge first. No `after:` and `baseRefName` is not the profile base → stop with one line:
   the first unit merges first. `isDraft` true → `sin-flow-gh pr ready <PR>`. Then `bash ~/.claude/sin-flow/merge.sh <PR>
   <MERGE from the ship block>` — the user's copy of `${CLAUDE_PLUGIN_ROOT}/examples/merge.sh.example` (absent → copy
   it there first, `chmod +x`). It waits for checks, merges by that method (squash when empty) and prints the merge
   commit. What it removed is only what its output and the disk show. Ledger `Plan <id>: merged <sha>`, `status:
   merged` in the header; one line back; then § After the merge of `reference/visual-check.md` (one
   `sin-flow:implementer`, grid role `visual`). `qa.check: on` → read § Hand-off from exec of
   `reference/qa-check.md` and follow it: a session `qa-<key>` runs the QA check, and this session runs it only
   when the hand-off opens no session.
   `qa.check: manual` → `sin-flow-qa wait <key> <id> <sha> <PR url>`, ledger `QA: waiting`, one line that
   `/sin-flow:qa` runs the check. `ci.after_merge: on` → watch each workflow run on the merge commit to its end (`gh
   run list --commit <sha>`, then `gh run watch <id> --exit-status`); a red run → a fix PR at once, as § After the
   merge of that file says for a `FAIL`. Exit 3 (the PR conflicts with its base) → the rebase round, then `merge.sh`
   once more, no question. Output with `error connecting to api.github.com` → run `merge.sh` once more. Any other non-zero exit → paste its
   output and stop; its lines run only through `merge.sh`.
