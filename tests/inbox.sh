#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$scratch"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

export FLOW_LEARNING_DIR="$scratch/learning"
mkdir -p "$FLOW_LEARNING_DIR"
inbox="$FLOW_LEARNING_DIR/inbox.md"
cat > "$inbox" <<'EOF'
| # | date | stage | idea | source | status |
|---|---|---|---|---|---|
| 7 | 2026-01-01 | exec | open | gate failed | profile |
| 8 | 2026-01-01 | open | plan | probe denied | rule |
| 9 | 2026-01-01 | ingest | seed fence | exits.md | open |
| 10 | 2026-01-01 | review | done twice | x | declined 2026-01-02 |
EOF
printf '| 12 | 2025-12-01 | exec | old | x | applied |\n' > "$FLOW_LEARNING_DIR/inbox-archive.md"

out=$("$root/bin/sin-flow-inbox" add qa $'gh failed | exit 1\nretried' 'bin/x:3')
[ "$out" = "inbox #13" ] || fail "case 1: the number follows the highest in inbox and archive: $out"
[ "$(tail -1 "$inbox")" = "| 13 | $(date +%F) | qa | gh failed / exit 1 retried | bin/x:3 | open |" ] || fail "case 2: one row in the header order: $(tail -1 "$inbox")"
"$root/bin/sin-flow-inbox" add exec 'no source' >/dev/null
[ "$(tail -1 "$inbox" | cut -d'|' -f6)" = " - " ] || fail "case 3: no source gives -"

open=$("$root/bin/sin-flow-inbox" open)
[ "$(cut -f1,2 <<<"$open" | tr '\t\n' ': ')" = "7:exec 8:plan 9:ingest 13:qa 14:exec " ] || fail "case 4: each open row with its stage, in every legacy order: $open"
[ "$(awk -F'\t' '$1 == 8 { print $3 }' <<<"$open")" = "probe denied | rule" ] || fail "case 5: the text holds no stage and no status"
[ "$("$root/bin/sin-flow-inbox" open exec | cut -f1 | tr '\n' ' ')" = "7 14 " ] || fail "case 6: open <stage> filters"

for i in 1 2 3 4 5; do "$root/bin/sin-flow-inbox" add sync "row $i" >/dev/null & done
wait
[ "$(grep -cE '^\| (15|16|17|18|19) \|' "$inbox")" = 5 ] || fail "case 7: five writers at once get five numbers"
[ ! -d "$FLOW_LEARNING_DIR/.inbox.lock" ] || fail "case 8: the lock is gone"

rc=0; "$root/bin/sin-flow-inbox" add exec >/dev/null 2>&1 || rc=$?
[ "$rc" = 2 ] || fail "case 9: a row with no text is refused"

mkdir "$FLOW_LEARNING_DIR/.inbox.lock"
rc=0; "$root/bin/sin-flow-inbox" add exec 'while held' >/dev/null 2>&1 || rc=$?
rmdir "$FLOW_LEARNING_DIR/.inbox.lock"
[ "$rc" = 1 ] && ! grep -q 'while held' "$inbox" || fail "case 10: a held lock writes nothing"

export CLAUDE_CONFIG_DIR="$scratch/config" CLAUDE_CODE_SESSION_ID=aaaaaaaa-1111-4222-8333-444444444444
export FLOW_RUNS_LOG="$scratch/runs.tsv"
logs="$CLAUDE_CONFIG_DIR/projects/-work-app"
mkdir -p "$logs"
log="$logs/$CLAUDE_CODE_SESSION_ID.jsonl"
png=iVBORw0KGgo=
line() { jq -nc --arg t "2026-02-01T$1.123Z" --arg u "u-$1" "$2" --arg x "${3:-}" >> "$log"; }
agent() { line "$1" '{type: "assistant", timestamp: $t, uuid: $u, message: {role: "assistant", content: [{type: "text", text: $x}]}}' "$2"; }
tool() { line "$1" '{type: "assistant", timestamp: $t, uuid: $u, message: {role: "assistant", content: [{type: "tool_use", name: "Bash", input: {command: "ls"}}]}}'; line "$1" '{type: "user", timestamp: $t, uuid: ($u + "r"), message: {role: "user", content: [{type: "tool_result", tool_use_id: "x", content: "human words in a result"}]}}'; }
typed() { line "$1" '{type: "user", timestamp: $t, uuid: $u, isSidechain: false, origin: {kind: "human"}, promptSource: "typed", message: {role: "user", content: $x}}' "$2"; }
working() { line "$1" '{type: "attachment", timestamp: $t, uuid: $u, attachment: {type: "queued_command", commandMode: "prompt", humanTurn: true, origin: {kind: "human"}, prompt: $x}}' "$2"; }
notice() { line "$1" '{type: "attachment", timestamp: $t, uuid: $u, attachment: {type: "queued_command", commandMode: "task-notification", origin: {kind: "task-notification"}, prompt: "<task-notification>agent done</task-notification>"}}'; }
peer() { line "$1" '{type: "user", isMeta: true, timestamp: $t, uuid: $u, origin: {kind: "peer"}, promptSource: "system", message: {role: "user", content: "Another Claude session sent a message: hurry"}}'; }
scheduled() { line "$1" '{type: "user", isMeta: true, timestamp: $t, uuid: $u, promptSource: "system", message: {role: "user", content: "Scheduled check: read the mail"}}'; }
mail() { typed "$1" $'\nYou have 1 orchestration message. Run `orca orchestration check --terminal term_1`.'; }
picture() { jq -nc --arg t "2026-02-01T$1.123Z" --arg u "u-$1" --arg x "$2" --arg d "$png" '{type: "user", timestamp: $t, uuid: $u, origin: {kind: "human"}, promptSource: "typed", imagePasteIds: [1], message: {role: "user", content: [{type: "text", text: $x}, {type: "image", source: {type: "base64", media_type: "image/png", data: $d}}]}}' >> "$log"; }
last() { "$root/skills/learning/scripts/owner-said.sh" "$log" | tail -1 | jq -r .text; }
own="$FLOW_LEARNING_DIR/owner-inbox.md"
state() { "$root/bin/sin-flow-inbox" pains | awk -F'\t' -v id="$1" '$1 == id { print $5 }'; }

typed 08:00:00 '<command-message>sin-flow:exec</command-message><command-name>/sin-flow:exec</command-name><command-args>/work/plan.md</command-args>'
rc=0; "$root/bin/sin-flow-inbox" owner exec tabs-stay >/dev/null 2>&1 || rc=$?
[ "$rc" = 1 ] && [ ! -f "$own" ] || fail "case 11: the command that opened the tab is no word of the user"

agent 09:00:00 'The set is merged.'
typed 09:01:00 $'the tabs | stay open\n\n  again,  "third" time'
notice 09:01:05; peer 09:01:06; scheduled 09:01:07; mail 09:01:08; tool 09:01:09
typed 09:01:10 'Please carry out this task from my Orca coordinator: build'
[ "$(last)" = $'the tabs | stay open\n\n  again,  "third" time' ] || fail "case 12: only his message counts: $(last)"
out=$("$root/bin/sin-flow-inbox" owner coordinator 'Tabs stay')
[ "$(tail -1 <<<"$out")" = "chat: written down as O-1" ] || fail "case 13: the first call makes the file and one line for the chat: $out"
grep -qF '| O-1 | tabs-stay | complaint | 2026-02-01 | coordinator | [aaaaaaaa 2026-02-01 09:01:00] "the tabs &#124; stay open<br><br>  again,  "third" time" | [02-01 09:01] the agent said before: The set is merged. | - | open |' "$own" || fail "case 14: word for word, with the time and the agent message before: $(tail -1 "$own")"
"$root/bin/sin-flow-inbox" owner coordinator tabs-stay | tail -1 | grep -q 'already written down as O-1' || fail "case 15: a second call for one message"
[ "$(grep -o '09:01:00\]' "$own" | wc -l | tr -d ' ')" = 1 ] || fail "case 15: the words are there one time"

agent 10:00:00 'I start now.'
working 10:01:00 'one more change'
tool 10:01:05
working 10:01:30 'choose the account yourself'
agent 10:02:00 'Noted.'
tool 10:02:10
out=$("$root/bin/sin-flow-inbox" owner coordinator pick-account --order)
grep -q '| O-2 | pick-account | order |.*"one more change"<br>\[aaaaaaaa 2026-02-01 10:01:30\] "choose the account yourself"' "$own" || fail "case 16: messages while the agent worked, with no agent text between them: $(tail -1 "$own")"
grep -q '^other pains: O-1 tabs-stay$' <<<"$out" || fail "case 17: a new pain shows the others: $out"

picture 11:00:00 '[Image #1] what is this'
"$root/bin/sin-flow-inbox" owner exec empty-folder >/dev/null
shot="$FLOW_LEARNING_DIR/owner-images/aaaaaaaa-20260201110000-1.png"
grep -qF "\"[Image #1] what is this\" image: $shot" "$own" || fail "case 18: the image path stays with the words"
[ "$(base64 < "$shot")" = "$png" ] || fail "case 18: the image is a copy"

typed 11:30:00 "<pasted_content id=\"a1\">"$'\n'"$(printf 'x%.0s' $(seq 1 400))"$'\n'"</pasted_content id=\"a1\"> not again"
[ "$(last | sed 's/xx*/X/')" = '[pasted: X …+100] not again' ] || fail "case 19: a long paste is cut, his words are not: $(last)"
typed 11:31:00 '<command-name>/sin-flow:qa</command-name><command-args>why again</command-args>'
[ "$(last)" = '/sin-flow:qa why again' ] || fail "case 20: a later command with his words"
typed 11:32:00 $'half\nYou have 2 orchestration messages. Run `orca orchestration check --terminal term_1`.'
[ "$(last)" = half ] || fail "case 21: a notice behind his words is cut"

"$root/bin/sin-flow-inbox" tried O-1 'PR 7 | closes tabs, #12' >/dev/null
[ "$(state O-1)" = "tried $(date -u +%F)" ] || fail "case 22: tried: $(state O-1)"
typed 11:40:00 'old words'
"$root/bin/sin-flow-inbox" owner coordinator tabs-stay >/dev/null
[ "$(state O-1)" = "tried $(date -u +%F)" ] || fail "case 23: words from before the repair are no return"
sed -i.bak -E "s/tried $(date -u +%F) [0-9:]{8}/tried 2026-01-20 10:00:00/; s/tried $(date -u +%F)/tried 2026-01-20/" "$own"
typed 12:00:00 'tabs are open again'
out=$("$root/bin/sin-flow-inbox" owner coordinator tabs-stay)
[ "$(state O-1)" = "returned 1" ] || fail "case 24: a return opens the row: $(state O-1)"
grep -q 'PR 7 / closes tabs' <<<"$out" || fail "case 25: the last repair is shown"
grep -q '^| 12 | 2025-12-01 | exec | old' <<<"$out" || fail "case 26: an older row is shown from the archive: $out"
[ "$(tail -1 <<<"$out")" = "chat: written down as O-1, this pain came back, time 1" ] || fail "case 27: $(tail -1 <<<"$out")"

typed 12:10:00 'windows do not close'
"$root/bin/sin-flow-inbox" owner qa windows-stay >/dev/null
"$root/bin/sin-flow-inbox" tried O-1 'PR 8' >/dev/null
[ "$(state O-1)" = "tried $(date -u +%F), returned 1" ] || fail "case 28: the count stays: $(state O-1)"
sed -i.bak -E "s/tried $(date -u +%F) [0-9:]{8}/tried 2026-01-21 10:00:00/; s/tried $(date -u +%F)/tried 2026-01-21/" "$own"
"$root/bin/sin-flow-inbox" same O-4 O-1 >/dev/null
[ "$(state O-1)" = "returned 2" ] && [ "$(state O-4)" = "joined O-1" ] || fail "case 29: the same pain under another name is a return: $(state O-1)"
grep -q '^| O-1 .*windows do not close' "$own" || fail "case 29: its words move"

[ "$(grep -c 'windows do not close' "$own")" = 1 ] || fail "case 29: its words are in one row"
rc=0; "$root/bin/sin-flow-inbox" same O-1 O-4 >/dev/null 2>&1 || rc=$?
[ "$rc" = 1 ] || fail "case 34: a joined row and its target are one row"
typed 12:15:00 'a window is still there'
"$root/bin/sin-flow-inbox" owner qa windows-stay | tail -1 | grep -q 'written down as O-1' || fail "case 35: the joined name leads to its row"
"$root/bin/sin-flow-inbox" owner exec by-hand --from aaaaaaaa '02-01 10:01' >/dev/null
grep -q '^| O-5 .*one more change.*choose the account yourself' "$own" || fail "case 30: a message is found by its minute"
rc=0; "$root/bin/sin-flow-inbox" owner exec by-hand --from aaaaaaaa '02-01 03:00' >/dev/null 2>&1 || rc=$?
[ "$rc" = 1 ] || fail "case 31: no message at that minute"
typed 12:20:00 'drop it, I do not need it'
"$root/bin/sin-flow-inbox" decline O-5 >/dev/null
[ "$(state O-5)" = "closed $(date -u +%F), declined" ] && grep -q 'O-5 .*declined .*"drop it, I do not need it"' "$own" || fail "case 32: his own words decline a row"
rc=0; "$root/bin/sin-flow-inbox" tried O-99 x >/dev/null 2>&1 || rc=$?
[ "$rc" = 1 ] || fail "case 33: a row that does not exist"

echo "ok: 35 cases"
