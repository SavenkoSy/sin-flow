born() { LC_ALL=C TZ=UTC0 ps -o lstart= -p "$1" 2>/dev/null | sed 's/ *$//' || true; }
pid_mark() { printf '%s\t%s\n' "$$" "$(born "$$")" > "$1"; }
pid_runs() {
  local pid since
  IFS=$'\t' read -r pid since 2>/dev/null < "$1" || return 1
  [ -n "$since" ] && [ "$(born "$pid")" = "$since" ]
}
merge_runs() { [ -f "$fronts/$1/.merge.pid" ] && pid_runs "$fronts/$1/.merge.pid"; }
has_cloud() { awk -F'\t' 'NR > 1 && $9 == "cloud" && $12 !~ /^(planned|merged|done|closed)$/ { f = 1 } END { exit !f }' "$fronts/$1/units.tsv"; }

wait_state() {
  local front=$1 old=$2 full=$3 seen=$4 table room mark unit line
  awk -F'\t' 'FILENAME == ARGV[1] { seen[$1]; next } FNR > 1 && $9 == "open" && !($1 in seen) { print "mail " $1 "\t" $3 " " $4 }' "$seen" "$fronts/$front/mail.tsv"
  room=$(cat "$fronts/$front/.room" 2>/dev/null || true)
  [ -z "$room" ] || [ "$(date +%s)" -lt "$room" ] || printf 'account\thas room now: run sin-flow-front open %s\n' "$front"
  if [ "$full" = 0 ]; then grep -E '^(pr|tab|cloud|qa) ' "$old" || true; return 0; fi
  merge_runs "$front" || read_prs "$front"
  awk -F'\t' '
    FILENAME == ARGV[1] { was[$1] = $0; next }
    FNR == 1 || $2 == "-" { next }
    $2 == "unread" { if (("pr " $1) in was) print was["pr " $1]; next }
    { print "pr " $1 "\t" $2 " · " $3 " · " $9 " comments · " $5 }' "$old" "$fronts/$front/prs.tsv" 2>/dev/null || true
  for mark in "$fronts/$front"/.qa-*; do
    [ -f "$mark" ] || continue
    rm -f "$mark"
    printf 'qa %s\t%s\n' "${mark##*/.qa-}" "$(qa_unit "$front" "${mark##*/.qa-}" | tail -1)"
  done
  ! has_cloud "$front" || sin-flow-cloud list >/dev/null 2>&1 </dev/null || true
  terms_state=""
  table=$(status_front "$front" 0)
  if awk -F'\t' '$8 == "?" { f = 1 } END { exit !f }' <<<"$table"; then grep -E '^(tab|cloud) ' "$old" || true
  else
    awk -F'\t' '$4 == "cloud" { print "cloud " $1 "\t" $6 } $4 == "local" && $6 == "live" && $8 == "gone" { print "tab " $1 "\tgone with no report" }' <<<"$table" | while IFS= read -r line; do
      case "$line" in
        "tab "*)
          unit=${line#tab }
          ! run_orca terminal show --terminal "$(uget "$front" "${unit%%$'\t'*}" handle)" </dev/null && tab_gone || continue ;;
      esac
      printf '%s\n' "$line"
    done
  fi
  due_reminders "$front"
}

due_day() {
  (
    [ -z "$2" ] || export TZ="$2"
    perl -MPOSIX=strftime -MTime::Local=timegm -e '
      @t = $ARGV[0] =~ /^(\d+)-(\d+)-(\d+)T(\d+):(\d+):(\d+)/ or exit 1;
      $now = $ENV{FLOW_FRONT_NOW} || time;
      @l = localtime $now;
      exit 1 if $l[6] % 6 == 0 || $l[2] < 9 || $l[2] >= 18 || $now - timegm(@t[5, 4, 3, 2], $t[1] - 1, $t[0]) < 7200;
      print strftime "%Y-%m-%d", @l' "$1"
  )
}
due_reminders() {
  local unit verdict why key url base at who day name mark old title got
  [ -f "$fronts/$1/prs.tsv" ] || return 0
  while IFS=$'\t' read -r unit verdict why key url _ base _ _ title; do
    at=$(sed -n 's/.* merges, approved \([^ ]*\)$/\1/p' <<<"$why")
    [ "$verdict" = waits ] && [ -n "$at" ] || continue
    day=$(due_day "$at" "$(field_of "$key" merge.zone)") || continue
    name=$(tr '/' '-' <<<"${url#https://}")
    mark="$FLOW_HOME/reminders/$name.$day"
    [ ! -e "$mark" ] || continue
    if [ "$base" != "$(base_of "$key")" ]; then
      got=$(fgh pr list -R "$(slug_of "$url")" --head "$base" --state open --limit 1 --json number 2>/dev/null | jq length 2>/dev/null) && [ "$got" = 0 ] || continue
    fi
    mkdir -p "$FLOW_HOME/reminders"
    (set -C; printf '%s\t%s\n' "$1" "$(now)" > "$mark") 2>/dev/null || continue
    for old in "$FLOW_HOME/reminders/$name".*; do [ "$old" = "$mark" ] || rm -f "$old"; done
    who=${why%% *}
    printf 'reminder due: %s · %s\tready text: "%s" %s %s\n' "$url" "$who" "$title" "$url" "$(label 19)"
  done < "$fronts/$1/prs.tsv"
}

cmd_wait() {
  [ $# -eq 1 ] || usage
  local front=$1 d="$fronts/$1" me=${CLAUDE_CODE_SESSION_ID:-$$} snap seen new news i=0 end quiet="^$"
  need_front "$front"
  only_coord "$front"
  [ -n "$errf" ] || errf=$(mktemp)
  snap="$d/.wait-$me" seen="$d/.seen-$me"
  if [ -f "$snap.pid" ] && pid_runs "$snap.pid"; then echo "wait: one runs already"; return 0; fi
  pid_mark "$snap.pid"
  wait_pid="$snap.pid"
  touch "$seen"
  [ -f "$snap" ] || { : > "$snap"; quiet='^(tab|cloud) '; }
  end=$(($(date +%s) + ${FLOW_FRONT_WAIT_MAX:-28800}))
  while :; do
    new=$(wait_state "$front" "$snap" "$((i % 5 == 0 ? 1 : 0))" "$seen") || new=$(cat "$snap")
    write_line "$front"
    news=$(awk 'FILENAME == ARGV[1] { old[$0]; next } NF && !($0 in old)' "$snap" - <<<"$new" | grep -vE $'^pr [^\t]*\t(runs|unread) ' | grep -vE "$quiet" || true)
    quiet="^$"
    printf '%s\n' "$new" > "$snap.tmp"
    mv "$snap.tmp" "$snap"
    if [ -n "$news" ]; then
      sed -n 's/^mail \([0-9]*\).*/\1/p' <<<"$news" >> "$seen"
      printf 'news:\n%s\n' "$news"
      break
    fi
    [ "$(date +%s)" -lt "$end" ] || { echo "no news in $((${FLOW_FRONT_WAIT_MAX:-28800} / 3600)) h"; break; }
    i=$((i + 1))
    sleep "${FLOW_FRONT_WAIT_SLEEP:-60}"
  done
}

report_state() {
  local front=$1 unit=$2 kind=$3 text=$4 pr stage
  case "$(uget "$front" "$unit" state)" in merged | closed) return 0 ;; esac
  pr=$(grep -oE 'https://[^/ ]+/[^/ ]+/[^/ ]+/pull/[0-9]+' <<<"$text" | head -1 || true)
  stage=$(uget "$front" "$unit" stage)
  stage=${stage#sin-flow:}
  [ -z "$pr" ] || [ "$stage" != exec ] || uset "$front" "$unit" pr "$pr"
  ! awk -F'\t' -v u="$unit" 'NR > 1 && $3 == u && $4 == "next" && $9 == "open" { f = 1 } END { exit !f }' "$fronts/$front/mail.tsv" || return 0
  if [[ $text =~ ^merged\ [0-9a-f]{7,40} ]]; then uset "$front" "$unit" state merged
  elif [ "$stage" = exec ] && { [ -n "$pr" ] || { [ "$kind" = "done" ] && [ "$(uget "$front" "$unit" pr)" != - ]; }; }; then uset "$front" "$unit" state pr
  elif [ "$kind" = "done" ]; then uset "$front" "$unit" state "done"; fi
}

cmd_next() {
  [ $# -eq 2 ] || usage
  local front=$1 n=$2 unit text report stage target extra level cwd name now_cwd key gone=0
  need_front "$front"
  only_coord "$front"
  [ "$(tget "$front" mail.tsv "$n" kind)" = next ] || die 1 "mail row $n is no next row"
  [ "$(tget "$front" mail.tsv "$n" state)" = open ] || die 1 "mail row $n is handled already"
  unit=$(tget "$front" mail.tsv "$n" unit)
  report=$(awk -F'\t' -v u="$unit" -v n="$n" 'NR > 1 && $3 == u && ($4 == "done" || $4 == "blocked") && ($9 == "open" || $1 + 0 > n + 0) { r = $1 } END { print r }' "$fronts/$front/mail.tsv")
  if [ -z "$report" ] && [ "$(uget "$front" "$unit" handle)" != - ]; then
    agent_seen "$(uget "$front" "$unit" handle)" || gone=$?
    [ "$gone" = 1 ] || waits "the report of $unit"
  fi
  text=$(tget "$front" mail.tsv "$n" text)
  IFS=$'\037' read -r stage target extra level cwd name <<<"${text//\\t/$'\037'}"
  [ -d "$cwd" ] || die 1 "no folder $cwd"
  now_cwd=$(uget "$front" "$unit" cwd)
  if ! unit_worktree "$cwd" >/dev/null && unit_worktree "$now_cwd" >/dev/null; then cwd=$now_cwd; fi
  cmd_close "$front" "$unit" --stop
  uset "$front" "$unit" stage "$stage" target "$target" extra "$extra" level "$level" cwd "$cwd" handle - dispatch - task - state planned
  tsv_set "$front" mail.tsv "$n" state answered
  [ -z "$report" ] || tsv_set "$front" mail.tsv "$report" state answered
  key=$(uget "$front" "$unit" key)
  case "$key:$(place_of "$front" "$unit" why)" in -:* | *:set\ *) ;; *) place_unit "$front" "$unit" "$key" "$stage" "$target" ;; esac
  "$bin/sin-flow-front" open "$front" "$unit"
}
