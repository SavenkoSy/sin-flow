# The words of the user: a careful analysis for each pain

`LD/owner-inbox.md` holds what the user said about the flow, word for word, one row for each pain. The rows of agents
stay in `inbox.md`. These rows come first, in the work and in the report.

A row is `open`, `tried <date>` (the repair is live), `returned <n>` (the pain came back after a repair) or
`closed <date>`. `sin-flow-inbox` writes the file and sets the state. Do not type or shorten a quote. The word
`applied` does not exist here, and only the user declines a row.

## 1. Find the words that nobody wrote down

1. Run `sin-flow-inbox lines D/run` in the background. It compares each user line of the run with the rows.
2. For each stage with a line that has no row, run `$S/turns.sh D/run <stage> > D/flow-<stage>/turns.txt` and give it
   to one **turns reader** (`sin-flow:read-only-analyst`, grid row `learning-reader`), with item 4 of the exec list in
   `questions.md` and the output of `sin-flow-inbox pains`. Stages with fewer than 3 rows share one reader.
   It gives the class of each user turn, the count for each class and session, and each class e and g turn verbatim
   with the session and HH:MM. For each of these with `[no row]` it names the pain: a known name, or a new short one.
   Save the report to `D/flow-<stage>/readers/turns.md`.
3. For each such turn, run `sin-flow-inbox owner <stage> <pain> --from <sid8> "<MM-DD HH:MM>"`. Add `--order` for
   words that order a change and complain about nothing.
4. Two rows that are one pain → `sin-flow-inbox same <O-n> <O-m>`.
5. Run `sin-flow-inbox settle`. It closes a row after 2 learning runs and 14 days with 5 or more sessions of its stage
   and no return. Copy its last line, the share of pains that came back, into the ledger. The goal is 15 % or less.

## 2. One analyst for each pain

Each `open` or `returned` row gets one `general-purpose` agent on the grid row `learning-consolidator`, at most 2 in
flight. A run for one stage takes the rows of that stage. The agent gets the row, its older rows, `LD/ledger.md`, the
dumps of the sessions that the words name, and `D/run/flags.tsv`. It greps the words of the user in a dump and reads
60 lines around each hit. It writes only `D/owner/O-<n>.md`, 90 lines or fewer:

1. **What hurts the user**: one or two plain sentences from their side, with their words and the time. Look for more
   words on the same pain.
2. **How often**: the cases with their times and the filter of the count, in other sessions and stages too.
3. **The mechanism**: why the flow did it, with the `file:line` that made it happen or that is absent. Tag each claim
   `measured`, `read` or `inferred`.
4. **What was tried**: each earlier repair, and the evidence after it. **A `returned` row starts here**: say why the
   last repair did not hold, before any new option.
5. **Best practice**: web research, each time, with 3 or more good sources: official documentation, engineering blogs,
   papers. Give the URL, the date and what matters here. With no direct practice, take the nearest field and say so.
6. **Options**: two or three. For each: what changes for the user, the files, the cost, the risk, the layer (a hook or
   a script before a text line), and the number that shows the next run that the pain is gone.
7. **Pick**: one, with the reason in one sentence. A smaller scope is not a reason.

**An order** (kind `order`) skips points 6 and 7, and its words are the approval. The agent does points 1 to 5 and
ends with the build: files, tests and the number. A returned order gets all seven points.

Each prompt also says: read only outside `D/owner/`, no name, email, company, private repo or local path in a web
request, and return the mechanism, the pick and the files in 100 words.

## 3. One list, before the report

Show these rows as soon as the analysts return, in a message of their own, in plain words: **pain · today → after the change · the pick**. Mark a
pain that came back, and say why the last repair did not hold. End with one question that a "yes" answers for all.
The user declines a row in words → `sin-flow-inbox decline <O-n>` in the same turn. A row with no answer stays open.

## 4. Build and mark

A pick obeys the layers and the mode of `proposals.md`. One builder takes the picks that share files, writes the test
first, and works in the worktree of `apply.md`. When a repair is live, run
`sin-flow-inbox tried <O-n> "<what changed, PR>"`. A merged PR that no session loads yet is not live.
