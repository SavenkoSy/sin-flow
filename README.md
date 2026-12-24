# sin-flow

**Ticket in. PR out. One shot.**

Issue, ticket, feature, hotfix. Small or big, doesn't matter. Hand it over once, answer a few questions,
and get back a pull request. A Claude Code plugin for developers on a live codebase.

## Install

```
claude plugin marketplace add SavenkoSy/sin-flow
claude plugin install sin-flow@sin-flow
```

Then, inside your repo:

```
/sin-flow:setup
```

## One shot

```
/sin-flow:ingest <issue URL | GH-N | link to a connected source | "plain words" | screenshot | log>
```

Ingest reads the source in full, checks the claim against the code, measures it read-only, and tells you
what happened, the evidence, and what it would do. It asks only what changes the plan, one question per turn. With nothing to ask, it goes straight on.

Then it lets go. Plan opens in a new tab, reads every ticket, measures, writes the plan and never asks.
Exec opens in the next tab, writes the code with subagents in waves, runs your CI gates and a review,
and opens the PR without asking. You come back to a PR and a final message.

## How it works

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/img/cycle-dark.png">
  <img src="docs/img/cycle-light.png" alt="The sin-flow cycle. Setup runs once. Ingest takes one or more sources and you answer its questions; Sync takes a batch from a board instead. Both hand off to Plan, which never asks. Exec runs implementers in waves, then an audit, the gate, a review and the PR. On the PR, you merge; in a team repo a post-PR loop follows. Review runs the same pipeline on any PR. Ingest can also exit as a hotfix, a data-fix, an answer or an investigation. After N exec runs, Learning proposes edits; you say yes or no, and the approved edits loop back into the flow." width="880">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/img/ticket-to-pr-dark.png">
  <img src="docs/img/ticket-to-pr-light.png" alt="From ticket to PR, in five lanes: you, ingest, plan, exec and GitHub. You hand ingest a source; ingest verifies it, asks you questions and takes your answers, then writes a seed for plan. Plan writes a plan with evidence while read-only analysts fan out. Exec runs implementer agents in waves, a read-only analyst audits each unit with up to three fix rounds, reviewer agents run the final review, and the shipper agent pushes and opens the PR on GitHub. You merge." width="880">
</picture>

| command | what it does |
|---|---|
| `/sin-flow:setup` | installs the user layer, onboards a repo, checks all layers; `add <source>` registers a read-only data source |
| `/sin-flow:sync` | reads a GitHub Projects board, or a different tracker through a local adapter, triages it, takes a batch and hands it to plan |
| `/sin-flow:ingest` | takes one or more sources, verifies them in code and data, ends in one of five exits |
| `/sin-flow:plan` | turns a seed into a measured plan, one block per ticket, then hands off to exec; never asks |
| `/sin-flow:exec` | executes the plan with subagents in waves, runs the gates and a review, opens the PR without asking (upstream, from your fork, for an open-source repo) |
| `/sin-flow:review` | reviews any PR (quick or thorough), sorts findings into reproduces / possible / invented, posts the high and medium reproducing ones as one review when the `review_action` option says so |
| `/sin-flow:qa` | runs the QA check for each merged plan that waits for it, or for a merged PR that you name, when the profile key `qa.check` is `on` or `manual` |
| `/sin-flow:coordinator` | with the option `coordinator` on, runs a front: it splits a request into units, starts each unit as an Orca worker or a cloud session, answers the questions of the workers, and reports each merge to you |
| `/sin-flow:learning` | reads the logged runs of every stage and proposes changes to the flow |

On a solo repo, exec waits for your "merge" and merges (squash by default, or your `merge` option). It takes a draft PR out of draft before the merge. On a team repo, it follows the PR through review. With the profile key `merge.auto: on`, a script merges a PR that passes five checks. With `qa.check: on`, exec checks the merged change on the test environment. With `qa.check: manual`, exec records the merged plan as one that waits, and `/sin-flow:qa` runs the check when you start it.

## Five exits

Not every request is code. Ingest picks the exit that fits, among the ones your repo's channels enable.

| exit | when | what you get |
|---|---|---|
| plan | real work, one ticket or many | a seed handed to plan, then exec, then a PR |
| hotfix | a small, clear fix | a one-block plan straight to exec, PR without asking |
| data-fix | the code is fine, a record is wrong | a support recipe a human runs |
| answer | someone asked a question | a reply draft you post yourself |
| investigation | the cause needs writing down, not fixing | a written finding |

## Any open-source repo

Found a bug in a tool you use? Paste its GitHub URL to `/sin-flow:ingest`. You don't need a clone first.
Setup clones it into the `opensource_dir` option folder (default `~/.claude/sin-flow/opensource/<name>`) and adds your fork as the remote `fork`. The branch goes to
your fork, and the issue and the PR go upstream.

The project's rules win: its CONTRIBUTING, its templates, AGENTS.md and its AI policy. Maintainers see
only the issue and the PR. The plan and the measurements stay with you.

## What it won't do

- **Start from a blank repo.** It reads your history, CI and tracker to decide how to work. No history, nothing to read.
- **Open PRs outside GitHub.** PRs and reviews go through `gh`.
- **Post to a connected source.** It reads a link that a connected source can read (for example a chat thread); replies are drafts you post.
- **Put its notes in your repo.** Seeds, plans and evidence stay in `~/.claude/sin-flow/`, never in a commit.
- **Change itself on its own.** Learning proposes; nothing is edited before your yes.

## It learns

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/img/learning-dark.png">
  <img src="docs/img/learning-light.png" alt="The learning loop. The run log holds one row per session. Readers go through the transcripts in parallel and a digest ranks the failure modes. Only a mode seen in two or more sessions, or one you asked about, becomes a proposal; the rest goes to a watch list. You say yes or no; a declined proposal is marked declined. On yes, the targets are backed up and edited, and the next runs show the effect, which feeds back into the run log." width="880">
</picture>

Every finished session is a row in a run log. `/sin-flow:learning` reads those runs with parallel readers,
ranks what went wrong per stage, and proposes diffs. You say yes or no; a yes is applied with a backup.

You start it yourself, or the plugin does: when an exec session ends with `learning_runs` (default 0: never)
undigested exec runs in the log, a SessionEnd hook opens `/sin-flow:learning all` in a new tab in `learning_cwd` (default `learning_dir`), once per digest. With `learning_days` above 0 it also waits that many days after the last write to the learning ledger. Run it outside your product repos. Both are plugin options.

Two more options are off at 0. `outcome_days` is the window after a merge in which a commit on the same lines counts as corrective, and the scorecard shows it. `check_repeat` is how many tickets of one repo with the same defect pattern in confirmed review findings make a
proposal for a check.

- **User mode** (marketplace install): proposals change only your plugin options and repo profiles. Ideas for the
  plugin itself are written to `proposals-for-author.md` in your learning folder.
- **Author mode** (the plugin loaded from a git checkout you can commit to, linked with
  `ln -s <checkout> ~/.claude/skills/sin-flow`): proposals may change the plugin.
  Apply writes them to a worktree and opens a PR. After the merge, update the checkout and run `/reload-plugins`.
  A hook keeps other changes out of that checkout. A warning shows when it is not on its base branch or has local changes.

## Your data

Your preferences are the plugin options. Set them in `/plugin configure`, in `/config`, or with
`claude plugin configure <id> --values-stdin`. `sin-flow-profile user <key>` prints the value the flow uses.

Everything else of yours lives in `~/.claude/sin-flow/`:

- `profiles/<key>/`: one per repo (base branch, CI gates, merge methods, tracker). Setup writes it.
- `work/<key>/<id>/`: seeds, plans, evidence, ledgers
- `reviews/`: PR reviews
- `runs.tsv`: one row per finished session
- `learning/`: digests, inbox, ledger

`work/` and `profiles/` are a local git repo that a Stop hook commits to. Nothing of yours goes into the
plugin, and updates never touch this folder.

## Reference

<details>
<summary>First run, updates, hand-off, your own scripts, guards, models, extra reviewers, requirements</summary>

### First run

`/sin-flow:setup` creates `~/.claude/sin-flow/`, asks for your preferences once, infers the repo's profile
(base branch, CI gates, merge methods, tracker) and asks at most three questions. Or skip it:
`/sin-flow:ingest` runs setup's onboarding itself when the repo has no profile yet.

### Updates

`claude plugin marketplace update sin-flow`, then `claude plugin update sin-flow@sin-flow`, then a new session.
Each push to `main` is a new version (the commit SHA).

### Hand-off

Ingest, sync, plan and exec start the next stage in a new terminal tab. The `handoff` option decides how:

- `auto` (default): a tab through the adapter for the terminal you run in, or `print` when there is no adapter.
- `same-session`: continue in the current session.
- `tmux`, `cmux`, `iterm`, `ghostty`, `warp` or `orca`: that terminal's adapter, for when `auto` cannot tell where you run; setup asks and checks it with `sin-flow-handoff --check` (the command is on PATH; `tmux` and `cmux` also need a session inside them; the app is installed for `iterm`, `ghostty`, `warp`).
- `print`: print the ready command and copy it to the clipboard.
- a path to your own script.

In Claude Desktop the setting is ignored: ingest and sync start the next stage as a Desktop session, and every later stage continues in that session. Add `"mcp__ccd_session__start_session"` to `permissions.allow`, and keep the ingest conversation on screen so Desktop can ask you to trust the new worktree.

Any other work hands off the same way: `sin-flow-handoff --cwd <dir> --name <tab> --prompt "<text>"` opens a tab in `<dir>`, or in its repo root when `<dir>` is inside a git repo, that starts `claude` with that prompt.

A script gets `FLOW_CWD` (repo root), `FLOW_NAME` (tab name), `FLOW_MODEL` and `FLOW_PROMPT` (the full
`claude …` command line) in its environment. Exit 0 means the tab opened; any other code makes the flow print
the command instead. With `--probe` it prints what it would run and opens nothing.
`examples/handoff.sh.example` opens a macOS Terminal window; setup offers to copy it to
`~/.claude/sin-flow/handoff.sh`.

### Cloud sessions

`handoff: cloud` starts the stages of `cloud_stages` (default `exec review`) in a Claude Code cloud session. Each other
stage starts as `cloud_local` says (default `auto`). The profile key `cloud.stages` replaces the list for one repo, and
`none` keeps that repo local. Without `handoff: cloud` nothing changes.

- `sin-flow-cloud home` copies your rules, the hooks that can run in a cloud VM and the plugin options into
  `~/.claude/sin-flow/cloud/`. It prints each file that it leaves out and why. It never copies an env file. Put a path
  and a reason, with a tab between them, in `~/.claude/sin-flow/cloud/exclude.txt` to leave out one more file.
- The adapter pushes the plan folder and the profile to your notes repository (`work_remote`), then starts the session.
  `cloud_route: trigger` sends the API trigger of a scheduled task. Its URL and token are `FLOW_FIRE_URL` and
  `FLOW_FIRE_TOKEN` in `~/.config/sin-flow/cloud/<key>.env` (mode 600), or the file of the profile key
  `cloud.trigger_env`. `cloud_route: cli` runs `claude --cloud` in the checkout, and the cloud environment holds
  `FLOW_NOTES_URL`. The cli route starts the session with `--permission-mode auto`.
- The watcher blocks a session that sets no boot mark. It waits `SIN_FLOW_CLOUD_BOOT_MINUTES` minutes (default 20).
  `sin-flow-front status` shows the cause.
- The session runs `cloud/bootstrap.sh` first. The profile key `cloud.services` names the services that it starts.
  In the session `sin-flow-gh` uses REST for the `gh pr`, `gh issue` and `gh repo view` calls.
- `sin-flow-cloud watch` runs on your machine. It reads the notes that the session pushed, adds the run row, and runs
  `sin-flow-automerge` and `merge.sh` there. The session never merges. `sin-flow-cloud list` shows the live sessions.
- `/sin-flow:setup` reports what the cloud route lacks. `sin-flow-cloud probe --start` starts a session that reports
  what the cloud VM loaded.

### Coordinator

The `coordinator` option turns on `/sin-flow:coordinator`. The `front_max_live` option (default 3) is the number of units of one front that run at one time.

The `coordinator_home` option is one folder in which each coordinator tab opens, so all coordinators are under one project in the sidebar. Give an absolute path or a `~/` path, and add the folder to Orca as a project first. You can start a coordinator in any folder: it moves to a tab in the home and reads the `CLAUDE.md` of the folder where you started. When the option is empty, a new coordinator runs in the folder where you start it.

The profile keys `coordinator.label` and `coordinator.workspace` set the short title and the Orca workspace of such a tab.

### Your own scripts

A step that acts outside the flow can run your own script instead of the built-in. The
options `workspace` (worktrees), `extra_reviewers` (more reviewers) and `reviewer_watch` (reviewer steps), and the profile keys `notes.mirror` (the plan copy on
the ticket) and `tracker.adapter` (the board), take a path. `examples/` holds one script for each, and
`skills/setup/reference/user-scripts.md` gives each contract.

### Guards

The `context_guard` option (default 40) is the percent of the 1M-token context window at which a stage hands off to a fresh session; setup never stops on it. With `0` there is no guard: each session stays in its tab, Claude Code compacts it at the size of `autoCompactWindow` in `settings.json`, and a hook tells the stage to read its files again.

The `exec_edit_lines` option (default 0) is the number of lines that the exec session may change itself with one `Edit`. A larger change goes to an implementer.

The `limit_guard` option picks what a session does near a usage limit. `off` (the setup choice when you keep the built-in) leaves it to Claude Code, which waits and continues after the reset. `on` (the plugin default) adds the sin-flow LIMIT GUARD. Setup asks before it puts a small status line wrapper in your settings, and your own status line keeps working.

The `hook_plan_ask` option is a rule hook: the plan stage never asks. The `hook_impl_suite` option is a rule hook: an implementer never runs a whole-project gate command. The `hook_never` option is a rule hook: no stage runs a command or writes a file that a row of `guards.tsv` in the profile folder forbids (`ARCHITECTURE.md` § Guards). The size hook refuses a `git commit` with a new file above the `size.limit` bytes of the profile, or with a file that goes above it in that commit. A file that was above it before the commit passes, also after a rename. In a merge, the hook also lets a file through that is above the number on the merged branch. The same applies to a file that git reads as a rename of such a file. The hook says how to split a file, and is off with no key.
Each option takes `off` (the default), `log` (the hook writes each match and blocks nothing) or `block` (the hook denies the call and names the next step).

The `memory_floor` option (default 0, off) is a percent of free memory on macOS. Below it, `sin-flow-handoff` does not open a tab at once. The tab waits in a background queue and opens when memory is free again, one tab at a time.

The `tab_plugins_off` option lists plugin ids that each stage tab starts without, for example language-server plugins. A TypeScript language server holds the whole project in memory for the life of the tab.

Only one gate command runs at a time on a machine. `sin-flow-gate run` waits for its turn before each command, and the wait does not count in the seconds of the log. The lock is `gate.turn` in the flow home, and it opens when the command ends or its process dies.

The `ponytail` option (default `off`) gives each implementer the rules of [ponytail](https://github.com/DietrichGebert/ponytail) at its start: the smallest diff that does the whole task, and no code that nobody asked for. The brief still wins. A shortcut or a missing test becomes a `DEFERRED` line, never a code comment. The license of ponytail is in `hooks/ponytail-LICENSE.txt`.

### Models

The flow uses three tiers. The plugin ships the defaults; set any of them as a plugin option:

| key | default | used by |
|---|---|---|
| `models_strong` | `opus` | plan, exec and learning sessions, hand-offs, the review verify pass |
| `models_mid` | `sonnet` | analysts, implementers, shipper, review-poster |
| `models_cheap` | `haiku` | the board agent |

Values: `opus`, `sonnet`, `haiku`, `fable`. No Opus on your account: `models_strong: sonnet`.
Fable by default: `models_strong: fable`. A repo profile may set `models.strong`, `models.mid`, `models.cheap` for that
repo, which helps when it runs under another Claude account. The profile also sets `models.<stage>`, the session a
hand-off opens for that stage. Plan on Fable, exec on Opus: `models.plan: fable` in the profile.
`sin-flow-profile model strong` (or `model plan`) prints what the flow will use here.

The model grid `examples/models.tsv` names the model and the effort of each session and each subagent: `role`,
`level`, `model`, `effort`, tab-separated. To change rows, write only those rows below the header line in
`~/.claude/sin-flow/models.tsv` (every repo) or in `~/.claude/sin-flow/profiles/<key>/models.tsv` (one repo).
`model` is a tier (`strong`, `mid`, `cheap`) or a model name. `effort` is `low`, `medium`, `high`, `xhigh`, `max` or `-`.
`sin-flow-profile model implementer hard` prints the row that the flow will use. `ARCHITECTURE.md` § Model grid
has the order in which the layers apply.

### Extra reviewers

The `extra_reviewers` option is a space-separated list of more reviewers for the exec review: `codex`, your
own scripts, or both. Each one runs in parallel as one more finder, and one that fails never stops the others.

With `codex` in the list, the exec review also runs [Codex CLI](https://github.com/openai/codex), read-only, and the
verify pass judges its findings like every other finding. Without `codex` installed and logged in, the review goes on
without it. `examples/reviewer.sh.example` shows the contract of a
script. `reviewer_watch: orca` shows each step of each extra reviewer on the Orca workspace card. With `workspace: orca`, a hook moves the workspace card on the Orca board: to `in-review` when its PR is open, and to `completed` when the PR is merged.

### What's inside

Skills in `skills/`, agents in `agents/`, hooks in `hooks/`, and CLIs in `bin/`, on your PATH while the plugin is enabled.

### Requirements

- `git`, `gh` (logged in), `jq`, `bash`: every stage and hook.
- `node` and `npm`: optional, only for the visual check in exec (Playwright, installed on first use) and a
  browser probe in plan when a profile's measurement doc names one.
- `pbcopy`, `wl-copy` or `xclip`: optional, for the clipboard. `osascript`: the iTerm, Ghostty and example
  hand-offs on macOS.

</details>

## License

MIT. See [LICENSE](LICENSE).
