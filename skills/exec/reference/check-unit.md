# Check unit

Read this file only for a plan with a `check:` header line.

1. The rule lives in `lint.rule_dir` and runs through `lint.cmd`. The profile lacks one → `Plan <id>: blocked — no lint keys`.
2. Before the rule blocks, list the PRs merged in the last 30 days with `gh pr list --state merged`. Run the rule on the files that each PR changed, at the base head. Count the hits. Read each hit and class it true or false. Write `False positives: <f> of <n> hits on <p> PRs` under `## What` in the PR body.
3. More than zero false hits → the rule ships as a warn-level rule, and the final message says so.
4. The unit closes two exits. A gate step fails on a new disable comment for this rule. A gate step fails on a diff that adds a line to `lint.baseline`.
5. The lint message ends with "If this rule is wrong here, stop and report."
6. After the ship, append `never_line rule_id pr date` to `<profile dir>/checks.tsv`. The first cell is the `## Never` line, or `-`.
