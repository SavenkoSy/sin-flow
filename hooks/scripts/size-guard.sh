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
qv=$'"[^"]*"|\'[^\']*\'|[^ ]+'
cd_re="^cd +($qv)\$"
gdir_re="^-C +($qv) +"
gconf_re="^-c +($qv) +"
env_re=$'^[A-Za-z_][A-Za-z0-9_]*=("[^"]*"|\'[^\']*\'|[^ ]*) +'
tok_re="^ *($qv)"
sep=$'\001'
toks=()
add_dirs=()
add_segs=()
add_pfs=()
noseen="" pf="" pf_next="" vmap=""
asg_re=$'^(export +)?([A-Za-z_][A-Za-z0-9_]*)=("[^"]*"|\'[^\']*\'|[^ ]*)$'

tokenize() {
  local s=$1
  toks=()
  while [[ $s =~ $tok_re ]]; do
    toks+=("$(unquote "${BASH_REMATCH[1]}")")
    s=${s#"${BASH_REMATCH[0]}"}
  done
}

parse_git() {
  local s=$1
  gsub="" grest="" gdir=$dir
  [[ $s =~ ^git\ + ]] || return 1
  s=${s#"${BASH_REMATCH[0]}"}
  while :; do
    if [[ $s =~ $gdir_re ]]; then
      gdir=$(resolve "$gdir" "$(unquote "${BASH_REMATCH[1]}")")
    elif [[ ! $s =~ $gconf_re ]]; then
      break
    fi
    s=${s#"${BASH_REMATCH[0]}"}
  done
  [[ $s =~ ^(commit|add)(\ +(.*))?$ ]] || return 1
  gsub=${BASH_REMATCH[1]}
  grest=${BASH_REMATCH[3]}
}

parse_commit() {
  local scanning=1 skip="" dd="" i c tok
  all=""
  paths=()
  tokenize "$1"
  for ((i = 0; i < ${#toks[@]}; i++)); do
    tok=${toks[i]}
    if [ -n "$skip" ]; then skip=""; continue; fi
    if [ -n "$dd" ]; then paths+=("$tok"); continue; fi
    case "$tok" in
      --) dd=1 ;;
      --all) [ -z "$scanning" ] || all=1 ;;
      -m|-F) scanning=""; skip=1 ;;
      -c|-C|-t|--message|--file|--author|--date|--template|--cleanup|--reuse-message|--reedit-message|--fixup|--squash) skip=1 ;;
      --*) ;;
      -?*)
        for ((c = 1; c < ${#tok}; c++)); do
          case "${tok:c:1}" in
            a) [ -z "$scanning" ] || all=1 ;;
            m|F|c|C|t) [ $((c + 1)) -lt ${#tok} ] || skip=1; break ;;
            u) break ;;
          esac
        done ;;
      *) paths+=("$tok") ;;
    esac
  done
}

is_binary() {
  [ "$(head -c 8000 "$1" 2>/dev/null | wc -c)" != "$(head -c 8000 "$1" 2>/dev/null | LC_ALL=C tr -d '\000' | wc -c)" ]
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

above_limit() {
  local size
  size=$(git -C "$cdir" cat-file -s "$1" 2>/dev/null) && [ "$size" -gt "$limit" ]
}

merge_rename() {
  local mb status from to
  mb=$(git -C "$top" merge-base HEAD MERGE_HEAD 2>/dev/null)
  if [ -z "$mb" ] || ! git -C "$top" cat-file -e "$mb:$1" 2>/dev/null; then
    ! git -C "$top" cat-file -e "HEAD:$2" 2>/dev/null
    return
  fi
  while IFS= read -r -d '' status && IFS= read -r -d '' from && IFS= read -r -d '' to; do
    [ "$from" != "$1" ] || [ "$to" != "$2" ] || return 0
  done < <(git -C "$top" diff -M --diff-filter=R --name-status -z "$mb" HEAD 2>/dev/null)
  return 1
}

renamed_from_large() {
  local mode=$1 path=$2 base status old new index="" found=1
  if [ "$mode" = new ]; then
    index=$(mktemp) || return 1
    cp "$(git -C "$cdir" rev-parse --absolute-git-dir)/index" "$index" 2>/dev/null
    GIT_INDEX_FILE=$index git -C "$top" --literal-pathspecs add -N -- "$path" 2>/dev/null
  fi
  for base in HEAD MERGE_HEAD; do
    while IFS= read -r -d '' status && IFS= read -r -d '' old && IFS= read -r -d '' new; do
      [ "$new" = "$path" ] || continue
      [ "$base" = HEAD ] || merge_rename "$old" "$path" || continue
      ! above_limit "$base:$old" || found=0
    done < <(
      [ -z "$index" ] || export GIT_INDEX_FILE=$index
      git -C "$top" diff -M --diff-filter=R --name-status -z "$base" 2>/dev/null
      git -C "$top" diff --cached -M --diff-filter=R --name-status -z "$base" 2>/dev/null
    )
  done
  [ -z "$index" ] || rm -f "$index"
  return $found
}

was_large() {
  above_limit "HEAD:$2" || above_limit "MERGE_HEAD:$2" || renamed_from_large "$1" "$2"
}

scan() {
  local mode=$1 flag="" rec path size binaries=""
  shift
  [ "$mode" != cached ] || flag=--cached
  if [ "$mode" != new ]; then
    while IFS= read -r -d '' rec; do
      case "$rec" in
        -$'\t'-$'\t'*) binaries+="$sep${rec#-$'\t'-$'\t'}$sep" ;;
      esac
    done < <(git -C "$cdir" diff $flag --numstat --no-renames -z "$@" 2>/dev/null)
  fi
  if [ "$mode" = work ]; then
    while IFS= read -r -d '' path; do
      [ -n "$noseen" ] || seen+="$sep$path$sep"
    done < <(git -C "$cdir" diff --name-only --diff-filter=D --no-renames -z "$@" 2>/dev/null)
  fi
  while IFS= read -r -d '' path; do
    [[ $seen == *"$sep$path$sep"* ]] && continue
    [ -n "$noseen" ] || seen+="$sep$path$sep"
    [[ $binaries == *"$sep$path$sep"* ]] && continue
    skipped "$path" && continue
    if [ "$mode" = cached ]; then
      size=$(git -C "$cdir" cat-file -s ":$path" 2>/dev/null) || continue
    else
      [ -f "$top/$path" ] && [ ! -L "$top/$path" ] || continue
      [ "$mode" != new ] || ! is_binary "$top/$path" || continue
      size=$(wc -c 2>/dev/null < "$top/$path") || continue
      size=${size##* }
    fi
    [ "$size" -gt "$limit" ] 2>/dev/null || continue
    [[ ", $names, " == *", $path, "* ]] && continue
    was_large "$mode" "$path" && continue
    count=$((count + 1))
    names="${names:+$names, }$path"
    lines+=$'\n'"- $path: $size bytes"
  done < <(if [ "$mode" = new ]; then
    git -C "$cdir" ls-files -z --others --exclude-standard --full-name "$@" 2>/dev/null
  else
    git -C "$cdir" diff $flag --name-only --diff-filter=ACMR --no-renames -z "$@" 2>/dev/null
  fi)
}

scan_add() {
  local saved=$cdir adir=$1 whole="" upd="" unread="" from="" dd="" i c tok apaths spec f
  apaths=()
  spec=()
  [ -d "$adir" ] || return 0
  [ "$(git -C "$adir" rev-parse --show-toplevel 2>/dev/null)" = "$top" ] || return 0
  tokenize "$2"
  for ((i = 0; i < ${#toks[@]}; i++)); do
    tok=${toks[i]}
    if [ -n "$dd" ]; then apaths+=("$tok"); continue; fi
    case "$tok" in
      --) dd=1 ;;
      --all) whole=1 ;;
      --update) upd=1 ;;
      --pathspec-file-nul) unread=1 ;;
      --pathspec-from-file) from=${toks[i + 1]:-}; i=$((i + 1)); [ -n "$from" ] || unread=1 ;;
      --pathspec-from-file=*) from=${tok#*=}; [ -n "$from" ] || unread=1 ;;
      --*) ;;
      -?*)
        for ((c = 1; c < ${#tok}; c++)); do
          case "${tok:c:1}" in
            A) whole=1 ;;
            u) upd=1 ;;
          esac
        done ;;
      *) apaths+=("$tok") ;;
    esac
  done
  if [ -n "$from" ] && [ -z "$unread" ]; then
    apaths=()
    f=$(resolve "$adir" "$from")
    if [ "$from" = - ]; then
      f=${3#P}
      [ -n "$3" ] && [[ $f != *'$'* ]] || unread=1
    elif [[ $from != *'$'* && -f $f && -r $f ]]; then
      f=$(<"$f")
    else
      unread=1
    fi
    [ -n "$unread" ] || IFS=$'\n' read -d '' -ra apaths <<<"$f"
  fi
  [ -z "$unread" ] || { apaths=(); whole=1; noseen=1; }
  [ -n "$whole$upd" ] || [ ${#apaths[@]} -gt 0 ] || return 0
  [ ${#apaths[@]} -eq 0 ] || spec=(-- "${apaths[@]}")
  cdir=$adir
  scan work ${spec[@]+"${spec[@]}"}
  [ -n "$upd" ] || scan new ${spec[@]+"${spec[@]}"}
  cdir=$saved
  noseen=""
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
  } 2>/dev/null >> "$log"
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
stack="" pop=0
while IFS= read -r -u 3 seg; do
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
  while [[ $seg == *")" && $seg != *'$('* ]]; do seg=${seg%?}; pop=$((pop + 1)); done
  pf=$pf_next pf_next=""
  if [[ $seg =~ $asg_re ]]; then
    name=${BASH_REMATCH[2]}
    val=$(unquote "${BASH_REMATCH[3]}")
    case "$val" in ''|*'$'*|*'`'*|*' '*) val='$' ;; esac
    vmap="$sep$name=$val$sep$vmap"
    continue
  fi
  while [[ $seg =~ $env_re ]]; do seg=${seg#"${BASH_REMATCH[0]}"}; done
  if [[ $seg =~ ^printf\  ]]; then
    tokenize "$seg"
    if [[ ${toks[1]:-} != *%* ]]; then
      pf_next=P$'\n'${toks[1]:-}
      pf_next=${pf_next//\\n/$'\n'}
    elif [ "${toks[1]}" = '%s\n' ]; then
      pf_next=P
      for ((n = 2; n < ${#toks[@]}; n++)); do pf_next+=$'\n'"${toks[n]}"; done
    fi
    continue
  fi
  if [[ $seg =~ $cd_re ]]; then
    dir=$(resolve "$dir" "$(unquote "${BASH_REMATCH[1]}")")
    continue
  fi
  parse_git "$seg" || continue
  if [ "$gsub" = add ]; then
    add_dirs+=("$gdir")
    add_segs+=("$grest")
    add_pfs+=("$pf")
    continue
  fi
  cdir=$gdir
  [ -d "$cdir" ] || continue
  key=$(cd "$cdir" && "$profile" key 2>/dev/null) || continue
  [ -n "$key" ] || continue
  limit=$(cd "$cdir" && "$profile" "$key" get size.limit 2>/dev/null)
  [[ $limit =~ ^[1-9][0-9]*$ ]] || continue
  extra=$(cd "$cdir" && "$profile" "$key" get size.skip 2>/dev/null)
  skips="$default_skips $(unquote "$extra")"
  top=$(git -C "$cdir" rev-parse --show-toplevel 2>/dev/null) || continue
  parse_commit "$grest"
  count=0 names="" lines="" seen=""
  for ((n = 0; n < ${#add_segs[@]}; n++)); do
    scan_add "${add_dirs[n]}" "${add_segs[n]}" "${add_pfs[n]}"
  done
  if [ -n "$all" ]; then
    scan work
  elif [ ${#paths[@]} -gt 0 ]; then
    scan work -- "${paths[@]}"
  fi
  scan cached
  [ "$count" -eq 0 ] || deny
done 3< <(segments_of <<<"$text")
exit 0
