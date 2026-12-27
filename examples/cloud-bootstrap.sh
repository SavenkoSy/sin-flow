#!/usr/bin/env bash
set -uo pipefail

notes=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
home_tree="$notes/cloud/home"
config="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
state_file="$config/sin-flow-cloud.env"
tools_dir="${FLOW_CLOUD_BIN_DIR:-/usr/local/bin}"

key="" id="" stage="" notes_branch="" product="" product_name="" mac_home="" mac_repo="" mac_flow=""
while [ $# -gt 0 ]; do
  case "$1" in
    --key) key=${2:?}; shift 2 ;;
    --id) id=${2:?}; shift 2 ;;
    --stage) stage=${2:?}; shift 2 ;;
    --notes-branch) notes_branch=${2:?}; shift 2 ;;
    --product) product=${2:?}; shift 2 ;;
    --product-name) product_name=${2:?}; shift 2 ;;
    --mac-home) mac_home=${2:?}; shift 2 ;;
    --mac-repo) mac_repo=${2:?}; shift 2 ;;
    --mac-flow) mac_flow=${2:?}; shift 2 ;;
    *) echo "usage: bootstrap.sh --key KEY --id ID [--stage STAGE] [--notes-branch BRANCH] [--product DIR | --product-name NAME] [--mac-home DIR] [--mac-repo DIR] [--mac-flow DIR]" >&2; exit 2 ;;
  esac
done
[ -n "$key" ] && [ -n "$id" ] || { echo "bootstrap: --key and --id are required" >&2; exit 2; }
[ -d "$home_tree" ] || { echo "bootstrap: $home_tree does not exist. Run sin-flow-cloud home on the local machine and push the notes" >&2; exit 2; }

setting() { sed -n "s/^$1=//p" "$home_tree/cloud.env" 2>/dev/null | head -1; }
say() { printf '%s\n' "$*"; }
link() {
  local target=$1 name=$2
  [ -n "$name" ] || return 0
  [ "$(cd "$name" 2>/dev/null && pwd -P)" != "$(cd "$target" 2>/dev/null && pwd -P)" ] || return 0
  if [ -e "$name" ] && [ ! -L "$name" ]; then say "link: $name exists and is not a link, kept"; return 0; fi
  mkdir -p "$(dirname "$name")" && ln -sfn "$target" "$name" && say "link: $name -> $target"
}

mkdir -p "$config"
old_settings=""
[ ! -f "$config/settings.json" ] || old_settings=$(cat "$config/settings.json")
cp -R "$home_tree/." "$config/"
if [ -n "$old_settings" ] && jq -e . >/dev/null 2>&1 <<<"$old_settings"; then
  jq -s '.[0] * .[1]' <(printf '%s' "$old_settings") "$home_tree/settings.json" > "$config/settings.json.new" && mv "$config/settings.json.new" "$config/settings.json"
fi
find "$config/hooks" "$config/scripts" -type f \( -name '*.sh' -o -name '*.py' \) -exec chmod +x {} + 2>/dev/null

link "$notes" "$config/sin-flow"
[ -z "$mac_home" ] || link "$config" "$mac_home/.claude"
[ -z "$mac_flow" ] || link "$notes" "$mac_flow"

if [ -z "$product" ] && [ -n "$product_name" ]; then
  for dir in "$PWD" "$(dirname "$notes")"/* "$HOME"/* /workspace/* /home/user/*; do
    [ -d "$dir/.git" ] || continue
    [ "$(cd "$dir" && pwd -P)" != "$notes" ] || continue
    url=$(git -C "$dir" remote get-url origin 2>/dev/null) || continue
    url=${url%/}
    url=${url%.git}
    [ "${url##*/}" = "$product_name" ] || continue
    product=$(cd "$dir" && pwd -P)
    break
  done
fi
[ -z "$product" ] || [ -z "$mac_repo" ] || link "$product" "$mac_repo"

plugin_mode=$(setting FLOW_CLOUD_PLUGIN)
plugin_source=$(setting FLOW_CLOUD_PLUGIN_SOURCE)
plugin_dir=""
found=$(command -v sin-flow-profile 2>/dev/null || true)
[ -z "$found" ] || plugin_dir=$(cd "$(dirname "$found")/.." && pwd -P)
plugin_from=account
case "${plugin_mode:-account}" in clone|clone-hooks) plugin_dir="" ;; esac
if [ -z "$plugin_dir" ]; then
  plugin_from=clone
  plugin_dir="$config/skills/sin-flow"
  if [ ! -d "$plugin_dir/.git" ]; then
    [ -n "$plugin_source" ] && git clone -q --depth 1 "$plugin_source" "$plugin_dir" || { say "plugin: the clone of ${plugin_source:-<no source>} failed"; plugin_dir=""; plugin_from=none; }
  fi
fi

path_note=""
if [ -n "$plugin_dir" ] && [ "$plugin_from" = clone ]; then
  if [ -n "${CLAUDE_ENV_FILE:-}" ]; then
    printf 'export PATH=%q/bin:"$PATH"\n' "$plugin_dir" >> "$CLAUDE_ENV_FILE"
  fi
  if [ -w "$tools_dir" ]; then
    for tool in "$plugin_dir"/bin/sin-flow-*; do
      printf '#!/bin/sh\nexec %s "$@"\n' "$tool" > "$tools_dir/$(basename "$tool")"
      chmod +x "$tools_dir/$(basename "$tool")"
    done
  else
    path_note="Put this in front of each command that calls a sin-flow tool: PATH=$plugin_dir/bin:\$PATH"
  fi
fi

shim=off
if [ "$(setting FLOW_CLOUD_GH_SHIM)" != off ] && [ -n "$plugin_dir" ] && [ -w "$tools_dir" ]; then
  real=$(command -v gh 2>/dev/null || true)
  if [ -n "$real" ] && [ "$real" != "$tools_dir/gh" ]; then
    printf '#!/bin/sh\nSIN_FLOW_GH_REAL=%s exec %s/bin/sin-flow-gh "$@"\n' "$real" "$plugin_dir" > "$tools_dir/gh"
    chmod +x "$tools_dir/gh"
    hash -r
    [ "$(command -v gh)" = "$tools_dir/gh" ] && shim=on || rm -f "$tools_dir/gh"
  elif [ "$real" = "$tools_dir/gh" ] && grep -q sin-flow-gh "$real" 2>/dev/null; then
    shim=on
  fi
fi

checksum() { cksum < "$1"; }
fits() {
  local python="$1/.venv/bin/python" sum="$1/.venv/requirements.sum"
  [ -x "$python" ] || return 1
  if [ -f "$sum" ]; then [ "$(cat "$sum")" = "$(checksum "$2")" ]; return; fi
  "$python" -c '
import re, sys
from importlib.metadata import version
for line in open(sys.argv[1]):
    found = re.match(r"([A-Za-z0-9._-]+)(?:==([^ ;]+))?", line.strip())
    if found and version(found[1]) != (found[2] or version(found[1])):
        sys.exit(1)
' "$2" >/dev/null 2>&1 && checksum "$2" > "$sum"
}

venvs=""
while IFS= read -r req; do
  dir=$(dirname "$req")
  if fits "$dir" "$req"; then
    venvs="$venvs $(basename "$dir"):kept"
  elif { [ ! -L "$dir/.venv" ] || rm "$dir/.venv"; } && python3 -m venv --clear "$dir/.venv" >/dev/null 2>&1 && "$dir/.venv/bin/pip" install -q -r "$req" >/dev/null 2>&1; then
    venvs="$venvs $(basename "$dir"):ok"
    checksum "$req" > "$dir/.venv/requirements.sum"
  else
    venvs="$venvs $(basename "$dir"):failed"
  fi
done < <(find "$config" -maxdepth 2 -name requirements.cloud.txt 2>/dev/null)

work="$config/sin-flow/work/$key/$id"
mkdir -p "$work/cloud" "$config/sin-flow/work/$key/reviews"
if [ -f "$config/settings.json" ]; then
  jq --arg r "$config/sin-flow/work/$key/reviews" --arg l "$work/cloud/learning" '
    (.pluginConfigs // {} | keys | map(select(startswith("sin-flow@"))) | first) as $id
    | if $id then .pluginConfigs[$id].options += {reviews_dir: $r, learning_dir: $l} else . end' \
    "$config/settings.json" > "$config/settings.json.new" && mv "$config/settings.json.new" "$config/settings.json"
fi
[ ! -f "$notes/cloud/models.tsv" ] || cp "$notes/cloud/models.tsv" "$notes/models.tsv"

if [ -z "$(git -C "$notes" config user.email)" ]; then
  git -C "$notes" config user.name "$(git -C "$notes" log -1 --format=%an)"
  git -C "$notes" config user.email "$(git -C "$notes" log -1 --format=%ae)"
fi
[ -z "$notes_branch" ] || git -C "$notes" checkout -q -B "$notes_branch" 2>/dev/null || say "notes: the branch $notes_branch was not made"

services=""
profile="$notes/profiles/$key/profile.md"
if [ -f "$profile" ] && command -v service >/dev/null 2>&1; then
  for name in $(sed -n 's/^cloud\.services:[[:space:]]*//p' "$profile" | tr -d '"' | tr ',' ' '); do
    service "$name" start >/dev/null 2>&1 && services="$services $name:started" || services="$services $name:failed"
  done
fi

{
  printf 'FLOW_CLOUD_KEY=%s\n' "$key"
  printf 'FLOW_CLOUD_ID=%s\n' "$id"
  printf 'FLOW_CLOUD_STAGE=%s\n' "$stage"
  printf 'FLOW_CLOUD_WORK=%s\n' "$work"
  printf 'FLOW_CLOUD_NOTES=%s\n' "$notes"
  printf 'FLOW_CLOUD_NOTES_BRANCH=%s\n' "$notes_branch"
  printf 'FLOW_CLOUD_PRODUCT=%s\n' "$product"
  printf 'FLOW_CLOUD_PLUGIN_DIR=%s\n' "$plugin_dir"
} > "$state_file"

rules_mode=$(setting FLOW_CLOUD_RULES)
if [ "${rules_mode:-files}" = claude-md ] && ls "$config"/rules/*.md >/dev/null 2>&1 &&
  ! grep -qs '^# Rules of the user, copied by the cloud bootstrap$' "$config/CLAUDE.md"; then
  { echo; echo '# Rules of the user, copied by the cloud bootstrap'; cat "$config"/rules/*.md; } >> "$config/CLAUDE.md"
fi

{
  say "bootstrap: key $key, id $id, stage ${stage:-none}"
  say "remote: CLAUDE_CODE_REMOTE=${CLAUDE_CODE_REMOTE:-} session=${CLAUDE_CODE_REMOTE_SESSION_ID:-}"
  say "notes: $notes, branch ${notes_branch:-<current>}"
  case "$notes/work/" in */sin-flow/work/) ;; *) say "Write each note through the path $config/sin-flow/work/, because the hooks know only that name" ;; esac
  say "product: ${product:-not found}"
  say "plugin: $plugin_from ${plugin_dir:-not found}"
  say "tools: $(command -v sin-flow-profile >/dev/null 2>&1 && echo "sin-flow-* on PATH" || echo "sin-flow-* not on PATH")"
  [ -z "$path_note" ] || say "$path_note"
  say "gh shim: $shim"
  say "options: handoff $(jq -r '[(.pluginConfigs // {}) | to_entries[] | select(.key | startswith("sin-flow@"))][0].value.options.handoff // "not set"' "$config/settings.json" 2>/dev/null)"
  say "hooks: $(ls "$config/hooks" 2>/dev/null | tr '\n' ' ')"
  say "rules: $(ls "$config/rules" 2>/dev/null | tr '\n' ' ') (mode ${rules_mode:-files})"
  [ -z "$venvs" ] || say "venv:$venvs"
  [ -z "$services" ] || say "services:$services"
} | tee "$work/cloud/bootstrap.report"

if [ -n "$notes_branch" ]; then
  git -C "$notes" add -A -- "work/$key/$id/cloud/bootstrap.report" 2>/dev/null
  git -C "$notes" commit -q -m "cloud bootstrap $key $id" >/dev/null 2>&1
  git -C "$notes" push -q origin "HEAD:refs/heads/$notes_branch-boot" >/dev/null 2>&1 || say "notes: the boot mark was not pushed"
  if git -C "$notes" ls-remote --exit-code origin "refs/heads/$notes_branch-off" >/dev/null 2>&1; then
    git -C "$notes" push -q origin --delete "refs/heads/$notes_branch-boot" >/dev/null 2>&1
    say "STOP. This task went back to the local machine. Change nothing, push nothing and end the session now."
    exit 4
  fi
fi

say
say "## Rules of the user. They apply to this session."
cat "$config"/rules/*.md 2>/dev/null
exit 0
