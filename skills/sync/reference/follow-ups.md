# sin-flow:sync — answering follow-ups: the user asks by group, not by ticket

What the user types after a report: *"tell me about the reds"*, *"let's talk about the yellows"*,
*"1279, 1227, 1269 a bit more context"*, *"1310 a real example — link, I want to see it"*. Five to eight
tickets at a time, a whole colour or a whole batch.

The briefs are on disk, one block per in-scope ticket, comments included:

```
$(sin-flow-profile <key> dir)/board/tickets.md
```

**Read the slice that you need.** `grep -A6 '^### GH-102' …`, or one `grep` for the whole group
the user named. Only when a block is not enough do you open the issue — and then read the **latest
comment first**, because most of these are reopens.

Answer a group in the fixed ticket headings, one block per ticket: the ticket link as the signature
line, then **WHAT HAPPENED · EVIDENCE · WHAT WE DO** (see also the user's own rules, if any). A
heading with no content says so on its line.
