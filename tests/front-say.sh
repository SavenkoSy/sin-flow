#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-lib.sh"

options '{"coordinator":"on","front_max_live":0}'
runrun
mk fs
talk="$scratch/talk.jsonl"
news() { jq -cn '{type: "user", origin: {kind: "task-notification"}, message: {content: "<task-notification>\n<task-id>b1</task-id>"}}' > "$talk"; }
mail_news() { jq -cn '{type: "user", origin: {kind: "human"}, message: {content: "\nYou have 1 orchestration message. Run `orca orchestration check`"}}' > "$talk"; }
owner() { jq -cn --arg t "$1" '{type: "user", origin: {kind: "human"}, message: {content: $t}}' > "$talk"; }
tool() { jq -cn '{type: "user", message: {content: [{type: "tool_result", content: "ok"}]}}, {type: "user", isSidechain: true, message: {content: "a task of a subagent"}}, {type: "user", isMeta: true, message: {content: "a skill"}}' >> "$talk"; }
queued() { jq -cn --arg t "$1" '{type: "attachment", attachment: {type: "queued_command", commandMode: "prompt", origin: {kind: "human"}, prompt: $t}}' >> "$talk"; }
stop() {
  rc=0
  jq -cn --arg m "$1" --arg t "$talk" --argjson more "${2:-"{}"}" '{session_id: "s1", hook_event_name: "Stop", stop_hook_active: false, transcript_path: $t, last_assistant_message: $m} + $more' > "$scratch/input"
  out=$(ORCA_TERMINAL_HANDLE="${3:-term_coord}" CLAUDE_PLUGIN_ROOT="$root" /bin/bash "$root/hooks/scripts/front-say.sh" 2>&1 < "$scratch/input") || rc=$?
}
quiet() { eq "$1: exit 0" "$rc" 0; eq "$1: no text" "$out" ""; }
goes_on() { eq "$1: exit 0" "$rc" 0; eq "$1: the turn goes on" "$(jq -r .decision <<<"$out")" block; has "$1: the reason" "$(jq -r .reason <<<"$out")" "$2"; }

news
tool
stop "The list is ready. Do we release it today?"
goes_on "case 1: a question with no row after news" "ends in a question to the owner that has no row"
has "case 1: the command with the front" "$(jq -r .reason <<<"$out")" 'sin-flow-front question fs <unit|-> [<n>]'
stop '**Do we release it today?**'
goes_on "case 1: a question in bold" "has no row"
mail_news
stop "Do we release it today?"
goes_on "case 1: Orca mail is news" "has no row"
case_done

stop "Do we release it today?" '{"stop_hook_active": true}'
quiet "case 2: one continuation in a turn"
stop "Do we release it today?" '{"agent_id": "a1"}'
quiet "case 2: a subagent"
stop "Do we release it today?" '{}' term_other
quiet "case 2: a tab that coordinates nothing"
options '{"front_max_live":0}'
stop "Do we release it today?"
quiet "case 2: the option is off"
options '{"coordinator":"on","front_max_live":0}'
stop "The list is out. Nothing waits for you."
quiet "case 2: a message with no question"
stop "$(printf 'The command:\n```\ncurl x?\n```\nIt ran.')"
quiet "case 2: a question mark in code"
case_done

owner "What is the state?"
tool
stop "Two homes are out. Do we go on?"
quiet "case 3: a talk with the owner"
news
queued "and what about the map?"
stop "The map is next. Is that good?"
quiet "case 3: the owner wrote in the turn"
news
queued "You have 1 orchestration message. Run it"
stop "The map is next. Is that good?"
goes_on "case 3: mail in the turn is still news" "has no row"
rm "$talk"
stop "Is that good?"
quiet "case 3: no transcript"
case_done

news
co question fs - "Release of the list" --about "A buyer waits 4 seconds for the list." --decide "Does it go out today?" --option "Today: faster now" --option "Monday: a calm weekend" --pick "Today, no risk" --checked "stage, 400 searches, 0 empty" > "$scratch/block"
stop "$(sed 1,3d "$scratch/block")"
quiet "case 4: the printed block"
stop "$(printf '**release of the list**\n\nToday or Monday?')"
quiet "case 4: a question with its row"
mk fs-two
since() {
  printf '%s\t%s\n' "$(cut -f1,2 "$FLOW_HOME/fronts/fs/coordinator")" "$1" > "$scratch/bound"
  cp "$scratch/bound" "$FLOW_HOME/fronts/fs/coordinator"
}
since 2026-01-01T00:00:00Z
co question fs-two - "Name of the page" --about "The page is ready." --decide "Which name?" --option "Homes: warm" --option "Houses: exact" --pick "Homes, warm" --checked "stage, 3 pages, 0 with Houses" >/dev/null
stop "Name of the page: Homes or Houses?"
quiet "case 4: a row of another front of this tab"
co answer fs q1 owner "today" >/dev/null
stop "$(printf '**release of the list**\n\nToday or Monday?')"
goes_on "case 4: an answered question has no open row" "has no row"
has "case 4: the newest front of this tab" "$(jq -r .reason <<<"$out")" "sin-flow-front question fs-two <unit|->"
since 2999-01-01T00:00:00Z
stop "Do we release it today?"
has "case 4: the order of the names does not count" "$(jq -r .reason <<<"$out")" "sin-flow-front question fs <unit|->"
case_done

news
CLAUDE_CODE_REMOTE=true stop "Do we release it today?"
quiet "case 6: a cloud session"
jq -cn '[range(1500)] | map("x" * 1000) | .[] | {type: "user", message: {content: [{type: "tool_result", content: .}]}}' >> "$talk"
[ "$(wc -c < "$talk")" -gt 1500000 ] || fail "case 6: the turn is short"
stop "Do we release it today?"
goes_on "case 6: a long turn" "has no row"
jq -e '[.hooks.Stop[].hooks[].command | select(contains("/hooks/scripts/front-say.sh"))] | length == 1' "$root/hooks/hooks.json" >/dev/null || fail "case 6: the manifest has no front-say.sh"
case_done

owner "ok"
stop "Your part is the plan of the daily data: «P ок» or a number."
goes_on "case 5: a reply code" "a code that only you know: P ок"
stop "P-5 and P-11 wait for your word."
goes_on "case 5: codes" "a code that only you know: P-11, P-5"
lacks "case 5: no word about a row" "$(jq -r .reason <<<"$out")" "has no row"
owner "what is P-5?"
stop "P-5 is the daily import."
quiet "case 5: a code that the owner wrote"
owner "ok"
stop "COVID-19, GH-12 and https://example.test/P-5 and T-12.md are names."
quiet "case 5: names that are no codes"
case_done

echo "front-say: $cases cases ok"
