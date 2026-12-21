#!/bin/bash
set -u
input=$(cat)
sid=$(jq -r '.session_id // empty' <<<"$input")
tp=$(jq -r '.transcript_path // empty' <<<"$input")
[ -n "$sid" ] || exit 0
source "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/stage.sh"
stage_line=$(flow_stage "$sid" "$tp")
[ "${stage_line%% *}" = exec ] || exit 0

pref() { "${CLAUDE_PLUGIN_ROOT}/bin/sin-flow-profile" user "$1" 2>/dev/null; }

runs=$(pref learning_runs)
runs=${runs%%.*}
case "$runs" in '' | 0 | *[!0-9]*) exit 0 ;; esac
inbox_max=$(pref learning_inbox)
inbox_max=${inbox_max%%.*}
case "$inbox_max" in '' | *[!0-9]*) inbox_max=0 ;; esac
log="${FLOW_RUNS_LOG:-$HOME/.claude/sin-flow/runs.tsv}"
covered=$("${CLAUDE_PLUGIN_ROOT}"/skills/learning/scripts/covered-sids.sh)
count=$(awk -F'\t' 'NR>1 && $3=="exec" && $16 ~ /^(sin-flow:|flow-)/ {print $5}' "$log" 2>/dev/null | cut -c1-8 | grep -vxF -f <(printf '%s\n' "$covered") | wc -l | tr -d ' ')
grep -q "	$sid	" "$log" 2>/dev/null || count=$((count + 1))
learning=$("${CLAUDE_PLUGIN_ROOT}"/skills/learning/scripts/learning-dir.sh)
open=0
[ "$inbox_max" -gt 0 ] && open=$(grep -cE '^\| *[0-9]+ *\|.*\| *open *\|' "$learning/inbox.md" 2>/dev/null)
[ "$count" -ge "$runs" ] || { [ "$inbox_max" -gt 0 ] && [ "${open:-0}" -ge "$inbox_max" ]; } || exit 0
days=$(pref learning_days)
days=${days%%.*}
case "$days" in '' | *[!0-9]*) days=0 ;; esac
[ "$days" -gt 0 ] && [ -n "$(find "$learning/ledger.md" -mtime -"$days" 2>/dev/null)" ] && exit 0

launched="$HOME/.claude/state/learning-launched-flow"
[ -n "$(find "$launched" -mmin +1440 2>/dev/null)" ] && rm -f "$launched"
[ -e "$launched" ] && ! [ "$learning/ledger.md" -nt "$launched" ] && exit 0
ps -axo command | grep -qE -- "-n (flow-)?learning" && exit 0
for f in "$HOME"/.claude/state/sessions/*.flow-stage; do
  [ -f "$f" ] || continue
  [ "$(cut -d' ' -f1 "$f")" = learning ] || continue
  [ -n "$(find "${f%.flow-stage}.json" -mmin -15 2>/dev/null)" ] && exit 0
done

cwd=$(pref learning_cwd)
case "$cwd" in
  '') cwd=$learning ;;
  "~"/*) cwd="$HOME/${cwd#\~/}" ;;
esac
mkdir -p "$learning"
target="$cwd/CLAUDE.md"
if [ ! -f "$target" ]; then
  target="$learning/ledger.md"
  [ -f "$target" ] || : > "$target"
fi
mkdir -p "$(dirname "$launched")"
touch "$launched"
printf '%s\t%s\t%s undigested, %s open inbox rows\tlaunching\n' "$(date -u +%FT%TZ)" "$sid" "$count" "$open" >> "$learning/launch.log"
(
  out=$(env -u FLOW_FRONT -u FLOW_UNIT -u FLOW_FRONT_STAGE "${CLAUDE_PLUGIN_ROOT}/bin/sin-flow-handoff" --cwd "$cwd" --name learning sin-flow:learning "$target" all 2>&1)
  rc=$?
  [ "$rc" -eq 0 ] || rm -f "$launched"
  printf '%s\t%s\trc=%s\t%s\n' "$(date -u +%FT%TZ)" "$sid" "$rc" "$(printf '%s' "$out" | tr -s '\t\n' '  ')" >> "$learning/launch.log"
) </dev/null >/dev/null 2>&1 &
disown 2>/dev/null || true
exit 0
