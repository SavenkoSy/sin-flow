card_query='query($o: String!, $r: String!, $n: Int!, $bo: String!, $bn: Int!) {
  viewer { login }
  repository(owner: $o, name: $r) { issue(number: $n) { state assignees(first: 20) { nodes { login } }
    projectItems(first: 50) { nodes { id project { id } fieldValueByName(name: "Status") { ... on ProjectV2ItemFieldSingleSelectValue { name } } } } } }
  repositoryOwner(login: $bo) { ... on ProjectV2Owner { projectV2(number: $bn) { id field(name: "Status") { ... on ProjectV2SingleSelectField { id options { id name } } } } } }
}'
card_jq='.data as $d | $d.repository.issue as $i | $d.repositoryOwner.projectV2 as $p | ($p.field.options // []) as $o
  | ($o | map(.name | ascii_downcase)) as $names | ($names | index("in progress")) as $to
  | ([$i.projectItems.nodes[]? | select(.project.id == $p.id)][0]) as $card | ($card.fieldValueByName.name) as $at
  | ([$i.assignees.nodes[]?.login]) as $who
  | [$i.state, ($who | join(",")), ($who | index($d.viewer.login) != null), $card.id, $at, $p.id, $p.field.id, $o[$to // 99].id, $o[$to // 99].name,
     (if $at == null or $to == null then "before" else (($names | index($at | ascii_downcase)) // 0) as $now | if $now < $to then "before" elif $now == $to then "there" else "after" end end)]
  | map(if . == null or . == "" then "-" else tostring end) | @tsv'

card_words() {
  local target
  target=$(uget "$1" "$2" target)
  uget "$1" "$2" id
  if [ ! -f "$target" ]; then printf '%s\n' "$target"; return 0; fi
  awk '
    /^## / { exit }
    sub(/^ticket:/, "") { ticket = ticket " " $0 }
    sub(/^source:/, "") { source = source " " $0 }
    END { print (ticket ~ /[Gg][Hh]-[0-9]|:\/\/|^ *none/ ? ticket : ticket " " source) }' "$target"
}
card_tickets() {
  card_words "$1" "$2" | tr ' ,;()<>`' '\n' | sed 's/[.:]*$//' | awk -v slug="$3" '
    tolower($0) ~ /^gh-[0-9]+$/ { print slug "\t" substr($0, 4) }
    /^https:\/\/github\.com\/[^\/]+\/[^\/]+\/issues\/[0-9]+$/ { split($0, p, "/"); print p[4] "/" p[5] "\t" p[7] }' | awk '!seen[$0]++'
}

card_write() {
  local out
  out=$(fgh "$@" 2>&1) || { card_fault+="${card_fault:+, }$(head -1 <<<"$out")"; return 1; }
  printf -v card_out '%s' "$out"
}
card_result() {
  if [ -n "$card_fault" ]; then echo "card: #$1 not written: $card_fault"
  elif [ -n "$2$3" ]; then echo "card: #$1 is ${2}${2:+${3:+ and }}${3:+$3} now$4"; fi
}

claim_github() {
  local slug=$1 n=$2 home=$3 board=$4 status=$5 assign=$6 out state who mine item at project field option name place card_fault="" card_out="" yours="" moved="" stays=""
  out=$(fgh api graphql -f query="$card_query" -f o="${slug%/*}" -f r="${slug#*/}" -F n="$n" -f bo="${board%#*}" -F bn="${board#*#}" 2>&1) &&
    out=$(jq -r "$card_jq" <<<"$out" 2>/dev/null) && [ -n "$out" ] || { echo "card: #$n not read: $(head -1 <<<"${out:-GitHub gave no ticket}")"; return 0; }
  IFS=$'\t' read -r state who mine item at project field option name place <<<"$out"
  [ "$state" = OPEN ] && { [ "$item" != - ] || [ "$slug" = "$home" ]; } || return 0
  [ "$who" = - ] || [ "$mine" = true ] || { echo "held: #$n by $who"; return 0; }
  if [ "$who" = - ] && [ "$assign" = 1 ] && card_write issue edit "$n" -R "$slug" --add-assignee @me; then yours=yours; fi
  case "$status$place" in
    1after) stays=", and it stays in $at" ;;
    1before)
      if [ "$option" = - ]; then card_fault+="${card_fault:+, }the board has no status In progress"
      elif { [ "$item" != - ] || { card_write project item-add "${board#*#}" --owner "${board%#*}" --url "https://github.com/$slug/issues/$n" --format json && item=$(jq -r .id <<<"$card_out"); }; } &&
        card_write project item-edit --id "$item" --project-id "$project" --field-id "$field" --single-select-option-id "$option"; then moved=$name; fi ;;
  esac
  card_result "$n" "$yours" "$moved" "$stays"
}

claim_adapter() {
  local front=$1 unit=$2 key=$3 adapter=$4 status=$5 assign=$6 board can rows me n who at place card_fault yours moved stays
  [ -n "$errf" ] || errf=$(mktemp)
  board="$("$prof" "$key" dir)/board/state.json"
  can=$("$adapter" supports "$key" 2>"$errf" </dev/null) && rows=$("$adapter" read "$key" 2>"$errf" </dev/null) &&
    rows=$(jq -r --arg words "$(card_words "$front" "$unit" | tr ' ,;()<>`' '\n')" --argjson columns "$(jq -c '.scope.statuses // []' "$board" 2>/dev/null || echo '[]')" '
      ($words | ascii_downcase | split("\n") | map(sub("[.:]+$"; "") | select(. != "")) | . + map(ltrimstr("gh-"))) as $named
      | ($columns | map(ascii_downcase)) as $names | ($names | index("in progress")) as $to
      | .[] | select((.n | tostring | ascii_downcase | IN($named[])) or ((.u // "") | ascii_downcase | . != "" and IN($named[])))
      | (.s | ascii_downcase) as $at
      | [.n, (.a | if length == 0 then "-" else join(",") end), .s,
         (if $at == "in progress" then "there" elif $to != null and ($names | index($at) // 0) > $to then "after" else "before" end)] | @tsv' <<<"$rows" 2>"$errf") ||
    { echo "card: not read: $(head -1 "$errf")"; return 0; }
  grep -qx status <<<"$can" || status=0
  grep -qx assign <<<"$can" || assign=0
  me=$(jq -r '.owner // empty' "$board" 2>/dev/null) || me=""
  while IFS=$'\t' read -r n who at place; do
    [ -n "$n" ] || continue
    case ",$who," in ,-, | *",$me,"*) ;; *) echo "held: #$n by $who"; continue ;; esac
    yours="" moved="" stays="" card_fault=""
    if [ "$who" = - ] && [ "$assign" = 1 ] && [ -n "$me" ]; then
      if "$adapter" write assign "$key" "$n" "$me" >/dev/null 2>&1 </dev/null; then yours=yours; else card_fault="the adapter did not assign it"; fi
    fi
    case "$status$place" in
      1after) stays=", and it stays in $at" ;;
      1before) if "$adapter" write status "$key" "$n" "In progress" >/dev/null 2>&1 </dev/null; then moved="In progress"; else card_fault="the adapter did not move it"; fi ;;
    esac
    card_result "$n" "$yours" "$moved" "$stays"
  done <<<"$rows"
}

claim_cards() {
  local front=$1 unit=$2 key stage board adapter status=0 assign=0 home slug n
  key=$(uget "$front" "$unit" key)
  stage=$(uget "$front" "$unit" stage)
  case "$key:${stage#sin-flow:}:$(uget "$front" "$unit" extra)" in -:* | *:continue:*) return 0 ;; *:ingest:* | *:plan:* | *:exec:*) ;; *) return 0 ;; esac
  [ "$(field_of "$key" tracker.write.status)" != on ] || status=1
  case "$(field_of "$key" tracker.write.assign)" in on | own) assign=1 ;; esac
  [ "$status$assign" != 00 ] && [ -z "$(field_of "$key" repo.fork)" ] || return 0
  adapter=$(field_of "$key" tracker.adapter)
  board=$(field_of "$key" tracker.board)
  home=$(field_of "$key" repo.slug)
  if [ -n "$adapter" ]; then claim_adapter "$front" "$unit" "$key" "${adapter/#\~/$HOME}" "$status" "$assign"; return 0; fi
  [[ $board == ?*#?* ]] || return 0
  while IFS=$'\t' read -r slug n; do
    [ -z "$n" ] || claim_github "$slug" "$n" "$home" "$board" "$status" "$assign"
  done < <(card_tickets "$front" "$unit" "$home")
}
