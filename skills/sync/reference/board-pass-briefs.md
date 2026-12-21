# sin-flow:sync board pass — step 4, refresh the ticket briefs

## 4. Refresh the ticket briefs

`<board>/tickets.md` carries one block per ticket in scope; create it when missing. Each block
starts with a stamp line; re-fetch a ticket **only** when the board's `updated` is newer than the
stamp, or when it has no block yet. Fetch bodies and the last two comments in **one aliased query**
per batch of tickets, with `<org>` and `<repo>` split out of `repo.slug`. Change only the blocks of the re-fetched
tickets, with `Edit`, one block at a time:

```bash
gh api graphql -f query='query { repository(owner:"<org>",name:"<repo>"){
  i702: issue(number:702){ number title body
    comments(last:2){ nodes{ author{login} createdAt body } } }
  i705: issue(number:705){ number title body
    comments(last:2){ nodes{ author{login} createdAt body } } }
} }'
```

Write each block in exactly this shape:

```
### <prefix><n> · <light> · <batch> · <priority> · <status> · <assignee or unassigned> · updated <ISO date>
Problem: <one sentence: what a user of the product sees going wrong. Not what the code does.>
Where: <the file, component or surface the ticket names — or "not named">
Repo: <only when the ticket points outside repo.slug: the repo, package or vendor it names>
Comment: <date> <login>: <one sentence> | no comments
Comment: <date> <login>: <one sentence>
Link: <url>
```

`<prefix>` is `tracker.id_prefix`. `Problem:` is a compression, not an opinion: what the ticket
says, one sentence, in the ticket's own language. If the body describes no visible symptom, write
`Problem: body describes no symptom — <what it does describe>`. Write only what the ticket says. The cause and
the fix belong to the caller.

The two `Comment:` lines are the newest two, oldest first, and are not optional — most of these
tickets are reopens and the remaining defect lives in the comment. One comment → one line; none →
a single `Comment: no comments`. Drop the `Repo:` line when the fix is ours.

Drop blocks for tickets that left scope. Keep the file sorted by issue number.
