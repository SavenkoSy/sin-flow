#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$scratch"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

plugin="$scratch/plugin"
mkdir -p "$plugin/bin"
ln -s "$root/hooks" "$plugin/hooks"
ln -s "$root/skills" "$plugin/skills"
ln -s "$root/.claude-plugin" "$plugin/.claude-plugin"
for f in "$root"/bin/*; do ln -s "$f" "$plugin/bin/$(basename "$f")"; done
rm "$plugin/bin/sin-flow-handoff"
printf '#!/usr/bin/env bash\nsleep 2\necho "$*" >> "%s/opened"\necho "${FLOW_FRONT:-unset} ${FLOW_UNIT:-unset} ${FLOW_FRONT_STAGE:-unset}" >> "%s/front-seen"\necho "opened: stub tab"\n' "$scratch" "$scratch" > "$plugin/bin/sin-flow-handoff"
chmod +x "$plugin/bin/sin-flow-handoff"

unset FLOW_FRONT FLOW_UNIT FLOW_FRONT_STAGE FLOW_FRONT_OPEN $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
export CLAUDE_PLUGIN_ROOT="$plugin" HOME="$scratch/home" FLOW_HOME="$scratch/flow" FLOW_LEARNING_DIR="$scratch/learning"
export CLAUDE_CONFIG_DIR="$HOME/.claude" FLOW_RUNS_LOG="$scratch/runs.tsv"
export CLAUDE_PLUGIN_OPTION_LEARNING_RUNS=2
state="$HOME/.claude/state/sessions"
mkdir -p "$state" "$FLOW_HOME" "$FLOW_LEARNING_DIR"
printf 'date\trepo\tstage\tn\tsession_id\n' > "$FLOW_RUNS_LOG"
printf 'd\tacme\texec\t1\taaaaaaaa-1\ta\tm\ts\te\t1\t0\t1\t1\t0\t0\tsin-flow:exec\n' >> "$FLOW_RUNS_LOG"
printf 'exec 2 sin-flow:exec\n' > "$state/bbbbbbbb-2.flow-stage"
: > "$FLOW_LEARNING_DIR/ledger.md"
hook() { printf '{"session_id":"%s"}' "$1" | bash "$plugin/hooks/scripts/learning-launch.sh"; }
reset() { rm -f "$HOME/.claude/state/learning-launched-flow" "$scratch/opened" "$FLOW_LEARNING_DIR/launch.log"; }

start=$(date +%s)
hook bbbbbbbb-2
[ $(( $(date +%s) - start )) -le 1 ] || fail "case 1: the hook waits for the tab"
for _ in $(seq 1 20); do grep -q 'rc=0' "$FLOW_LEARNING_DIR/launch.log" 2>/dev/null && break; sleep 0.5; done
grep -q 'rc=0	opened: stub tab' "$FLOW_LEARNING_DIR/launch.log" || fail "case 2: the rc line comes after the hook returned: $(cat "$FLOW_LEARNING_DIR/launch.log")"
grep -q 'sin-flow:learning' "$scratch/opened" || fail "case 3: the tab opens"

reset
printf 'learning x sin-flow:learning\n' > "$state/cccccccc-3.flow-stage"
printf '{}\n' > "$state/cccccccc-3.json"
hook bbbbbbbb-2
sleep 3
[ ! -e "$scratch/opened" ] || fail "case 4: a live learning session gets no second tab"
touch -t 202001010000 "$state/cccccccc-3.json"
hook bbbbbbbb-2
for _ in $(seq 1 20); do [ -e "$scratch/opened" ] && break; sleep 0.5; done
[ -e "$scratch/opened" ] || fail "case 5: a learning session silent for 15 minutes does not block the launch"

reset
export CLAUDE_PLUGIN_OPTION_LEARNING_RUNS=9 CLAUDE_PLUGIN_OPTION_LEARNING_INBOX=2
printf '| # | date | stage | idea | source | status |\n|---|---|---|---|---|---|\n| 1 | d | exec | x | y | open |\n| 2 | d | plan | open | x | y |\n| 3 | d | plan | x | y | declined d |\n' > "$FLOW_LEARNING_DIR/inbox.md"
hook bbbbbbbb-2
for _ in $(seq 1 20); do [ -e "$scratch/opened" ] && break; sleep 0.5; done
[ -e "$scratch/opened" ] || fail "case 6: open inbox rows at the limit launch a run"
grep -q '2 undigested, 2 open inbox rows' "$FLOW_LEARNING_DIR/launch.log" || fail "case 6: the launch line counts both"

reset
export CLAUDE_PLUGIN_OPTION_LEARNING_INBOX=3
hook bbbbbbbb-2
sleep 3
[ ! -e "$scratch/opened" ] || fail "case 7: under both limits nothing opens"

reset
export CLAUDE_PLUGIN_OPTION_LEARNING_RUNS=2
touch "$HOME/.claude/state/learning-launched-flow"
touch -t 202001010000 "$FLOW_LEARNING_DIR/ledger.md"
hook bbbbbbbb-2
sleep 3
[ ! -e "$scratch/opened" ] || fail "case 8: a fresh launch marker waits for the ledger"
touch -t 202001010000 "$HOME/.claude/state/learning-launched-flow"
hook bbbbbbbb-2
for _ in $(seq 1 20); do [ -e "$scratch/opened" ] && break; sleep 0.5; done
[ -e "$scratch/opened" ] || fail "case 9: a launch marker older than a day is dropped"

reset
rm -f "$scratch/front-seen"
FLOW_FRONT=front-a FLOW_UNIT=u1 FLOW_FRONT_STAGE=exec hook bbbbbbbb-2
for _ in $(seq 1 20); do [ -e "$scratch/front-seen" ] && break; sleep 0.5; done
[ -e "$scratch/opened" ] || fail "case 10: a learning tab under a front variable reaches the launcher"
[ "$(cat "$scratch/front-seen")" = "unset unset unset" ] || fail "case 10: the launcher sees the front variables: $(cat "$scratch/front-seen")"

reset
export CLAUDE_PLUGIN_OPTION_LEARNING_DAYS=6
touch "$FLOW_LEARNING_DIR/ledger.md"
hook bbbbbbbb-2
sleep 3
[ ! -e "$scratch/opened" ] || fail "case 11: a ledger written inside learning_days blocks the launch"
touch -t 202001010000 "$FLOW_LEARNING_DIR/ledger.md"
hook bbbbbbbb-2
for _ in $(seq 1 20); do [ -e "$scratch/opened" ] && break; sleep 0.5; done
[ -e "$scratch/opened" ] || fail "case 12: a ledger older than learning_days does not block the launch"

echo "ok: 12 cases"
