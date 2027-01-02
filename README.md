# sin-flow

**One message in. Merged, tested, stable work out.**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/img/coordinator-dark.gif">
  <img src="docs/img/coordinator-light.gif" alt="Animation. You send one message: ship these 5. The coordinator splits it into five units and shows a plan card, and you say go. Three workers run side by side in terminal tabs and in the cloud, each through research, plan, code and review. The coordinator answers a worker itself, and sends you only the real decision: A or B. Ready pull requests merge into main as one set. Finished tabs close and the next units start. One QA check tests all that is live and finds a bug, a worker ships the fix, and the set is stable. You get a short report. Learning reads every run and improves the flow." width="100%">
</picture>

You talk to one coordinator. It runs research, plans, code, reviews and QA in parallel with its own agents, and comes back to you only for a decision. A Claude Code plugin for a codebase that is already live.

## Start

```
claude plugin marketplace add SavenkoSy/sin-flow
claude plugin install sin-flow@sin-flow
```

Then, inside your repo:

| command | what it does |
|---|---|
| `/sin-flow:setup` | once: reads your repo, its CI and its tracker, and asks at most three questions |
| `/sin-flow:coordinator` | many things at once: give it a name for the work, then say what to ship |
| `/sin-flow:ingest` | one thing: an issue URL, a chat link, a screenshot, a log or plain words |

The coordinator runs in the Orca terminal, with the option `coordinator` [turned on](docs/coordinator.md). Ingest runs in any terminal. Nothing merges without your word. QA and the closing of tabs stay off until you turn them on.

## Inside one worker

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/img/worker-dark.gif">
  <img src="docs/img/worker-light.gif" alt="Animation. Ingest checks the request in the code and the data until the claim is true, measured and its cause is found. Plan measures every claim with analysts and never asks you. Exec writes the code with agents, wave after wave, then runs tests, the build and a review. The review finds a bug, the bug goes back to the agents, and the review passes. You get a pull request that is reviewed, green and ready. The exit is not always code: sometimes it is an answer, a data fix or a finding." width="100%">
</picture>

## More

- [Coordinator](docs/coordinator.md): the card, your merge word, tabs and accounts
- [Cloud](docs/cloud.md): run workers in Claude Code cloud sessions
- [Reference](docs/reference.md): all nine commands, options, models, guards, your data, limits

Your notes, plans and settings stay in `~/.claude/sin-flow/`, never in your repo. [MIT](LICENSE).
