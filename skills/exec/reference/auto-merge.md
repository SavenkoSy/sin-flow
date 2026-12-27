# Auto-merge by risk: `merge.auto` is `shadow` or `on`

Read by `skills/exec/SKILL.md` at `reference/after-pr.md` § Solo step 3, after the final message, when the profile sets `merge.auto` to
`shadow` or `on`. No key, or `off` → skip this file, and wait for the user as before.

`sin-flow-automerge` decides and leaves the merge to `merge.sh` at `reference/after-pr.md` § Solo step 4. You follow its line as it prints it.

1. **A plan with `after:`** → skip the script. Its PR is a draft on another branch. Wait for the user.
2. **The review names the head.** A fix commit followed the last review package → run steps 3 to 5 of
   `reference/final-review.md` once more on the fix commits, with `--depth quick`, into `<workspace>/final-review-<n>`. The new
   package then names the head. No fix commit after the last package, or only a merge of the base → skip this step.
   From the third package of the workspace on, a package whose rows are all `low` ends the review: ledger each row as `final-review open: K<n> — <claim>`,
   fix none of them, and go to step 3. The script accepts that package.
3. **Wait for the checks.** Run the script only after the `sin-flow-gh pr checks <PR> --watch` call of `reference/after-pr.md` § Solo ended. A red
   check goes through its fix round first, and then step 2 applies. The script waits five minutes for a check that is
   still pending.
4. **Run the script** in the checkout: `sin-flow-automerge <PR url> <workspace>`. Add `--ui-surface` when a plan unit
   says `UI surface: yes`. Ledger the line that it prints.
5. **Exit 0.** Under a coordinator → merge nothing. Report `ready <PR url>`, as § Merge of
   `skills/coordinator/reference/worker.md` says. Else go to `reference/after-pr.md` § Solo step 4 as if the user approved the merge. Write one line to the user: the checks
   passed and exec merges, with the PR link. The permission check denies the merge → send one report to the
   coordinator, or to the user when there is no coordinator. Then wait, with no second call.
6. **Exit 3** → tell the user where to look, then wait for the user as `reference/after-pr.md` § Solo step 3 says. Write in plain words and
   in the chat language, under `shadow` and under `on`.
   - Decision `human` → write why a person must look, one phrase for each reason of the script line. Then list the
     rows of `<workspace>/look.tsv`, ten at most, and give the number of files that the PR changes. A `ui` row holds the
     page, what changes, and the paths of the old and the new picture: show these. The only source
     path in it is a changed screen file that no page shows. When `gate` and
     `review` are not in the reasons, say that the gate is green and the review is clean for the other files.
   - Decision `merge` under `shadow` → write one line: each check passed, and the flow merges such a PR with no wait
     when `merge.auto` is `on`.
   - The phrases: `gate` is a gate or a PR check that is not green. `review` is no clean review of this head.
     `human-path` is a file that a person always reads. `ui` is a change of a screen, or no proof that
     the screen is the same. `state` is a draft or a different base.
7. **Exit 2** → the script failed. Show its line to the user and wait.
8. **One run for each head.** Call the script one time for each head. Leave each reason, review
   package, gate record and path list as it is, so that the result stands. A new commit on the PR is a new head: start at step 2.
9. **A fix plan with `qa-of:`** follows the same steps.

The reason words are `gate`, `review`, `human-path`, `ui` and `state`. The script writes one row for each run to
`automerge.tsv` in the flow home. With the decision `human` it writes `look.tsv` in the workspace: a reason and a path for
`human-path`, a reason and a `file:line` for each finding that the review kept, and the `ui` rows of step 6.

The script gives `ui` by the changed lines of the screen files, and `ui-files.tsv` in the workspace names the kind of each
file. A test file (`merge.test_paths`, else the usual names) and a changed import path do not count. A line with
markup, a class, a style or a text always gives `ui`. Only logic changed → `ui`, unless the option `same_view_first`
holds a number and `same-view.tsv` (`reference/visual-check.md` § Every changed surface) shows each pair equal for this
commit, and a page for each of these files. Pixels that move on the old page are left out, and the row counts them. The first cases of that number still give `ui`, and `same-view.tsv` in the flow home lists each case.

The script reads the review from the packages `<workspace>/final-review*`: `manifest.env` names the commit and
`verdict.md` holds the result. It does not read the reviews folder.
