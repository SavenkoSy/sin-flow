# A stage in a cloud session

This file applies when `CLAUDE_CODE_REMOTE` is `true` and the `handoff` option is `cloud`.

## Each stage

- **Bootstrap first.** The start prompt names one `bash cloud/bootstrap.sh …` command. If
  `~/.claude/sin-flow-cloud.env` does not exist, run that command now and read its output.
- **Plugin.** The plugin of the account can be absent here. Then the bootstrap clones the public plugin repository
  and prints `plugin: clone <folder>`. Read each `${CLAUDE_PLUGIN_ROOT}` as that folder. When the Agent tool has no
  `sin-flow:<agent>` type, give a `general-purpose` agent the file `agents/<agent>.md` of that folder as its brief.
- **Rules.** The user rules come only from the bootstrap output. They do not come with the session.
- **Notes.** Write notes only below `~/.claude/sin-flow/work/<key>/<id>/`. Run `sin-flow-cloud stop done` one time,
  before the last message. It pushes the notes and each screenshot in that folder that is smaller than 3 MB. After
  that, the Stop hook pushes the notes at the end of each turn.
- **STOP.** When the bootstrap prints `STOP`, the task runs on the local machine again. Change nothing and end.
- **GitHub.** `sin-flow-gh` uses REST here. `gh api repos/…` also works. `gh api graphql`, `gh pr …` and `gh issue …` do
  not work. When `sin-flow-gh` prints `Recorded for the local machine`, that call is done for this session. Go on.
- **No key.** The tunnel, the `preflight`, the `verify` command and the env file of a `sources.*` entry belong to the
  local machine. A claim that needs one keeps the measured number of the seed. A check that needs one goes to
  `progress.md`, heading `## After the merge`, one list item for each check: the command, and what it must show.
  Then go on. Such a step does not block the run.
- **No worktree and no tab.** The product clone is the checkout. `sin-flow-handoff`
  continues in this session, or it records the next session for the local machine and tells you to stop.
- **Not here:** a local MCP server, the Codex reviewer, an iOS simulator, a file of `repo.local_files`. Write one
  ledger line for each one that a step needs, and go on with the other steps.
- **The user watches from a terminal tab.** It shows your commits, the PR and its checks. Push after each step.

## exec

- The hand-back is the pushed branch, the PR that `sin-flow:shipper` opens, and the pushed notes.
- **The merge stays on the local machine.** After the ledger line `Plan <id>: shipped <PR-URL>`, the final message
  and the checks watch, stop. The local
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
- The browser harness of the measure doc runs on the local machine.
- The board step is recorded for the local machine.
- The hand-off to exec continues in this session.

## qa

- Run only the conditions that a public URL of the test environment can answer. A condition that needs a database
  behind a tunnel gets the result `blocked: environment`, cause `cloud session`.

## ingest

- Ask each question in this session. The user answers from the web or the phone.
- The exits `plan` and `hotfix` continue in this session.

## Set-up, for a person on the local machine

1. Set the option `work_remote` to a private repository. Run `sin-flow-cloud home` and read what it leaves out.
2. At claude.ai/code connect GitHub. The Claude GitHub App must reach the product repository and the notes repository.
3. In the cloud environment of each account set `FLOW_NOTES_URL` to the clone URL of the notes repository.
   `examples/cloud-setup.sh` is a setup script that installs a browser.
4. In the profile set `cloud.stages: exec` and `cloud.route: cli`. Set the option `handoff` to `cloud`, and
   `cloud_local` to your terminal. Set `cloud_return_minutes` to `5` for a silent start to come back by itself.
5. Write what only your cloud machine has (variables, tools, packages) as list items into `profiles/<key>/cloud.md`.
   Each plan gets these lines in its section `Cloud session`.
6. Run `sin-flow-cloud check`, then `sin-flow-cloud probe --start`.
