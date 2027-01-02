#!/bin/bash
set -u
[ -n "${CLAUDE_PLUGIN_ROOT:-}" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
agent=$(jq -r '.agent_type // empty' <<<"$input" 2>/dev/null) || exit 0
agent=${agent#sin-flow:}
[ -n "$agent" ] && [ -f "${CLAUDE_PLUGIN_ROOT}/agents/$agent.md" ] || exit 0
profile="${CLAUDE_PLUGIN_ROOT}/bin/sin-flow-profile"
tool=$(jq -r '.tool_name // empty' <<<"$input")
sid=$(jq -r '.session_id // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")

deny() {
  local rule=$1 detail=$2 reason=$3 header="" log="${FLOW_HOME:-$HOME/.claude/sin-flow}/hook-log.tsv"
  [ -f "$log" ] || header=1
  {
    [ -z "$header" ] || printf 'time\tsid\tstage\trule\tmode\tagent_type\ttool\tdetail\n'
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${sid:--}" - "agent:$rule" block "$agent" "$tool" "$(printf '%s' "$detail" | tr '\t\n\r\001' '    ' | cut -c1-200)"
  } 2>/dev/null >> "$log"
  jq -cn --arg r "$reason" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

in_checkout() {
  local p=$1 d
  case "$p" in /*) ;; *) p=$cwd/$p ;; esac
  case "$p" in "$HOME/.claude/"*) return 1 ;; esac
  d=${p%/*}
  while [ -n "$d" ] && [ ! -d "$d" ]; do d=${d%/*}; done
  git -C "${d:-/}" rev-parse --show-toplevel >/dev/null 2>&1
}

temp_file() {
  local p=$1 tmp=${TMPDIR:-/tmp}
  case "$p" in /*) ;; *) p=$cwd/$p ;; esac
  case "$p" in
    */../*) return 1 ;;
    "${tmp%/}"/*|/tmp/*|/private/tmp/*) ! in_checkout "$p" ;;
    *) return 1 ;;
  esac
}

forbidden_names() {
  case "$agent" in
    qa-executor-api|qa-executor-ui) echo "conditions.tsv" ;;
    qa-triage) echo "conditions.tsv results-api.tsv results-ui.tsv" ;;
    qa-validator) echo "conditions.tsv results-api.tsv results-ui.tsv triage.tsv" ;;
  esac
}

own_files_reason() {
  printf 'This role leaves `%s` as it is. Write your own result file: `results-api.tsv`, `results-ui.tsv`, `triage.tsv` or `bugs/B<n>.md`, as your role says.' "$1"
}

qa_write_reason='This role changes no file of the app. Write what you saw in your own result file. Then go on.'
plan_re='(^|[/[:space:]"'\''])(plan\.md|progress\.md)([[:space:]"'\'']|$)|/briefs([/[:space:]"'\'']|$)'
plan_reason='This role reads the ticket and the diff. The files `plan.md`, `briefs/` and `progress.md` say what the developer meant, not what the ticket asks. Read the files in the QA folder instead: `ticket.md`, `diff.patch`, `files.txt` and `scope.md`.'

file_rules() {
  local path=$1 name
  case "$agent" in
    reviewer)
      [ "$tool" = Write ] || return 0
      [[ $path =~ /(context|verdict|settle)\.md$ ]] && return 0
      [[ $path =~ /findings/[^/]+\.md$ ]] && return 0
      temp_file "$path" && return 0
      deny reviewer-write "$path" "A reviewer writes only its one file in the package: context.md, findings/<lens>.md, verdict.md or settle.md. The path $path is not one of them. Write your result to the file of your lens in the package and go on."
      ;;
    board)
      if [[ $path =~ /board/runs\.log$ ]] || { [[ $path =~ /board/board-triage\.rules\.html$ ]] && [ -e "$path" ]; }; then
        deny board-logs "$path" 'runs.log takes appended lines only, and the copy board-triage.rules.html is made once. Append with >>, copy with cp -n, and go on with the next step.'
      fi
      ;;
    qa-*)
      if in_checkout "$path"; then
        deny qa-checkout-write "$path" "$qa_write_reason"
      fi
      for name in $(forbidden_names); do
        [ "${path##*/}" != "$name" ] || deny qa-own-files "$path" "$(own_files_reason "$name")"
      done
      ;;
  esac
}

path_rules() {
  case "$agent" in qa-designer|qa-scope) ;; *) return 0 ;; esac
  local p
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    [[ $p =~ $plan_re ]] && deny qa-no-plan "$p" "$plan_reason"
  done
  return 0
}

artifact_rules() {
  [ "$agent" = board ] || return 0
  local force action url fp
  { read -r force; read -r action; read -r url; read -r fp; } < <(jq -r '(.tool_input.force // false | tostring), (.tool_input.action // "publish"), (.tool_input.url // ""), (.tool_input.file_path // "")' <<<"$input")
  local reason='A publish without url makes a new page, and force overwrites the live page. Pass the artifactUrl of board/state.json as url, leave out force, and publish again. After a refusal about the latest version, read the live page as step 8 says, and publish again.'
  [ "$force" != true ] || deny board-artifact "force: true $fp" "$reason"
  case "$action" in list|read) return 0 ;; esac
  [ -z "$url" ] && [ -n "$fp" ] || return 0
  [ -z "$(jq -r '.artifactUrl // ""' "${fp%/*}/state.json" 2>/dev/null)" ] || deny board-artifact "no url $fp" "$reason"
}

if [ "$tool" = Bash ]; then
  source "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/segments.sh" 2>/dev/null || exit 0
  sep=$'\001'
  vmap=""
  qv=$'"[^"]*"|\'[^\']*\'|[^ ]+'
  cd_re="^cd +($qv)\$"
  env_re=$'^[A-Za-z_][A-Za-z0-9_]*=("[^"]*"|\'[^\']*\'|[^ ]*) +'
  gdir_re="^git +-C +($qv)"
  re_push='^git( -C [^ ]+)? push( |$)'
  re_commit='^git( -C [^ ]+)? commit( |$)'
  re_feed='(printf|echo)[^;&|]*\|[[:space:]]*git[^;&|]*--pathspec-from-file'
  secret_re='(^|/)(\.env[^/]*|[^/]*\.pem|[^/]*\.key|[^/]*\.p12|credentials[^/]*|id_[a-z0-9]+)$'
  template_re='(^|/)\.env[^/]*\.(example|sample|template)$'
  closing_re='\b(clos(e|es|ed)|fix(es|ed)?|resolv(e|es|ed))\b:?[[:space:]]+([[:alnum:]._-]+/[[:alnum:]._-]+)?#[0-9]+'
  redir_re='(^|[^>])>[[:space:]]*[^>[:space:];|&]*'
  write_re='(>|tee|sed -i)[^|;&]*'
  base=""
  base_read=""
  added_secret=""
  last=""

  secret_names() { grep -E "$secret_re" | grep -vE "$template_re" | head -1; }

  git_dir() {
    local d=$dir
    if [[ $1 =~ $gdir_re ]]; then
      d=$(resolve "$dir" "$(unquote "${BASH_REMATCH[1]}")")
    fi
    printf '%s' "${d:-$dir}"
  }

  base_branch() {
    if [ -z "$base_read" ]; then
      local key
      key=$(cd "$cwd" 2>/dev/null && "$profile" key 2>/dev/null)
      [ -z "$key" ] || base=$("$profile" "$key" get repo.base 2>/dev/null)
      base=${base:-main}
      base_read=1
    fi
    printf '%s' "$base"
  }

  is_base() {
    local b=${1#refs/heads/}
    [ "$b" = main ] || [ "$b" = master ] || [ "$b" = "$(base_branch)" ]
  }

  push_names_base() {
    local tok seen_push="" refs=() dest
    for tok in $1; do
      if [ -z "$seen_push" ]; then
        [ "$tok" != push ] || seen_push=1
        continue
      fi
      case "$tok" in -*) ;; *) refs+=("$tok") ;; esac
    done
    if [ ${#refs[@]} -ge 2 ]; then
      for tok in "${refs[@]:1}"; do
        tok=${tok#+}
        dest=${tok##*:}
        [ "$dest" != HEAD ] || dest=$(git -C "$(git_dir "$1")" branch --show-current 2>/dev/null)
        ! is_base "$dest" || return 0
      done
      return 1
    fi
    is_base "$(git -C "$(git_dir "$1")" branch --show-current 2>/dev/null)"
  }

  git_roles() {
    local cmd=$1 reason amend="" msg_stdin="" all="" paths=()
    if [[ $cmd =~ $re_push ]] && push_names_base "$cmd"; then
      deny git-roles "$cmd" "This command pushes the base branch. Push your own branch, and open a pull request for it."
    fi
    case "$agent" in
      shipper)
        reason='This command rewrites history, merges a pull request or reads stdin. Make the change as a new commit on top of the branch. Use `git restore --staged <path>` to unstage a path. Give each command its input from a file. Then go on with your mode. The caller merges.'
        if [[ $cmd =~ $re_push ]]; then
          [[ $cmd != *' --force-with-lease'* ]] || reason+=' A push with lease after a rebase goes to `sin-flow:implementer`, grid role `rebase`.'
          if [[ $cmd =~ (^|\ )(-[a-zA-Z]*f[a-zA-Z]*|--force|--force-with-lease(=[^\ ]+)?|--force-if-includes)(\ |$) ]] || [[ $cmd =~ \ \+[^\ ] ]]; then
            deny git-roles "$cmd" "$reason"
          fi
        fi
        [[ $cmd =~ ^git(\ -C\ [^\ ]+)?\ (rebase|cherry-pick|stash)(\ |$) ]] && deny git-roles "$cmd" "$reason"
        [[ $cmd =~ ^git(\ -C\ [^\ ]+)?\ reset\ .*--hard ]] && deny git-roles "$cmd" "$reason"
        [[ $cmd =~ ^git(\ -C\ [^\ ]+)?\ clean\ .*-[a-zA-Z]*f ]] && deny git-roles "$cmd" "$reason"
        [[ $cmd =~ ^git(\ -C\ [^\ ]+)?\ checkout\ .*\ --\  ]] && deny git-roles "$cmd" "$reason"
        [[ $cmd =~ ^(sin-flow-)?gh\ pr\ merge(\ |$) ]] && deny git-roles "$cmd" "$reason"
        if [[ $cmd =~ $re_commit ]]; then
          commit_args "$cmd"
          [ -z "$msg_stdin" ] || deny git-roles "$cmd" "$reason"
          [ -z "$amend" ] || unpushed_head "$(git_dir "$cmd")" || deny git-roles "$cmd" "$reason"
          [[ $cmd == *'$(cat)'* ]] && deny git-roles "$cmd" "$reason"
        fi
        ;;
      implementer)
        reason='This command changes the `.git` that other sessions share. Read an old version with `git show <ref>:<path>`. When a tool changed a file that the brief does not list, run `sin-flow-restore <folder above briefs/> <path>`. Then go on with your task.'
        [[ $cmd =~ ^git(\ -C\ [^\ ]+)?\ stash\ (list|show)(\ |$) ]] && return 0
        [[ $cmd =~ ^git(\ -C\ [^\ ]+)?\ stash(\ |$) ]] && deny git-roles "$cmd" "$reason"
        if [[ $cmd =~ ^git(\ -C\ [^\ ]+)?\ (reset(\ |$)|checkout\ .*\ --\ ) ]]; then
          keeps_files "$(git_dir "$cmd")" "$cmd" || nothing_to_lose "$(git_dir "$cmd")" "$cmd" || deny git-roles "$cmd" "$reason"
        fi
        ;;
    esac
    return 0
  }

  unpushed_head() {
    ! is_base "$(git -C "$1" branch --show-current 2>/dev/null)" \
      && [ -n "$(git -C "$1" rev-list -1 HEAD --not --remotes 2>/dev/null)" ]
  }

  keeps_files() {
    [[ $2 =~ ^git(\ -C\ [^\ ]+)?\ reset(\ |$) ]] && ! [[ $2 =~ \ --(h|me|k) ]] \
      && ! is_base "$(git -C "$1" branch --show-current 2>/dev/null)"
  }

  nothing_to_lose() {
    local d=$1 cmd=$2 g mark
    is_base "$(git -C "$d" branch --show-current 2>/dev/null)" && return 1
    g=$(git -C "$d" rev-parse --absolute-git-dir 2>/dev/null) || return 1
    for mark in rebase-merge rebase-apply CHERRY_PICK_HEAD MERGE_HEAD; do
      [ ! -e "$g/$mark" ] || return 0
    done
    [ -z "$(git -C "$d" status --porcelain --untracked-files=no 2>/dev/null)" ] && keeps_commits "$d" "$cmd"
  }

  keeps_commits() {
    local d=$1 args tok target=""
    [[ $2 =~ ^git(\ -C\ [^\ ]+)?\ reset\ (.*)$ ]] || return 0
    args=${BASH_REMATCH[2]}
    for tok in $args; do
      case "$tok" in
        -*) ;;
        *'>'*|*'<'*) break ;;
        *) target=$(unquote "$tok"); break ;;
      esac
    done
    [ -n "$target" ] || return 0
    git -C "$d" rev-parse -q --verify "$target^{commit}" >/dev/null 2>&1 || return 1
    [ -z "$(git -C "$d" rev-list -1 "$target..HEAD" --not --remotes 2>/dev/null)" ]
  }

  pathspec_file_paths() {
    local f line tok expanded toks=()
    if [ "$1" = - ]; then
      [[ $last =~ ^(printf|echo)\  ]] && [[ $last != *'$'* && $last != *'`'* && $2 != *'<'* ]] \
        && [[ $command =~ $re_feed ]] || { unknown=1; return 0; }
      read -ra toks <<<"${last#* }"
      for tok in ${toks[@]+"${toks[@]}"}; do
        expanded=$(printf '%b' "$(unquote "$tok")")
        while IFS= read -r line || [ -n "$line" ]; do
          [ -z "$line" ] || paths+=("$line")
        done <<<"$expanded"
      done
      return 0
    fi
    f=$(resolve "$(git_dir "$2")" "$1")
    [ -n "$f" ] && [ -r "$f" ] || return 0
    while IFS= read -r line || [ -n "$line" ]; do
      [ -z "$line" ] || paths+=("$line")
    done < "$f"
  }

  shipper_add() {
    local tok seen_add="" paths=() upd="" force="" pf="" skip="" nul="" unknown="" flags=-mo exclude=--exclude-standard hit
    [[ $1 =~ ^git(\ -C\ [^\ ]+)?\ add(\ |$) ]] || return 0
    for tok in $1; do
      if [ -z "$seen_add" ]; then
        [ "$tok" != add ] || seen_add=1
        continue
      fi
      if [ -n "$skip" ]; then pf=$tok; skip=""; continue; fi
      case "$tok" in
        --update) upd=1 ;;
        --force) force=1 ;;
        --pathspec-from-file) skip=1 ;;
        --pathspec-from-file=*) pf=${tok#*=} ;;
        --pathspec-file-nul) nul=1 ;;
        --*) ;;
        -*u*) upd=1 ;;
        -*f*) force=1 ;;
        -*) ;;
        *) paths+=("$tok") ;;
      esac
    done
    if [ -n "$pf" ]; then
      [ -z "$nul" ] || unknown=1
      [ -n "$unknown" ] || pathspec_file_paths "$(unquote "$pf")" "$1"
      [ -n "$unknown" ] || [ ${#paths[@]} -gt 0 ] || return 0
    fi
    [ -z "$unknown" ] || paths=()
    [ -z "$upd" ] || flags=-m
    [ -z "$force" ] || exclude=
    hit=$(git -C "$(git_dir "$1")" ls-files $flags $exclude -- ${paths[@]+"${paths[@]}"} 2>/dev/null | secret_names)
    [ -z "$hit" ] || added_secret=$hit
  }

  commit_args() {
    local s=$1 tok seen_commit="" skip="" ends="" g c
    local word_re=$'^[[:space:]]*(("([^"\\\\]|\\\\.)*"|\'[^\']*\'|[^[:space:]"\']|["\'])+)'
    while [[ $s =~ $word_re ]]; do
      tok=${BASH_REMATCH[1]}
      s=${s:${#BASH_REMATCH[0]}}
      if [ -z "$seen_commit" ]; then
        [ "$tok" != commit ] || seen_commit=1
        continue
      fi
      if [ -n "$skip" ]; then
        case "$skip" in
          F) [ "$(unquote "$tok")" != - ] || msg_stdin=1 ;;
          pf) pathspec_file_paths "$(unquote "$tok")" "$1" ;;
        esac
        skip=""
        continue
      fi
      if [ -n "$ends" ]; then paths+=("$(unquote "$tok")"); continue; fi
      case "$tok" in
        --) ends=1 ;;
        --all) all=1 ;;
        --amend) amend=1 ;;
        --file=-) msg_stdin=1 ;;
        --file) skip=F ;;
        --pathspec-from-file) skip=pf ;;
        --pathspec-from-file=*) pathspec_file_paths "$(unquote "${tok#*=}")" "$1" ;;
        --message|--reuse-message|--reedit-message|--template|--author|--date|--cleanup|--fixup|--squash|--trailer) skip=1 ;;
        --*) ;;
        -?*)
          g=${tok#-}
          while [ -n "$g" ]; do
            c=${g:0:1}
            g=${g:1}
            case "$c" in
              a) all=1 ;;
              [mFCct])
                if [ -n "$g" ]; then
                  [ "$c$g" != F- ] || msg_stdin=1
                else
                  skip=1
                  [ "$c" != F ] || skip=F
                fi
                break
                ;;
              [uS]) break ;;
            esac
          done
          ;;
        *) paths+=("$(unquote "$tok")") ;;
      esac
    done
  }

  shipper_secret() {
    local hit=$added_secret gd all="" paths=()
    [[ $1 =~ $re_commit ]] || return 0
    commit_args "$1"
    gd=$(git_dir "$1")
    [ -n "$hit" ] || hit=$(git -C "$gd" diff --cached --name-only 2>/dev/null | secret_names)
    [ -n "$hit" ] || [ -z "$all" ] || hit=$(git -C "$gd" diff --name-only 2>/dev/null | secret_names)
    [ -n "$hit" ] || [ ${#paths[@]} -eq 0 ] || hit=$(git -C "$gd" diff HEAD --name-only -- "${paths[@]}" 2>/dev/null | secret_names)
    [ -z "$hit" ] || deny shipper-secret "$hit" "This commit holds a file with the name of a secret: $hit. Leave the path out of the add and out of the paths of the commit, and do not use \`-a\` while it has changes. If it is staged, run \`git restore --staged $hit\`. Name the path in a \`NOTE\`. Then commit again."
  }

  board_writes() {
    local cmd=$1 reason='The board agent does not run git and does not change the body, the title, the state or the comments of an issue. Write the need in the NOTES slot of the digest with the exact command, and go on with the next step of the playbook.'
    [[ $cmd =~ ^git(\ -C\ [^\ ]+)?\ (commit|push)(\ |$) ]] && deny board-writes "$cmd" "$reason"
    [[ $cmd =~ gh[[:space:]]+issue[[:space:]]+(comment|close|reopen|delete|lock|transfer|pin|develop)([^[:alnum:]_]|$) ]] && deny board-writes "$cmd" "$reason"
    if [[ $cmd =~ gh[[:space:]]+issue[[:space:]]+edit([^[:alnum:]_]|$) ]] && [[ $cmd =~ ([[:space:]]--title|[[:space:]]--body|[[:space:]]--body-file|[[:space:]]-[tb][[:space:]]) ]]; then
      deny board-writes "$cmd" "$reason"
    fi
    if [[ $cmd =~ gh[[:space:]]+api[[:space:]]+graphql ]] && [[ $cmd =~ addComment|updateIssue|closeIssue|reopenIssue|deleteIssue ]]; then
      deny board-writes "$cmd" "$reason"
    fi
    return 0
  }

  board_logs() {
    local cmd=$1 reason='runs.log takes appended lines only, and the copy board-triage.rules.html is made once. Append with >>, copy with cp -n, and go on with the next step.'
    [[ $cmd =~ ${redir_re}runs\.log ]] && deny board-logs "$cmd" "$reason"
    if [[ $cmd =~ runs\.log ]]; then
      [[ $cmd =~ ^sed(\ .*)?(\ -[a-zA-Z]*i|\ --in-place) ]] && deny board-logs "$cmd" "$reason"
      if [[ $cmd =~ ^tee\  ]] && ! [[ $cmd =~ (^|\ )(-[a-zA-Z]*a[a-zA-Z]*|--append)(\ |$) ]]; then
        deny board-logs "$cmd" "$reason"
      fi
    fi
    [[ $cmd =~ ^(cp|mv)\ .*\ [^\ ]*runs\.log[\"\']?$ ]] && deny board-logs "$cmd" "$reason"
    [[ $cmd =~ ${redir_re}board-triage\.rules\.html ]] && deny board-logs "$cmd" "$reason"
    if [[ $cmd =~ ^(cp|mv)\  ]] && [[ $cmd =~ board-triage\.rules\.html[\"\']?$ ]] && ! [[ $cmd =~ \ (-[a-zA-Z]*n[a-zA-Z]*|--no-clobber)(\ |$) ]]; then
      deny board-logs "$cmd" "$reason"
    fi
    return 0
  }

  qa_bash() {
    local cmd=$1 name
    case "$agent" in qa-designer|qa-scope) [[ $cmd =~ $plan_re ]] && deny qa-no-plan "$cmd" "$plan_reason" ;; esac
    for name in $(forbidden_names); do
      [[ $cmd =~ ${write_re}${name//./\\.} ]] && deny qa-own-files "$cmd" "$(own_files_reason "$name")"
    done
    return 0
  }

  qa_headed() {
    case "$agent" in qa-executor-ui|qa-validator) ;; *) return 0 ;; esac
    if [[ $1 =~ (^|[[:space:]])HEADED=1([[:space:]]|$) ]] || [[ $1 == *--headed* ]]; then
      deny qa-headed "$1" 'The harness runs headless. Run the same command with no `HEADED` variable and no `--headed` flag.'
    fi
    return 0
  }

  shipper_closing() {
    local raw=$1 seg stripped body file m
    [ "$agent" = shipper ] || return 0
    [[ $raw == *"gh pr create"* ]] || return 0
    while IFS= read -r seg; do
      [[ $seg =~ ^(sin-flow-)?gh\ pr\ create(\ |$) ]] || continue
      key=$(cd "$cwd" 2>/dev/null && "$profile" key 2>/dev/null)
      [ -z "$key" ] || [ -z "$("$profile" "$key" get repo.fork 2>/dev/null)" ] || return 0
      stripped=$(sed -E $'s/(--title|-t)[ =]("[^"]*"|\'[^\']*\'|[^ ]+)//' <<<"$seg")
      body=$(tr '\001' '\n' <<<"$stripped")
      if [[ $stripped =~ (--body-file|-F)[\ =](\"[^\"]*\"|\'[^\']*\'|[^\ ]+) ]]; then
        file=$(unquote "${BASH_REMATCH[2]}")
        file=$(resolve "$cwd" "$file")
        [ -z "$file" ] || [ ! -r "$file" ] || body+=$'\n'$(<"$file")
      fi
      m=$(grep -Eio "$closing_re" <<<"$body" | head -1)
      [ -z "$m" ] || deny shipper-closing "$m" "The PR body has a closing keyword: $m. Change it to \`Ref #<N>\` in the body file. Then run \`sin-flow-gh pr create\` again."
    done < <(segments_of <<<"$raw")
    return 0
  }

  command=$(jq -r '.tool_input.command // empty' <<<"$input")
  [ -n "$command" ] || exit 0
  text=$(heredoc_free <<<"$command")
  dir=$cwd
  while IFS= read -r -u 3 seg; do
    cmd=$seg
    while [[ $cmd =~ $env_re ]]; do cmd=${cmd#"${BASH_REMATCH[0]}"}; done
    if [[ $cmd =~ $cd_re ]]; then
      moved=$(resolve "$dir" "$(unquote "${BASH_REMATCH[1]}")")
      [ -z "$moved" ] || dir=$moved
      continue
    fi
    git_roles "$cmd"
    case "$agent" in
      shipper) shipper_add "$cmd"; shipper_secret "$cmd" ;;
      board) board_writes "$cmd"; board_logs "$cmd" ;;
      qa-*) qa_bash "$cmd"; qa_headed "$seg" ;;
    esac
    last=$cmd
  done 3< <(segments_of <<<"$text")
  shipper_closing "$command"
  exit 0
fi

case "$tool" in
  Write|Edit|MultiEdit)
    path=$(jq -r '.tool_input.file_path // empty' <<<"$input")
    [ -z "$path" ] || file_rules "$path"
    ;;
  Read|Grep|Glob)
    path_rules < <(jq -r --arg t "$tool" '.tool_input | [.file_path, .path] + (if $t == "Glob" then [.pattern] else [] end) | map(select(. != null)) | .[]' <<<"$input")
    ;;
  Artifact) artifact_rules ;;
esac
exit 0
