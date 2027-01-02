coord_home() {
  local h
  h=$(pref coordinator_home)
  case "$h" in "~/"*) h="$HOME/${h#\~/}" ;; esac
  printf '%s' "$h"
}
need_home() { [[ $1 = /* && -d $1 ]] || die 2 "the option coordinator_home names no folder: $1"; }
at_home() {
  local real
  real=$(cd "$1" 2>/dev/null && pwd -P) || return 1
  [ "$(cd "$(start_folder)" && pwd -P)" = "$real" ]
}
start_folder() {
  local shown=${ORCA_WORKTREE_ID:-}
  shown=${shown#*::}
  shown=${shown%%::*}
  if [[ $shown = /* && -d $shown ]]; then echo "$shown"; else git rev-parse --show-toplevel 2>/dev/null || pwd; fi
}
of_origin() {
  local origin key
  origin=$(cat "$fronts/$1/origin" 2>/dev/null || true)
  key=$([ ! -d "$origin" ] || "$prof" key "$origin" 2>/dev/null || true)
  [ -n "$key" ] || return 0
  case "$2" in
    label) "$prof" "$key" get coordinator.label 2>/dev/null || echo "$key" ;;
    *) "$prof" "$key" get "coordinator.$2" 2>/dev/null || true ;;
  esac
}

open_coordinator() {
  local front=$1 cwd=$2 prompt=$3 want=${4:-} grid label rc=0
  grid=$("$prof" model coordinator "*" "$PWD") || die 2 "no model for the coordinator: $grid"
  read -r model effort <<<"$grid"
  [ -z "$want" ] || effort=$want
  label=$(of_origin "$front" label)
  local name="coordinator-$front"
  [ -z "$(coord_home)" ] || name="${label:+$label }$front"
  local hargs=(--cwd "$cwd" --name "$name" --model "$model")
  case "${effort:--}" in - | "") ;; *) hargs+=(--effort "$effort") ;; esac
  hargs+=(--prompt "$prompt")
  if [ -n "${5:-}" ]; then export FLOW_CONFIG_DIR="$5"; else pin_account "$front"; fi
  out=$(FLOW_WORKSPACE=$(of_origin "$front" workspace) sin-flow-handoff "${hargs[@]}" 2>&1) || rc=$?
  printf '%s\n' "$out"
  [ "$rc" -eq 0 ] || exit 4
}

cmd_home() {
  [ $# -eq 1 ] || usage
  local front=$1 home model effort out
  valid "$front"
  home=$(coord_home)
  if [ -z "$home" ] || [ "$(pref handoff)" = same-session ] || at_home "$home"; then echo "home: here"; return 0; fi
  need_home "$home"
  [ ! -e "$fronts/$front/coordinator" ] || die 1 "the front $front exists: its coordinator opens the next tab with successor"
  mkdir -p "$fronts/$front"
  start_folder > "$fronts/$front/origin"
  open_coordinator "$front" "$home" "/sin-flow:coordinator $front"
  if grep -q '^opened:' <<<"$out"; then echo "home: opened $home"; else echo "home: no tab yet"; fi
}

cmd_start() {
  local front=${1:-} takeover=0 run old home handle="${ORCA_TERMINAL_HANDLE:--}" d
  [ -n "$front" ] || usage
  shift
  [ "${1:-}" != --takeover ] || takeover=1
  valid "$front"
  d="$fronts/$front"
  if [ "$takeover" = 1 ]; then
    [ -f "$d/coordinator" ] || die 1 "no front $front"
    IFS=$'\t' read -r run old _ < "$d/coordinator"
    run_orca orchestration run-use --id "$run" || die 4 "run-use failed: $(orca_msg)"
    printf '%s\t%s\t%s\n' "$run" "$handle" "$(now)" > "$d/coordinator.tmp.$$"
    mv "$d/coordinator.tmp.$$" "$d/coordinator"
    add_log "$front" coordinator "takeover: the Run $run is bound to $handle"
    echo "takeover: $front run $run handle $handle"
    case "${old:--}" in - | "$handle") ;; *) echo "previous: $old" ;; esac
    rights "$front"
    return 0
  fi
  [ ! -e "$d/coordinator" ] || die 1 "the front $front exists"
  run_orca orchestration run-create --environment local --objective "front $front" || die 4 "run-create failed: $(orca_msg)"
  run=$(orca_field .result.runId)
  [ -n "$run" ] || die 4 "run-create gave no .result.runId"
  mkdir -p "$d/briefs"
  home=$(coord_home)
  [ -f "$d/origin" ] || { [ -n "$home" ] && at_home "$home"; } || start_folder > "$d/origin"
  printf '%s\t%s\t%s\n' "$run" "$handle" "$(now)" > "$d/coordinator"
  printf '%s\n' "$units_header" > "$d/units.tsv"
  printf '%s\n' "$mail_header" > "$d/mail.tsv"
  printf '%s\n' "$log_header" > "$d/log.tsv"
  printf '# Front %s\n\n## Card\n\n## Goal\n\n## Decisions\n\n## Split\n\n## Owner questions\n\n## Hand-over\n' "$front" > "$d/front.md"
  echo "front $front: run $run"
  rights "$front" "$@"
}

account_folder() {
  local dir="$HOME/.claude-$1"
  [ "$1" != main ] || dir="$HOME/.claude"
  [ -d "$dir" ] || die 1 "no account folder $dir"
  printf '%s' "$dir"
}

cmd_account() {
  [ $# -ge 1 ] && [ $# -le 2 ] || usage
  local front=$1 name=${2:-} pin dir
  need_front "$front"
  pin="$fronts/$front/account"
  if [ -n "$name" ]; then
    only_coord "$front"
    if [ "$name" = - ]; then
      rm -f "$pin"
    else
      dir=$(account_folder "$name") || exit 1
      printf '%s\n' "$dir" > "$pin"
    fi
    add_log "$front" coordinator "account: $name"
  fi
  if [ -f "$pin" ]; then echo "account: $(account_name "$(cat "$pin")")"; else echo "account: not set, each new tab takes the account that sin-flow-account pick names"; fi
}

cmd_successor() {
  [ $# -ge 1 ] && [ $# -le 3 ] || usage
  local front=$1 cwd model effort out one name="" dir="" want=""
  shift
  need_front "$front"
  only_coord "$front"
  for one in "$@"; do
    case "$one" in
      low | medium | high | xhigh | max) want=$one ;;
      *) [ -z "$name" ] || usage; name=$one ;;
    esac
  done
  [ -z "$name" ] || dir=$(account_folder "$name") || exit 1
  [ -n "$want" ] || case "${CLAUDE_EFFORT:-}" in low | medium | high | xhigh | max) want=$CLAUDE_EFFORT ;; esac
  cwd=$(coord_home)
  if [ -n "$cwd" ]; then
    need_home "$cwd"
    [ -f "$fronts/$front/origin" ] || at_home "$cwd" || start_folder > "$fronts/$front/origin"
  else
    cwd=$(cat "$fronts/$front/origin" 2>/dev/null || true)
    [ -d "$cwd" ] || cwd=$PWD
  fi
  open_coordinator "$front" "$cwd" "/sin-flow:coordinator $front continue:" "$want" "$dir"
  [ -z "$name" ] || echo "account: $name, for the coordinator only"
  add_log "$front" coordinator "successor: $model, effort ${effort:--}${name:+, account $name}"
}
