#!/bin/bash
set -uf
[ -n "${CLAUDE_PLUGIN_ROOT:-}" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
profile="${CLAUDE_PLUGIN_ROOT}/bin/sin-flow-profile"
input=$(cat)
tool=$(jq -r '.tool_name // empty' <<<"$input" 2>/dev/null) || exit 0
[ "$tool" = Bash ] || exit 0
source "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/segments.sh" 2>/dev/null || exit 0
source "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/stage.sh" 2>/dev/null || exit 0
cwd=$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null)
sid=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null)
tp=$(jq -r '.transcript_path // empty' <<<"$input" 2>/dev/null)
agent_type=$(jq -r '.agent_type // empty' <<<"$input" 2>/dev/null)
text=$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null | heredoc_free)
[ -n "$text" ] || exit 0

default_skips='package-lock.json pnpm-lock.yaml *.lock *.generated.* *.min.js *.min.css *.snap db/schema.rb drizzle/meta/* */drizzle/meta/* vendor/* dist/*'
commit_re='^git( +-C +([^ ]+))? +commit( |$)'
cd_re='^cd +([^ ]+)$'
sep=$'\001'

unquote() {
  local v=$1
  case "$v" in \"*\"|\'*\') v=${v#?}; v=${v%?} ;; esac
  printf '%s' "$v"
}

resolve() {
  case "$2" in
    /*) printf '%s' "$2" ;;
    *) printf '%s/%s' "$1" "$2" ;;
  esac
}

skipped() {
  local path=$1 glob
  for glob in $skips; do
    case "$glob" in
      */*) [[ $path == $glob ]] && return 0 ;;
      *) [[ ${path##*/} == $glob ]] && return 0 ;;
    esac
  done
  return 1
}

scan() {
  local mode=$1 flag="" rec path size binaries=""
  [ "$mode" = work ] || flag=--cached
  while IFS= read -r -d '' rec; do
    case "$rec" in
      -$'\t'-$'\t'*) binaries+="$sep${rec#-$'\t'-$'\t'}$sep" ;;
    esac
  done < <(git -C "$cdir" diff $flag --numstat --no-renames -z 2>/dev/null)
  while IFS= read -r -d '' path; do
    [[ $seen == *"$sep$path$sep"* ]] && continue
    seen+="$sep$path$sep"
    [[ $binaries == *"$sep$path$sep"* ]] && continue
    skipped "$path" && continue
    if [ "$mode" = work ]; then
      size=$(wc -c < "$top/$path" 2>/dev/null) || continue
      size=${size##* }
    else
      size=$(git -C "$cdir" cat-file -s ":$path" 2>/dev/null) || continue
    fi
    [ "$size" -gt "$limit" ] 2>/dev/null || continue
    count=$((count + 1))
    names="${names:+$names, }$path"
    lines+=$'\n'"- $path: $size bytes"
  done < <(git -C "$cdir" diff $flag --name-only --diff-filter=ACMR --no-renames -z 2>/dev/null)
}

deny() {
  local stage_line stage=- header="" noun=files verb=are advice reason
  stage_line=$(flow_stage "$sid" "$tp" 2>/dev/null)
  [ -z "$stage_line" ] || stage=${stage_line%% *}
  local log="${FLOW_HOME:-$HOME/.claude/sin-flow}/hook-log.tsv"
  [ -f "$log" ] || header=1
  {
    [ -z "$header" ] || printf 'time\tsid\tstage\trule\tmode\tagent_type\ttool\tdetail\n'
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${sid:--}" "$stage" size block "${agent_type:--}" "$tool" "$(printf '%s' "$names" | tr '\t\n\r' '   ')"
  } >> "$log" 2>/dev/null
  [ "$count" -ne 1 ] || { noun=file; verb=is; }
  IFS= read -r -d '' advice <<EOF
Split each file into smaller files, each below $limit bytes. Keep the behaviour the same.
Code: move each class, module or group of functions with one job to its own file. Change the imports and the callers.
Tests: move each group of cases for one unit to its own test file.
Text: move each long section to its own file beside it, and put a link to it in its place.
Stage the new files and the changed files, then commit again.
If your role does not let you edit this file, return STATUS: blocked with this text. The implementer splits it.
If no agent writes this file (generated code, a lockfile, captured data), return STATUS: blocked and say so. Its glob then goes into size.skip of the flow profile.
EOF
  reason="File size check: $count staged $noun $verb above $limit bytes (about $((limit / 4)) tokens). A model reads a smaller file better.$lines"$'\n'"${advice%$'\n'}"
  jq -cn --arg r "$reason" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

dir=$cwd
while IFS= read -r -u 3 seg; do
  if [[ $seg =~ $cd_re ]]; then
    dir=$(resolve "$dir" "$(unquote "${BASH_REMATCH[1]}")")
    continue
  fi
  [[ $seg =~ $commit_re ]] || continue
  cdir=$dir
  [ -z "${BASH_REMATCH[2]}" ] || cdir=$(resolve "$dir" "$(unquote "${BASH_REMATCH[2]}")")
  [ -d "$cdir" ] || continue
  key=$(cd "$cdir" && "$profile" key 2>/dev/null) || continue
  [ -n "$key" ] || continue
  limit=$("$profile" "$key" get size.limit 2>/dev/null)
  [[ $limit =~ ^[1-9][0-9]*$ ]] || continue
  extra=$("$profile" "$key" get size.skip 2>/dev/null)
  skips="$default_skips $(unquote "$extra")"
  top=$(git -C "$cdir" rev-parse --show-toplevel 2>/dev/null) || continue
  all=""
  for word in $seg; do
    case "$word" in
      -m|-F) break ;;
      --all) all=1 ;;
      -[A-Za-z]*) [[ $word =~ ^-[A-Za-z]*a[A-Za-z]*$ ]] && all=1 ;;
    esac
  done
  count=0 names="" lines="" seen=""
  [ -z "$all" ] || scan work
  scan cached
  [ "$count" -eq 0 ] || deny
done 3< <(segments_of <<<"$text")
exit 0
