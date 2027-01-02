# sin-flow

A Claude Code plugin: a coordinator and the stages of the flow as skills, agents, hooks and CLIs.

- The scripts in `bin/` are on the Bash PATH while the plugin is enabled. Call the scripts in `bin/` by name.
- Reference plugin files through `${CLAUDE_PLUGIN_ROOT}`.

## Rules

- Every change belongs to one layer: plugin, user or profile. Read `ARCHITECTURE.md` before a change to `skills/`, `agents/`, `hooks/` or `bin/`; `scripts/check-layers.sh` and `tests/run-all.sh` must pass. One suite: `bash tests/<suite>.sh`.
- Work through pull requests to `main`: make a worktree with `sin-flow-worktree`, push its branch and open a PR. The checkout that the installed plugin loads from stays on `main` with no local changes. A hook denies a commit, a branch change and an edit there.
- No AI attribution: no `Co-Authored-By`, no "Generated with" line, in commits or PR bodies.
- No code comments in any language; tool directives are allowed.
- User data lives in `~/.claude/sin-flow/` (profiles, work, reviews, runs log); the plugin holds skills, agents, hooks and CLIs.
