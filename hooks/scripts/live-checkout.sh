#!/bin/bash
set -uf
[ -n "${CLAUDE_PLUGIN_ROOT:-}" ] || exit 0
live=$(cd "$CLAUDE_PLUGIN_ROOT" 2>/dev/null && pwd -P) || exit 0
case "$live/" in */plugins/cache/*) exit 0 ;; esac
[ -d "$live/.git" ] && [ -w "$live/.git" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
IFS=$'\037' read -r event sid cwd tool agent_type path source tp < <(jq -r '[.hook_event_name, .session_id, .cwd, .tool_name, .agent_type, (.tool_input.file_path // .tool_input.notebook_path), .source, .transcript_path] | map((. // "") | tostring | gsub("[\n\u001f]"; " ")) | join("\u001f")' <<<"$input" 2>/dev/null)
base=$(git -C "$live" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)
base=${base#origin/}
base=${base:-main}

warn() {
  local state="$HOME/.claude/state/sessions/$sid.live-checkout" branch what="" msg
  branch=$(git -C "$live" branch --show-current 2>/dev/null)
  [ "$branch" = "$base" ] || what="is on \`${branch:-a detached HEAD}\`, not on \`$base\`"
  [ -z "$(git --no-optional-locks -C "$live" status --porcelain --untracked-files=no 2>/dev/null)" ] || what="${what:+$what, and }has local changes"
  [ -n "$what" ] || { rm -f "$state"; exit 0; }
  msg="The live sin-flow checkout $live $what. Each session on this machine runs the hooks and skills of that state."
  [ "$event" = SessionStart ] || [ "$(cat "$state" 2>/dev/null)" != "$msg" ] || exit 0
  { mkdir -p "${state%/*}" && printf '%s\n' "$msg" > "$state"; } 2>/dev/null
  jq -cn --arg e "$event" --arg m "$msg" '{systemMessage: $m, hookSpecificOutput: {hookEventName: $e, additionalContext: ($m + " A hook that behaves in a strange way can come from this. Another session can be at work there, so change that checkout only when the user asks for it.")}}'
  exit 0
}

deny() {
  local log="${FLOW_HOME:-$HOME/.claude/sin-flow}/hook-log.tsv" header="" stage="" detail branch how
  source "$live/hooks/scripts/stage.sh" 2>/dev/null && stage=$(flow_stage "$sid" "$tp" 2>/dev/null)
  stage=${stage%% *}
  detail=$(printf '%s' "$2" | tr '\001\t\n\r' '    ' | cut -c1-200)
  mkdir -p "${log%/*}" 2>/dev/null
  [ -f "$log" ] || header=1
  {
    [ -z "$header" ] || printf 'time\tsid\tstage\trule\tmode\tagent_type\ttool\tdetail\n'
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${sid:--}" "${stage:--}" "live:$1" block "${agent_type:--}" "$tool" "$detail"
  } 2>/dev/null >> "$log"
  branch=$(git -C "$live" branch --show-current 2>/dev/null)
  if [ -z "$branch" ] || [ "$branch" = "$base" ]; then
    how="Run \`sin-flow-worktree --repo $live --name <name> --branch <branch> --base $base\`, and work in the path that it prints. For a branch that exists already, give a new branch name there, then run \`git switch <branch>\` in that path. To bring this checkout back to \`$base\`, run \`git -C $live switch $base && git -C $live pull --ff-only\`."
    case "$branch:${3:-}" in "$base:merge"|"$base:pull") how+=" To update this checkout, run \`git merge --ff-only origin/$base\` in it." ;; esac
  else
    how="This checkout is on \`$branch\`. Other sessions can use it, so leave its branch and its changes as they are. Run \`sin-flow-worktree --repo $live --name <name> --branch <new branch> --base $base\`, and work in the path that it prints. For the commits of \`$branch\`, run \`git merge $branch\` in that path. For local changes of your own, run \`git -C $live diff --binary HEAD -- <files> | git apply\` in that path. Copy an untracked file of your own to that path. To bring this checkout back to \`$base\`, run \`git -C $live switch $base\` only when the user asks for it."
  fi
  jq -cn --arg r "$live is the live plugin checkout: each session on this machine runs its hooks and skills. Make the change in a separate worktree. $how" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

in_live() { [ -d "$1" ] && [ "$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" = "$live" ]; }

edit_rule() {
  local d
  [ -n "$path" ] || return 0
  case "$path" in /*) ;; *) path=$cwd/$path ;; esac
  local to hops=0
  while [ -L "$path" ] && [ "$hops" -lt 40 ]; do
    to=$(readlink "$path")
    case "$to" in /*) path=$to ;; *) path=${path%/*}/$to ;; esac
    hops=$((hops + 1))
  done
  d=${path%/*}
  while [ -n "$d" ] && [ ! -d "$d" ]; do d=${d%/*}; done
  in_live "${d:-/}" || return 0
  git -C "$live" check-ignore -q -- "$(cd "$d" && pwd -P)${path#"$d"}" 2>/dev/null || deny edit "$path"
}

sep=$'\001'
vmap="${sep}HOME=$HOME$sep${sep}PWD=$cwd$sep"
dq=$'"(\\\\.|[^"\\\\])*"'
sq=$'\'[^\']*\''
tok_re="^ *(($dq|$sq|\\\\.|[^ \"'\\\\])+|[^ ]+)"
quoted_re="$dq|$sq|\\\\."
tail_re="( +| *[0-9&]*[<>]+[&|]? *($dq|$sq|\\\$\\([^()]*\\)|[^ <>()\"'])+)\$"
pair_re=$'^([^"\']*)("([^"]*)"|\'([^\']*)\')(.*)$'
top_call='$(git rev-parse --show-toplevel)'
quiet_call='$(git rev-parse --show-toplevel 2>/dev/null)'
env_re=$'^([A-Za-z_][A-Za-z0-9_]*=("[^"]*"|\'[^\']*\'|[^ ]*)|do|then|else|if|!|\{|time|command|env) +'
asg_re=$'^(export +)?([A-Za-z_][A-Za-z0-9_]*)=("[^"]*"|\'[^\']*\'|[^ ]*)$'

dequote() {
  local s=$1 out=""
  while [[ $s =~ $pair_re ]]; do
    out+=${BASH_REMATCH[1]}${BASH_REMATCH[3]}${BASH_REMATCH[4]}
    s=${BASH_REMATCH[5]}
  done
  printf '%s' "$out$s"
}

tokenize() {
  local s=$1 t skip=""
  toks=()
  while [[ $s =~ $tok_re ]]; do
    t=${BASH_REMATCH[1]}
    s=${s#"${BASH_REMATCH[0]}"}
    if [ -n "$skip" ]; then skip=""; continue; fi
    if [[ $t =~ ^[0-9\&]*[\<\>] ]]; then [[ ! $t =~ [\<\>]$ ]] || skip=1; continue; fi
    toks+=("$(expand "$(dequote "$t")")")
  done
}

only_base() {
  local p
  [ "$cur" = "$base" ] || return 1
  for p in ${pos[@]+"${pos[@]}"}; do
    case "$p" in origin|"$base"|"origin/$base"|"refs/remotes/origin/$base"|origin/HEAD|'@{u}'|'@{upstream}') ;; *) return 1 ;; esac
  done
}

moves_head() {
  local sub=$1 a flags=" " dd="" skip=""
  shift
  pos=()
  for a in "$@"; do
    if [ -n "$skip" ]; then skip=""; continue; fi
    if [ -n "$dd" ]; then dd=paths; continue; fi
    case "$a" in
      --) [ "$sub" = branch ] || dd=end ;;
      -m|-F|-s|-X) case "$sub" in switch|checkout|branch) flags+="$a " ;; *) skip=1 ;; esac ;;
      -?*) a=${a%%=*}; flags+="${a%% *} " ;;
      *) pos+=("$a") ;;
    esac
  done
  case "$flags" in *" --abort "*|*" --quit "*|*" --dry-run "*|*" --show-current-patch "*|*" --help "*|*" -h "*) return 1 ;; esac
  case "$sub" in
    commit|cherry-pick|revert|am|rebase) return 0 ;;
    merge|pull) ! only_base; return ;;
    branch) [[ $flags =~ \ (-[a-zA-Z]*[mM][a-zA-Z]*|--move)\  ]] && [ "$cur ${pos[*]-}" != "$base $base" ] && { [ "${#pos[@]}" -eq 1 ] || [ "${pos[0]:-}" = "$cur" ]; }; return ;;
    stash) [ "${pos[0]:-}" = branch ]; return ;;
    bisect) case "${pos[0]:-}" in start|replay) return 0 ;; esac; return 1 ;;
    switch|checkout) ;;
    *) return 1 ;;
  esac
  [[ ! $flags =~ \ (-[a-zA-Z]*[cCbBdt]|--create|--force-create|--orphan|--detach|--track)\  ]] || return 0
  [ "$dd" != paths ] || return 1
  [[ ${pos[*]-} != *'$('* && ${pos[*]-} != *'`'* ]] || return 0
  [ "${#pos[@]}" -eq 1 ] || return 1
  if [ "${pos[0]}" = "$base" ]; then cur=$base; return 1; fi
  [ "$sub" = checkout ] || return 0
  git -C "$live" rev-parse -q --verify "${pos[0]}^{commit}" >/dev/null 2>&1 && return 0
  git -C "$live" rev-parse -q --verify "refs/remotes/origin/${pos[0]}" >/dev/null 2>&1 && return 0
  ! git -C "$gdir" ls-files --error-unmatch -- "${pos[0]}" >/dev/null 2>&1
}

bash_rule() {
  local vmap=$vmap seg dir=$cwd gdir stack="" pop=0 i val cur parens opens closes extra nested=0 used own
  cur=$(git -C "$live" branch --show-current 2>/dev/null)
  while IFS= read -r seg; do
    while [ "$pop" -gt 0 ]; do
      pop=$((pop - 1))
      [ -n "$stack" ] || continue
      stack=${stack%"$sep"}
      dir=${stack##*"$sep"}
      stack=${stack%"$dir"}
    done
    while [[ $seg == " "* || $seg == "("* ]]; do
      [[ $seg != "("* ]] || stack+="$dir$sep"
      seg=${seg#?}
    done
    if [[ $seg == *[\(\)]* ]]; then
      parens=$(printf '%s' "$seg" | LC_ALL=C sed -E "s/$quoted_re//g" | LC_ALL=C tr -cd '()')
      opens=${parens//")"/} closes=${parens//"("/}
      extra=$((${#closes} - ${#opens}))
      used=$((extra < nested ? extra : nested))
      nested=$((nested - used)) own=$((extra - used))
      while [ "$extra" -gt 0 ]; do
        while [[ $seg =~ $tail_re ]]; do seg=${seg%"${BASH_REMATCH[0]}"}; done
        [[ $seg == *")" ]] || break
        seg=${seg%?} extra=$((extra - 1))
        if [ "$own" -gt 0 ]; then own=$((own - 1)) pop=$((pop + 1)); fi
      done
    fi
    seg=${seg//'$(pwd)'/$dir}
    seg=${seg//"$quiet_call"/$top_call}
    if [[ $seg == *"$top_call"* && -n $dir ]] && val=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null); then
      seg=${seg//"$top_call"/$val}
    fi
    if [[ $seg =~ $asg_re ]]; then
      val=$(dequote "${BASH_REMATCH[3]}")
      case "$val" in *'`'*|*'$('*) val='$' ;; *) val=$(expand "$val") ;; esac
      vmap="$sep${BASH_REMATCH[2]}=$val$sep$vmap"
      continue
    fi
    while [[ $seg =~ $env_re ]]; do seg=${seg#"${BASH_REMATCH[0]}"}; done
    case "$seg" in cd\ *|git\ *|gh\ *|sin-flow-gh\ *) tokenize "$seg" ;; *) continue ;; esac
    case "${toks[0]}" in
      cd)
        i=1
        while [[ ${toks[i]:-} == -?* ]]; do i=$((i + 1)); done
        dir=$(resolve "$dir" "${toks[i]:-}")
        vmap="${sep}PWD=$dir$sep$vmap"
        continue ;;
      gh|sin-flow-gh)
        [ "${toks[1]:-} ${toks[2]:-}" = "pr checkout" ] && in_live "$dir" && deny branch "$seg"
        continue ;;
    esac
    gdir=$dir i=1
    while :; do
      case "${toks[i]:-}" in
        -C) gdir=$(resolve "$gdir" "${toks[i + 1]:-}"); i=$((i + 2)) ;;
        -c) i=$((i + 2)) ;;
        -*) i=$((i + 1)) ;;
        *) break ;;
      esac
    done
    case "${toks[i]:-}" in commit|cherry-pick|revert|am|rebase|merge|pull|switch|checkout|branch|stash|bisect) ;; *) continue ;; esac
    in_live "$gdir" || continue
    if moves_head "${toks[@]:i}"; then deny git "$seg" "${toks[i]}"; fi
  done < <(heredoc_free "$1" <<<"$cmd" | segments_of "$1")
}

case "$event:$tool" in
  SessionStart:*|UserPromptSubmit:*) warn ;;
  *:Edit|*:Write|*:MultiEdit|*:NotebookEdit) edit_rule ;;
  *:Bash)
    cmd=$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null)
    case "$cmd" in *git\ *|*gh\ *) ;; *) exit 0 ;; esac
    source "$live/hooks/scripts/segments.sh" 2>/dev/null || exit 0
    bash_rule ""
    [[ $cmd != *'#'* ]] || bash_rule comments
    ;;
esac
exit 0
