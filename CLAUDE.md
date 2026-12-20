# sin-flow

A Claude Code plugin: the ticket-to-PR flow as skills, agents, hooks and CLIs.

- The scripts in `bin/` are on the Bash PATH while the plugin is enabled. Call them by name, never by absolute path.
- Reference plugin files through `${CLAUDE_PLUGIN_ROOT}`.

## Rules

- Every change belongs to one layer: plugin, user or profile. Read `ARCHITECTURE.md` before a change to `skills/`, `agents/`, `hooks/` or `bin/`; `scripts/check-layers.sh` and `tests/run-all.sh` must pass. One suite: `bash tests/<suite>.sh`.
- Work through pull requests to `main`; never push to `main` directly.
- No AI attribution: no `Co-Authored-By`, no "Generated with" line, in commits or PR bodies.
- No code comments in any language; tool directives are allowed.
- User data lives in `~/.claude/sin-flow/` (profiles, work, reviews, runs log), never in the plugin.
