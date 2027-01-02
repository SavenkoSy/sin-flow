#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(cd "$(mktemp -d)" && pwd -P)
cases=0
failed=""
last_check="none"
last_err="none"

env_line() { printf '%s | %s' "$(bash --version | head -1 || true)" "$({ awk --version 2>/dev/null || awk -W version 2>&1; } | head -1 || true)"; }
finish() {
  local rc=$?
  [ "$rc" -eq 0 ] || [ -n "$failed" ] || echo "DIED: exit $rc after $cases cases ok, last check [$last_check], last failing command [$last_err] | $(env_line)" >&2
  rm -rf "$scratch"
}
set -E
trap 'last_err="$BASH_COMMAND (exit $?, line $LINENO)"' ERR
trap finish EXIT

fail() { failed=1; echo "FAIL: $* | $(env_line)" >&2; exit 1; }
case_done() { cases=$((cases + 1)); }
eq() { last_check=$1; [ "$2" = "$3" ] || fail "$1: want [$3], got [$2]"; }
has() { last_check=$1; case "$2" in *"$3"*) ;; *) fail "$1: want [$3] in [$2]" ;; esac; }
lacks() { last_check=$1; case "$2" in *"$3"*) fail "$1: [$3] must not be in [$2]" ;; *) ;; esac; }
count() { grep -cF -- "$1" "$CALLS" || true; }
line_of() { grep -nF -- "$1" "$CALLS" | head -1 | cut -d: -f1 || true; }

unset CLAUDE_EFFORT FLOW_CONFIG_DIR CLAUDE_CODE_REMOTE CLAUDE_CODE_ENTRYPOINT FLOW_CLOUD TMUX CMUX_WORKSPACE_ID ORCA_TERMINAL_HANDLE ORCA_WORKTREE_ID FLOW_WORKSPACE FLOW_FRONT FLOW_UNIT XDG_CONFIG_HOME $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
export HOME="$scratch/home"
export CLAUDE_CONFIG_DIR="$HOME/.claude" FLOW_HOME="$HOME/.claude/sin-flow" FLOW_CONFIG_DIR="$HOME/.claude"
export CALLS="$scratch/calls" ALL="$scratch/all" FAKE="$scratch/fake" FLOW_FRONT_RETRY_SLEEP=0 FLOW_FRONT_AGENT_SLEEP=0 FLOW_FRONT_AGENT_TRIES=3 FLOW_FRONT_STOP_SLEEP=0 FLOW_FRONT_STOP_TRIES=3
mkdir -p "$scratch/stub" "$FAKE" "$FLOW_HOME" "$CLAUDE_CONFIG_DIR"
: > "$CALLS"
: > "$ALL"

cat > "$scratch/stub/orca" <<'EOF'
#!/usr/bin/env bash
printf 'orca %s\n' "$*" >> "$CALLS"
case "$1" in orchestration) name=$2 ;; *) name="$1-$2" ;; esac
[ ! -f "$FAKE/all.rc" ] || exit "$(cat "$FAKE/all.rc")"
n=$(($(cat "$FAKE/$name.n" 2>/dev/null || echo 0) + 1)); echo "$n" > "$FAKE/$name.n"
if [ -f "$FAKE/$name.$n.json" ]; then cat "$FAKE/$name.$n.json"
elif [ -f "$FAKE/$name.json" ]; then cat "$FAKE/$name.json"
elif [ "$name" = terminal-list ]; then echo '{"ok":true,"result":{"terminals":[{"handle":"term_new1","agentIdentity":"claude"}]}}'
elif [ "$name" = worktree-ps ]; then echo '{"ok":true,"result":{"worktrees":[]}}'
else echo '{"ok":true,"result":{}}'; fi
exit "$(cat "$FAKE/$name.rc" 2>/dev/null || echo 0)"
EOF
cat > "$scratch/stub/sin-flow-handoff" <<'EOF'
#!/usr/bin/env bash
printf 'handoff %s\n' "$*" >> "$CALLS"
[ -z "${FLOW_WORKSPACE:-}" ] || printf 'workspace %s\n' "$FLOW_WORKSPACE" >> "$CALLS"
printf '%s\n' "$#" >> "$FAKE/handoff.argc"
[ ! -f "$FAKE/handoff.hook" ] || bash "$FAKE/handoff.hook"
if [ -f "$FAKE/handoff.out" ]; then cat "$FAKE/handoff.out"; else printf 'handle: term_new1\naccount: /acct/second\ncwd: /work/app\n'; fi
exit "$(cat "$FAKE/handoff.rc" 2>/dev/null || echo 0)"
EOF
cat > "$scratch/stub/sin-flow-cloud" <<'EOF'
#!/usr/bin/env bash
printf 'cloud %s\n' "$*" >> "$CALLS"
EOF
chmod +x "$scratch/stub/"*
export PATH="$scratch/stub:$root/bin:$PATH"

options() { jq -n --argjson o "$1" '{pluginConfigs: {"sin-flow@test": {options: $o}}}' > "$CLAUDE_CONFIG_DIR/settings.json"; }
clear() { cat "$CALLS" >> "$ALL"; : > "$CALLS"; }
reset() { clear; rm -f "$FAKE"/*; }
f() { sin-flow-front "$@"; }
run() { rc=0; out=$("$@" 2>&1) || rc=$?; }
units() { echo "$FLOW_HOME/fronts/$1/units.tsv"; }
mail() { echo "$FLOW_HOME/fronts/$1/mail.tsv"; }
cellof() { awk -F'\t' -v u="$2" -v c="$3" 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == c) k = i; next } $1 == u { print $k }' "$(units "$1")"; }
mailcell() { awk -F'\t' -v n="$2" -v c="$3" 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == c) k = i; next } $1 == n { print $k }' "$(mail "$1")"; }
mk() { ORCA_TERMINAL_HANDLE=term_coord f start "$1" >/dev/null; }
addu() { ORCA_TERMINAL_HANDLE=term_coord f add "$1" "$2" demo 12-3 exec /work/app "${5:-local}" "${4:--}" "${3:--}" target x; }
co() { ORCA_TERMINAL_HANDLE=term_coord f "$@"; }
sets() { local fr=$1 un=$2; shift 2; while [ $# -gt 0 ]; do co set "$fr" "$un" "$1" "$2" >/dev/null; shift 2; done; }
worker() { local front=$1 unit=$2; shift 2; FLOW_FRONT=$front FLOW_UNIT=$unit f "$@"; }
runrun() { printf '{"ok":true,"result":{"runId":"run_fake1"}}' > "$FAKE/run-create.json"; }
workerok() { printf '{"ok":true,"result":{"dispatchId":"ctx_d1","taskId":"task_t1"}}' > "$FAKE/worker-start.json"; }
unavailable() { printf '{"ok":false,"error":{"code":"runtime_unavailable","message":"no runtime"}}' > "$FAKE/ask.json"; echo 1 > "$FAKE/ask.rc"; }
