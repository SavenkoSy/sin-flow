#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

plugin="$scratch/plugin"
mkdir -p "$plugin/hooks/scripts" "$plugin/bin" "$scratch/home/.claude/state/sessions" "$scratch/product" "$scratch/bare"
cp "$root/hooks/scripts/exec-guard.sh" "$root/hooks/scripts/stage.sh" "$plugin/hooks/scripts/"
cat > "$plugin/bin/sin-flow-profile" <<'STUB'
#!/usr/bin/env bash
[ "$1" = key ] || exit 1
case "$PWD" in
  */plugin) [ -z "${NO_PLUGIN_KEY:-}" ] || exit 1; echo flow ;;
  */product) echo shop ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$plugin/bin/sin-flow-profile"

run() {
  local stage=$1 cwd=$2 kind=$3 prompt=$4
  echo "$stage 7 sin-flow:$stage" > "$scratch/home/.claude/state/sessions/s1.flow-stage"
  jq -cn --arg c "$cwd" --arg k "$kind" --arg p "$prompt" \
    '{session_id: "s1", tool_name: "Agent", cwd: $c, tool_input: {subagent_type: $k, prompt: $p}}' \
    | HOME="$scratch/home" CLAUDE_PLUGIN_ROOT="$plugin" bash "$plugin/hooks/scripts/exec-guard.sh"
}

denied() {
  cases=$((cases + 1))
  jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$2" >/dev/null 2>&1 || fail "$1: no deny ($2)"
}

allowed() {
  cases=$((cases + 1))
  [ -z "$2" ] || fail "$1: want no output, got $2"
}

brief="work_dir: /h/.claude/sin-flow/work/flow/fix-1"

denied "an implementer for the plugin from a product run" "$(run exec "$scratch/product" sin-flow:implementer "$brief")"
denied "a shipper for the plugin from a product run" "$(run exec "$scratch/product" sin-flow:shipper "mode: local $brief")"
denied "a short agent name" "$(run exec "$scratch/product" shipper "$brief")"
allowed "an analyst reads the plugin work folder" "$(run exec "$scratch/product" sin-flow:read-only-analyst "$brief")"
allowed "an implementer for the product" "$(run exec "$scratch/product" sin-flow:implementer "work_dir: /h/.claude/sin-flow/work/shop/7")"
allowed "a run of the plugin repo" "$(run exec "$plugin" sin-flow:implementer "$brief")"
allowed "a folder with no profile" "$(run exec "$scratch/bare" sin-flow:implementer "$brief")"
allowed "the plan stage" "$(run plan "$scratch/product" sin-flow:implementer "$brief")"
allowed "no profile for the plugin" "$(NO_PLUGIN_KEY=1 run exec "$scratch/product" sin-flow:implementer "$brief")"

echo "ok: $cases cases"
