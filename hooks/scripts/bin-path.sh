#!/bin/bash
set -u
[ -n "${CLAUDE_ENV_FILE:-}" ] && [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] || exit 0

add() { grep -qxF -- "$1" "$CLAUDE_ENV_FILE" 2>/dev/null || printf '%s\n' "$1" >> "$CLAUDE_ENV_FILE"; }

add "$(printf 'export PATH=%q/bin:"$PATH"' "$CLAUDE_PLUGIN_ROOT")"
[ ! -d "$HOME/.rvm/environments" ] || add '[ ! -f .ruby-version ] || . "$HOME/.rvm/environments/ruby-$(sed s/^ruby-// .ruby-version)" 2>/dev/null || true'

slots=$("$CLAUDE_PLUGIN_ROOT/bin/sin-flow-profile" user heavy_slots 2>/dev/null)
[[ $slots =~ ^[0-9]+$ ]] || slots=2
[ "$slots" -gt 0 ] || exit 0
turn=$(cd "$CLAUDE_PLUGIN_ROOT/bin" 2>/dev/null && pwd -P)/turn
case "$turn" in *[[:space:]\"\'\\]*) exit 0 ;; esac
add "export FLOW_TURN_SLOTS=$slots"
add "$(printf 'if [ -r %q ]; then case "${NODE_OPTIONS-}" in */turn.cjs*) ;; *) export NODE_OPTIONS="${NODE_OPTIONS:+$NODE_OPTIONS }--require "%q ;; esac; fi' "$turn.cjs" "$turn.cjs")"
add "$(printf 'if [ -r %q ]; then case "${RUBYOPT-}" in */turn.rb*) ;; *) export RUBYOPT="${RUBYOPT:+$RUBYOPT }-r"%q ;; esac; fi' "$turn.rb" "$turn.rb")"
