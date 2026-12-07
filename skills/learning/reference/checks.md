# Checks: from a repeated finding to a check seed

Read this file only when `findings.sh` prints a row, or when `never.sh` prints an `enforced: none` line.

## Files

- `D/run/findings.tsv`: one row for each confirmed review finding, `repo review sha8 k severity kind file line claim`.
  The kind is the `[<checklist>]` tag of the finder row that the `K` row cites.
- `D/run/kinds.tsv`: `repo kind prs rows`. `findings.sh` prints the rows where `prs` is the `check_repeat` option or
  more. With `check_repeat` at 0 it prints no row, and this file does not apply.

## Patterns

1. For each printed row, dispatch one reader on the grid row `learning-reader`. It gets the `findings.tsv` rows of
   that repo and kind, and the review files that they name.
2. The reader splits the rows into patterns. One pattern is one defect shape in code. It returns each pattern with
   its rows and its count of PRs.
3. A pattern on fewer PRs than `check_repeat` goes to the Watch list of the digest of stage `exec`.
4. Each pattern that repeats gets one check proposal by `proposals.md`. Its layer is `profile`. Its switch is
   `check_repeat`. Its proposed copy is the seed file `D/flow-exec/proposed/user/work/<key>/check-<slug>/seed.md`.

## Limits

- The stage never starts plan. After the approval and the apply, the chat gives the command
  `/sin-flow:plan <seed path>`. The user decides when it starts.
- The stage never writes to a product repo. The seed is the one file that it writes for a product repo.

## Seed format

The header is the seed header of `${CLAUDE_PLUGIN_ROOT}/skills/ingest/reference/exits.md`, with `exit: plan`,
`ticket: none` and one more line `check: <slug>`. Sections, in this order:

- `## Problem`: the pattern in three sentences.
- `## Evidence`: one line for each finding: the review file, the `K` id, `file:line`, the claim.
- `## Fix order`: first an API or structure change that makes the defect impossible to write. Second a lint rule.
  Third a script on the diff, for a defect that the linter cannot read. The plan picks the first one that fits and
  says why.
- `## Lint rule`: the linter is the profile key `lint.cmd`. The rule folder is the profile key `lint.rule_dir`. The
  message names the root-cause fix and ends with "If this rule is wrong here, stop and report."
- `## Exits to close`: the disable comment of that linter, and an edit to the file in the profile key
  `lint.baseline`.
- `## False positives`: exec runs the rule on the merged PRs of the last 30 days and writes the count to the PR body.
- `## Open decisions`: `lint.cmd` or `lint.rule_dir` absent in the profile. With both present, one line says so.

## The `## Never` list

1. `$S/never.sh <key>` ran for each repo of the run. It prints each line of the profile section `## Never` with
   `enforced: <rule id>` or `enforced: none`. It reads `checks.tsv` in the profile folder, which exec appends to when
   a check unit ships. It also reads `guards.tsv` through `sin-flow-profile <key> guards`. A guard row counts as
   enforcement: a line that starts with the `never` cell of a row prints `enforced: guard:<id>`.
2. The digest of stage `exec` gets a section "Never lines with no check" with each `enforced: none` line.
3. A line that has `enforced: none` in 2 or more runs is a check proposal with the same seed format. Read the earlier
   digests of stage `exec` for the count.
4. A line that forbids a command or a file path gets no lint seed. Its proposal is one row in the proposed copy
   `D/flow-exec/proposed/user/profiles/<key>/guards.tsv`, with the layer `profile` and the switch `hook_never`.
   `${CLAUDE_PLUGIN_ROOT}/ARCHITECTURE.md` § Guards gives the row format.
