# Cloud sessions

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
- `sin-flow-cloud place <key> <stage> [<plan path>]` prints `cloud` or `local` and the reason. `sin-flow-cloud check` says
  in one line that the cloud is off, or gives one line for each thing that is missing.
- With `cloud_return_minutes` a start that fails, or that gives no sign of life in that time, comes back to this machine
  by itself, and one line says so. After that the next starts stay local for 60 minutes. The default 0 keeps such a
  start blocked.
- `cloud_accounts` names the accounts that have a cloud environment. The start copies the rules and hooks fresh, takes
  the newest `claude` that knows `--cloud`, and writes the section `Cloud session` into the plan. Lines of
  `profiles/<key>/cloud.md` go into that section.
- `/sin-flow:setup` reports what the cloud route lacks. `sin-flow-cloud probe --start` starts a session that reports
  what the cloud VM loaded.
