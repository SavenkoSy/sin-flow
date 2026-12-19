#!/bin/bash
set -u
[ -n "${CLAUDE_ENV_FILE:-}" ] && [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] || exit 0
line=$(printf 'export PATH=%q/bin:"$PATH"' "$CLAUDE_PLUGIN_ROOT")
grep -qxF -- "$line" "$CLAUDE_ENV_FILE" 2>/dev/null || printf '%s\n' "$line" >> "$CLAUDE_ENV_FILE"
