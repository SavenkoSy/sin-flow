#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/front-lib.sh"
unset FLOW_CONFIG_DIR
co() { ORCA_TERMINAL_HANDLE=term_co sin-flow-front "$@"; }
options '{"coordinator":"on","front_max_live":0}'
echo '{"ok":true,"result":{"runId":"run_1"}}' > "$FAKE/run-create.json"
co start front-a >/dev/null
co add front-a u1 demo GH-1 exec /work/app local - - /plans/p.md

mkdir -p "$HOME/.claude-second"
run co account front-a
has "account: not set" "$out" "not set"
run co account front-a nobody
eq "account: an unknown name exits 1" "$rc" 1
run co account front-a second
eq "account: the name" "$out" "account: second"
printf '#!/usr/bin/env bash\necho "handoff dir=${FLOW_CONFIG_DIR:-}" >> "$CALLS"\nprintf "handle: term_new1\\naccount: %%s\\ncwd: /work/app\\n" "$FLOW_CONFIG_DIR"\n' > "$scratch/stub/sin-flow-handoff"
run co open front-a u1
has "account: open starts the tab on it" "$(cat "$CALLS")" "handoff dir=$HOME/.claude-second"
has "account: status shows the name" "$(co status front-a)" "$(printf '\tsecond\t')"
lacks "account: status shows no folder" "$(co status front-a)" ".claude-second"
run co account front-a main
eq "account: main" "$out" "account: main"
clear
run co successor front-a
has "account: the successor starts on it" "$(cat "$CALLS")" "handoff dir=$HOME/.claude"
run co account front-a -
has "account: cleared" "$out" "not set"
case_done

reset
export CLAUDE_CODE_SESSION_ID=s1
run co status front-a --changed
has "changed: the first call prints the rows" "$out" "u1"
run co status front-a --changed
has "changed: the same state is one line" "$out" "no change since"
eq "changed: one line" "$(grep -c . <<<"$out")" 1
co add front-a u2 demo GH-2 exec /work/app local - - /plans/q.md
run co status front-a --changed
has "changed: a new row" "$out" "u2"
lacks "changed: an old row" "$out" "u1"
has "changed: the header" "$out" "unit"
CLAUDE_CODE_SESSION_ID=s2 run co status front-a --changed
has "changed: a new session gets each row" "$out" "u1"
case_done

reset
co add front-a c1 demo GH-3 exec /work/app cloud - - /plans/c.md
run co open front-a c1
lacks "account: a cloud unit with no pin prints no line" "$out" "does not apply"
co add front-a c2 demo GH-4 exec /work/app cloud - - /plans/d.md
co account front-a second >/dev/null
run co open front-a c2
eq "account: a cloud unit with a pin still opens" "$rc" 0
has "account: a cloud unit says so" "$out" "account: second does not apply to a cloud session"
co account front-a - >/dev/null
case_done

echo "front-context: $cases cases ok"
