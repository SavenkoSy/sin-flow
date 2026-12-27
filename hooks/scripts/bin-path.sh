#!/bin/bash
set -u
[ -n "${CLAUDE_ENV_FILE:-}" ] && [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] || exit 0

add() { grep -qxF -- "$1" "$CLAUDE_ENV_FILE" 2>/dev/null || printf '%s\n' "$1" >> "$CLAUDE_ENV_FILE"; }

add "$(printf 'export PATH=%q/bin:"$PATH"' "$CLAUDE_PLUGIN_ROOT")"
[ ! -d "$HOME/.rvm/environments" ] || add '[ ! -f .ruby-version ] || for flow_ruby in "$(sed "s/^ruby-//; s/@.*//" .ruby-version)@$(cat .ruby-gemset 2>/dev/null)" "$(sed "s/^ruby-//" .ruby-version)"; do if [ -f "$HOME/.rvm/environments/ruby-$flow_ruby" ]; then . "$HOME/.rvm/environments/ruby-$flow_ruby"; break; fi; done 2>/dev/null || true'

add 'case "${NODE_OPTIONS-}" in */turn.cjs*) export NODE_OPTIONS="$(printf %s "$NODE_OPTIONS" | sed -E "s#(^| )--require [^ ]*/(bin|turn)/turn\.cjs##g")" ;; esac'
add 'case "${RUBYOPT-}" in */turn.rb*) export RUBYOPT="$(printf %s "$RUBYOPT" | sed -E "s#(^| )-r[^ ]*/(bin|turn)/turn\.rb##g")" ;; esac'

slots=$("$CLAUDE_PLUGIN_ROOT/bin/sin-flow-profile" user heavy_slots 2>/dev/null)
[[ $slots =~ ^[0-9]+$ ]] || slots=2
[ "$slots" -gt 0 ] || exit 0

turn="${FLOW_HOME:-$HOME/.claude/sin-flow}/turn"
mkdir -p "$turn" 2>/dev/null || exit 0
for file in turn.pl turn.rb turn.cjs; do
  cmp -s "$CLAUDE_PLUGIN_ROOT/bin/$file" "$turn/$file" && continue
  cp "$CLAUDE_PLUGIN_ROOT/bin/$file" "$turn/$file.$$" 2>/dev/null && mv -f "$turn/$file.$$" "$turn/$file" || exit 0
done
turn=$(cd "$turn" && pwd -P)/turn
case "$turn" in *[[:space:]\"\'\\]*) exit 0 ;; esac
add "export FLOW_TURN_SLOTS=$slots"
add "$(printf '[ ! -r %q ] || export NODE_OPTIONS="${NODE_OPTIONS:+$NODE_OPTIONS }--require "%q' "$turn.cjs" "$turn.cjs")"
add "$(printf '[ ! -r %q ] || export RUBYOPT="${RUBYOPT:+$RUBYOPT }-r"%q' "$turn.rb" "$turn.rb")"
