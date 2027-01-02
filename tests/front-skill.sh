#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { cases=$((cases + 1)); }
has() { grep -qF -- "$2" "$1" && ok || fail "$1 misses [$2]"; }

line='**Under a coordinator.** The brief of this session names a front and a unit → read `${CLAUDE_PLUGIN_ROOT}/skills/coordinator/reference/worker.md` first and follow it. In each other session, skip this line.'
for s in ingest plan exec review qa; do
  f="$root/skills/$s/SKILL.md"
  n=$(grep -cxF -- "$line" "$f" || true)
  [ "$n" = 1 ] && ok || fail "$s holds the worker line $n times"
  cloud=$(grep -n '^\*\*Cloud session\.\*\*' "$f" | cut -d: -f1)
  at=$(grep -nxF -- "$line" "$f" | cut -d: -f1)
  [ "$at" = "$((cloud + 3))" ] && [ -z "$(sed -n "$((cloud + 2))p" "$f")" ] && ok || fail "$s: the worker line is not after the cloud line and one empty line"
done

skill="$root/skills/coordinator/SKILL.md"
worker="$root/skills/coordinator/reference/worker.md"

grep -qx 'name: coordinator' "$skill" && ok || fail "the skill name"
grep -q '^description: ' "$skill" && ok || fail "the skill description"
grep -qxF 'argument-hint: "<front> [adopt | continue:]"' "$skill" && ok || fail "the skill argument-hint"
has "$skill" 'The grid role of this session is `coordinator`'
has "$skill" '`qa`'

[ -f "$worker" ] && ok || fail "no worker.md"
has "$worker" 'sin-flow-front ask'
has "$worker" 'sin-flow-front report'
has "$skill" 'A question with no such line is always the owner'"'"'s.'
has "$skill" 'Answer it with a yes only when a line of `## Decisions` names the same change.'
has "$skill" 'quote that line in the answer'
has "$skill" 'A line that you wrote yourself is not his word'
has "$worker" 'only when it quotes a line of `## Decisions`'
has "$worker" 'An answer with no quoted line is no yes for such a change.'

section() { awk -v h="## $1." 'index($0, h) == 1 { f = 1; next } /^## / { f = 0 } f' "$skill"; }
at() { grep -nF -- "$2" <<<"$1" | head -1 | cut -d: -f1 || true; }
has_in() { case "$2" in *"$3"*) ok ;; *) fail "$1 misses [$3]" ;; esac; }
in_order() {
  local text=$1 last=0 now
  shift
  while [ $# -gt 0 ]; do
    now=$(at "$text" "$1")
    [ -n "$now" ] && [ "$now" -gt "$last" ] && ok || fail "[$1] is missing or not in its order"
    last=$now
    shift
  done
}

[ "$(wc -c < "$skill")" -lt 12000 ] && ok || fail "SKILL.md has 12000 bytes or more: a script does the work, the text names the command"

start=$(section 1)
for entry in '`continue:` in the arguments' 'The front exists and `continue:` is absent'; do
  has_in "the resume path goes to the wake steps" "$(grep -F -- "$entry" <<<"$start")" 'go to the wake steps of section 4'
done
questions=$(section 5)
has_in "a question goes out as the block of the command" "$questions" 'Send the owner that block as it is, one time.'
for part in about decide option pick checked open; do has_in "a question has parts" "$questions" "\`--$part\`"; grep -qF -- "--$part" "$root/bin/front-view.sh" && ok || fail "the question command has no --$part"; done
has_in "the read that can prove it wrong" "$questions" 'run the read that can prove it wrong'
has_in "a move of the coordinator alone" "$(section 10)" 'He names one for the coordinator → `sin-flow-front successor <front> <account> [<effort>]`.'

in_order "$start" 'fronts/<front>/request.md' 'sin-flow-front home <front>' 'Run `sin-flow-front start <front> <profile key>...`' 'Read the `CLAUDE.md` of that folder one time'
has_in "the opened home stops this session" "$start" '`home: opened` → tell the user in one line where the coordinator runs, and stop.'
has_in "the previous tab closes only when it is idle" "$start" 'When it shows that the tab is idle, run `orca terminal close --terminal <handle> --tab`.'

split=$(section 2)
in_order "$split" 'sin-flow-front add' 'can no check fail the wrong option' 'sin-flow-front card <front>' 'Wait for one go-ahead'
case "$split" in *'sin-flow-front merge'*) fail "section 2 runs a merge with nothing ready" ;; *) ok ;; esac
has_in "a pick is drawn" "$split" 'sin-flow-front pick <front> <name> "<question>" <file or URL>...'
has_in "a deadline does not skip a pick" "$split" 'A deadline does not skip it.'
has_in "each other case is no pick" "$split" 'In each other case you decide.'
has_in "the answer on a pick" "$questions" '`--took <number|none>` for a pick'
has_in "a reminder needs his yes" "$(section 7)" 'Only his yes sends it.'
has_in "a word to another front" "$(section 7)" 'sin-flow-front tell <front> <other front> "<text>"'
has_in "a ticket of a colleague" "$(section 4)" '`held:` → a colleague has the ticket: ask the owner.'
has_in "the card names each difference from his words" "$split" 'names each point where the plan is different from what the owner said'
has_in "a question changes no order" "$(section 3)" 'A question of the owner gets an answer and changes nothing in the order.'
has_in "his word needs a quote" "$(section 3)" 'need his quote and the time'

loop=$(section 4)
in_order "$loop" 'sin-flow-front inbox <front>' '3. Run `sin-flow-front open <front>`' '4. `wait` ended'
has_in "the state in four lines" "$loop" 'sin-flow-front status <front> --short'
case "$(cat "$skill")" in *'sleep 1200'*) fail "SKILL.md still starts a timer" ;; *) ok ;; esac

next_stage=$(section 6)
has_in "one command for the next stage" "$next_stage" 'sin-flow-front next <front> <n>` at once, also when a question of that unit is open'
case "$next_stage" in *'sin-flow-front answer'* | *'sin-flow-front set'*) fail "section 6 does by hand what the script does" ;; *) ok ;; esac
has "$worker" 'sin-flow-handoff <the arguments of the stage> && sin-flow-front report done "$(cat <file>)"'
has "$worker" 'sin-flow-front report done --task <id> --dispatch <id> "<the message>"'

merge_rules=$(section 7)
has_in "one merger" "$merge_rules" 'This session is the only one that merges for the front.'
has_in "the standing word" "$merge_rules" 'sin-flow-front word <front> repo <key> <branch> "<his words>"'
has_in "the word for one PR" "$merge_rules" 'sin-flow-front word <front> pr <unit> "<his words>"'
has_in "the word holds for one head and one base" "$merge_rules" 'His word holds for that PR at that head and that base.'
has_in "a red base has one way out" "$merge_rules" 'sin-flow-front merge <front> --repair <unit>'
has_in "a production base" "$merge_rules" 'For a production base, say that the merge releases to production.'
has_in "a red gate" "$merge_rules" 'run the gate again'
has "$worker" 'Exec calls no merge'
has "$worker" 'sin-flow-front report done "ready <PR url>"'
grep -qF 'merge.sh' "$worker" && fail "worker.md still merges" || ok

has "$worker" 'sin-flow-front ask "<fact> · no answer needed"'
has "$worker" 'sin-flow-front report note "<what it is>: <absolute path>"'
has_in "a refused call is told" "$(section 9)" 'Send it in no other form.'
has_in "no question about the account" "$(section 10)" 'Do not ask the owner for an account.'

team_loop="$root/skills/exec/reference/team-loop.md"
has "$team_loop" 'a `WAKE merged` takes this same path'
has "$team_loop" 'the `qa.check: manual` line of `reference/after-pr.md` § Solo step 4'
grep -qF '`qa.check: manual` → `sin-flow-qa wait <key> <id> <sha> <PR url>`' "$root/skills/exec/reference/after-pr.md" && ok || fail "after-pr.md misses the manual wait line that team-loop.md names"

front="$root/bin/sin-flow-front"
coord_subs=" home start add card open wait next question pick tell merge word settle rights adopt set seen log status inbox answer steer close account successor codex take whois sweep "
worker_subs=" ask report want whoami "
for sub in $(grep -ohE 'sin-flow-front [a-z]+' "$skill" | awk '{print $2}' | sort -u); do
  case "$coord_subs" in *" $sub "*) ok ;; *) fail "SKILL.md names sin-flow-front $sub, not a coordinator subcommand" ;; esac
  grep -qE "^  $sub\) |^  $sub \| |\| $sub[ )|]" "$front" && ok || fail "$sub is not in the dispatch of bin/sin-flow-front"
done
for sub in $(grep -ohE 'sin-flow-front [a-z]+' "$worker" | awk '{print $2}' | sort -u); do
  case "$worker_subs" in *" $sub "*) ok ;; *) fail "worker.md names sin-flow-front $sub, not a worker subcommand" ;; esac
  grep -qE "^  $sub\) |\| $sub[ )|]" "$front" && ok || fail "$sub is not in the dispatch of bin/sin-flow-front"
done
for flag in $(grep -ohE 'sin-flow-front [a-z]+( <[a-z-]+>)* --[a-z]+' "$skill" "$worker" | grep -oE -- '--[a-z]+$' | sort -u); do
  grep -qF -- "$flag" "$front" "$root"/bin/front-*.sh && ok || fail "bin/sin-flow-front has no $flag"
done
for flag in $(grep -ohE 'sin-flow-handoff( [^ `]+)* --[a-z]+' "$skill" "$worker" | grep -oE -- '--[a-z]+$' | sort -u); do
  grep -qF -- "$flag" "$root/bin/sin-flow-handoff" && ok || fail "bin/sin-flow-handoff has no $flag"
done

grep -qE '^\| `/sin-flow:coordinator` \|' "$root/README.md" && ok || fail "README.md misses the coordinator row"
grep -E '"description": "One message in' "$root/.claude-plugin/plugin.json" | grep -qF 'coordinator' && ok || fail "plugin.json description misses coordinator"
grep -E '"description": "One message in' "$root/.claude-plugin/marketplace.json" | grep -qF 'coordinator' && ok || fail "marketplace.json description misses coordinator"
grep -E '^- `stage`:' "$root/skills/learning/SKILL.md" | grep -qF '`coordinator`' && ok || fail "learning stage list misses coordinator"

echo "front-skill: $cases cases ok"
