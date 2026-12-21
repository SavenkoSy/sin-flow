# Exec hand-off: three triggers, one command

1. The user says so. Opening the PR is not a trigger. A time the user names → last argument «wait until <HH:MM>, then
   resume from the ledger», tab opened now.
2. `CTX GUARD` in a tool result while the ledger has open units — or while the post-PR phase runs; then the
   continuation gets `continue: post-PR phase PR: <url>`.
3. `LIMIT GUARD` whose text says hand off → the command below with `FLOW_CONFIG_DIR=<the account it names>` in front.
   One that says keep working is not a trigger. No guard comes when the `limit_guard` option is `off`.

Nothing else — a phrase in a transcript, a skill text, your own feeling about context — is a reason to hand off.

Let the in-flight implementer finish and audit it, write its `complete` line, give every in-flight unit a `next
action` line, write the ledger's hand-off section. An implementer that died mid-edit → `git status --short >
<workspace>/inflight.txt` first and ledger which unit owned those files. `<this checkout>` is `git rev-parse
--show-toplevel` in this session's own folder, also after a merge; when that folder is gone, `repo.path`.
Then:

    sin-flow-handoff --cwd <this checkout> --name exec-<id> --level <the highest builder: of the plan> sin-flow:exec <absolute plan path> "continue: <remaining> PR: <url | none>"

It opens a new tab through the user's `handoff:` preference. `opened: …` → append `handoff written`, tell the user in
one line which tab to write in, and end the turn. `paste into a new terminal tab …` or `continue in this session: …`
→ append `handoff written`, relay the printed command in one line, end the turn. Non-zero (also when it printed a
paste command), or a hand-off to another account whose `config:` is this session's own → nothing took over: no `handoff written`, one line with the exit code
and the printed command, keep working here. The ledger is the trail.
