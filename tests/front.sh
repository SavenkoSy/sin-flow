#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(cd "$(mktemp -d)" && pwd -P)
cases=0
failed=""
last_check="none"
last_err="none"

env_line() { printf '%s | %s' "$(bash --version | head -1 || true)" "$({ awk --version 2>/dev/null || awk -W version 2>&1; } | head -1 || true)"; }
finish() {
  local rc=$?
  [ "$rc" -eq 0 ] || [ -n "$failed" ] || echo "DIED: exit $rc after $cases cases ok, last check [$last_check], last failing command [$last_err] | $(env_line)" >&2
  rm -rf "$scratch"
}
set -E
trap 'last_err="$BASH_COMMAND (exit $?, line $LINENO)"' ERR
trap finish EXIT

fail() { failed=1; echo "FAIL: $* | $(env_line)" >&2; exit 1; }
case_done() { cases=$((cases + 1)); }
eq() { last_check=$1; [ "$2" = "$3" ] || fail "$1: want [$3], got [$2]"; }
has() { last_check=$1; case "$2" in *"$3"*) ;; *) fail "$1: want [$3] in [$2]" ;; esac; }
lacks() { last_check=$1; case "$2" in *"$3"*) fail "$1: [$3] must not be in [$2]" ;; *) ;; esac; }
count() { grep -cF -- "$1" "$CALLS" || true; }
line_of() { grep -nF -- "$1" "$CALLS" | head -1 | cut -d: -f1 || true; }

unset FLOW_CONFIG_DIR CLAUDE_CODE_REMOTE CLAUDE_CODE_ENTRYPOINT FLOW_CLOUD TMUX CMUX_WORKSPACE_ID ORCA_TERMINAL_HANDLE FLOW_FRONT FLOW_UNIT XDG_CONFIG_HOME $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
export HOME="$scratch/home"
export CLAUDE_CONFIG_DIR="$HOME/.claude" FLOW_HOME="$HOME/.claude/sin-flow" FLOW_CONFIG_DIR="$HOME/.claude"
export CALLS="$scratch/calls" ALL="$scratch/all" FAKE="$scratch/fake" FLOW_FRONT_RETRY_SLEEP=0 FLOW_FRONT_AGENT_SLEEP=0 FLOW_FRONT_AGENT_TRIES=3
mkdir -p "$scratch/stub" "$FAKE" "$FLOW_HOME" "$CLAUDE_CONFIG_DIR"
: > "$CALLS"
: > "$ALL"

cat > "$scratch/stub/orca" <<'EOF'
#!/usr/bin/env bash
printf 'orca %s\n' "$*" >> "$CALLS"
case "$1" in orchestration) name=$2 ;; *) name="$1-$2" ;; esac
[ ! -f "$FAKE/all.rc" ] || exit "$(cat "$FAKE/all.rc")"
n=$(($(cat "$FAKE/$name.n" 2>/dev/null || echo 0) + 1)); echo "$n" > "$FAKE/$name.n"
if [ -f "$FAKE/$name.$n.json" ]; then cat "$FAKE/$name.$n.json"
elif [ -f "$FAKE/$name.json" ]; then cat "$FAKE/$name.json"
elif [ "$name" = terminal-list ]; then echo '{"ok":true,"result":{"terminals":[{"handle":"term_new1","agentIdentity":"claude"}]}}'
else echo '{"ok":true,"result":{}}'; fi
exit "$(cat "$FAKE/$name.rc" 2>/dev/null || echo 0)"
EOF
cat > "$scratch/stub/sin-flow-handoff" <<'EOF'
#!/usr/bin/env bash
printf 'handoff %s\n' "$*" >> "$CALLS"
printf '%s\n' "$#" >> "$FAKE/handoff.argc"
[ ! -f "$FAKE/handoff.hook" ] || bash "$FAKE/handoff.hook"
if [ -f "$FAKE/handoff.out" ]; then cat "$FAKE/handoff.out"; else printf 'handle: term_new1\naccount: /acct/second\ncwd: /work/app\n'; fi
exit "$(cat "$FAKE/handoff.rc" 2>/dev/null || echo 0)"
EOF
cat > "$scratch/stub/sin-flow-cloud" <<'EOF'
#!/usr/bin/env bash
printf 'cloud %s\n' "$*" >> "$CALLS"
EOF
chmod +x "$scratch/stub/"*
export PATH="$scratch/stub:$root/bin:$PATH"

options() { jq -n --argjson o "$1" '{pluginConfigs: {"sin-flow@test": {options: $o}}}' > "$CLAUDE_CONFIG_DIR/settings.json"; }
clear() { cat "$CALLS" >> "$ALL"; : > "$CALLS"; }
reset() { clear; rm -f "$FAKE"/*; }
f() { sin-flow-front "$@"; }
run() { rc=0; out=$("$@" 2>&1) || rc=$?; }
units() { echo "$FLOW_HOME/fronts/$1/units.tsv"; }
mail() { echo "$FLOW_HOME/fronts/$1/mail.tsv"; }
cellof() { awk -F'\t' -v u="$2" -v c="$3" 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == c) k = i; next } $1 == u { print $k }' "$(units "$1")"; }
mailcell() { awk -F'\t' -v n="$2" -v c="$3" 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == c) k = i; next } $1 == n { print $k }' "$(mail "$1")"; }
mk() { ORCA_TERMINAL_HANDLE=term_coord f start "$1" >/dev/null; }
addu() { ORCA_TERMINAL_HANDLE=term_coord f add "$1" "$2" demo 12-3 exec /work/app "${5:-local}" "${4:--}" "${3:--}" target x; }
co() { ORCA_TERMINAL_HANDLE=term_coord f "$@"; }
sets() { local fr=$1 un=$2; shift 2; while [ $# -gt 0 ]; do co set "$fr" "$un" "$1" "$2" >/dev/null; shift 2; done; }
worker() { local front=$1 unit=$2; shift 2; FLOW_FRONT=$front FLOW_UNIT=$unit f "$@"; }
runrun() { printf '{"ok":true,"result":{"runId":"run_fake1"}}' > "$FAKE/run-create.json"; }
workerok() { printf '{"ok":true,"result":{"dispatchId":"ctx_d1","taskId":"task_t1"}}' > "$FAKE/worker-start.json"; }
unavailable() { printf '{"ok":false,"error":{"code":"runtime_unavailable","message":"no runtime"}}' > "$FAKE/ask.json"; echo 1 > "$FAKE/ask.rc"; }

options '{}'
run f start front-a
eq "case 1: start with the option off exits 2" "$rc" 2
has "case 1: the message" "$out" "the option coordinator is off"
eq "case 1: no orca call" "$(wc -c < "$CALLS" | tr -d ' ')" 0
run f status
eq "case 1: status exits 0 with the option off" "$rc" 0
eq "case 1: status with no fronts" "$out" "no fronts"
for sub in start add open adopt set seen log inbox answer steer close successor codex take whois ask report want; do
  run f "$sub" front-a
  eq "case 1: $sub exits 2 with the option off" "$rc" 2
  has "case 1: $sub message" "$out" "the option coordinator is off"
done
eq "case 1: no orca or handoff call from any gated subcommand" "$(wc -c < "$CALLS" | tr -d ' ')" 0
run f whoami
eq "case 1: whoami exits 0 with the option off" "$rc" 0
case_done

options '{"coordinator":"on","front_max_live":0}'
runrun
run env ORCA_TERMINAL_HANDLE=term_coord sin-flow-front start front-a
eq "case 2: start exits 0" "$rc" 0
d="$FLOW_HOME/fronts/front-a"
for file in front.md coordinator units.tsv mail.tsv log.tsv; do [ -f "$d/$file" ] || fail "case 2: $file is missing"; done
eq "case 2: the Run id of the receipt" "$(cut -f1 "$d/coordinator")" run_fake1
eq "case 2: the coordinator handle" "$(cut -f2 "$d/coordinator")" term_coord
eq "case 2: the headings of front.md" "$(grep -c '^## ' "$d/front.md")" 5
has "case 2: run-create call" "$(cat "$CALLS")" "orchestration run-create --environment local --objective front front-a --json"
run env ORCA_TERMINAL_HANDLE=term_coord sin-flow-front start front-a
eq "case 2: a second start exits 1" "$rc" 1
manifest="$root/.claude-plugin/plugin.json"
eq "case 2: the option coordinator" "$(jq -r '.userConfig.coordinator | "\(.type) \(.default) \(.options | join(","))"' "$manifest")" "string off off,on"
eq "case 2: the option front_max_live" "$(jq -r '.userConfig.front_max_live | "\(.type) \(.default) \(.min)"' "$manifest")" "number 3 0"
eq "case 2: the option codex_model_front" "$(jq -r '.userConfig.codex_model_front | "\(.type) \(has("default"))"' "$manifest")" "string false"
case_done

reset
runrun
mk front-b
addu front-b u1 app/models
run f status front-b
eq "case 3: header and row" "$out" "$(printf 'unit\tkey\tstage\tplace\taccount\tstate\tpr\ttab\twaits\nu1\tdemo\texec\tlocal\t-\tplanned\t-\t-\t0')"
addu front-b u2 - u1
run f status front-b
has "case 3: waits holds the after unit while it runs" "$out" "$(printf 'u2\tdemo\texec\tlocal\t-\tplanned\t-\t-\tu1')"
worker front-b u1 ask "first" >/dev/null
worker front-b u1 ask "second" >/dev/null
run f status front-b
has "case 3: waits holds the count of open mail rows" "$out" "$(printf 'u1\tdemo\texec\tlocal\t-\tplanned\t-\t-\t2')"
co seen front-b 1
run f status front-b
has "case 3: a handled row leaves the count" "$out" "$(printf 'u1\tdemo\texec\tlocal\t-\tplanned\t-\t-\t1')"
co set front-b u1 state merged
run f status front-b
has "case 3: after a merged after unit waits is the own count" "$out" "$(printf 'u2\tdemo\texec\tlocal\t-\tplanned\t-\t-\t0')"
mk front-empty
run f status
has "case 3: a front with no units prints its line and the header" "$out" "$(printf 'front: front-empty\nunit\tkey\tstage\tplace\taccount\tstate\tpr\ttab\twaits')"
case_done

clear
run env ORCA_TERMINAL_HANDLE=term_other sin-flow-front open front-b u1
eq "case 4: open from another terminal exits 1" "$rc" 1
has "case 4: the message" "$out" "only the coordinator of front-b does this"
eq "case 4: no handoff" "$(count handoff)" 0
printf 'spec\n' > "$scratch/spec4.txt"
for sub in "adopt front-b u1 term_x" "answer front-b 1 ledger t" "seen front-b 1" "steer front-b u1 t" "close front-b u1" "successor front-b" "codex front-b u1 $scratch/spec4.txt" "take front-b u1"; do
  run env ORCA_TERMINAL_HANDLE=term_other sin-flow-front $sub
  eq "case 4: ${sub%% *} from another terminal exits 1" "$rc" 1
  has "case 4: ${sub%% *} message" "$out" "only the coordinator of front-b does this"
done
eq "case 4: no call from any coordinator-only subcommand" "$(wc -c < "$CALLS" | tr -d ' ')" 0
case_done

reset
runrun
mk front-c
for u in x1 x2 x3; do addu front-c "$u" -; co set front-c "$u" state live; done
addu front-c u1 app/models
options '{"coordinator":"on","front_max_live":3}'
run co open front-c u1
eq "case 5: open at the cap exits 3" "$rc" 3
has "case 5: waits" "$out" "waits:"
eq "case 5: no handoff at the cap" "$(count handoff)" 0
options '{"coordinator":"on","front_max_live":0}'
run co open front-c u1
eq "case 5: no cap opens" "$rc" 0
eq "case 5: the unit is live" "$(cellof front-c u1 state)" live
case_done

reset
runrun
mk front-d
addu front-d held app/models
co set front-d held state live
addu front-d user-file app/models/user.rb
addu front-d views app/views
run co open front-d user-file
eq "case 6: a path below a live path waits" "$rc" 3
has "case 6: the reason" "$out" "held holds app/models"
run co open front-d views
eq "case 6: a free path opens" "$rc" 0
case_done

reset
runrun
mk front-e
addu front-e first -
co set front-e first state live
addu front-e second - first
run co open front-e second
eq "case 7: a live after unit waits" "$rc" 3
has "case 7: the reason" "$out" "after first"
co set front-e first state merged
run co open front-e second
eq "case 7: a merged after unit opens" "$rc" 0
case_done

reset
runrun
workerok
mk front-f
addu front-f u1 -
co open front-f u1 >/dev/null
handoff_line=$(line_of "handoff --front front-f --unit u1 --place local --cwd /work/app --name front-f-exec-u1 sin-flow:exec target x")
wait_line=$(line_of "orca terminal wait --terminal term_new1 --for tui-idle --timeout-ms 60000 --json")
start_line=$(line_of "orca orchestration worker-start --environment local --run run_fake1 --spec-file $FLOW_HOME/fronts/front-f/briefs/u1-exec.txt --task-title u1 exec --terminal term_new1 --json")
[ -n "$handoff_line" ] && [ -n "$wait_line" ] && [ -n "$start_line" ] || fail "case 8: a call is missing: $(cat "$CALLS")"
[ "$handoff_line" -lt "$wait_line" ] && [ "$wait_line" -lt "$start_line" ] || fail "case 8: the order is $handoff_line $wait_line $start_line"
eq "case 8: handle" "$(cellof front-f u1 handle)" term_new1
eq "case 8: dispatch" "$(cellof front-f u1 dispatch)" ctx_d1
eq "case 8: task" "$(cellof front-f u1 task)" task_t1
eq "case 8: account" "$(cellof front-f u1 account)" /acct/second
eq "case 8: title" "$(cellof front-f u1 title)" front-f-exec-u1
has "case 8: the brief" "$(cat "$FLOW_HOME/fronts/front-f/briefs/u1-exec.txt")" 'Start the skill `sin-flow:exec` with the Skill tool. Arguments: `target x`.'
has "case 8: the brief reads worker.md" "$(cat "$FLOW_HOME/fronts/front-f/briefs/u1-exec.txt")" "/skills/coordinator/reference/worker.md"
case_done

reset
runrun
printf '{"ok":false,"error":{"code":"worker_failed","message":"no worker today"}}' > "$FAKE/worker-start.json"
echo 1 > "$FAKE/worker-start.rc"
mk front-g
addu front-g u1 -
run co open front-g u1
eq "case 9: a failed worker-start exits 4" "$rc" 4
has "case 9: the message of the CLI" "$out" "no worker today"
eq "case 9: tab-only" "$(cellof front-g u1 state)" tab-only
eq "case 9: handle kept" "$(cellof front-g u1 handle)" term_new1
eq "case 9: one worker-start call" "$(count 'orchestration worker-start')" 1

reset
runrun
workerok
noagent='{"ok":true,"result":{"terminals":[{"handle":"term_new1","agentIdentity":null},{"handle":"term_other","agentIdentity":"claude"}]}}'
printf '%s' "$noagent" > "$FAKE/terminal-list.1.json"
printf '%s' "$noagent" > "$FAKE/terminal-list.2.json"
mk front-late
addu front-late u1 -
run co open front-late u1
eq "case 33: an agent that appears late ends live" "$rc" 0
eq "case 33: state live" "$(cellof front-late u1 state)" live
eq "case 33: three list calls" "$(count 'orca terminal list --limit 500 --json')" 3
first_list=$(line_of "orca terminal list --limit 500 --json")
start_line=$(line_of "orca orchestration worker-start")
[ "$first_list" -lt "$start_line" ] || fail "case 33: worker-start before the agent was seen"
eq "case 33: one worker-start call" "$(count 'orchestration worker-start')" 1

reset
runrun
workerok
printf '%s' "$noagent" > "$FAKE/terminal-list.json"
mk front-nv1
addu front-nv1 u1 -
run co open front-nv1 u1
eq "case 34: an agent that never appears: the list calls stop at the bound" "$(count 'orca terminal list --limit 500 --json')" 3
eq "case 34: one worker-start call" "$(count 'orchestration worker-start')" 1
printf '{"ok":false,"error":{"code":"worker_failed","message":"Terminal term_new1 is not running a recognized agent."}}' > "$FAKE/worker-start.json"
echo 1 > "$FAKE/worker-start.rc"
mk front-nv2
addu front-nv2 u1 -
run co open front-nv2 u1
eq "case 34: exits 4" "$rc" 4
has "case 34: the message" "$out" "not running a recognized agent"
eq "case 34: tab-only" "$(cellof front-nv2 u1 state)" tab-only
eq "case 34: still one worker-start call" "$(count 'orchestration worker-start')" 2
case_done

reset
runrun
printf '5\n' > "$FAKE/handoff.rc"
printf 'memory is low\n' > "$FAKE/handoff.out"
mk front-g2
addu front-g2 u1 -
run co open front-g2 u1
eq "case 3: handoff exit 5 exits 3" "$rc" 3
eq "case 3: the line" "$out" "waits: memory"
eq "case 3: still planned" "$(cellof front-g2 u1 state)" planned
rm -f "$FAKE"/handoff.*
workerok
co set front-g2 u1 level mid
run co open front-g2 u1
eq "case 3: the level reaches the handoff" "$(count 'handoff --front front-g2 --unit u1 --place local --cwd /work/app --name front-g2-exec-u1 --level mid sin-flow:exec target x')" 1

reset
runrun
printf '{"ok":false,"error":{"code":"timeout","message":"tab never idle"}}' > "$FAKE/terminal-wait.json"
echo 1 > "$FAKE/terminal-wait.rc"
mk front-g3
addu front-g3 u1 -
run co open front-g3 u1
eq "case 5: a failed terminal wait exits 4" "$rc" 4
has "case 5: the message" "$out" "tab never idle"
eq "case 5: tab-only" "$(cellof front-g3 u1 state)" tab-only
eq "case 5: handle kept" "$(cellof front-g3 u1 handle)" term_new1
eq "case 5: no worker-start" "$(count 'orchestration worker-start')" 0

reset
runrun
mk front-g4
addu front-g4 uc - - cloud
run co open front-g4 uc
eq "case 4: a cloud unit opens" "$rc" 0
eq "case 4: the handoff call with the cloud place" "$(count 'handoff --front front-g4 --unit uc --place cloud --cwd /work/app --name front-g4-exec-uc sin-flow:exec target x')" 1
eq "case 4: live" "$(cellof front-g4 uc state)" live
eq "case 4: no terminal wait" "$(count 'terminal wait')" 0
eq "case 4: no worker-start" "$(count 'orchestration worker-start')" 0
case_done

reset
runrun
mk front-h
addu front-h u1 -
co set front-h u1 dispatch ctx_u1
unavailable
clear
run worker front-h u1 ask "which way"
eq "case 10: exit 0" "$rc" 0
has "case 10: the message" "$out" "recorded in the ledger of front-h: the coordinator reads it at its next wake"
eq "case 10: four calls" "$(count 'orchestration ask')" 4
eq "case 10: the row stays unsent" "$(mailcell front-h 1 orca)" unsent
has "case 10: the question" "$(cat "$CALLS")" "orchestration ask --question u1 1: which way --json"
run co inbox front-h
has "case 10: inbox prints the row" "$out" "which way"
case_done

printf '{"ok":false,"error":{"code":"runtime_timeout","message":"slow","data":{"requestSent":true}}}' > "$FAKE/ask.json"
echo 1 > "$FAKE/ask.rc"
clear
worker front-h u1 ask "second" >/dev/null
eq "case 11: one call after a sent request" "$(count 'orchestration ask')" 1
printf '{"ok":false,"error":{"code":"runtime_timeout","message":"slow","data":{"requestSent":false}}}' > "$FAKE/ask.json"
clear
run worker front-h u1 ask "unsent timeout"
eq "case 11: a timeout with requestSent false runs four calls" "$(count 'orchestration ask')" 4
eq "case 11: it still exits 0" "$rc" 0
eq "case 11: the row stays unsent" "$(mailcell front-h 3 orca)" unsent
case_done

printf '{"ok":false,"error":{"code":"runtime_timeout","message":"slow","data":{"requestSent":false,"orchestrationRequestId":"req-77"}}}' > "$FAKE/ask.json"
clear
worker front-h u1 ask "third" >/dev/null
eq "case 12: two calls" "$(count 'orchestration ask')" 2
eq "case 12: the retry id" "$(count 'orchestration ask --question u1 4: third --retry-request req-77 --json')" 1
case_done

reset
runrun
mk front-i
addu front-i u1 -
clear
c13="$scratch/c13"
mkdir -p "$c13"
c13_diag() {
  local i out
  out="front dir: $(ls -A "$FLOW_HOME/fronts/front-i" | tr '\n' ' ')"
  for i in 1 2 3 4 5; do out+=" | writer $i rc=$(cat "$c13/rc.$i" 2>&1) stdout=[$(cat "$c13/out.$i" 2>&1)] stderr=[$(cat "$c13/err.$i" 2>&1)]"; done
  out+=" | mail file: $(awk '{ gsub(/\t/, "\\t"); print $0 "$" }' "$(mail front-i)" | tr '\n' ' ')"
  printf '%s' "$out"
}
for i in 1 2 3 4 5; do
  (
    rc=0
    FLOW_FRONT=front-i FLOW_UNIT=u1 sin-flow-front report note "row $i" >"$c13/out.$i" 2>"$c13/err.$i" || rc=$?
    echo "$rc" > "$c13/rc.$i"
  ) &
done
wait
c13_rows=$(awk -F'\t' 'NR > 1 && $4 == "note"' "$(mail front-i)" | wc -l | tr -d ' ')
if [ "$c13_rows" != 5 ] || [ -d "$FLOW_HOME/fronts/front-i/.lock" ]; then
  fail "case 13: rows $c13_rows (want 5), lock left: $([ -d "$FLOW_HOME/fronts/front-i/.lock" ] && echo yes || echo no) | $(c13_diag)"
fi
eq "case 13: five numbers" "$(awk -F'\t' 'NR > 1 { print $1 }' "$(mail front-i)" | sort -n | tr '\n' ' ')" "1 2 3 4 5 "
eq "case 13: a note calls no orca" "$(wc -c < "$CALLS" | tr -d ' ')" 0
case_done

mkdir "$FLOW_HOME/fronts/front-i/.lock"
echo 999999 > "$FLOW_HOME/fronts/front-i/.lock/owner"
run worker front-i u1 report note "blocked row"
eq "case 13a: a held lock stops the write" "$rc" 1
has "case 13a: the message" "$out" "is held, nothing written"
eq "case 13a: no row is added" "$(awk -F'\t' 'NR > 1' "$(mail front-i)" | wc -l | tr -d ' ')" 5
eq "case 13a: the foreign lock stays" "$(cat "$FLOW_HOME/fronts/front-i/.lock/owner")" 999999
rm -rf "$FLOW_HOME/fronts/front-i/.lock"
case_done

mkdir "$scratch/lockstub"
printf '#!/usr/bin/env bash\n/bin/mkdir "$@" || exit\ncase "${@: -1}" in */.lock) ln -s /nonexistent/owner "${@: -1}/owner" ;; esac\n' > "$scratch/lockstub/mkdir"
chmod +x "$scratch/lockstub/mkdir"
run env PATH="$scratch/lockstub:$PATH" FLOW_FRONT=front-i FLOW_UNIT=u1 sin-flow-front report note "the owner write fails"
eq "case 13b: a failed owner write stops the writer" "$rc" 1
[ ! -d "$FLOW_HOME/fronts/front-i/.lock" ] || fail "case 13b: the lock stays after a failed owner write"
run worker front-i u1 report note "after the failed owner write"
eq "case 13b: the next writer is not blocked" "$rc" 0
eq "case 13b: the next row is added" "$(awk -F'\t' 'NR > 1' "$(mail front-i)" | wc -l | tr -d ' ')" 6
eq "case 13b: no temporary name is built from BASHPID" "$(grep -c 'tmp\.\${BASHPID' "$root/bin/sin-flow-front" || true)" 0
case_done

mkdir "$scratch/liarstub"
printf '#!/usr/bin/env bash\n/bin/mkdir "$@" 2>/dev/null\nexit 0\n' > "$scratch/liarstub/mkdir"
chmod +x "$scratch/liarstub/mkdir"
mkdir "$FLOW_HOME/fronts/front-i/.lock"
: > "$FLOW_HOME/fronts/front-i/.lock/claim"
echo 999999 > "$FLOW_HOME/fronts/front-i/.lock/owner"
run env PATH="$scratch/liarstub:$PATH" FLOW_FRONT=front-i FLOW_UNIT=u1 sin-flow-front report note "a mkdir that lies"
eq "case 13c: a mkdir that exits 0 on a held lock admits no second writer" "$rc" 1
has "case 13c: the message" "$out" "is held, nothing written"
eq "case 13c: no row is added" "$(awk -F'\t' 'NR > 1' "$(mail front-i)" | wc -l | tr -d ' ')" 6
eq "case 13c: the foreign lock stays" "$(cat "$FLOW_HOME/fronts/front-i/.lock/owner")" 999999
rm -rf "$FLOW_HOME/fronts/front-i/.lock"
case_done

mkdir "$scratch/sealstub"
printf '#!/usr/bin/env bash\n/bin/mkdir "$@" || exit\ncase "${@: -1}" in */.lock) chmod 555 "${@: -1}" ;; esac\n' > "$scratch/sealstub/mkdir"
chmod +x "$scratch/sealstub/mkdir"
run env PATH="$scratch/sealstub:$PATH" FLOW_FRONT=front-i FLOW_UNIT=u1 sin-flow-front report note "the claim cannot be created"
eq "case 13d: a failed claim stops the writer" "$rc" 1
[ ! -d "$FLOW_HOME/fronts/front-i/.lock" ] || fail "case 13d: an empty lock stays after a failed claim"
run worker front-i u1 report note "after the failed claim"
eq "case 13d: the next writer is not blocked" "$rc" 0
case_done

reset
runrun
printf '{"ok":true,"result":{"messageId":"msg_a1"}}' > "$FAKE/ask.json"
mk front-j
addu front-j u1 -
co set front-j u1 dispatch ctx_u1
worker front-j u1 ask "one" >/dev/null
eq "case 15: the message id is stored" "$(mailcell front-j 1 orca)" msg_a1
clear
co answer front-j 1 ledger "yes please" >/dev/null
eq "case 15: reply by id" "$(count 'orchestration reply --id msg_a1 --body yes please --json')" 1
eq "case 15: answered" "$(mailcell front-j 1 state)" answered
eq "case 15: answered_by" "$(mailcell front-j 1 answered_by)" ledger
eq "case 15: the answer" "$(mailcell front-j 1 answer)" "yes please"
unavailable
worker front-j u1 ask "two" >/dev/null
eq "case 15: unsent row" "$(mailcell front-j 2 orca)" unsent
clear
co answer front-j 2 owner "no" >/dev/null
eq "case 15: send to the dispatch" "$(count 'orchestration send --to dispatch:ctx_u1 --subject answer 2 --body no --json')" 1
eq "case 15: no reply for an unsent row" "$(count 'orchestration reply')" 0
addu front-j uc - - cloud
co set front-j uc session session_c1
clear
co steer front-j uc "use the other key" >/dev/null
eq "case 15: steer calls the cloud CLI with the session" "$(count 'cloud steer session_c1 use the other key')" 1
eq "case 15: steer adds a log row" "$(grep -c 'steer uc' "$FLOW_HOME/fronts/front-j/log.tsv")" 1
printf '{"ok":true,"result":{"messageId":"msg_a3"}}' > "$FAKE/ask.json"
rm -f "$FAKE/ask.rc"
worker front-j u1 ask "three" >/dev/null
printf '{"ok":false,"error":{"code":"runtime_unavailable","message":"no runtime"}}' > "$FAKE/reply.json"
echo 1 > "$FAKE/reply.rc"
run co answer front-j 3 ledger "later"
eq "case 15: a failed delivery exits 0" "$rc" 0
has "case 15: the line" "$out" "answered-unsent 3"
eq "case 15: answered-unsent" "$(mailcell front-j 3 state)" answered-unsent
eq "case 15: the answer is kept" "$(mailcell front-j 3 answer)" later
run co inbox front-j
has "case 15: inbox prints the answered-unsent row" "$out" "three"
has "case 15: inbox row state" "$out" "answered-unsent"
lacks "case 15: inbox skips an answered row" "$out" "yes please"
case_done

reset
runrun
mk front-k
addu front-k u1 -
co set front-k u1 state live
co set front-k u1 handle term_old
co set front-k u1 title front-k-exec-u1
printf '{"ok":true,"result":{"terminals":[{"handle":"term_new","title":"front-k-exec-u1"},{"handle":"term_x","title":"other"}]}}' > "$FAKE/terminal-list.json"
clear
run co status front-k
eq "case 16: the tab list is read with the page limit of open" "$(count 'orca terminal list --limit 500 --json')" 1
has "case 16: the tab is live" "$out" "$(printf 'u1\tdemo\texec\tlocal\t-\tlive\t-\tlive\t0')"
eq "case 16: the new handle is written" "$(cellof front-k u1 handle)" term_new
printf '{"ok":true,"result":{"terminals":[{"handle":"term_x","title":"other"}]}}' > "$FAKE/terminal-list.json"
run co status front-k
has "case 16: a gone tab" "$out" "$(printf 'live\t-\tgone\t0')"
echo 1 > "$FAKE/all.rc"
run co status front-k
has "case 16: no answer" "$out" "orca: no answer"
has "case 16: the unknown tab" "$out" "$(printf 'live\t-\t?\t0')"
case_done

reset
runrun
mk front-l
addu front-l u1 -
for i in 1 2 3; do FLOW_FRONT=front-l FLOW_UNIT=u1 f ask "q $i" >/dev/null; done
co answer front-l 1 ledger a >/dev/null
co answer front-l 2 ledger b >/dev/null
co answer front-l 3 owner c >/dev/null
run co status front-l --counts
eq "case 17: the counts line" "$(tail -1 <<<"$out")" "questions: 3 · from the ledger: 2 · to the owner: 1"
case_done

reset
runrun
workerok
mk front-m
addu front-m u1 -
addu front-m u2 -
co open front-m u1 >/dev/null
run co close front-m u1
eq "case 18: a live unit is refused" "$rc" 1
has "case 18: the hint" "$out" "--stop"
eq "case 18: still live" "$(cellof front-m u1 state)" live
sets front-m u2 state merged handle term_u2 dispatch ctx_u2
clear
run co close front-m u2
eq "case 18: a merged unit closes" "$rc" 0
eq "case 18: release" "$(count 'orchestration worker-release --dispatch ctx_u2 --json')" 1
eq "case 18: terminal close" "$(count 'orca terminal close --terminal term_u2 --tab --json')" 1
eq "case 18: closed" "$(cellof front-m u2 state)" closed
addu front-m u3 -
sets front-m u3 state merged handle term_u3
printf '{"ok":false,"error":{"code":"runtime_error","message":"tab_not_found"}}' > "$FAKE/terminal-close.json"
echo 1 > "$FAKE/terminal-close.rc"
run co close front-m u3
eq "case 18: a tab that is gone still closes the unit" "$(cellof front-m u3 state)" closed
printf '{"ok":false,"error":{"code":"runtime_error","message":"busy"}}' > "$FAKE/terminal-close.json"
sets front-m u3 state merged
run co close front-m u3
eq "case 18: another close error exits 4" "$rc" 4
eq "case 18: and keeps the state" "$(cellof front-m u3 state)" merged
case_done

reset
runrun
mk front-n
clear
run env ORCA_TERMINAL_HANDLE=term_second sin-flow-front start front-n --takeover
eq "case 19: takeover exits 0" "$rc" 0
eq "case 19: run-use call" "$(count 'orca orchestration run-use --id run_fake1 --json')" 1
lacks "case 19: no environment flag" "$(grep run-use "$CALLS")" "--environment"
eq "case 19: the new handle" "$(cut -f2 "$FLOW_HOME/fronts/front-n/coordinator")" term_second
eq "case 19: a log row" "$(grep -c takeover "$FLOW_HOME/fronts/front-n/log.tsv")" 1
case_done

reset
runrun
mk front-o
addu front-o u1 -
rows_before=$(wc -l < "$(mail front-o)")
clear
run env CLAUDE_CODE_REMOTE=true FLOW_FRONT=front-o FLOW_UNIT=u1 sin-flow-front ask "from the cloud"
eq "case 20: exit 0" "$rc" 0
has "case 20: the message" "$out" "a cloud unit reports through its PR and its ledger"
eq "case 20: no row" "$(wc -l < "$(mail front-o)")" "$rows_before"
eq "case 20: no orca call" "$(wc -c < "$CALLS" | tr -d ' ')" 0
case_done

reset
runrun
mk front-p
addu front-p u1 -
printf 'Reply worker_done with the body OK.\n' > "$scratch/spec.txt"
co codex front-p u1 "$scratch/spec.txt" >/dev/null
has "case 21: the agent" "$(grep 'agent codex' "$CALLS")" "--agent codex --worktree path:/work/app --spec-file $scratch/spec.txt --task-title u1 codex --json"
lacks "case 21: no model with an empty option" "$(grep 'agent codex' "$CALLS")" "--model"
has "case 21: the Run" "$(grep 'agent codex' "$CALLS")" "worker-start --environment local --run run_fake1 --agent codex"
eq "case 21: a log row" "$(grep -c 'codex u1' "$FLOW_HOME/fronts/front-p/log.tsv")" 1
options '{"coordinator":"on","front_max_live":0,"codex_model_front":"gpt-test"}'
clear
co codex front-p u1 "$scratch/spec.txt" >/dev/null
has "case 21: the model option" "$(grep 'agent codex' "$CALLS")" "--model gpt-test"
options '{"coordinator":"on","front_max_live":0}'
case_done

reset
runrun
mk front-q
addu front-q uc - - cloud
co set front-q uc session session_c2
clear
run co take front-q uc
eq "case 22: exit 0" "$rc" 0
eq "case 22: steer call" "$(count 'cloud steer session_c2 Stop now. Push your branch and your notes. Then run sin-flow-cloud stop done.')" 1
eq "case 22: place" "$(cellof front-q uc place)" local
eq "case 22: state" "$(cellof front-q uc state)" planned
eq "case 22: extra" "$(cellof front-q uc extra)" "continue: from the cloud session session_c2"
eq "case 22: the next line" "$out" "next: sin-flow-front open front-q uc"
eq "case 22: a log row" "$(grep -c 'take uc' "$FLOW_HOME/fronts/front-q/log.tsv")" 1
case_done

reset
runrun
run co start Bad/Name
eq "case 23: start" "$rc" 2
mk front-r
run co add front-r Bad/Name demo - exec /w local - - t
eq "case 23: add" "$rc" 2
case_done

reset
runrun
ORCA_TERMINAL_HANDLE=term_cs f start front-s >/dev/null
addu front-s u1 -
co set front-s u1 handle term_w1
run env ORCA_TERMINAL_HANDLE=term_cs sin-flow-front whoami
eq "case 24: the coordinator" "$out" "coordinator front-s $FLOW_HOME/fronts/front-s"
run env ORCA_TERMINAL_HANDLE=term_zzz FLOW_FRONT=front-s FLOW_UNIT=u1 sin-flow-front whoami
eq "case 24: a worker from the variables" "$out" "worker front-s u1 exec $FLOW_HOME/fronts/front-s"
run env ORCA_TERMINAL_HANDLE=term_w1 sin-flow-front whoami
eq "case 24: a worker from the handle" "$out" "worker front-s u1 exec $FLOW_HOME/fronts/front-s"
run env ORCA_TERMINAL_HANDLE=term_zzz sin-flow-front whoami
eq "case 24: nothing" "$out" ""
eq "case 24: exit 0" "$rc" 0
case_done

reset
runrun
workerok
mk front-t
clear
run co adopt front-t u9 term_w9
eq "case 25: exit 0" "$rc" 0
eq "case 25: the row handle" "$(cellof front-t u9 handle)" term_w9
eq "case 25: the row state" "$(cellof front-t u9 state)" live
eq "case 25: dispatch" "$(cellof front-t u9 dispatch)" ctx_d1
has "case 25: the brief" "$(cat "$FLOW_HOME/fronts/front-t/briefs/u9-adopt.txt")" 'Pass `--front front-t --unit u9` to each `sin-flow-front` call.'
has "case 25: worker-start" "$(grep worker-start "$CALLS")" "--task-title u9 adopt --terminal term_w9 --timeout-ms 1800000 --json"
has "case 25: the Run and the brief" "$(grep worker-start "$CALLS")" "worker-start --environment local --run run_fake1 --spec-file $FLOW_HOME/fronts/front-t/briefs/u9-adopt.txt"
addu front-t u8 -
run co adopt front-t u8 term_w8
eq "case 25: the update path keeps one row" "$(awk -F'\t' '$1 == "u8"' "$(units front-t)" | wc -l | tr -d ' ')" 1
eq "case 25: the update path sets the handle" "$(cellof front-t u8 handle)" term_w8
eq "case 25: the update path sets live" "$(cellof front-t u8 state)" live
eq "case 25: the update path keeps the key" "$(cellof front-t u8 key)" demo
run co adopt front-t u8 term_w88
eq "case 25: a second adopt changes the handle" "$(cellof front-t u8 handle)" term_w88
case_done

reset
runrun
mk front-u
printf 'role\tlevel\tmodel\teffort\ncoordinator\t*\tsonnet\thigh\n' > "$FLOW_HOME/models.tsv"
clear
run co successor front-u
eq "case 26: exit 0" "$rc" 0
eq "case 26: the handoff call" "$(count "handoff --cwd $PWD --name coordinator-front-u --model sonnet --effort high --prompt /sin-flow:coordinator front-u continue:")" 1
rm -f "$FLOW_HOME/models.tsv"
case_done

reset
runrun
mk front-v
addu front-v u1 -
run co set front-v u1 nonsense value
eq "case 27: an unknown column exits 2" "$rc" 2
has "case 27: the message" "$out" "unknown column nonsense"
co log front-v coordinator "hello world"
eq "case 27: one log row" "$(awk -F'\t' 'NR > 1' "$FLOW_HOME/fronts/front-v/log.tsv" | wc -l | tr -d ' ')" 1
has "case 27: the row" "$(tail -1 "$FLOW_HOME/fronts/front-v/log.tsv")" "$(printf 'coordinator\thello world')"
co set front-v u1 pr "https://example.test/o/demo/pull/1" >/dev/null
eq "case 27: set changes the cell" "$(cellof front-v u1 pr)" "https://example.test/o/demo/pull/1"
case_done

reset
runrun
mk front-w
addu front-w u1 -
sets front-w u1 task task_t9 dispatch ctx_u9
clear
worker front-w u1 report done "all merged" >/dev/null
has "case 28: done" "$(grep 'orchestration send' "$CALLS")" "orchestration send --type worker_done --outcome succeeded --subject u1 done --body all merged --task-id task_t9 --dispatch-id ctx_u9 --json"
clear
worker front-w u1 report blocked "no key" >/dev/null
has "case 28: blocked" "$(grep 'orchestration send' "$CALLS")" "orchestration send --type escalation --subject u1 blocked --body no key --task-id task_t9 --dispatch-id ctx_u9 --json"
clear
worker front-w u1 report local "need the vault" >/dev/null
eq "case 28: report local goes through send, which does not wait for a reply" "$(count 'orchestration send --type escalation --subject u1 local --body 3: need the vault --json')" 1
eq "case 28: report local calls no ask" "$(count 'orchestration ask')" 0
eq "case 28: the row of a local request keeps the id unsent" "$(mailcell front-w 3 orca)" unsent
eq "case 28: the kind is local" "$(mailcell front-w 3 kind)" local
clear
run worker front-w u1 report bogus "text"
eq "case 28: a bad kind exits 2" "$rc" 2
eq "case 28: a bad kind writes no row" "$(awk 'END { print NR }' "$(mail front-w)")" 4
eq "case 28: a bad kind calls no orca" "$(wc -c < "$CALLS" | tr -d ' ')" 0
case_done

reset
runrun
mk front-x
addu front-x u1 -
clear
worker front-x u1 want exec target extra lvl /c nm >/dev/null
has "case 29: the orca mail carries real tabs" "$(cat "$CALLS")" "$(printf 'orchestration send --type escalation --subject u1 next --body 1: exec\ttarget\textra\tlvl\t/c\tnm --json')"
eq "case 29: a next row calls no ask" "$(count 'orchestration ask')" 0
run co inbox front-x
has "case 29: inbox prints the six values separated" "$out" "exec | target | extra | lvl | /c | nm"
eq "case 29: one next row" "$(awk -F'\t' 'NR > 1 && $4 == "next"' "$(mail front-x)" | wc -l | tr -d ' ')" 1
eq "case 29: six values" "$(mailcell front-x 1 text)" 'exec\ttarget\textra\tlvl\t/c\tnm'
clear
co seen front-x 1
eq "case 29: seen sets answered" "$(mailcell front-x 1 state)" answered
eq "case 29: seen calls no orca" "$(wc -c < "$CALLS" | tr -d ' ')" 0
co set front-x u1 dispatch ctx_x1
worker front-x u1 want exec target extra lvl /c nm >/dev/null
clear
run co answer front-x 2 ledger "exec starts in a new tab"
eq "case 29: the answer to a next row goes to the dispatch" "$(count 'orchestration send --to dispatch:ctx_x1 --subject answer 2 --body exec starts in a new tab --json')" 1
eq "case 29: the answer to a next row calls no reply" "$(count 'orchestration reply')" 0
eq "case 29: the next row is answered" "$(mailcell front-x 2 state)" answered
clear
worker front-x u1 want sin-flow:qa "" "" - /c nm >/dev/null
eq "case 29: a want with an empty target and extra writes a next row" "$(mailcell front-x 3 kind)" next
eq "case 29: its text holds six values" "$(mailcell front-x 3 text)" 'sin-flow:qa\t-\t-\t-\t/c\tnm'
case_done

reset
runrun
mk front-y
addu front-y uc - - cloud
addu front-y ul - - local
sets front-y uc key demo id gh-1
sets front-y ul key demo id gh-2
eq "case 30: a cloud row" "$(co whois demo gh-1)" "front-y uc"
eq "case 30: a local row" "$(co whois demo gh-2)" ""
case_done

reset
runrun
printf '3\n' > "$FAKE/handoff.rc"
printf 'handle: term_left\nno account is free\n' > "$FAKE/handoff.out"
mk front-z
addu front-z u1 -
run co open front-z u1
eq "case 31: exit 4" "$rc" 4
has "case 31: the output of the handoff" "$out" "no account is free"
eq "case 31: still planned" "$(cellof front-z u1 state)" planned
eq "case 31: no handle written" "$(cellof front-z u1 handle)" -
eq "case 31: no wait call" "$(count 'terminal wait')" 0
case_done

reset
runrun
mk front-aa
addu front-aa uc - - cloud
sets front-aa uc key demo id 12-3
mkdir -p "$FLOW_HOME/work/demo/12-3"
printf 'Plan 12-3: started\nPlan 12-3: blocked — needs a local key\n' > "$FLOW_HOME/work/demo/12-3/progress.md"
printf 'ts\tkey\tid\tstage\tsession\turl\taccount\troute\tbranch\tnotes_branch\tcwd\tprompt\tstate\n' > "$FLOW_HOME/cloud-sessions.tsv"
printf '1\tdemo\t12-3\texec\tsession_old\tu\t-\tcli\tb\tn\t/w\tp\topen\n' >> "$FLOW_HOME/cloud-sessions.tsv"
printf '2\tdemo\t12-3\texec\tsession_new\tu\t-\tcli\tb\tn\t/w\tp\tblocked\n' >> "$FLOW_HOME/cloud-sessions.tsv"
run co status front-aa
eq "case 32: the local request of a cloud unit" "$(tail -1 <<<"$out")" "$(printf 'uc\tdemo\texec\tcloud\t-\tblocked\t-\t-\tneeds a local key')"
eq "case 32: the session cell" "$(cellof front-aa uc session)" session_new
printf '3\tdemo\t12-3\texec\tsession_third\tu\t-\tcli\tb\tn\t/w\tp\topen\n' >> "$FLOW_HOME/cloud-sessions.tsv"
run co status front-aa
eq "case 32: the session cell follows the newest session row" "$(cellof front-aa uc session)" session_third
case_done

reset
runrun
workerok
mk front-st
options '{"coordinator":"on","front_max_live":1}'
addu front-st u1 -
addu front-st u2 -
printf 'rm -f "$FAKE/handoff.hook"\nORCA_TERMINAL_HANDLE=term_coord sin-flow-front open front-st u2 > "$FAKE/inner.out" 2>&1; echo $? > "$FAKE/inner.rc"\n' > "$FAKE/handoff.hook"
run co open front-st u1
eq "case 35: the first open ends live" "$(cellof front-st u1 state)" live
eq "case 35: an open that starts while the first one is in the hand-off waits at the cap" "$(cat "$FAKE/inner.rc")" 3
has "case 35: the reason" "$(cat "$FAKE/inner.out")" "units live, the cap is 1"
eq "case 35: the second unit stays planned" "$(cellof front-st u2 state)" planned
eq "case 35: one hand-off call" "$(count 'handoff ')" 1
options '{"coordinator":"on","front_max_live":0}'
reset
runrun
workerok
mk front-sf
addu front-sf u1 app/models
addu front-sf u2 app/models/user.rb
printf 'rm -f "$FAKE/handoff.hook"\nORCA_TERMINAL_HANDLE=term_coord sin-flow-front open front-sf u2 > "$FAKE/inner.out" 2>&1; echo $? > "$FAKE/inner.rc"\n' > "$FAKE/handoff.hook"
run co open front-sf u1
eq "case 35: an open that starts while the first one is in the hand-off waits for its files" "$(cat "$FAKE/inner.rc")" 3
has "case 35: the file reason" "$(cat "$FAKE/inner.out")" "u1 holds app/models"
printf '5\n' > "$FAKE/handoff.rc"
printf 'memory is low\n' > "$FAKE/handoff.out"
run co open front-sf u2
eq "case 35: a hand-off that waits for memory frees the claim" "$(cellof front-sf u2 state)" planned
case_done

reset
runrun
workerok
mk front-sp
co add front-sp u1 demo 12-3 exec /work/app local - - "/plans/with space/plan.md" >/dev/null
run co open front-sp u1
eq "case 36: a target with a space opens" "$rc" 0
eq "case 36: the target is one argument of the hand-off" "$(cat "$FAKE/handoff.argc")" 12
has "case 36: the whole path reaches the hand-off" "$(cat "$CALLS")" "sin-flow:exec /plans/with space/plan.md"
case_done

reset
runrun
mk front-rt
addu front-rt u1 -
printf '{"ok":false,"error":{"code":"runtime_unavailable","message":"no runtime"}}' > "$FAKE/ask.1.json"
printf '{"ok":false,"error":{"code":"runtime_timeout","message":"slow","data":{"requestSent":true}}}' > "$FAKE/ask.json"
echo 1 > "$FAKE/ask.rc"
run worker front-rt u1 ask "once"
eq "case 37: a later try with requestSent true is the last call" "$(count 'orchestration ask')" 2
eq "case 37: the row stays unsent" "$(mailcell front-rt 1 orca)" unsent
case_done

reset
runrun
workerok
mk front-ja
mk front-jb
addu front-ja u1 -
addu front-jb u1 -
co open front-ja u1 >/dev/null
co open front-jb u1 >/dev/null
printf '{"ok":true,"result":{"terminals":[{"handle":"term_b","title":"%s"}]}}' "$(cellof front-jb u1 title)" > "$FAKE/terminal-list.json"
run co status front-ja
has "case 38: a tab of another front with the same unit and stage is not taken" "$out" "$(printf 'live\t-\tgone\t0')"
eq "case 38: the handle of the first front stays" "$(cellof front-ja u1 handle)" term_new1
case_done

reset
runrun
workerok
mk front-bw
addu front-bw u1 -
rm -rf "$FLOW_HOME/fronts/front-bw/briefs"
: > "$FLOW_HOME/fronts/front-bw/briefs"
run co open front-bw u1
eq "case 41: an open whose brief write fails exits non-zero" "$rc" 1
eq "case 41: the unit keeps the tab it opened as tab-only" "$(cellof front-bw u1 state)" tab-only
eq "case 41: the handle of the opened tab stays in the row" "$(cellof front-bw u1 handle)" term_new1
rm -f "$FLOW_HOME/fronts/front-bw/briefs"
mkdir "$FLOW_HOME/fronts/front-bw/briefs"
clear
run co open front-bw u1
eq "case 41: a second open waits and opens no second tab" "$rc" 3
eq "case 41: no second hand-off" "$(count 'handoff')" 0
co set front-bw u1 state planned >/dev/null
run co open front-bw u1
eq "case 41: the next open starts it" "$(cellof front-bw u1 state)" live
[ ! -d "$FLOW_HOME/fronts/front-bw/.lock" ] || fail "case 41: the lock stays"
case_done

reset
eq "case 14: no consuming check in any call of the suite" "$(grep -c 'orchestration check' "$ALL" || true)" 0
case_done

echo "front: $cases cases ok"
