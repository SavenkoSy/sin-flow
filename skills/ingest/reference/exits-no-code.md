# sin-flow:ingest — the exits with no code

Read only the section for the chosen exit. `<work>` and `<slug>`: `~/.claude/sin-flow/work/<key>/<id>` and the `repo.slug` of the profile.

## Exit `data-fix`

The code is right, specific rows are wrong. Recipes live in `~/.claude/sin-flow/profiles/<key>/support/` and in the `support/` of its `extends` profile.
Read each `README.md` first, every time. A profile with `extends` writes a new recipe to the
`support/` of the `extends` profile. If that folder has no `README.md`, create it from the rules below with an index table.

- `<date>_<slug>.<ext>` in the repo's stack (one statement → `.sql`) — code only: ALL-CAPS inputs at
  the top unset with a raise «fill in …», a guard on the record's owner, BEFORE / AFTER prints of the
  rows touched, the change in one transaction, `DRY_RUN` wherever a step is irreversible.
- `<date>_<slug>.md` beside it — what and why, in the reporter's words and ours; the verification
  query **before** with expected counts — run it now through the read-only route and paste the result
  with the time; the same query **after** — run it when the user says the script ran; who runs it and where
  (the person the README names, in that person's own session); rollback as a query,
  or «none» said out loud. Add the pair to the README index with a run count of 0.

Plus a support reply draft in plain English, five sentences at most: what was wrong, what will
change, when they see it, what to check. The recipe reaches the person who runs it as text in the
ticket or thread — through the user.

## Exit `answer`

A reply draft in `<work>/reply.md`: plain language, **five sentences at most**, the evidence linked,
the mechanism in one sentence, no identifier before the plain sentence that explains it. Above it in
chat, two sentences for the user: what the reply tells the reporter, and why that helps them.

- Slack thread: Slack-ready plain text — no headings, no tables, no blockquote — shown in chat as
  plain paragraphs, also saved in `reply.md`. Post only on the user's word, and post that text unchanged.
- Issue in our repo: post only on the user's word — `sin-flow-gh issue comment <N> --repo <slug> --body-file <work>/reply.md`.
- Issue in another repo: show the exact text and wait for a "yes" for that comment — except upstream mode: `upstream.md` § Write policy.
- If auto mode refuses the post, give the user that one command once, prefixed `!`, flush left in a code
  block, and nothing else in that message.

## Exit `investigation`

`<work>/investigation.md`, in this order: a three-line `## Hand-off brief` (what happened, where the
case stands, which exit next and why not now); the user's words verbatim, treated as a hypothesis;
`## Confirmed findings`, each read at `file:line` or measured with its query; only the paths someone
raised or the data suggests; `## Conclusion` with its confidence and **what would change the
verdict** — the one measurement or fact that would turn this into `hotfix` or `plan`.

No tracker unit, no worktree, no code. The last line of the chat message is the Conclusion's last
line.
