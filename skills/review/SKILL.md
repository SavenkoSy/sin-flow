---
name: review
description: 'Review stage of the flow, for any repo with a flow profile. Reviews a PR through the review pipeline — a package of the code at the PR''s SHA, a context pass (what the PR does, the flow from its entry point, three files to read first), one finder agent at quick, two at thorough (code checklists; team, docs, tests, intent) and one verify pass that sorts every finding into reproduces / possible / invented with a quoted file:line. Depth comes from the profile: review-team.md in the profile folder → thorough, none → quick. Writes the review to the reviews folder from the user preferences as <key>-<pr>-<sha8>.md and summarizes it in chat in the chat language. The `review_action` option decides what happens next: `none` (default) shows the review in chat only, `post` posts the high/med reproduces findings, settle-confirmed ones included, as ONE review with event COMMENT through the review-poster agent, `post-approve` also approves the PR when nothing is left open. `recheck` reviews only the commits since the last review. Must run inside the product repo. Use when invoked as "/sin-flow:review <PR>" or "/sin-flow:review post <n,n>", or when the user says "look at this PR", "review a teammate''s PR", "what is in this PR".'
argument-hint: "<PR number|url> [quick|thorough] [--at <sha>] [--base <sha>] | post <n,n,…> | recheck <PR>"
---

# Flow Review

```
/sin-flow:review <PR number|url> [quick|thorough] [--at <sha>] [--base <sha>]
/sin-flow:review post <n,n,…>
/sin-flow:review recheck <PR number|url>
```

Chat with the user in the `chat_language` option (`sin-flow-profile user chat_language`), or in the language the user writes in when it is absent. Headings and fixed phrases defined here are rendered in that language. Files, commits, PRs and issues are always English.

**The user complains about the flow, repeats a word or orders a change of the flow** → in the same turn run `sin-flow-inbox owner review <short name of the pain>`, with `--order` for an order. It takes the message itself. Say its `chat:` line, then repair.

`REF=${CLAUDE_PLUGIN_ROOT}/skills/review/reference` — the package script, the pipeline, the lenses.

Depth: an explicit `quick` / `thorough` wins; otherwise `build-package.sh` picks `thorough` when the
profile folder has `review-team.md` and `quick` when it does not. `quick` = context + `all` + verify;
`thorough` splits the finder into `code` and `fit`. `--at <sha>` reviews the PR as it
was at that commit. `--base <sha>` sets the fork point explicitly — for a PR whose base branch was
rewritten after that commit.

`CTX GUARD` in a tool result: finish the step in flight and its chat (the review file is the trail), then say in
one line that the next `/sin-flow:review` command — `post`, `recheck` or another PR — belongs in a new session, and stop.

A flaw of the flow (a tool, script, hook or rule of this plugin fails, or another rule of the user conflicts with
this skill) goes to the inbox in the same turn: `sin-flow-inbox add review "<exact error or the two rules>; <what
you did>"`. Then go on. Offer a change to the plugin, a profile or memory only through the inbox.

**Cloud session.** `CLAUDE_CODE_REMOTE` is `true` and the `handoff` option is `cloud` → read
`${CLAUDE_PLUGIN_ROOT}/skills/exec/reference/cloud.md` first and follow it. In each other session, skip this line.

**Under a coordinator.** The brief of this session names a front and a unit → read `${CLAUDE_PLUGIN_ROOT}/skills/coordinator/reference/worker.md` first and follow it. In each other session, skip this line.

## Where it runs

Inside the product repo that owns the PR. `git rev-parse --show-toplevel` must succeed; if it does
not, say in one line which repo the review needs and stop. `KEY=$(sin-flow-profile key)`; no profile →
one line "no profile for this repo — running setup", run `sin-flow:setup`'s onboard in this session, then continue. The model grid gives the model and the effort of each dispatch: `sin-flow-profile model <role>` prints both. An effort of `-` means: pass no effort. The lens rows are in `reference/pipeline.md`.

User preferences are the plugin options, read with `sin-flow-profile user <key>`. `REVIEWS` = the `reviews_dir` option (default
`~/.claude/sin-flow/reviews`). The verdict tokens `reproduces` / `possible` / `invented` and the
review file headings are format: they stay English, in chat too.

## Review a PR

1. `sin-flow-gh pr view <PR> --json url,headRefOid -q '[.url, .headRefOid] | @tsv'`. `SHA8` = the first 8
   characters of the `--at` value, else of `headRefOid`.
2. `PKG=<scratchpad>/review/$KEY-<pr>-$SHA8`, where `<scratchpad>` is this session's scratchpad
   directory from your system prompt.
3. `"$REF/build-package.sh" pr <PR> "$PKG" [--at <sha>] [--base <sha>] [--depth quick|thorough]`.
   It prints only the package path. Non-zero → relay its stderr in one line and stop.
4. Follow `$REF/pipeline.md` with that `PKG`. Its render step writes `$REVIEWS/$KEY-<pr>-$SHA8.md`
   (call it `REVIEW`) and records `Package: <PKG>` as its last line.
5. **Settle before the verdict.** When the profile's `measure.doc` is not `none` and a K row is
   `possible` at `med`, take those rows' `settle` lines (the second command in `$REF/pipeline.md` § 6)
   and run each one yourself by `measure.doc`, its preflight first — a measurement is yours alone.
   Each row gets one number with its query and filter. When the number refutes the row (zero
   rows, a value that no writer sets), the row is `settled — <number, filter>` and does not count for
   the verdict. When the number confirms the row, the number stays beside it and the row counts as
   `reproduces` for step 6. When the preflight fails
   or `measure.doc` is `none`, relay as usual and add one line: the human step that the preflight names.
6. **After the review:** `ACTION=$(sin-flow-profile user review_action)`. `post` or `post-approve`: every K
   row that is `high` or `med` and `reproduces` goes through Post, below, in this invocation. Nothing else is
   posted. None qualifies → post nothing. With `post` or `post-approve`, a high or med row that this step does
   not post shows `not posted` in FINDINGS. `none`: post nothing; the user posts with `post <n,…>`.
7. `ACTION` is `post-approve` and the VERDICT below is `approve` → Approve, below, without asking.
8. Chat, below.

## Chat — in the chat language, plain

Take the content out of `REVIEW` with shell and relay it in the chat language — translate each
finding as it stands:

```bash
sed -n '/^## What it does$/,/^## External input$/p' "$REVIEW" | sed '$d'
grep -E '^\| K[0-9]+ \| (high|med) \|' "$REVIEW"
grep -cE '^\| K[0-9]+ \| low \|' "$REVIEW"
grep -cE '^- R[0-9]+ \|' "$REVIEW"
grep '^lens .* failed' "$REVIEW"
```

- **VERDICT** — the first line: `approve` when no K row is high or med (rows that step 5 settled do not count,
  and with `post` or `post-approve` rows that step 6 did not post do not count) and verify said `blocking no`;
  else `don't approve — K<n>, …` (those rows). Advice unless `ACTION` is `post-approve`.
- **WHAT IT DOES** — the `## What it does` sentences.
- **ENTRY POINT** — the `## Entry points` rows.
- **FLOW** — the `## Flow` lines, then the three `## Read first` files.
- **FINDINGS** — the high and med rows as a table `# · severity · reality · file:line · claim`
  (`no high/med` when there are none); a row that step 5 measured shows its number in `reality`; low
  as one line: `N more low — in the file`.
- **REJECTED** — `N — in the file` (invented, needless validation, duplicates, pre-existing, nit without a rule).
- A failed lens, if any, in one line.
- The `REVIEW` path, absolute, on its own line.
- The last line, always: `posted: K<n>, … — <review url>`, or `not posted — no high/med reproduces`, or `not posted — review_action none`.

## Post

1. The numbers: Review step 6's selection, or the user's `/sin-flow:review post <n,…>` (`1,3` and `K1,K3`
   both mean K1 and K3), which posts exactly what the user numbered.
2. `REVIEW` = the review file this session rendered; if none, the newest `$REVIEWS/$KEY-*.md` — name
   it in the relay. From its `REPO=… PR=… SHA=…` line take `REPO`, `PR`, `SHA`; from its last line
   take `PKG`. `PR=-` is an exec-mode review: nothing to post, say so and stop.
3. `sin-flow-gh pr view "$PR" --repo "$REPO" --json headRefOid -q .headRefOid` differs from `SHA` → run Recheck,
   below, in this invocation. Then post its selection, or for the user's `post <n,…>` the named rows that are
   still open at the new head. Name each named row that Recheck closed. Run the recheck yourself.
4. Build `post.json` from the chosen rows (`WANT` = the numbers as `,1,3,`):

   ```bash
   mkdir -p "$PKG"
   awk -v want="$WANT" '/^### K[0-9]+ · / { k = substr($(2), 2); loc = $NF; next }
     /^comment_en: / && index(want, "," k ",") { p = loc; sub(/:[0-9]+$/, "", p); l = loc; sub(/^.*:/, "", l)
       printf "%s\t%s\t%s\n", p, l, substr($(0), 13) }' "$REVIEW" \
     | jq -R -s 'split("\n") | map(select(length > 0) | split("\t") | {path: .[0], line: (.[1] | tonumber), body: .[2]})' \
     > "$PKG/post.json"
   jq length "$PKG/post.json"
   ```

   The count must equal the numbers asked; a number with no row → name it and stop.
5. Dispatch `sin-flow:review-poster`: Agent tool, `subagent_type: "sin-flow:review-poster"`,
   the model and the effort of the grid row `review-poster`, prompt `PR: https://github.com/<REPO>/pull/<PR>. post.json: <PKG>/post.json.` — nothing else.
6. Relay the review URL, the inline and body counts, and anything it skipped.
7. `ACTION` is `post-approve` and the PR is not approved → before the turn ends, start one background Bash
   (`run_in_background`): `sin-flow-watch --review <url>`. It prints one `WAKE` line when the author replies,
   the head moves, the base changes or the PR merges. `WAKE merged` ends the watch. `WAKE DIRTY` ends the
   watch too: tell the user that the PR has a merge conflict. Any other wake → Recheck, then this step again.

## Recheck

`/sin-flow:review recheck <PR>`, or "recheck", "they pushed the fixes", "approved or not?". A question about the state
of a PR that this session reviewed ("what is there?") is a recheck too when its head differs from `SHA` or a comment
we posted has a reply: run Recheck before you answer. `SHA` = the newest `$REVIEWS/$KEY-<pr>-*.md`; `K` = the rows
posted from it. When nothing was posted from it (`review_action` `none`), `K` = its open high and med `reproduces`
rows.
1. `"$REF/build-package.sh" pr <PR> "$PKG" --base <SHA> --depth quick`, then `$REF/pipeline.md` — the
   commits since the review only — and `bash "$REF/eval.sh" responses "$KEY" <PR>`: the author's answer to
   each comment we posted (`fixed`, `intentional`, `wrong`, `ignored`), appended to `$REVIEWS/responses.tsv`, and
   `bash "$REF/eval.sh" build "$KEY" <PR>`: each teammate comment the author fixed, appended to the profile's
   `review-evals.tsv`.
2. Chat opens with one line: `approve` or `don't approve — K<n>, …`: each posted K row closed /
   open at the head, then the new high/med rows, then the answer counts from step 1.
3. `ACTION` as in Review step 6. Every K row closed and no new high/med row → with `ACTION` `post-approve`, Approve, below, without
   asking; else say that approve is due. Anything else → no approve; the new high/med `reproduces` rows
   follow Review step 6. Then Post 7.

## Approve

"approve", "approve it", "… but approve", or Recheck step 3. `REVIEW`, `REPO`, `PR`, `SHA` as in Post 2.
1. Head ≠ `SHA` → as Post 3.
2. Numbers named in the same line → Post them first.
3. `sin-flow-gh pr review "$PR" --repo "$REPO" --approve`, then
   `gh api "repos/$REPO/pulls/$PR/reviews" --jq 'map(select(.state=="APPROVED"))[-1].submitted_at'`.
   Say approved only with that time; empty → say it did not land.
