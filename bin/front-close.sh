why=""

stop_agent() {
  local i rc
  for i in $(seq 1 "${FLOW_FRONT_STOP_TRIES:-20}"); do
    rc=0; agent_seen "$1" || rc=$?
    [ "$rc" -ne 1 ] || return 0
    [ "$rc" -ne 0 ] || run_orca terminal send --terminal "$1" --text $'\x03' || true
    sleep "${FLOW_FRONT_STOP_SLEEP:-0.4}"
  done
  rc=0; agent_seen "$1" || rc=$?
  [ "$rc" -eq 1 ] || echo "stop: could not confirm that the agent of $1 stopped, closing its tab" >&2
}

unit_worktree() {
  local dirs top
  [ "$1" != - ] && [ -d "$1" ] || return 1
  dirs=$(git -C "$1" rev-parse --path-format=absolute --git-dir --git-common-dir 2>/dev/null) || return 1
  [ "${dirs%%$'\n'*}" != "${dirs#*$'\n'}" ] || return 1
  top=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || return 1
  (cd "$top" && pwd -P)
}

within() {
  local d
  [ "$1" != - ] && d=$(cd "$1" 2>/dev/null && pwd -P) || return 1
  case "$d/" in "$2"/*) return 0 ;; esac
  return 1
}

branch_prs() {
  (cd "$1" && shift && "$bin/sin-flow-gh" pr "$@" --json url,state,headRefOid 2>"$errf" </dev/null)
}

local_note() {
  local main file
  main=$(git -C "$1" worktree list --porcelain 2>"$errf" | awk 'NR == 1 { print substr($0, 10) }')
  while IFS= read -r -d '' file; do
    cmp -s "$1/$file" "$main/$file" || { echo "$file"; return 0; }
  done < <(git -C "$1" ls-files -z --others --ignored --exclude-standard -- ':(glob)**/*.local.md' ':(exclude,glob)**/node_modules/**' 2>"$errf")
}

merged_with() {
  git -C "$1" cat-file -e "$2^{commit}" 2>/dev/null || git -C "$1" fetch -q origin "$2" 2>/dev/null </dev/null || return 1
  git -C "$1" merge-base --is-ancestor HEAD "$2" 2>/dev/null
}

workspace_free() {
  local top=$1 f u c state key url keys="" urls="" own="[]" list="[]" all one branch dirty ahead oid pushed rows
  for f in $(all_fronts); do
    [ -f "$fronts/$f/units.tsv" ] || continue
    while IFS=$'\t' read -r u c state key url; do
      within "$c" "$top" || continue
      [ "$state" = closed ] || { why="the unit $u of the front $f uses it"; return 1; }
      keys+="$key"$'\n'
      [ "$url" = - ] || urls+="$url"$'\n'
    done < <(awk -F'\t' 'NR > 1 { print $1 "\t" $8 "\t" $12 "\t" $2 "\t" $18 }' "$fronts/$f/units.tsv")
  done

  dirty=$(git -C "$top" status --porcelain --untracked-files=normal --ignore-submodules=none 2>"$errf") || { why="git status failed"; return 1; }
  [ -z "$dirty" ] || { why="an uncommitted change"; return 1; }
  one=$(local_note "$top")
  [ -z "$one" ] || { why="a local note that the main checkout does not have: $one"; return 1; }

  branch=$(git -C "$top" branch --show-current 2>"$errf") || { why="git branch failed"; return 1; }
  [ -n "$branch$urls" ] || { why="no branch and no PR in the row"; return 1; }
  if [ -n "$branch" ]; then
    list=$(branch_prs "$top" list --head "$branch" --state all) || { why="gh failed: $(head -1 "$errf")"; return 1; }
  fi
  for url in $(sort -u <<<"$urls"); do
    one=$(branch_prs "$top" view "$url") || { why="gh failed: $(head -1 "$errf")"; return 1; }
    own=$(jq -c --argjson one "$one" '. + [$one]' <<<"$own" 2>"$errf") || { why="gh gave no PR for $url"; return 1; }
  done
  all=$(jq -ce --argjson own "$own" 'if type == "array" then $own + . else empty end' <<<"$list" 2>"$errf") || { why="gh gave no PR list"; return 1; }
  why=$(jq -r --argjson own "$own" '
    ([.[] | select(.state == "OPEN")][0].url) as $open
    | if $open then "an open PR: \($open)"
      elif any($own[]; .state != "MERGED") or (length > 0 and (any(.[]; .state == "MERGED") | not)) then "a PR closed with no merge"
      else "" end' <<<"$all" 2>"$errf") || { why="gh gave no PR list"; return 1; }
  [ -z "$why" ] || return 1

  ahead=$(git -C "$top" rev-list -n 1 HEAD --not --remotes 2>"$errf") || { why="git rev-list failed"; return 1; }
  if [ -n "$ahead" ]; then
    pushed=0
    for oid in $(jq -r '.[] | select(.state == "MERGED") | .headRefOid // empty' <<<"$all"); do
      ! merged_with "$top" "$oid" || pushed=1
    done
    [ "$pushed" = 1 ] || { why="a commit that is not pushed"; return 1; }
  fi

  urls=$(printf '%s%s\n' "$urls" "$(jq -r '.[].url // empty' <<<"$all")" | sed '/^$/d')
  if [ -n "$urls" ]; then
    for key in $(sort -u <<<"$keys"); do
      rows=$(sin-flow-qa waiting "$key" 2>"$errf") || { why="sin-flow-qa failed: $(head -1 "$errf")"; return 1; }
      one=$(cut -f3 <<<"$rows" | grep -xF -- "$urls" | head -1) || true
      [ -z "$one" ] || { why="a waiting QA row: $one"; return 1; }
    done
  fi

  run_orca terminal list --limit 500 && jq -e '.result.truncated != true and (.result.terminals | type) == "array"' <<<"$raw" >/dev/null 2>&1 \
    || { why="no full tab list from Orca: $(orca_msg | head -1)"; return 1; }
  while IFS= read -r c; do
    [ "$c" != '?' ] && ! within "$c" "$top" || { why="an agent runs in it"; return 1; }
  done < <(jq -r '.result.terminals[] | select(.agentIdentity != null or (.verdict // "live") != "live") | .worktreePath // "?"' <<<"$raw")
}

kept() { echo "kept: $unit · $1"; }

drop_workspace() {
  local front=$1 unit=$2 cwd top out
  cwd=$(uget "$front" "$unit" cwd)
  [ "$cwd" != - ] && [ -d "$cwd" ] || return 0
  [ "$(uget "$front" "$unit" place)" = local ] || { kept "a cloud unit"; return 0; }
  top=$(unit_worktree "$cwd") || { kept "not a linked git worktree"; return 0; }
  [ -n "$errf" ] || errf=$(mktemp) || { kept "mktemp failed"; return 0; }
  workspace_free "$top" || { kept "$why"; return 0; }
  if out=$("$bin/sin-flow-worktree" --remove "$top" 2>&1) || [ ! -d "$top" ]; then
    echo "removed: $unit · $top"
  else
    kept "the removal failed: ${out%%$'\n'*}"
  fi
}

cmd_close() {
  [ $# -ge 2 ] || usage
  local front=$1 unit=$2 stop=${3:-} state place dispatch handle
  need_front "$front"
  only_coord "$front"
  need_unit "$front" "$unit"
  state=$(uget "$front" "$unit" state)
  [ "$state" != live ] || [ "$stop" = --stop ] || die 1 "$unit is live: pass --stop to close it"
  place=$(uget "$front" "$unit" place)
  if [ "$place" = local ]; then
    dispatch=$(uget "$front" "$unit" dispatch)
    handle=$(uget "$front" "$unit" handle)
    [ "$handle" = - ] || stop_agent "$handle"
    if [ "$dispatch" != - ]; then
      run_orca orchestration worker-release --dispatch "$dispatch" || echo "release: $(orca_msg)" >&2
    fi
    if [ "$handle" != - ] && ! run_orca terminal close --terminal "$handle" --tab; then
      case "$(orca_field .error.code) $(orca_field .error.message)" in *not_found*) ;; *) echo "close: $(orca_msg)"; exit 4 ;; esac
    fi
  fi
  uset "$front" "$unit" state closed
  echo "closed: $unit"
  case "$stop:$state" in :merged | :done) drop_workspace "$front" "$unit" ;; esac
}

cmd_sweep() {
  [ $# -eq 0 ] || usage
  case "$(cmd_whoami)" in "coordinator "*) ;; *) die 1 "only a coordinator does this" ;; esac
  local f unit cwd ts top cutoff rows fresh=$'\n' seen=$'\n'
  cutoff=$(jq -rn 'now - 1800 | floor | todate')
  rows=$(for f in $(all_fronts); do
    [ ! -f "$fronts/$f/units.tsv" ] || awk -F'\t' -v f="$f" 'NR > 1 && $12 == "closed" { print f "\t" $1 "\t" $8 "\t" $20 }' "$fronts/$f/units.tsv"
  done)
  while IFS=$'\t' read -r f unit cwd ts; do
    [[ ! $ts < $cutoff ]] || continue
    top=$(unit_worktree "$cwd") || continue
    fresh+="$top"$'\n'
  done <<<"$rows"
  while IFS=$'\t' read -r f unit cwd ts; do
    top=$(unit_worktree "$cwd") || continue
    case "$fresh$seen" in *$'\n'"$top"$'\n'*) continue ;; esac
    seen+="$top"$'\n'
    drop_workspace "$f" "$unit" </dev/null
  done <<<"$rows"
}
