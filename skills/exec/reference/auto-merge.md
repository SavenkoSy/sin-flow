# Auto-merge by risk: `merge.auto` is `shadow` or `on`

Read by `skills/exec/SKILL.md` at § Solo step 3, after the final message, when the profile sets `merge.auto` to
`shadow` or `on`. No key, or `off` → do not read this file, and wait for the user as before.

`sin-flow-automerge` decides. It never merges: `merge.sh` at § Solo step 4 does. You never decide, and you never
argue with its line.

1. **A plan with `after:`** → do not run the script. Its PR is a draft on another branch. Wait for the user.
2. **The review names the head.** A fix commit followed the last review file → run steps 3 to 5 of § Final gate and
   final review once more on the fix commits, with `--depth quick`. The new review file then names the head. No fix
   commit after the last review file → skip this step.
3. **Wait for the checks.** Run the script only after the `gh pr checks <PR> --watch` call of § Solo ended. A red
   check goes through its fix round first, and then step 2 applies.
4. **Run the script** in the checkout: `sin-flow-automerge <PR url> <workspace>`. Add `--ui-surface` when a plan unit
   says `UI surface: yes`. Ledger the line that it prints.
5. **Exit 0** → go to § Solo step 4 as if the user approved the merge. Write one line to the user: the checks
   passed and exec merges, with the PR link.
6. **Exit 3** → wait for the user as § Solo step 3 says. Under `on`, write one line that names the reasons from the
   script line. Under `shadow`, write nothing more: the decision is in the log.
7. **Exit 2** → the script failed. Show its line to the user and wait.
8. **One run for each head.** Never call the script a second time for the same head. Never edit a reason, a review
   file, a gate record or a path list to change the result. A new commit on the PR is a new head: start at step 2.
9. **A fix plan with `qa-of:`** follows the same steps.

The reason words are `gate`, `review`, `human-path`, `ui` and `state`. The script writes one row for each run to
`automerge.tsv` in the flow home.
