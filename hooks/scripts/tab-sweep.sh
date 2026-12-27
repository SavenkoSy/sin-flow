#!/usr/bin/env bash
set -u

[ "${CLAUDE_CODE_REMOTE:-}" != true ] || exit 0
command -v orca >/dev/null 2>&1 || exit 0
home="${FLOW_HOME:-$HOME/.claude/sin-flow}"
bin="${CLAUDE_PLUGIN_ROOT}/bin"
owner=${FLOW_FRONT:-}
if [ -z "$owner" ] && [ -n "${ORCA_TERMINAL_HANDLE:-}" ]; then
  owner=$(grep -lF -- "$ORCA_TERMINAL_HANDLE" "$home"/fronts/*/coordinator 2>/dev/null | head -1)
  [ -z "$owner" ] || owner=$(basename "$(dirname "$owner")")
fi
stamp="$home/sweep/stamp-$(basename "${owner:-none}")"
[ -z "$(find "$stamp" -mmin -10 2>/dev/null)" ] || exit 0
(
  [ "$("$bin/sin-flow-profile" user close_finished)" = on ] && [ "$("$bin/sin-flow-profile" user coordinator)" = on ] || exit 0
  mkdir -p "$home/sweep"
  touch "$stamp"
  rc=0
  PATH="$bin:$PATH" "$bin/sin-flow-front" sweep || rc=$?
  [ "$rc" -ne 3 ] || rm -f "$stamp"
) </dev/null >/dev/null 2>&1 &
disown 2>/dev/null || true
exit 0
