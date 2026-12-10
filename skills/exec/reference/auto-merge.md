# Auto-merge by risk: `merge.auto` is `shadow` or `on`

Read by `skills/exec/SKILL.md` at § Solo step 3, after the final message, when the profile sets `merge.auto` to
`shadow` or `on`. No key, or `off` → do not read this file, and wait for the user as before.

`sin-flow-automerge` decides. It never merges: `merge.sh` at § Solo step 4 does. You never decide, and you never
argue with its line.

1. **A plan with `after:`** → do not run the script. Its PR is a draft on another branch. Wait for the user.
2. **The review names the head.** A fix commit followed the last review package → run steps 3 to 5 of § Final gate
   and final review once more on the fix commits, with `--depth quick`, into `<workspace>/final-review-<n>`. The new
   package then names the head. No fix commit after the last package → skip this step.
3. **Wait for the checks.** Run the script only after the `gh pr checks <PR> --watch` call of § Solo ended. A red
   check goes through its fix round first, and then step 2 applies.
4. **Run the script** in the checkout: `sin-flow-automerge <PR url> <workspace>`. Add `--ui-surface` when a plan unit
   says `UI surface: yes`. Ledger the line that it prints. The script clears `ui` when `<workspace>/visual.green`
   names a commit of this PR (after the merge base with the base branch, up to the head), and no later commit changed
   a ui path. The record comes from § After of
   `reference/visual-check.md`. A later commit that changed a ui path → run that check again first.
5. **Exit 0** → go to § Solo step 4 as if the user approved the merge. Write one line to the user: the checks
   passed and exec merges, with the PR link.
6. **Exit 3** → tell the user where to look, then wait for the user as § Solo step 3 says. Write in plain words and
   in the chat language, under `shadow` and under `on`.
   - Decision `human` → write why a person must look, one phrase for each reason of the script line. Then list the
     files of `<workspace>/look.tsv`, ten at most, and give the number of files that the PR changes. When `gate` and
     `review` are not in the reasons, say that the gate is green and the review is clean for the other files.
   - Decision `merge` under `shadow` → write one line: each check passed, and the flow merges such a PR with no wait
     when `merge.auto` is `on`.
   - The phrases: `gate` is a gate or a PR check that is not green. `review` is no clean review of this head.
     `human-path` is a file that a person always reads. `ui` is a change of a screen with no green visual check on
     this code. `state` is a draft or a different base.
7. **Exit 2** → the script failed. Show its line to the user and wait.
8. **One run for each head.** Never call the script a second time for the same head. Never edit a reason, a review
   package, a gate record or a path list to change the result. A new commit on the PR is a new head: start at step 2.
9. **A fix plan with `qa-of:`** follows the same steps.

The reason words are `gate`, `review`, `human-path`, `ui` and `state`. The script writes one row for each run to
`automerge.tsv` in the flow home. With the decision `human` it writes `look.tsv` in the workspace: a reason and a path on
each line, for `human-path` and `ui`, and a reason and a `file:line` for each finding that the review kept.

The script reads the review from the packages `<workspace>/final-review*`: `manifest.env` names the commit and
`verdict.md` holds the result. It does not read the reviews folder.
