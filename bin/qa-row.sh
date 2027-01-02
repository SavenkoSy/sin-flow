plain_row() {
  local arg
  for arg in "$@"; do
    case "$arg" in ''|*[[:space:]]*) bad "an empty value or a value with a space: '$arg'" ;; esac
  done
  case "$1" in */*|.*) bad "not a profile key: $1" ;; esac
}

cmd_nothing() {
  local key=$1 id=$2 sha=$3 pr=$4 members one
  plain_row "$@"
  members=$(set_file "$key" "$id")
  if [ -f "$members" ]; then
    while IFS=$'\t' read -r one sha pr; do
      log_row "$(date +%F)" "$key" "$id" "$pr" "$sha" 1 NOTHING 0/0 0/0 0 0
    done <"$members"
  else
    log_row "$(date +%F)" "$key" "$id" "$pr" "$sha" 1 NOTHING 0/0 0/0 0 0
  fi
  cmd_done "$key" "$id"
}

cmd_done() {
  local members
  members=$(set_file "$1" "$2")
  [ ! -f "$members" ] || drop_set "$(waiting_file "$1")" "$members"
  drop_row "$(waiting_file "$1")" "$2"
}

cmd_hold() {
  local file id=$2 n
  file=$(waiting_file "$1")
  if [ -f "$(set_file "$1" "$id")" ] && ! grep -q "^$id$(printf '\t')" "$file" 2>/dev/null; then
    drop_set "$file" "$(set_file "$1" "$id")"
    printf '%s\t%s\t%s\t%s\n' "$id" "$(awk '/^LIVE / { print $2; exit }' "$FLOW_HOME/work/$1/$id/qa/live.txt")" "$(head -1 "$(set_file "$1" "$id")" | cut -f3)" "$(date +%F)" >>"$file"
  fi
  [ -f "$file" ] && n=$(awk -F'\t' -v id="$id" '$1 == id { print $5 + 1; exit }' "$file")
  [ -n "${n:-}" ] || bad "not in the waiting list: $id"
  if [ "$n" -ge 3 ]; then
    drop_row "$file" "$id"
    echo "removed: $id, blocked in $n rounds"
    return 1
  fi
  awk -F'\t' -v OFS='\t' -v id="$id" -v n="$n" '$1 == id { $5 = n } 1' "$file" >"$file.tmp" && mv "$file.tmp" "$file"
  echo "held: $id, blocked in $n of 3 rounds"
}
