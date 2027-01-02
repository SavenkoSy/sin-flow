#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-lib.sh"

work="$scratch/work" home="$HOME/coordinators"
mkdir -p "$work/sub" "$home"
git init -q "$work"
ln -s "$home" "$scratch/link"
dir() { echo "$FLOW_HOME/fronts/$1"; }
at() { local folder=$1; shift; (cd "$folder" && ORCA_TERMINAL_HANDLE=term_coord sin-flow-front "$@"); }
plain() { options '{"coordinator":"on"}'; }
homed() { options '{"coordinator":"on","coordinator_home":"~/coordinators"}'; }
calls() { wc -c < "$CALLS" | tr -d ' '; }

plain
run at "$work" home front-a
eq "case 1: no option exits 0" "$rc" 0
eq "case 1: no option" "$out" "home: here"
[ ! -e "$(dir front-a)" ] || fail "case 1: home wrote a folder"
homed
run at "$scratch/link" home front-a
eq "case 1: a link to the home is the home" "$out" "home: here"
[ ! -e "$(dir front-a)" ] || fail "case 1: home wrote a folder in the home"
options '{"coordinator":"on","coordinator_home":"~/coordinators","handoff":"same-session"}'
run at "$work" home front-a
eq "case 1: a same-session hand-off stays here" "$out" "home: here"
homed
eq "case 1: no call" "$(calls)" 0
eq "case 1: the option" "$(jq -r '.userConfig.coordinator_home | "\(.type) \(has("default"))"' "$root/.claude-plugin/plugin.json")" "string false"
case_done

for bad in "$scratch/absent" relative/path; do
  options "$(jq -n --arg h "$bad" '{coordinator: "on", coordinator_home: $h}')"
  run at "$work" home front-a
  eq "case 2: $bad exits 2" "$rc" 2
  has "case 2: the option and the path" "$out" "the option coordinator_home names no folder: $bad"
done
[ ! -e "$(dir front-a)" ] || fail "case 2: home wrote a folder"
eq "case 2: no call" "$(calls)" 0
case_done

homed
printf 'role\tlevel\tmodel\teffort\ncoordinator\t*\tsonnet\thigh\n' > "$FLOW_HOME/models.tsv"
mkdir -p "$(dir front-a)"
echo "the request" > "$(dir front-a)/request.md"
echo 3 > "$FAKE/handoff.rc"
echo "no workspace" > "$FAKE/handoff.out"
run at "$work/sub" home front-a
eq "case 3: a failed hand-off exits 4" "$rc" 4
eq "case 3: its text" "$out" "no workspace"
eq "case 3: the request stays" "$(cat "$(dir front-a)/request.md")" "the request"
reset
echo "queued: 9% memory free" > "$FAKE/handoff.out"
run at "$work/sub" home front-a
eq "case 3: a queued tab" "$(tail -1 <<<"$out")" "home: no tab yet"
clear
echo "opened: term_x tab" > "$FAKE/handoff.out"
run at "$work/sub" home front-a
eq "case 3: exit 0" "$rc" 0
eq "case 3: the last line" "$(tail -1 <<<"$out")" "home: opened $home"
eq "case 3: the hand-off" "$(count "handoff --cwd $home --name front-a --model sonnet --effort high --prompt /sin-flow:coordinator front-a")" 1
eq "case 3: origin is the git top level" "$(cat "$(dir front-a)/origin")" "$work"
run f status
eq "case 3: a front that did not start is not in the list" "$out" "no fronts"
run f status front-a
eq "case 3: status of it exits 1" "$rc" 1
run at "$home" start front-a --takeover
eq "case 3: a takeover of it exits 1" "$rc" 1
case_done

reset
runrun
run at "$home" start front-a
eq "case 4: start in a folder with no coordinator file" "$rc" 0
eq "case 4: origin stays" "$(cat "$(dir front-a)/origin")" "$work"
eq "case 4: the request stays" "$(cat "$(dir front-a)/request.md")" "the request"
run at "$home" start front-a
eq "case 4: a second start exits 1" "$rc" 1
has "case 4: the message" "$out" "the front front-a exists"
clear
run at "$work" home front-a
eq "case 4: home of a started front exits 1" "$rc" 1
has "case 4: it names successor" "$out" "successor"
eq "case 4: no hand-off" "$(calls)" 0
at "$home" start front-b >/dev/null
[ ! -e "$(dir front-b)/origin" ] || fail "case 4: the home is no origin"
plain
at "$scratch" start front-c >/dev/null
eq "case 4: start writes origin outside a repo" "$(cat "$(dir front-c)/origin")" "$scratch"
case_done

clear
run at "$scratch" successor front-a
eq "case 5: the successor opens in origin" "$(count "handoff --cwd $work --name coordinator-front-a --model sonnet --effort high --prompt /sin-flow:coordinator front-a continue:")" 1
has "case 5: the log names the model" "$(tail -1 "$(dir front-a)/log.tsv")" "successor: sonnet"
echo "$scratch/absent" > "$(dir front-a)/origin"
run at "$work/sub" successor front-a
eq "case 5: an absent origin gives the current folder" "$(count "handoff --cwd $work/sub ")" 1
homed
run at "$work" successor front-a
eq "case 5: the option wins" "$(count "handoff --cwd $home ")" 1
rm "$(dir front-a)/origin"
run at "$work/sub" successor front-a
eq "case 5: a front with no origin gets one" "$(cat "$(dir front-a)/origin")" "$work"
case_done

run env ORCA_TERMINAL_HANDLE=term_new sin-flow-front start front-a --takeover
has "case 6: the old handle" "$out" "previous: term_coord"
run env ORCA_TERMINAL_HANDLE=term_new sin-flow-front start front-a --takeover
eq "case 6: the same handle exits 0" "$rc" 0
lacks "case 6: the same handle" "$out" "previous:"
printf 'run_fake1\t-\tx\n' > "$(dir front-a)/coordinator"
run env ORCA_TERMINAL_HANDLE=term_new sin-flow-front start front-a --takeover
lacks "case 6: no old handle" "$out" "previous:"
case_done

reset
runrun
mk front-d
addu front-d u1 -
sets front-d u1 task task_1 dispatch ctx_1
worker front-d u1 report note "a question" >/dev/null
printf '{"ok":true,"result":{"messageId":"msg_1"}}' > "$FAKE/send.json"
co answer front-d 1 owner "go on" >/dev/null
eq "case 7: a plain message keeps the dispatch" "$(cellof front-d u1 dispatch) $(cellof front-d u1 task)" "ctx_1 task_1"
printf '{"ok":true,"result":{"delivery":"follow_up","followUpOf":"ctx_1","dispatchId":"ctx_2","taskId":"task_2"}}' > "$FAKE/send.json"
co answer front-d 1 owner "one more task" >/dev/null
eq "case 7: a follow-up task gives its ids to the row" "$(cellof front-d u1 dispatch) $(cellof front-d u1 task)" "ctx_2 task_2"
clear
worker front-d u1 report done "ready" >/dev/null
eq "case 7: the report closes the newest dispatch" "$(count '--body ready --task-id task_2 --dispatch-id ctx_2 --json')" 1
worker front-d u1 report done --task task_3 --dispatch ctx_3 "later" >/dev/null
eq "case 7: the options win over the row" "$(count '--body later --task-id task_3 --dispatch-id ctx_3 --json')" 1
clear
run worker front-d u1 report done --dispatch ctx_3 "half"
eq "case 7: one id alone exits 2" "$rc" 2
eq "case 7: one id alone sends nothing" "$(calls)" 0
case_done

git -C "$work" remote add origin https://github.com/acme/app.git
mkdir -p "$FLOW_HOME/profiles/app"
printf -- '---\nkey: app\nrepo.slug: acme/app\n---\n' > "$FLOW_HOME/profiles/app/profile.md"
reset
run at "$work/sub" home front-e
eq "case 8: the profile key is the label" "$(count "handoff --cwd $home --name app front-e --model")" 1
eq "case 8: no workspace key" "$(count workspace)" 0
printf -- '---\nkey: app\nrepo.slug: acme/app\ncoordinator.label: ap\ncoordinator.workspace: side group\n---\n' > "$FLOW_HOME/profiles/app/profile.md"
clear
run at "$work/sub" home front-f
eq "case 8: the label of the profile" "$(count "handoff --cwd $home --name ap front-f --model")" 1
eq "case 8: the workspace of the profile" "$(count "workspace side group")" 1
clear
run env ORCA_WORKTREE_ID="r1::$work" bash -c 'cd "$1" && sin-flow-front home front-g' _ "$scratch"
eq "case 8: a shell in another folder keeps the start folder of the tab" "$(cat "$(dir front-g)/origin")" "$work"
run env ORCA_WORKTREE_ID="r1::$home::workspace:w9" bash -c 'cd "$1" && sin-flow-front home front-h' _ "$scratch"
eq "case 8: a shell that left the home is at home" "$out" "home: here"
case_done

reset
runrun
plain
unset FLOW_CONFIG_DIR
mkdir -p "$HOME/.claude-third"
printf '#!/usr/bin/env bash\nprintf "handoff dir=%%s %%s\\n" "${FLOW_CONFIG_DIR#"$HOME"/}" "$*" >> "$CALLS"\necho "opened: tab"\nexit "$(cat "$FAKE/handoff.rc" 2>/dev/null || echo 0)"\n' > "$scratch/stub/sin-flow-handoff"
mk front-i
clear
co successor front-i >/dev/null
eq "case 9: no account leaves the choice to the hand-off" "$(count "handoff dir= --cwd")" 1
CLAUDE_EFFORT=xhigh co successor front-i >/dev/null
eq "case 9: the effort of the tab wins over the grid" "$(count "--model sonnet --effort xhigh --prompt")" 1
clear
run env CLAUDE_EFFORT=xhigh ORCA_TERMINAL_HANDLE=term_coord sin-flow-front successor front-i third medium
eq "case 9: an account and an effort" "$rc $(count "handoff dir=.claude-third --cwd") $(count "--effort medium --prompt")" "0 1 1"
has "case 9: it says who moves" "$out" "account: third, for the coordinator only"
[ ! -e "$(dir front-i)/account" ] || fail "case 9: the account of the coordinator became the account of the units"
has "case 9: the log" "$(tail -1 "$(dir front-i)/log.tsv")" "successor: sonnet, effort medium, account third"
clear
co successor front-i low >/dev/null
eq "case 9: an effort alone" "$(count "handoff dir= --cwd") $(count "--effort low")" "1 1"
co account front-i third >/dev/null
clear
co successor front-i >/dev/null
eq "case 9: the account of the front holds for its coordinator" "$(count "handoff dir=.claude-third --cwd")" 1
co successor front-i main >/dev/null
eq "case 9: a named account wins, and the units keep theirs" "$(count "handoff dir=.claude --cwd") $(cat "$(dir front-i)/account")" "1 $HOME/.claude-third"
clear
run co successor front-i nobody
eq "case 9: an unknown account exits 1" "$rc $(calls)" "1 0"
has "case 9: its folder" "$out" "no account folder $HOME/.claude-nobody"
run co successor front-i third main
eq "case 9: two accounts exit 2" "$rc $(calls)" "2 0"
CLAUDE_EFFORT=auto co successor front-i >/dev/null
eq "case 9: an effort with no flag gives the grid" "$(count "--effort high")" 1
case_done

echo "front-home: $cases cases ok"
