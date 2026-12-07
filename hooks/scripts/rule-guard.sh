#!/bin/bash
set -u
[ -n "${CLAUDE_PLUGIN_ROOT:-}" ] || exit 0
ask_mode=${CLAUDE_PLUGIN_OPTION_HOOK_PLAN_ASK:-}
suite_mode=${CLAUDE_PLUGIN_OPTION_HOOK_IMPL_SUITE:-}
never_mode=${CLAUDE_PLUGIN_OPTION_HOOK_NEVER:-}
if [ -z "$ask_mode" ] || [ -z "$suite_mode" ] || [ -z "$never_mode" ]; then
  settings="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
  stored=""
  [ ! -r "$settings" ] || stored=$(<"$settings")
  case "$stored" in
    *'"hook_plan_ask"'*|*'"hook_impl_suite"'*|*'"hook_never"'*)
      read -r stored_ask stored_suite stored_never <<<"$(jq -r --slurpfile manifest "${CLAUDE_PLUGIN_ROOT}/.claude-plugin/plugin.json" '
        ([(.pluginConfigs // {}) | to_entries[] | select(.key | startswith("sin-flow@"))][0].value.options // {}) as $options
        | ["hook_plan_ask", "hook_impl_suite", "hook_never"]
        | map(. as $k | ($options[$k] // "" | tostring) | if . == "" then ($manifest[0].userConfig[$k].default // "off" | tostring) else . end | gsub("\\s"; ""))
        | join(" ")' "$settings" 2>/dev/null)"
      ask_mode=${ask_mode:-${stored_ask:-}}
      suite_mode=${suite_mode:-${stored_suite:-}}
      never_mode=${never_mode:-${stored_never:-}}
      ;;
  esac
fi
case "$ask_mode" in log|block) ;; *) ask_mode=off ;; esac
case "$suite_mode" in log|block) ;; *) suite_mode=off ;; esac
case "$never_mode" in log|block) ;; *) never_mode=off ;; esac
[ "$ask_mode:$suite_mode:$never_mode" != off:off:off ] || exit 0

command -v jq >/dev/null 2>&1 || exit 0
profile="${CLAUDE_PLUGIN_ROOT}/bin/sin-flow-profile"
replay=${RULE_GUARD_REPLAY:-}
input=$(cat)
sid=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
[ -n "$sid" ] || exit 0
tp=$(jq -r '.transcript_path // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
tool=$(jq -r '.tool_name // empty' <<<"$input")
agent_id=$(jq -r '.agent_id // empty' <<<"$input")
agent_type=$(jq -r '.agent_type // empty' <<<"$input")

source "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/stage.sh" 2>/dev/null || exit 0
stage_line=$(flow_stage "$sid" "$tp" 2>/dev/null)
[ -n "$stage_line" ] || exit 0
stage=${stage_line%% *}

profile_key() {
  [ -n "$cwd" ] && [ -d "$cwd" ] || return 1
  "$profile" key "$cwd" 2>/dev/null
}

one_line() { tr '\t\n\r' '   ' | cut -c1-200 | sed -E 's/[[:space:]]+$//'; }

segments_of() {
  awk '
    function keep(s) { gsub(/\n/, "\001", s); seg = seg s }
    function flush() {
      sub(/^[ \t]+/, "", seg); sub(/[ \t]+$/, "", seg)
      if (seg != "") out[++count] = seg
      seg = ""
    }
    { text = text (NR > 1 ? "\n" : "") $0 }
    END {
      n = length(text); seg = ""; quote = ""
      for (i = 1; i <= n; i++) {
        c = substr(text, i, 1)
        if (quote == "\047") { if (c == "\047") quote = ""; keep(c); continue }
        if (c == "\\") { keep(c substr(text, i + 1, 1)); i++; continue }
        if (quote == "\"") { if (c == "\"") quote = ""; keep(c); continue }
        if (c == "\047" || c == "\"") { quote = c; keep(c); continue }
        if (c == "\n") { flush(); continue }
        if (c == "&" && substr(text, i + 1, 1) == "&") { flush(); i++; continue }
        if (c == "|") { if (substr(text, i + 1, 1) == "|") i++; flush(); continue }
        if (c == ";") { flush(); continue }
        keep(c)
      }
      flush()
      if (quote != "") exit
      for (j = 1; j <= count; j++) print out[j]
    }'
}

gate_entries() {
  local key=$1 whole commands
  whole=$("$profile" "$key" get gates.whole_project 2>/dev/null)
  if [ -n "$whole" ]; then
    jq -r 'if type == "array" then .[] | strings else empty end' <<<"$whole" 2>/dev/null
    return 0
  fi
  commands=$("$profile" "$key" get gates.commands 2>/dev/null)
  [ -n "$commands" ] || return 0
  if [[ $commands == *'`'* ]]; then
    grep -oE '`[^`]+`' <<<"$commands" | sed -E 's/^`//; s/`$//'
  else
    printf '%s\n' "$commands"
    tr ';' '\n' <<<"$commands"
  fi
}

trimmed() { sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' | grep -v '^$'; }

heredoc_free() {
  awk '
    body {
      line = $0
      if (tabs[current]) sub(/^\t+/, "", line)
      if (line == delim[current] && ++current > pending) body = pending = 0
      next
    }
    {
      print
      n = length($0)
      for (i = 1; i <= n; i++) {
        c = substr($0, i, 1)
        if (quote == "\047") { if (c == "\047") quote = ""; continue }
        if (c == "\\") { i++; continue }
        if (c == "$" && substr($0, i + 1, 1) == "(") { stack[++depth] = quote; quote = ""; i++; continue }
        if (quote == "\"") { if (c == "\"") quote = ""; continue }
        if (c == "\047" || c == "\"") { quote = c; continue }
        if (depth > 0 && c == "(") { stack[++depth] = ""; continue }
        if (depth > 0 && c == ")") { quote = stack[depth--]; continue }
        if (substr($0, i, 2) != "<<") continue
        if (substr($0, i, 3) == "<<<") { i += 2; continue }
        rest = substr($0, i + 2)
        if (!match(rest, /^-?[ \t]*[^ \t;&|<>()]+/)) continue
        word = substr(rest, 1, RLENGTH)
        tabs[++pending] = sub(/^-/, "", word)
        sub(/^[ \t]*/, "", word)
        gsub(/["\047\\]/, "", word)
        delim[pending] = word
        i += 1 + RLENGTH
      }
      if (pending > 0 && quote == "") { body = 1; current = 1 }
    }'
}

emit() {
  local rule=$1 mode=$2 detail=$3 reason=$4 header=""
  if [ -n "$replay" ]; then
    printf 'MATCH %s\t%s\n' "$rule" "$detail"
    exit 0
  fi
  local log="${FLOW_HOME:-$HOME/.claude/sin-flow}/hook-log.tsv"
  [ -f "$log" ] || header=1
  {
    [ -z "$header" ] || printf 'time\tsid\tstage\trule\tmode\tagent_type\ttool\tdetail\n'
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$sid" "$stage" "$rule" "$mode" "${agent_type:--}" "$tool" "$detail"
  } >> "$log" 2>/dev/null
  [ "$mode" = block ] || return 0
  jq -cn --arg r "$reason" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

never_guard() {
  local kind text path top candidates key id guard_tool pattern message never hit
  case "$tool" in
    Bash)
      kind=Bash
      text=$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null | heredoc_free)
      [ -n "$text" ] || return 0
      candidates=$(segments_of <<<"$text"; printf '%s\n' "${text//$'\n'/ }")
      ;;
    Edit|Write|MultiEdit|NotebookEdit)
      kind=Edit
      path=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$input" 2>/dev/null)
      [ -n "$path" ] || return 0
      candidates=$path
      top=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null)
      [ -z "$top" ] || [ "${path#"$top"/}" = "$path" ] || candidates+=$'\n'"${path#"$top"/}"
      ;;
    *) return 0 ;;
  esac
  key=$(profile_key) && [ -n "$key" ] || return 0
  while IFS=$'\037' read -r id guard_tool pattern message never; do
    [ "$guard_tool" = "$kind" ] || continue
    hit=$(grep -E -m 1 -- "$pattern" <<<"$candidates" 2>/dev/null)
    [ -n "$hit" ] || continue
    emit "never:$id" "$never_mode" "$(tr '\001' ' ' <<<"$hit" | one_line)" "$message If this rule is wrong here, stop and report."
    return 0
  done < <("$profile" "$key" guards 2>/dev/null | tr '\t' '\037')
}

[ "$never_mode" = off ] || never_guard

rule="" mode="" detail="" reason=""
case "$stage:$tool" in
  plan:AskUserQuestion)
    [ "$ask_mode" != off ] && [ -z "$agent_id" ] || exit 0
    key=$(profile_key) && [ -n "$key" ] || exit 0
    rule=plan-ask mode=$ask_mode
    detail=$(jq -r '.tool_input.questions[0].question // empty' <<<"$input" 2>/dev/null | one_line)
    reason='sin-flow:plan asks the user no question. Decide the point, write it as a `Ruling:` line in the plan, and go on. If no path is safe, set `status: blocked — <why>` in the plan header and end the turn.'
    ;;
  exec:Bash)
    [ "$suite_mode" != off ] || exit 0
    case "$agent_type" in sin-flow:implementer|implementer) ;; *) exit 0 ;; esac
    cmd=$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null)
    [ -n "$cmd" ] || exit 0
    case "$cmd" in *'<<'*) exit 0 ;; esac
    key=$(profile_key) && [ -n "$key" ] || exit 0
    entries=$(gate_entries "$key" | trimmed)
    [ -n "$entries" ] || exit 0
    detail=$(segments_of <<<"$cmd" | grep -Fx -f <(printf '%s\n' "$entries") | head -1)
    [ -n "$detail" ] || exit 0
    rule=impl-suite mode=$suite_mode
    spec_cmd=$("$profile" "$key" get gates.spec_cmd 2>/dev/null)
    reason="An implementer runs only the spec files that its brief names. Run \`${spec_cmd:-<the test command>} <those files>\`. If the brief orders this exact command, write \`RULING_NEEDED: the brief orders a whole-project run\` in the return block and finish."
    ;;
  *) exit 0 ;;
esac

emit "$rule" "$mode" "$detail" "$reason"
exit 0
