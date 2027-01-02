#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

plugin="$scratch/plugin"
repo="$scratch/repo"
elsewhere="$scratch/elsewhere"
mkdir -p "$plugin/hooks/scripts" "$plugin/bin" "$scratch/home" "$scratch/flow" "$elsewhere" "$scratch/nojq"
cp "$root"/hooks/scripts/size-{guard,rules,note}.sh "$root/hooks/scripts/segments.sh" "$root/hooks/scripts/stage.sh" "$plugin/hooks/scripts/"
cat > "$plugin/bin/sin-flow-profile" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = key ]; then
  [ "$(basename "$(git rev-parse --show-toplevel 2>/dev/null)")" = repo ] || exit 1
  echo demo
  exit 0
fi
[ "$1" = demo ] && [ "$2" = get ] || exit 1
[ -z "${KEYS_NEED_REPO:-}" ] || [ "$(basename "$(git rev-parse --show-toplevel 2>/dev/null)")" = repo ] || exit 0
case "$3" in
  size.limit) [ -z "${SIZE_LIMIT:-}" ] || echo "$SIZE_LIMIT" ;;
  size.skip) [ -z "${SIZE_SKIP:-}" ] || echo "$SIZE_SKIP" ;;
esac
STUB
chmod +x "$plugin/bin/sin-flow-profile"
export SIZE_LIMIT=20000 SIZE_SKIP=""

fresh() {
  rm -rf "$repo"
  mkdir -p "$repo"
  git -C "$repo" init -q -b main
  echo base > "$repo/base.txt"
  git -C "$repo" add base.txt
  git -C "$repo" commit -q -m base
}

mkfile() {
  mkdir -p "$(dirname "$repo/$1")"
  head -c "$2" /dev/zero | tr '\0' a > "$repo/$1"
}

stage() { git -C "$repo" add -A; }

feed() {
  (cd "${FEED_DIR:-$repo}" && HOME="$scratch/home" FLOW_HOME="${FLOW_HOME_TEST:-$scratch/flow}" CLAUDE_PLUGIN_ROOT="$plugin" bash "$plugin/hooks/scripts/size-guard.sh")
}

run() {
  local cwd=$1 command=$2
  jq -cn --arg c "$cwd" --arg k "$command" \
    '{session_id: "s1", tool_name: "Bash", cwd: $c, tool_input: {command: $k}}' | feed
}

run_as() {
  local tool=$1 agent=$2
  jq -cn --arg c "$repo" --arg t "$tool" --arg a "$agent" \
    '{session_id: "s1", tool_name: $t, agent_type: $a, cwd: $c, tool_input: {command: "git commit -m x"}}' | feed
}

reason_of() { jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$1"; }

eq() {
  cases=$((cases + 1))
  [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"
}

lacks() {
  cases=$((cases + 1))
  case "$3" in *"$2"*) fail "$1: unwanted substring [$2] in [$3]" ;; esac
}

denied() {
  cases=$((cases + 1))
  jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$2" >/dev/null 2>&1 || fail "$1: no deny ($2)"
}

allowed() {
  cases=$((cases + 1))
  [ -z "$2" ] || fail "$1: want no output, got $2"
}

names() {
  cases=$((cases + 1))
  case "$3" in *"$2"*) ;; *) fail "$1: want substring [$2], got [$3]" ;; esac
}

[ "${BASH_SOURCE[0]}" != "$0" ] || echo "ok: helpers only"
