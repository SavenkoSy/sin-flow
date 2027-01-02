watch_row() { [ ! -f "$sweeps/prs.tsv" ] || awk -F'\t' -v u="$1" '$1 == u' "$sweeps/prs.tsv" | tail -1; }

watch_set() {
  local file="$sweeps/prs.tsv"
  [ -z "$dry" ] || return 0
  { [ ! -f "$file" ] || awk -F'\t' -v u="$1" '$1 != u' "$file"; [ $# -eq 1 ] || printf '%s\t%s\t%s\n' "$1" "$2" "${3:--}"; } > "$file.tmp.$$"
  mv "$file.tmp.$$" "$file"
}

has_coordinator() { [ "$unit" != - ] && [ -n "$(tab_col "$(cut -f2 "$fronts/$front/coordinator" 2>/dev/null)" 1)" ]; }

hand_off() {
  local at=$1 out rc=0
  shift
  out=$(cd "$at" && env -u FLOW_FRONT -u FLOW_UNIT -u FLOW_FRONT_STAGE -u FLOW_CONFIG_DIR -u TMUX -u CMUX_WORKSPACE_ID \
    ORCA_TERMINAL_HANDLE="${ORCA_TERMINAL_HANDLE:-sweep}" sin-flow-handoff --cwd "$at" "$@" 2>&1 </dev/null) || rc=$?
  why=$(head -1 <<<"$out")
  case "$out" in *"paste into a new terminal tab"* | *"continue in this session"*) return 1 ;; esac
  return "$rc"
}

start_exec() {
  local at=$1 reason=$2 link=$3 plan extra
  plan="$FLOW_HOME/work/$key/$id/plan.md"
  [ -f "$plan" ] || { did "nobody works on it: $reason, and no plan names $link"; return 0; }
  extra="continue: $reason PR: $link"
  if [ -n "$dry" ]; then
    did "would be opened: exec-$id · $reason: $link"
  elif has_coordinator; then
    [ -z "$(awk -F'\t' -v u="$unit" '$3 == u && $4 == "next" && $9 == "open"' "$fronts/$front/mail.tsv")" ] || return 0
    (mail_add "$front" "$unit" next "$(printf 'sin-flow:exec\t%s\t%s\t-\t%s\texec-%s' "$plan" "$extra" "$at" "$id")") || return 1
    did "asked the coordinator: $unit · $reason: $link"
  elif [ "$opened" -ge 2 ]; then
    keeps "$name" "$reason, the next sweep opens a tab"
    return 1
  elif FLOW_CLOUD=off hand_off "$at" --name "exec-$id" sin-flow:exec "$plan" "$extra"; then
    opened=$((opened + 1))
    did "opened: exec-$id · $reason: $link"
  else
    keeps "$name" "$reason, and no tab opened: $why"
    return 1
  fi
}

follow_open() {
  local json=$1 link row since seen oid mark="" reason=""
  link=$(jq -r .url <<<"$json")
  oid=$(jq -r .headRefOid <<<"$json")
  row=$(watch_row "$link")
  since=$(cut -f2 <<<"$row")
  seen=$(cut -f3 <<<"$row")
  if [ -z "$since" ]; then
    since=$(jq -r --arg opened "$ts" --argjson commit "$(git -C "$dir" log -1 --format=%ct "refs/heads/$branch" 2>/dev/null || echo 0)" '
      .author.login as $me
      | [$commit, (($opened, (.reviews[]? | select(.author.login == $me) | .submittedAt), (.comments[]? | select(.author.login == $me) | .createdAt)) | fromdateiso8601? // 0)] | max' <<<"$json")
  fi
  if pr_news "$json" "$since" "$dir" "$key"; then
    reason="a new review comment"
  else
    if [ "$(jq -r .mergeStateStatus <<<"$json")" = DIRTY ]; then
      reason="the PR conflicts with its base" mark="$oid:conflict"
    elif [[ $(pr_not_ready "$json") == "a red check"* ]]; then
      reason="a check is red" mark="$oid:red"
    fi
    [ -z "$mark" ] || [ "$mark" != "$seen" ] || return 0
  fi
  if [ -z "$reason" ]; then
    [ -n "$row" ] || watch_set "$link" "$since"
  elif start_exec "$dir" "$reason" "$link"; then
    watch_set "$link" "$(date +%s)" "$mark"
  fi
}

update_base() {
  local main=$1 base=$2
  if [ "$(git -C "$main" branch --show-current)" != "$base" ]; then
    git -C "$main" fetch -q origin "$base:$base"
  else
    git -C "$main" fetch -q origin "$base" && git -C "$main" merge -q --ff-only "origin/$base"
  fi >/dev/null 2>&1 </dev/null || true
}

only_tests_and_docs() {
  local json dir="$work/after" rc=0
  json=$(fgh pr view "$1" --json files,changedFiles 2>/dev/null) || return 1
  mkdir -p "$dir"
  pr_files "$1" "$json" > "$dir/files.txt" && [ -s "$dir/files.txt" ] && ! grep -qE "$ci_re" "$dir/files.txt" || return 1
  sin-flow-qa surface "$dir" >/dev/null 2>&1 || rc=$?
  [ "$rc" = 5 ]
}

finish_plan() {
  local json=$1 main=$2 ledger plan sha link check ci base head oid used out
  ledger="$FLOW_HOME/work/$key/$id/progress.md"
  plan="$FLOW_HOME/work/$key/$id/plan.md"
  sha=$(jq -r '.mergeCommit.oid // empty' <<<"$json")
  link=$(jq -r .url <<<"$json")
  [ "$id" != - ] && [ -f "$ledger" ] && [ -n "$sha" ] || return 0
  ! grep -i merged "$ledger" | grep -qF -- "${sha:0:7}" || return 0
  [ -z "$dry" ] || { did "would be noted: $id merged · $link"; return 0; }
  check=$("$prof" "$key" get qa.check 2>/dev/null || true)
  case "$check" in
    on | manual)
      if ! { sin-flow-qa waiting "$key"; cat "$FLOW_HOME/qa.tsv"; } 2>/dev/null | grep -F -- "$link"$'\t' >/dev/null; then
        out=$(sin-flow-qa wait "$key" "$id" "$sha" "$link") || return 1
        [ "$check" = manual ] || [[ $out == JOINED:* ]] || has_coordinator || qa_ids+="$key"$'\t'"$main"$'\n'
      fi ;;
    *)
      ci=$("$prof" "$key" get ci.after_merge 2>/dev/null || true)
      if [ "$ci" = on ] || [ -n "$("$prof" "$key" get ui.sweep 2>/dev/null)$("$prof" "$key" get ui.after_merge 2>/dev/null)" ]; then
        if [ "$ci" != on ] && only_tests_and_docs "$link"; then printf 'after the merge: tests and docs only\n' >> "$ledger"
        else start_exec "$main" "the checks after the merge" "$link" || return 1; fi
      fi ;;
  esac
  printf 'Plan %s: merged %s\n' "$id" "$sha" >> "$ledger"
  if [ -f "$plan" ]; then
    awk '!done && /^status:/ { print "status: merged"; done = 1; next } 1' "$plan" > "$plan.tmp.$$" && mv "$plan.tmp.$$" "$plan"
  fi
  base=$(jq -r .baseRefName <<<"$json")
  head=$(jq -r .headRefName <<<"$json")
  oid=$(jq -r '.headRefOid // empty' <<<"$json")
  used=$(cd "$main" && "$bin/sin-flow-gh" pr list --base "$head" --state all --limit 1 --json number 2>/dev/null </dev/null | jq length 2>/dev/null) || used=""
  if [ "$used" = 0 ] && [ -n "$oid" ] && [ "$head" = "$branch" ] && [ "$head" != "$base" ]; then
    git -C "$main" push -q --force-with-lease="$head:$oid" origin ":refs/heads/$head" >/dev/null 2>&1 </dev/null || true
  fi
  update_base "$main" "$base"
  did "noted: $id merged · $link"
}

start_qa() {
  local one main
  while IFS=$'\t' read -r one main; do
    [ -n "$one" ] || continue
    if hand_off "$main" --name "qa-$one" --prompt "/sin-flow:qa $one"; then did "opened: qa-$one"; else did "the QA of $one waits: $why"; fi
  done < <(sort -u -k1,1 <<<"$qa_ids")
}

drop_folder() {
  local label=$1 top=$2 out
  workspace_free "$top" || { keeps "$label" "$why"; return 0; }
  if [ -n "$dry" ]; then
    did "would be removed: $label · $top"
  elif out=$("$bin/sin-flow-worktree" --remove "$top" 2>&1) || [ ! -d "$top" ]; then
    did "removed: $label · $top"
  else
    keeps "$label" "the removal failed: ${out%%$'\n'*}"
  fi
}

sweep_folders() {
  local handle cwd stage id key url front unit state name ts folder dir branch json main
  while IFS=$'\t' read -r handle cwd stage id key url front unit state name ts; do
    [ "$state" != closed ] || continue
    case "$stage" in ingest | plan | exec | qa | -) ;; *) continue ;; esac
    ! never_swept && locate || continue
    case "$state" in - | pr | merged | done) ;; *) [ -z "$folder" ] || notes "$name" "the unit is $state"; continue ;; esac
    [ -n "$branch" ] || { [ -z "$folder" ] || keeps "$name" "no branch in its folder"; continue; }
    ! grep -qxF -- "$dir $branch" "$work/seen" || continue
    printf '%s\n' "$dir $branch" >> "$work/seen"
    if [ -z "$folder" ]; then
      git -C "$dir" rev-parse -q --verify "refs/heads/$branch" >/dev/null || continue
      [ -z "$(tab_col "$handle" 1)" ] || grep -qxF -- "$handle" "$work/closed" || continue
      read_procs && [ -z "$(proc_in "$dir" 1 "$name")" ] || continue
    fi
    ! somebody_in "${folder:-$work}" "$branch" "" 1 || { [ -z "$folder" ] || grep -qF -- "kept: $name · " "$work/kept" || keeps "$name" "$why"; continue; }
    json=$(pr_json "$dir" "$branch" "$url") || { keeps "$name" "GitHub did not answer"; continue; }
    [ -n "$json" ] || { [ -z "$folder" ] || notes "$name" "no PR yet"; continue; }
    case "$(jq -r .state <<<"$json")" in
      OPEN)
        [ -z "$folder" ] || notes "$name" "its folder waits for the merge of $(jq -r .url <<<"$json")"
        [ "$stage" != exec ] || follow_open "$json" </dev/null ;;
      CLOSED) [ -z "$folder" ] || notes "$name" "the PR is closed with no merge" ;;
      MERGED)
        main=$(git -C "$dir" worktree list --porcelain | awk 'NR == 1 { print substr($0, 10) }')
        finish_plan "$json" "$main" </dev/null || { keeps "$name" "the steps after the merge did not end"; continue; }
        [ -z "$(watch_row "$(jq -r .url <<<"$json")")" ] || watch_set "$(jq -r .url <<<"$json")"
        [ -z "$folder" ] || { printf '%s\n' "$folder" >> "$work/tried"; own_unit="$front $unit" drop_folder "$name" "$folder" </dev/null; own_unit=""; } ;;
    esac
  done < <(awk -F'\t' '{ print ($3 == "exec" ? 0 : 1) "\t" $0 }' "$work/rows" | sort -s -n -k1,1 | cut -f2-)
}

sweep_closed() {
  local f unit cwd ts top cutoff fresh=$'\n'
  cutoff=$(jq -rn 'now - 1800 | floor | todate')
  for f in $(all_fronts); do
    ! in_scope "$f" || awk -F'\t' -v f="$f" 'NR > 1 && $9 == "local" && $12 == "closed" { print f "\t" $1 "\t" $8 "\t" $20 }' "$fronts/$f/units.tsv"
  done > "$work/shut"
  while IFS=$'\t' read -r f unit cwd ts; do
    top=$(unit_folder "$f" "$unit" "$cwd" local) || continue
    printf '%s\t%s\n' "$unit" "$top" >> "$work/tops"
    [[ $ts < $cutoff ]] || fresh+="$top"$'\n'
  done < "$work/shut"
  while IFS=$'\t' read -r unit top; do
    case "$fresh" in *$'\n'"$top"$'\n'*) notes "$unit" "closed less than 30 min ago"; continue ;; esac
    ! grep -qxF -- "$top" "$work/tried" || continue
    printf '%s\n' "$top" >> "$work/tried"
    drop_folder "$unit" "$top" </dev/null
  done < "$work/tops"
}
