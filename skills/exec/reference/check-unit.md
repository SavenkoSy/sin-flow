# Check unit

Read this file only for a plan with a `check:` header line.

1. The plan names the type of the check: a structure change, a lint rule or a script on the diff.
   - A lint rule lives in `lint.rule_dir` and runs through `lint.cmd`. The profile lacks one → `Plan <id>: blocked — no lint keys`.
   - A script lives in the repo. A check runner that the repo already has runs it: a pre-commit step, a test or a CI step. The plan names the runner. No lint key is necessary.
   - A structure change has no rule. Steps 2 to 5 do not apply to it.
2. Before the rule or the script blocks, list the PRs merged in the last 30 days with `sin-flow-gh pr list --state merged`. Run it on the files that each PR changed, at the base head. Count the hits. Read each hit and class it true or false. Write `False positives: <f> of <n> hits on <p> PRs` under `## What` in the PR body.
3. More than zero false hits → the check ships at warn level: it prints the hit and does not fail. The final message says so.
4. A lint rule closes two exits. A gate step fails on a new disable comment for this rule. A gate step fails on a diff that adds a line to `lint.baseline`. A script has no disable comment: the plan lists its exits, and the unit closes each one.
5. The message of the rule or the script ends with "If this rule is wrong here, stop and report."
6. After the ship, append `never_line rule_id pr date` to `<profile dir>/checks.tsv`. The first cell is the `## Never` line, or `-`. The rule id of a script is `script:<slug>`, and of a structure change `structure:<slug>`.
