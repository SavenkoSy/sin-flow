#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { cases=$((cases + 1)); }
eq() { [ "$2" = "$3" ] && ok || fail "$1: want [$3], got [$2]"; }
has() { case "$2" in *"$3"*) ok ;; *) fail "$1: want [$3] in [$2]" ;; esac; }
lacks() { case "$2" in *"$3"*) fail "$1: [$3] must not be in [$2]" ;; *) ok ;; esac; }

unset FLOW_FRONT FLOW_UNIT FLOW_FRONT_STAGE FLOW_FRONT_OPEN FLOW_CONFIG_DIR FLOW_CLOUD CLAUDE_CODE_REMOTE CLAUDE_CODE_ENTRYPOINT TMUX CMUX_WORKSPACE_ID ORCA_TERMINAL_HANDLE ORCA_WORKTREE_ID __CFBundleIdentifier TERM_PROGRAM XDG_CONFIG_HOME $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
export HOME="$scratch/home" FLOW_HOME="$scratch/flow" CLAUDE_CONFIG_DIR="$scratch/flow"
export CALLS="$scratch/calls" FRONT_CALLS="$scratch/front-calls" FREE="$scratch/free"
mkdir -p "$HOME" "$FLOW_HOME" "$scratch/stub"
echo 90 > "$FREE"

plug="$scratch/plugin"
mkdir -p "$plug"
cp -R "$root/bin" "$root/examples" "$root/.claude-plugin" "$plug/"
cat > "$plug/bin/sin-flow-front" <<'EOF'
#!/usr/bin/env bash
printf '%s|' "$@" >> "$FRONT_CALLS"
echo >> "$FRONT_CALLS"
EOF
cat > "$plug/bin/sin-flow-cloud" <<'EOF'
#!/usr/bin/env bash
if [ "$1" = place ]; then
  [ "$3" = exec ] && [ "${FLOW_CLOUD:-}" != off ] && printf 'cloud\texec is a cloud stage\n' || printf 'local\tthe cloud stages are: exec\n'
  exit 0
fi
echo "task: /$FLOW_STAGE $FLOW_TARGET$FLOW_EXTRA" >> "$CALLS"
echo "cloud started"
EOF
cat > "$scratch/stub/orca" <<'EOF'
#!/usr/bin/env bash
echo "orca $*" >> "$CALLS"
case "$1 $2" in
  "worktree list") jq -n --arg p "$PLAIN" --arg n "$NEWWT" '{result: {worktrees: [{id: "w1::\($p)", path: $p}, {id: "w2::\($n)", path: $n}]}}' ;;
  "worktree set") [ -z "${SET_FAILS:-}" ] || exit 9 ;;
  "terminal create")
    echo "env STAGE=${FLOW_STAGE:-} TARGET=${FLOW_TARGET:-} EXTRA=${FLOW_EXTRA:-}" >> "$CALLS"
    echo '{"result":{"terminal":{"handle":"term_fake"}}}' ;;
  *) exit 9 ;;
esac
EOF
printf '#!/bin/sh\nprintf "System-wide memory free percentage: %%s%%%%\\n" "$(cat "$FREE")"\n' > "$scratch/stub/memory_pressure"
chmod +x "$plug/bin/"* "$scratch/stub/"*
export PATH="$scratch/stub:$PATH"
export PLAIN="$scratch/plain" NEWWT="$scratch/newwt"
mkdir -p "$PLAIN" "$NEWWT"
touch "$PLAIN/x.md"
printf '#!/usr/bin/env bash\nprintf "path: %%s\\nshell: \\n" "$NEWWT"\n' > "$plug/bin/sin-flow-worktree"
chmod +x "$plug/bin/sin-flow-worktree"
H="$plug/bin/sin-flow-handoff"

options() { jq -n --argjson o "$1" '{pluginConfigs: {"sin-flow@test": {options: $o}}}' > "$CLAUDE_CONFIG_DIR/settings.json"; }
reset() { : > "$CALLS"; : > "$FRONT_CALLS"; }
run() { rc=0; out=$("$@" 2>&1) || rc=$?; }
front_args=(--front front-a --unit u1 --place local --cwd "$PLAIN" --name plan-u1)

reset
options '{"coordinator":"on","handoff":"print","memory_floor":0}'
FLOW_FRONT=front-a run "$H" --cwd "$PLAIN" --name plan-1 --level hard sin-flow:plan "$PLAIN/x.md" more words
eq "case 1: exit 0" "$rc" 0
has "case 1: the handed line" "$out" "handed: the coordinator of the front front-a starts plan-1. Stop here."
eq "case 1: one want call with six values" "$(cat "$FRONT_CALLS")" "want|sin-flow:plan|$PLAIN/x.md|more words|hard|$PLAIN|plan-1|"
eq "case 1: no launcher call" "$(cat "$CALLS")" ""

reset
FLOW_FRONT=front-a run "$H" --cwd "$PLAIN" --name qa-gh-1 --prompt "/sin-flow:qa demo gh-1"
eq "case 1: a --prompt hand-off sends the stage of the prompt, its first word as the target and the rest as extra" "$(cat "$FRONT_CALLS")" "want|sin-flow:qa|demo|gh-1|-|$PLAIN|qa-gh-1|"
reset
FLOW_FRONT=front-a run "$H" --cwd "$PLAIN" --name qa-bare --prompt "/sin-flow:qa"
eq "case 1: a --prompt with a stage and no arguments sends six values with an empty target and extra" "$(cat "$FRONT_CALLS")" "want|sin-flow:qa|||-|$PLAIN|qa-bare|"
reset
options '{"coordinator":"on","handoff":"orca","memory_floor":0}'
CLAUDE_CODE_ENTRYPOINT=claude-desktop run "$H" --front front-a --unit u1 --place local --cwd "$PLAIN" --name front-a-plan-u1 sin-flow:plan
has "case 1: inside a front the next stage is named front, exec, unit" "$out" "name front-a-exec-u1,"
CLAUDE_CODE_ENTRYPOINT=claude-desktop run "$H" --cwd "$PLAIN" --name plan-7 sin-flow:plan "$PLAIN/x.md"
has "case 1: outside a front the next stage is named as before" "$out" "name exec-7,"
reset
FLOW_FRONT=front-a run "$H" --cwd "$PLAIN" --name launch-posts --prompt "Continue the posts"
eq "case 1: a --prompt with no stage keeps the stage - and the text as the target" "$(cat "$FRONT_CALLS")" "want|-|Continue the posts||-|$PLAIN|launch-posts|"

reset
options '{"handoff":"print"}'
run "$H" --probe --cwd "$PLAIN" --name launch-posts --prompt "Continue the posts"
plain_out=$out
has "case 2: the call with no front variable gives the command string" "$plain_out" "claude -n 'launch-posts' --model '"
FLOW_FRONT=front-a run "$H" --probe --cwd "$PLAIN" --name launch-posts --prompt "Continue the posts"
eq "case 2: the output with the option off equals the output with no front variable" "$out" "$plain_out"
eq "case 2: no want call with the option off" "$(cat "$FRONT_CALLS")" ""

reset
options '{"coordinator":"on","handoff":"print"}'
FLOW_FRONT=front-a run "$H" --probe --cwd "$PLAIN" --name plan-1 sin-flow:plan "$PLAIN/x.md"
eq "case 3: the probe line" "$out" "front front-a: the coordinator starts plan-1"
eq "case 3: no want call" "$(cat "$FRONT_CALLS")" ""

reset
options '{"coordinator":"on","handoff":"orca","memory_floor":0}'
run "$H" "${front_args[@]}" sin-flow:plan
eq "case 4: exit 0" "$rc" 0
has "case 4: the handle" "$out" "handle: term_fake"
has "case 4: the account" "$out" "account: $CLAUDE_CONFIG_DIR"
has "case 4: the cwd" "$out" "cwd: $PLAIN"
has "case 4: the three variables" "$(cat "$CALLS")" "FLOW_FRONT='front-a' FLOW_UNIT='u1' FLOW_FRONT_STAGE='plan' "
lacks "case 4: no stage text" "$(cat "$CALLS")" "/sin-flow:plan"

reset
options '{"handoff":"orca"}'
run "$H" "${front_args[@]}" sin-flow:plan
eq "case 5: the option off exits 2" "$rc" 2
options '{"coordinator":"on","handoff":"tmux"}'
run "$H" "${front_args[@]}" sin-flow:plan
eq "case 5: handoff tmux exits 2" "$rc" 2
eq "case 5: no tab opened" "$(cat "$CALLS")" ""
options '{"coordinator":"on","handoff":"auto","memory_floor":0}'
ORCA_TERMINAL_HANDLE=term_here run "$H" "${front_args[@]}" sin-flow:plan
eq "case 5: handoff auto inside Orca opens the tab" "$rc" 0
has "case 5: the tab call" "$(cat "$CALLS")" "orca terminal create"
run "$H" "${front_args[@]}" sin-flow:plan
eq "case 5: handoff auto outside Orca exits 2" "$rc" 2

reset
options '{"coordinator":"on","handoff":"orca","memory_floor":50}'
echo 5 > "$FREE"
run "$H" "${front_args[@]}" sin-flow:plan
eq "case 6: exit 5" "$rc" 5
eq "case 6: the line" "$out" "waits: memory"
[ ! -e "$FLOW_HOME/tab-queue.lock" ] && ok || fail "case 6: the queue lock exists"
lacks "case 6: no tab opened" "$(cat "$CALLS")" "terminal create"
echo 90 > "$FREE"

reset
options '{"coordinator":"on","handoff":"orca","cloud_stages":"exec","memory_floor":0}'
run "$H" --front front-a --unit u1 --place cloud --cwd "$PLAIN" --name exec-u1 sin-flow:exec "$PLAIN/x.md"
eq "case 7: exit 0" "$rc" 0
eq "case 7: the cloud start" "$(grep '^task:' "$CALLS")" "task: /sin-flow:exec $PLAIN/x.md front: front-a unit: u1"
lacks "case 7: no Orca tab" "$(cat "$CALLS")" "orca terminal"
run "$H" --front front-a --unit u1 --place cloud --cwd "$PLAIN" --name plan-u1 sin-flow:plan "$PLAIN/x.md"
eq "case 7: a stage outside cloud_stages exits 2" "$rc" 2

reset
out=$(FLOW_CWD="$PLAIN" FLOW_NAME=n FLOW_PROMPT=x "$plug/bin/handoff/orca.sh")
eq "case 8: the adapter prints nothing by default" "$out" ""
out=$(FLOW_FRONT_OPEN=1 FLOW_CWD="$PLAIN" FLOW_NAME=n FLOW_PROMPT=x "$plug/bin/handoff/orca.sh")
eq "case 8: the adapter prints the handle with FLOW_FRONT_OPEN" "$out" "handle: term_fake"

reset
options '{"coordinator":"on","handoff":"orca","memory_floor":0}'
run "$H" "${front_args[@]}" --model m-1 sin-flow:qa "demo gh-1"
eq "case 10: front mode with a target that is no file opens the tab" "$rc" 0
has "case 10: the tab call" "$(cat "$CALLS")" "orca terminal create"
lacks "case 10: no stage text in the command of the tab" "$(grep 'orca terminal create' "$CALLS")" "/sin-flow:"
run "$H" --cwd "$PLAIN" --name qa-1 sin-flow:qa "demo gh-1"
eq "case 10: no --front exits 1" "$rc" 1
has "case 10: the message" "$out" "no such file: demo gh-1"

reset
run "$H" "${front_args[@]}" sin-flow:setup
eq "case 11: a stage with no target opens the tab" "$rc" 0
has "case 11: the tab call" "$(cat "$CALLS")" "orca terminal create"
lacks "case 11: no stage text in the command of the tab" "$(grep 'orca terminal create' "$CALLS")" "/sin-flow:"

reset
run "$H" "${front_args[@]}" sin-flow:plan "$PLAIN/x.md" extra words
eq "case 14: exit 0" "$rc" 0
has "case 14: the adapter gets the long stage, the target and the extra" "$(cat "$CALLS")" "env STAGE=sin-flow:plan TARGET=$PLAIN/x.md EXTRA= extra words"

run "$H" --front front-a --unit u1 --place sideways --cwd "$PLAIN" sin-flow:setup
eq "case 15: a bad --place exits 2" "$rc" 2
has "case 15: the message" "$out" "--place is local or cloud, not sideways"

reset
options '{"coordinator":"on","handoff":"cloud","cloud_local":"orca","cloud_stages":"plan","memory_floor":0}'
run "$H" "${front_args[@]}" sin-flow:plan
eq "case 16: handoff cloud with cloud_local orca and --place local opens an Orca tab" "$rc" 0
has "case 16: the handle" "$out" "handle: term_fake"
has "case 16: the tab call" "$(cat "$CALLS")" "orca terminal create"

reset
printf '#!/usr/bin/env bash\necho "custom launcher" >> "$CALLS"\n' > "$scratch/launch.sh"
chmod +x "$scratch/launch.sh"
options "$(jq -n --arg h "$scratch/launch.sh" '{coordinator: "on", handoff: $h, memory_floor: 0}')"
run "$H" "${front_args[@]}" sin-flow:plan
eq "case 17: a custom launcher path exits 2" "$rc" 2
eq "case 17: the custom launcher did not run" "$(cat "$CALLS")" ""
options "$(jq -n --arg h "$plug/bin/handoff/orca.sh" '{coordinator: "on", handoff: $h, memory_floor: 0}')"
run "$H" "${front_args[@]}" sin-flow:plan
eq "case 17: the path of the Orca adapter opens the tab" "$rc" 0
has "case 17: the handle" "$out" "handle: term_fake"

reset
repo="$scratch/repo"
git init -q -b main "$repo"
git -C "$repo" remote add origin git@github.com:o/demo.git
mkdir -p "$FLOW_HOME/profiles/demo"
printf -- '---\nkey: demo\nrepo.slug: o/demo\nrepo.base: main\n---\n' > "$FLOW_HOME/profiles/demo/profile.md"
options '{"coordinator":"on","handoff":"orca","workspace":"orca","memory_floor":0}'
run "$H" --front front-a --unit u1 --place local --cwd "$repo" --name ingest-u1 sin-flow:ingest
eq "case 18: front mode with the stage ingest exits 0" "$rc" 0
has "case 18: cwd is the new worktree" "$out" "cwd: $NEWWT"
lacks "case 18: cwd is not the input folder" "$out" "cwd: $repo"
has "case 18: the tab opens in the new worktree" "$(cat "$CALLS")" "--worktree id:w2::$NEWWT"
has "case 18: the workspace name is the front and the unit" "$(cat "$CALLS")" "orca worktree set --worktree path:$NEWWT --display-name front-a · u1 --json"
SET_FAILS=1 run "$H" --front front-a --unit u1 --place local --cwd "$repo" --name ingest-u1 sin-flow:ingest
eq "case 18: a failed workspace name does not stop the tab" "$rc" 0
reset
options '{"coordinator":"on","handoff":"orca","workspace":"orca","memory_floor":0}'
run "$H" --cwd "$repo" --name ingest-u1 sin-flow:ingest "$PLAIN/x.md"
lacks "case 18: no front, no workspace name" "$(cat "$CALLS")" "orca worktree set"

reset
mkdir -p "$repo/home"
options "$(jq -n --arg h "$repo/home" '{coordinator: "on", coordinator_home: $h, handoff: "orca", memory_floor: 0}')"
PLAIN="$repo/home" run "$H" --cwd "$repo/home" --name coordinator-front-a --prompt "/sin-flow:coordinator front-a"
has "case 19: a home inside a repo opens in the home, in its plain folder project" "$(cat "$CALLS")" "orca terminal create --worktree id:w1::$repo/home --title coordinator-front-a --command cd $repo/home && "
reset
options '{"coordinator":"on","handoff":"orca","memory_floor":0}'
NEWWT="$repo" run "$H" --cwd "$repo/home" --name x --prompt "text"
has "case 19: with no home option the tab opens in the repo root" "$(cat "$CALLS")" "--worktree id:w2::$repo "

run "$H" --front front-a --cwd "$PLAIN" sin-flow:setup
eq "case 13: --front with no --unit exits 2" "$rc" 2
run "$H" --unit u1 --cwd "$PLAIN" sin-flow:setup
eq "case 13: --unit with no --front exits 2" "$rc" 2

echo "front-handoff: $cases cases ok"
