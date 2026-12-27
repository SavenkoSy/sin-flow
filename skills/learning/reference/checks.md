# Checks: from a repeated finding to a check seed

Read this file only when `findings.sh` prints a row, or when `never.sh` prints an `enforced: none` line.

## Files

- `D/run/findings.tsv`: one row for each confirmed review finding, `repo review sha8 k severity kind file line claim`.
  The kind is the `[<checklist>]` tag of the finder row that the `K` row cites.
- `LD/pattern-rows.tsv`: the pattern memory. It has one row for each finding that a reader gave a pattern:
  `repo slug ticket review_file k kind file_line claim`. The slug `-` marks a finding that fits no pattern.
- `LD/patterns.tsv`: one row for each pattern, `repo slug description check_kind first_seen proposed`. `check_kind`
  is `lint`, `script`, `structure` or `judgement`. `proposed` is `-` or a date.
- The ticket of a review is its name with no repo key, no sha8 and no `-final-review[-N]` suffix. When the name or
  the first line of the review file holds `GH-<N>`, the ticket is `gh-<N>`. A name that is only a number becomes
  `pr-<N>`. Two reviews of one ticket count one time.
- `$S/findings.sh import <rows.tsv> <patterns.tsv>` adds a split that a person made to the memory. The rows file has
  the columns of `pattern-rows.tsv`. The patterns file has `repo slug prs_script tickets rows check_kind rule_sketch
  description merged_from`. A row with the slug `one-off` gets the slug `-`. A second import adds no row.
- With `check_repeat` at 0, `findings.sh` writes only `findings.tsv` and prints no row, and § Patterns does not apply.

## Patterns

One pattern is one defect shape in code. A checklist tag is not a pattern.

1. `$S/findings.sh D/run` prints `repo count` for each repo with findings that the memory does not hold. For each
   printed repo it writes two files in `D/run/patterns/`. `<repo>.new.tsv` is the work list:
   `review_file k ticket kind file_line claim`. `<repo>.slugs.tsv` is the slug list of the repo:
   `slug check_kind description`.
2. Dispatch ONE `general-purpose` agent for each printed repo, with the model and effort of the grid row
   `learning-reader`. One agent covers every kind of its repo. It gets the two files of its repo, the path of the reviews
   folder and steps 3 and 4. It writes only `D/run/patterns/<repo>.reply.txt` and returns one line:
   `<repo> rows <n> slugs <m>`.
3. The reader gives each finding of the work list one slug. The slug is a slug of the slug list, a new slug, or `-`
   for a finding that fits no pattern. A new slug names the defect shape in lower case words with hyphens. It gets
   one check kind and one sentence of description:
   - `lint`: a lint rule can find the defect.
   - `script`: a script on the diff can find it.
   - `structure`: a change of an API or a type makes it impossible to write.
   - `judgement`: only a reader can find it.
4. The reply file holds one `SLUG` line for each new slug and one `ROW` line for each finding, in this form:

   ```
   SLUG | <slug> | <lint|script|structure|judgement> | <description>
   ROW | <review_file> | <k> | <slug or ->
   ```

5. When all agents returned, run `$S/findings.sh ingest D/run <repo> D/run/patterns/<repo>.reply.txt` for each repo
   in one Bash call. It adds the rows to the memory. When it cannot take a line, or a finding has no `ROW` line, it
   prints a message and exits 1. Send the message to the same agent, and ingest its corrected file. A row that the
   memory holds is not added again.
6. `$S/findings.sh patterns` prints `repo slug tickets rows check_kind description` for each pattern on
   `check_repeat` tickets or more. It prints no pattern with a date in `proposed`. It prints no pattern with a row in
   `checks.tsv` of the profile folder, where the rule id is `<slug>`, `script:<slug>` or `structure:<slug>`.
7. A printed pattern with the check kind `judgement` gets one team rule proposal by § Team rule row, at most 5 for
   each repo in a run, most tickets first. Name only the count of the other judgement patterns. Step 9 does not
   mark them.
8. Each other printed pattern gets one check proposal by `proposals.md`. Its layer is `profile`. Its switch is
   `check_repeat`. All check proposals of one repo go into one seed,
   `D/flow-exec/proposed/user/work/<key>/check-pack-<date>/seed.md`. When the repo has a check seed with no `plan.md`,
   add its checks to this seed and name the old folder in it. The report asks the user one time to start the packs.
   The evidence is the rows of that slug in `LD/pattern-rows.tsv`.
9. After the digest names a printed pattern in a proposal, run `$S/findings.sh proposed <repo> <slug>`. That pattern
   prints no more.

## Team rule row

A reviewer can find a judgement pattern when the review rules name it. The review package appends the profile's
`review-team.md` to its rules, so one row there reaches every later finder of that repo.

- Layer `profile`, switch `check_repeat`. The proposed copy is `D/flow-exec/proposed/user/profiles/<key>/review-team.md`.
- The row is one block at the end of the file:

  ```
  ### T<next number> <SLUG IN CAPITALS> — <rows> findings / <tickets> tickets · <path globs of the rows>
  - <the defect and the correct shape, in one or two sentences>
  - seen: <review file> K<n>
  ```

- With no `review-team.md` in the profile folder, the proposal creates the file with the heading
  `## team rules — <repo.slug>` and the row. Its **now** line says that the file turns the review depth to `thorough`
  and turns on the review loop of exec step 6, so the user approves that change too.
- The effect line: the rows of that slug in `LD/pattern-rows.tsv` from reviews after the apply, which must fall.

## Limits

- After the approval and the apply, the chat gives the command
  `/sin-flow:plan <seed path>`. The user decides when it starts.
- The seed is the one file that it writes for a product repo.

## Seed format

The header is the seed header of `${CLAUDE_PLUGIN_ROOT}/skills/ingest/reference/exits.md`, with `exit: plan`,
`ticket: none` and one more line `check: <slug>`. Sections, in this order:

- `## Problem`: the pattern in three sentences.
- `## Evidence`: one line for each finding: the review file, the `K` id, `file:line`, the claim.
- `## Fix order`: first an API or structure change that makes the defect impossible to write. Second a lint rule,
  or a spec in the repo's suite that fails while the defect is in the code. Third a script on the diff, for a defect
  that the linter and a spec cannot read. The plan picks the first one that fits and
  says why.
- `## Lint rule`: the linter is the profile key `lint.cmd`. The rule folder is the profile key `lint.rule_dir`. The
  message names the root-cause fix. The message of the rule or the script ends with the next step that repairs the work.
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
