#!/bin/bash
set -uf
input=$(cat)
IFS=$'\037' read -r sid tp cwd tool agent_id agent_type path skill kind < <(jq -r '[.session_id, .transcript_path, .cwd, .tool_name, .agent_id, .agent_type, (.tool_input.file_path // .tool_input.notebook_path), .tool_input.skill, .tool_input.subagent_type] | map((. // "") | tostring | gsub("[\n\u001f]"; " ")) | join("\u001f")' <<<"$input" 2>/dev/null)
[ -n "${sid:-}" ] || exit 0
source "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/stage.sh" 2>/dev/null || exit 0
source "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/segments.sh" 2>/dev/null || exit 0
profile="${CLAUDE_PLUGIN_ROOT}/bin/sin-flow-profile"

flow_session() {
  local dir="$HOME/.claude/state/sessions" off=0 seen=0 size
  [ -n "$tp" ] && [ -f "$tp" ] && [ ! -s "$dir/$sid.flow-stage" ] || return 0
  [ -s "$dir/$sid.sg-scan" ] && read -r off seen < "$dir/$sid.sg-scan"
  [ "$seen" = 1 ] && return 0
  size=$(wc -c < "$tp")
  [ "$off" -le "$size" ] || off=0
  [ "$off" -gt 32 ] && off=$((off - 32)) || off=0
  if [ "$off" -eq 0 ]; then
    grep -qF '<command-name>/' "$tp" && seen=1
  else
    tail -c +$((off + 1)) "$tp" | grep -qF '<command-name>/' && seen=1
  fi
  { mkdir -p "$dir" && printf '%s %s\n' "$size" "$seen" > "$dir/$sid.sg-scan"; } 2>/dev/null
  [ "$seen" = 1 ]
}

stage="" stage_done=""
need_stage() {
  if [ -z "$stage_done" ]; then
    stage_done=1
    if flow_session; then
      stage=$(flow_stage "$sid" "$tp" 2>/dev/null)
      stage=${stage%% *}
    fi
  fi
  [ -n "$stage" ]
}

in_stage() {
  local s
  need_stage || return 1
  for s in "$@"; do [ "$stage" = "$s" ] && return 0; done
  return 1
}

remote() { [ "${CLAUDE_CODE_REMOTE:-}" = true ]; }
m() { [[ $1 =~ $2 ]]; }

deny() {
  local id=$1 detail=$2 reason=$3 log header=""
  log="${FLOW_HOME:-$HOME/.claude/sin-flow}/hook-log.tsv"
  mkdir -p "${log%/*}" 2>/dev/null
  [ -f "$log" ] || header=1
  detail=$(printf '%s' "$detail" | tr '\001\t\n\r' '    ' | cut -c1-200 | sed -E 's/[[:space:]]+$//')
  {
    [ -z "$header" ] || printf 'time\tsid\tstage\trule\tmode\tagent_type\ttool\tdetail\n'
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$sid" "$stage" "stage:$id" block "${agent_type:--}" "$tool" "$detail"
  } 2>/dev/null >> "$log"
  jq -cn --arg r "$reason" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

key_in() {
  local dir=$1
  [ -n "$dir" ] && [ -d "$dir" ] || return 1
  (cd "$dir" && "$profile" key 2>/dev/null)
}

upstream_mode() {
  local key
  key=$(key_in "$cwd") && [ -n "$key" ] && [ -n "$("$profile" "$key" get repo.fork 2>/dev/null)" ]
}

GH='(sin-flow-gh|gh)'
GIT='git( +-C +[^ ]+)?'
PROFILE_MD='[^ ]*sin-flow/profiles/[^/ ]+/profile\.md'
FLOW_NOTE='(~|/Users/[^/ ]+|/home/[^/ ]+)/\.claude|\.claude/sin-flow|<!-- sin-flow:plan'
MSG_UPSTREAM='In upstream mode this call sends a flow note, a local path or a board change to the upstream repository. Remove that flag, link or file from the call, and run it again. Keep notes and evidence in `~/.claude/sin-flow/work/<key>/<id>/`.'
MSG_MERGE='The learning stage does not merge a PR. Leave the PR open, put its URL in the final message, and go on with the next step of the stage.'
MSG_DOWNSTREAM='The learning stage does not start `sin-flow:plan` or `sin-flow:exec`. Put the command `/sin-flow:plan <seed path>` in the final message, and go on with the next step.'
MSG_BOARD='The board agent does the board work in the sync stage. Dispatch the `sin-flow:board` agent with mode `sync`, or with mode `publish` for the page, and read `board/digest.md` for its result.'
MSG_PROFILE='`profile.md` is read-only in the sync stage. Name the missing field in your digest or in your final message, and go on with the next step.'

upstream_hit() {
  local s=$1 file bare=$1
  m "$s" " --(assignee|add-assignee|milestone|add-reviewer|reviewer|add-project)([ =]|\$)" && return 0
  m "$s" "^$GH +(issue|pr) +close( |\$)" && return 0
  m "$s" "^$GH +pr +review( .*)? --approve" && return 0
  m "$s" "^$GH +project +[a-z-]+" && return 0
  if m "$s" ' (--body-file|-F)[ =]+("[^"]+"|[^ ]+)'; then
    file=${BASH_REMATCH[2]}
    bare=${s/"${BASH_REMATCH[0]}"/}
    case "$file" in \"*\"|\'*\') file=${file#?}; file=${file%?} ;; esac
    case "$file" in *=@*) file=${file#*=@} ;; esac
    file=${file/#\~/$HOME}
    [ -f "$file" ] && grep -Eq -- "$FLOW_NOTE" "$file" && return 0
  fi
  m "$bare" "$FLOW_NOTE|/sin-flow/work/" && return 0
  return 1
}

plan_upstream_hit() {
  local s=$1
  m "$s" "^$GH +issue +(comment|create)( |\$)" && return 0
  m "$s" "^$GH +api( .*)?[ /]issues/[0-9]+/comments" && return 0
  return 1
}

push_names_base() {
  local s=$1 dir=$cwd rest t n=0 cur key base=main named=""
  if m "$s" '^git +-C +([^ ]+)'; then
    dir=${BASH_REMATCH[1]}
    case "$dir" in /*) ;; *) dir=$cwd/$dir ;; esac
  fi
  key=$(key_in "$dir") && [ -n "$key" ] && base=$("$profile" "$key" get repo.base 2>/dev/null) && [ -n "$base" ] || base=main
  cur=$(git -C "$dir" branch --show-current 2>/dev/null)
  rest=${s#* push}
  for t in $rest; do
    case "$t" in -*) continue ;; esac
    n=$((n + 1))
    [ "$n" -gt 1 ] || continue
    t=${t#+}; t=${t##*:}; t=${t#refs/heads/}
    [ "$t" != HEAD ] || t=$cur
    case "$t" in main|master|"$base") named=1 ;; esac
  done
  if [ "$n" -le 1 ]; then
    case "$cur" in main|master|"$base") named=1 ;; esac
  fi
  [ -n "$named" ]
}

segment_rules() {
  local s=$1

  if m "$s" '^([^ ]*/)?sin-flow-worktree( |$)' && remote && need_stage; then
    deny cloud-worktree "$s" 'A cloud session uses the product clone as its checkout and opens no worktree. Run the step in this clone, on the branch of the plan header, and let `sin-flow-handoff` continue in this session.'
  fi

  if m "$s" '^((bash|sh) +)?([^ ]*/)?(sin-flow-automerge|merge\.sh)( |$)' && ! m "$s" 'sin-flow-automerge +look( |$)' && remote && in_stage exec; then
    deny cloud-merge "$s" 'A cloud session leaves the merge to the local machine. Write the final message, run `sin-flow-gh pr checks <PR> --watch --fail-fast`, and end the run so that the local watcher decides the merge.'
  fi

  if m "$s" 'osascript.*set[[:space:]]+volume' && need_stage; then
    deny system-volume "$s" 'The user may be on a call, so no check changes the system volume. Mute the track instead: give Chromium `--mute-audio`, and set page media to muted with volume 0. Then run the check again.'
  fi

  if m "$s" '^orca +terminal +send( |$)' && in_stage coordinator; then
    deny coordinator-type "$s" 'A worker tab takes input as Orca mail. Send the word with `sin-flow-front steer <front> <unit> "<text>"`, or answer the question with `sin-flow-front answer <front> <n> ledger "<text>"`. Then go on with the loop.'
  fi

  if [ -z "$agent_id" ] && ! m "$s" "^$GIT +reset( +(-q|--quiet))?( *[0-9]*>(&[0-9]|>? *[^ >]+))*\$" && { m "$s" "^$GIT +(commit|push|reset|rebase)( |\$)" || { m "$s" "^$GIT +tag +[^ ]" && ! m "$s" ' (-l|--list)( |$)'; } || m "$s" "^$GH +pr +create( |\$)"; } && in_stage exec; then
    deny exec-main-git "$s" 'The exec session runs no commit, tag, push, reset, rebase or PR create itself. Dispatch the `sin-flow:shipper` agent in mode `local`, `commit` or `ship` with this step. A rebase, a reset or a push with lease goes to `sin-flow:implementer` (grid role `rebase`). Then read the return block and go on.'
  fi

  if m "$s" "^$GIT +push( |\$)" && push_names_base "$s" && need_stage; then
    deny base-push "$s" 'This command pushes the base branch. Push your own branch instead, and open a pull request for it.'
  fi

  if m "$s" "^$GIT +(commit|push)( |\$)" && in_stage ingest; then
    deny ingest-git "$s" 'sin-flow:ingest makes no commit and no push in a repository. Make the worktree of the exit with `sin-flow-worktree`, and end with an exit that hands off to the next stage.'
  fi

  if m "$s" "^$GH "; then
    if upstream_hit "$s"; then
      in_stage ingest plan exec && upstream_mode && deny upstream-writes "$s" "$MSG_UPSTREAM"
    elif plan_upstream_hit "$s"; then
      in_stage plan && upstream_mode && deny upstream-writes "$s" "$MSG_UPSTREAM"
    fi
    if m "$s" "^$GH +issue +edit( .*)? +(--body(-file)?([ =]|\$)|(-b|-F)( |\$))" || { m "$s" "^$GH +api( .*)? (-X|--method)[ =]+PATCH" && m "$s" 'issues/[0-9]+([^0-9/]|$)'; }; then
      in_stage plan && deny plan-issue-body "$s" 'The body of an issue is the ticket text. Write the plan as a comment: run `sin-flow-mirror --comment plan.md > mirror.md`, then create or edit the comment of this plan as the Mirror section of `'"${CLAUDE_PLUGIN_ROOT}"'/skills/plan/reference/finish.md` says.'
    fi
    if m "$s" "^$GH +issue +close( |\$)" || { m "$s" "^$GH +api( .*)?[ /]issues/[0-9]+" && m "$s" 'state=closed'; } || m "$s" "^$GH +project +item-edit( .*)? --value[ =]+[\"']?Blocked[\"']?( |\$)"; then
      in_stage plan && deny plan-close "$s" 'A plan session does not close a ticket and does not move it to `Blocked`. Write the blocker in the plan row and in an `ingest-miss:` line. Move the ticket to the column that the disposition part of `'"${CLAUDE_PLUGIN_ROOT}"'/skills/plan/reference/finish.md` names, and go on.'
    fi
    if m "$s" "^$GH +pr +merge( |\$)" && in_stage learning; then
      deny learning-merge "$s" "$MSG_MERGE"
    fi
  fi

  if m "$s" '^([^ ]*/)?sin-flow-automerge( |$)' && in_stage learning; then
    deny learning-merge "$s" "$MSG_MERGE"
  fi

  if m "$s" '^git( +-C +[^ ]+)? +worktree +remove( +[^ ]+)* +(--force|-ff?)( |$)' || m "$s" "^$GIT +reset( +[^ ]+)* +--hard( |\$)"; then
    in_stage plan && deny plan-git "$s" 'A forced worktree removal and `git reset --hard` can destroy work. Run `git worktree remove <path>` with no force flag. To move a worktree onto a branch, run `git merge --no-edit <head>` in it. If a dirty worktree blocks the removal, keep it and create a new one with `sin-flow-worktree --name <new name>`. Then go on with the step.'
  fi

  if m "$s" '^([^ ]*/)?sin-flow-handoff( |$)' && m "$s" 'sin-flow:(plan|exec)([^a-z-]|$)' && in_stage learning; then
    deny learning-downstream "$s" "$MSG_DOWNSTREAM"
  fi

  if [ -z "$agent_type" ] && m "$s" 'fetch-board\.sh|gh +project |classification\.json|board-triage\.html' && in_stage sync; then
    deny sync-main-board "$s" "$MSG_BOARD"
  fi

  if { m "$s" ">>?[[:space:]]*$PROFILE_MD" || m "$s" "(^| )tee( .*)? $PROFILE_MD" || m "$s" "(^| )sed( .*)? -[a-zA-Z]*i[^ ]*( .*)? $PROFILE_MD" || m "$s" "(^| )(cp|mv)( .*)? $PROFILE_MD[\"']?\$"; } && in_stage sync; then
    deny sync-profile-write "$s" "$MSG_PROFILE"
  fi

  if m "$s" '^/[^ ]*/bin/sin-flow-[a-z-]+( |$)' && need_stage; then
    deny bin-by-name "$s" 'Call the script by name, for example `sin-flow-gate`. The plugin puts `bin/` on the Bash PATH. Run the same command with the name only.'
  fi
}

board_rule() {
  if [ -z "$agent_type" ] && m "$path" '/board/(classification\.json|board-triage\.html)$' && in_stage sync; then
    deny sync-main-board "$path" "$MSG_BOARD"
  fi
}

edit_max=0
small_edit() {
  local lines
  edit_max=$("$profile" user exec_edit_lines 2>/dev/null)
  case "$edit_max" in ''|*[!0-9]*) edit_max=0 ;; esac
  [ "$tool" = Edit ] && [ "$edit_max" -gt 0 ] || return 1
  [ "$(jq -r '.tool_input.replace_all' <<<"$input" 2>/dev/null)" != true ] || return 1
  lines=$(jq -r '
    def body: . // "" | rtrimstr("\n") | split("\n");
    def same($a; $b): ([$a, $b | length] | min) as $n | first(range(0; $n + 1) as $i | select($i == $n or $a[$i] != $b[$i]) | $i);
    (.tool_input.old_string | body) as $a | (.tool_input.new_string | body) as $b
    | same($a; $b) as $h | same($a[$h:] | reverse; $b[$h:] | reverse) as $t
    | [$a, $b | length - $h - $t] | max' <<<"$input" 2>/dev/null)
  [ "${lines:-999}" -le "$edit_max" ]
}

edit_rules() {
  local d live="" top why
  [ -n "$path" ] || return 0
  case "$path" in /*) ;; *) path=$cwd/$path ;; esac
  case "$path" in
    "$CLAUDE_PLUGIN_ROOT"/skills/*|"$CLAUDE_PLUGIN_ROOT"/agents/*|"$CLAUDE_PLUGIN_ROOT"/hooks/*|"$CLAUDE_PLUGIN_ROOT"/bin/*|"$HOME"/.claude/sin-flow/profiles/*) live=1 ;;
  esac

  board_rule

  if m "$path" '/sin-flow/profiles/[^/]+/profile\.md$' && in_stage sync; then
    deny sync-profile-write "$path" "$MSG_PROFILE"
  fi

  if [ -z "$agent_id" ] && [ -n "$live" ] && in_stage learning; then
    deny learning-live-edit "$path" 'The learning stage changes a live skill, agent, hook, script or profile only through the apply scripts. Those scripts make the backup. Write the change as a proposed copy under `D/flow-<stage>/proposed/`, run `make-apply.sh D`, and go on with the next step.'
  fi


  [[ $path == "$HOME/.claude/"* ]] && return 0

  if [ -z "$agent_id" ]; then
    top=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null)
    if [ -n "$top" ] && [[ $path == "$top"/* ]] && in_stage exec; then
      small_edit && return 0
      why='The exec session edits no repo file.'
      [ "$edit_max" -eq 0 ] || why="The exec session changes only $edit_max lines or fewer itself, with one \`Edit\` and no \`replace_all\`."
      deny exec-main-edit "$path" "$why"' Write the finding into a brief and dispatch `sin-flow:implementer` with the grid role `fix`. Then read its return block and go on.'
    fi
  fi

  d=$path
  while [ ! -d "$d" ]; do d=${d%/*}; [ -n "$d" ] || d=/; done
  if [ "$(git -C "$d" rev-parse --is-inside-work-tree 2>/dev/null)" = true ] && in_stage ingest; then
    deny ingest-repo-write "$path" 'sin-flow:ingest writes no file inside a repository. Write this file in `~/.claude/sin-flow/work/<key>/<id>/`. Put a change to code in the plan, and end with an exit that hands off to `sin-flow:exec`.'
  fi
}

case "$tool" in
  AskUserQuestion)
    if [ -n "${FLOW_FRONT:-}" ] && [ -n "${FLOW_UNIT:-}" ] && ! remote && need_stage; then
      deny unit-ask "AskUserQuestion" 'A unit under a coordinator sends its questions as Orca mail. Run `sin-flow-front ask "<question> · options: <a> | <b> · pick: <one, why>"`, then end the turn.'
    fi
    ;;
  EnterWorktree)
    if in_stage exec; then
      deny exec-enterworktree "EnterWorktree" 'Exec makes its worktree with `sin-flow-worktree`. Run `sin-flow-worktree --repo <this checkout> --name <id> --branch <branch> --base <base>`, then hand off with `--cwd <its path>`.'
    fi
    ;;
  Agent)
    if { [ -z "$kind" ] || [ "$kind" = general-purpose ]; } && ! remote && in_stage exec; then
      deny exec-agent-kind "${kind:-empty}" 'Exec dispatches purpose-made agents only. Set `subagent_type` to the agent of the grid row: `sin-flow:implementer`, `sin-flow:read-only-analyst`, `sin-flow:reviewer` or `sin-flow:shipper`. Then dispatch again.'
    fi
    ;;
  Skill)
    if m "$skill" '^sin-flow:(plan|exec)$' && in_stage learning; then
      deny learning-downstream "$skill" "$MSG_DOWNSTREAM"
    fi
    ;;
  Artifact)
    if [ -z "$agent_type" ] && in_stage sync; then
      deny sync-main-board "Artifact" "$MSG_BOARD"
    fi
    ;;
  Read)
    board_rule
    if [ -z "$agent_id" ] && m "$path" '/(final-review|review/[^/]+)/(findings/[^/]+\.md|diff\.patch)$' && in_stage review exec; then
      deny review-main-read "$path" 'The orchestrator of the review does not open finding bodies or `diff.patch`. Take the first line of a findings file with `head -1` in Bash, and take the rows of `verdict.md` with the extracts in `pipeline.md`. Then go on.'
    fi
    ;;
  Edit|Write|MultiEdit|NotebookEdit)
    edit_rules
    ;;
  Bash)
    segs=$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null | heredoc_free | segments_of)
    while IFS= read -r seg; do
      [ -n "$seg" ] && segment_rules "$seg"
    done <<<"$segs"
    ;;
esac
exit 0
