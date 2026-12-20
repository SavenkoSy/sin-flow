# A stage in a cloud session

This file applies when `CLAUDE_CODE_REMOTE` is `true` and the `handoff` option is `cloud`.

## Each stage

- **Bootstrap first.** The start prompt names one `bash cloud/bootstrap.sh …` command. If
  `~/.claude/sin-flow-cloud.env` does not exist, run that command now and read its output.
- **Plugin.** The plugin of the account can be absent here. Then the bootstrap clones the public plugin repository
  and prints `plugin: clone <folder>`. Read each `${CLAUDE_PLUGIN_ROOT}` as that folder. When the Agent tool has no
  `sin-flow:<agent>` type, give a `general-purpose` agent the file `agents/<agent>.md` of that folder as its brief.
- **Rules.** The user rules come only from the bootstrap output. They do not come with the session.
- **Notes.** `~/.claude/sin-flow` is the clone of the notes repository. Write notes only below
  `~/.claude/sin-flow/work/<key>/<id>/`. Never write a note in the product clone. Do not commit or push the notes for
  progress. Run `sin-flow-cloud stop done` one time, before the last message. It commits the notes and pushes them.
  After that, the Stop hook pushes the notes at the end of each turn, so a fix round also reaches the local machine.
- **GitHub.** `sin-flow-gh` uses REST here. `gh api repos/…` also works. `gh api graphql`, `gh pr …` and `gh issue …` do
  not work. When `sin-flow-gh` prints `Recorded for the local machine`, that call is done for this session. Go on.
- **No private source.** Do not run the `tunnel`, the `preflight` or the `verify` command of a `sources.*` entry. Do
  not read an env file of a source. A claim that needs such a source keeps the measured number of the seed. Without
  that number, write `not measured: cloud session` and name the local unit that measures it.
- **No worktree and no tab.** The product clone is the checkout. Do not run `sin-flow-worktree`. `sin-flow-handoff`
  continues in this session, or it records the next session for the local machine and tells you to stop.
- **Not here:** a local MCP server, the Codex reviewer, an iOS simulator, a file of `repo.local_files`. Write one
  ledger line for each one that a step needs, and go on with the steps that do not need it.

- **The user watches from a terminal tab.** The local tab shows your commits, the PR and its checks. A message from
  the user can come in between turns. Do not make a commit or a push only to show progress.

## exec

- The hand-back is the pushed branch, the PR that `sin-flow:shipper` opens, and the pushed notes.
- **The merge stays on the local machine.** After the ledger line `Plan <id>: shipped <PR-URL>`, the final message
  and the checks watch, stop. Do not run § Solo step 3 or step 4, `sin-flow-automerge` or `merge.sh`. The local
  watcher makes the merge decision. A change to a UI path always waits for the user.
- The checks watch that starts with the final message works: `sin-flow-gh pr checks <PR> --watch --fail-fast`. A red
  check is one fix round, as that step says.
- The visual check before the merge runs headless in the clone, as the profile `## Run` says. A screenshot cannot go
  to the PR from here: `sin-flow-gh` drops `--attach`. The shots go to the local machine with the notes. Write
  `NOTE: screens: not attached, cloud session` in the ledger.

## review

- `build-package.sh` builds the package through REST. With `--at <sha>` it uses the PR body and the issue body as
  they are now.
- Skip a settle pass that needs a private source. Its findings stay `possible`.
- `review_action` works as written. The post and the approve go through REST.

## plan

- Read the code, fan out and write `plan.md` as written. Measure only what the clone or a public URL can answer.
- Do not run the browser harness of the measure doc.
- The board step is recorded for the local machine.
- The hand-off to exec continues in this session.

## qa

- Run only the conditions that a public URL of the test environment can answer. A condition that needs a database
  behind a tunnel gets the result `blocked: environment`, cause `cloud session`.

## ingest

- Ask each question in this session. The user answers from the web or the phone.
- The exits `plan` and `hotfix` continue in this session.
