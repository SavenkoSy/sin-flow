#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { cases=$((cases + 1)); }
has() { case "$2" in *"$3"*) ok ;; *) fail "$1: want [$3] in [$2]" ;; esac; }
lacks() { case "$2" in *"$3"*) fail "$1: [$3] must not be in [$2]" ;; *) ok ;; esac; }
eq() { [ "$2" = "$3" ] && ok || fail "$1: want [$2], got [$3]"; }

unset FLOW_FRONT FLOW_UNIT FLOW_FRONT_STAGE FLOW_FRONT_OPEN FLOW_CONFIG_DIR FLOW_CLOUD_TAB_TERMINAL CLAUDE_CODE_ENTRYPOINT CLAUDE_CODE_REMOTE FLOW_CLOUD TMUX CMUX_WORKSPACE_ID ORCA_TERMINAL_HANDLE XDG_CONFIG_HOME $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export HOME="$scratch/home" SIN_FLOW_CLOUD_NO_WATCH=1 SIN_FLOW_CLOUD_LOCK_TRIES=2
export CLAUDE_CONFIG_DIR="$HOME/.claude" FLOW_HOME="$HOME/.claude/sin-flow" SEEN="$scratch/seen"
second="$HOME/.claude-second"
third="$HOME/.claude-spare"
mkdir -p "$scratch/stub" "$scratch/old" "$SEEN" "$second" "$third" "$HOME/.claude/rules" "$FLOW_HOME/profiles/demo" "$FLOW_HOME/profiles/family" "$FLOW_HOME/work/demo/12-3"

plug="$scratch/plugin"
mkdir -p "$plug"
cp -R "$root/bin" "$root/examples" "$root/.claude-plugin" "$root/hooks" "$plug/"
printf '#!/usr/bin/env bash\necho "FLOW_CLOUD=${FLOW_CLOUD:-} $*" >> "$SEEN/handoff"\nexit "${FAKE_HANDOFF_RC:-0}"\n' > "$plug/bin/sin-flow-handoff"
printf '#!/usr/bin/env bash\necho "$*" >> "$SEEN/front"\n' > "$plug/bin/sin-flow-front"
cat > "$scratch/stub/sin-flow-account" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$SEEN/account"
case "$1" in
  pick) printf '%s\tthe week has the most room\n' "$HOME/.claude-second" ;;
  list) printf 'main\t%s\t10\t1\t70\t1\t0\t1\nsecond\t%s\t95\t1\t5\t1\t0\t1\nthird\t%s\t20\t1\t40\t1\t0\t1\n' "$HOME/.claude" "$HOME/.claude-second" "$HOME/.claude-spare" ;;
esac
STUB
cat > "$scratch/stub/claude" <<'STUB'
#!/usr/bin/env bash
case "$1" in --version) echo "2.1.358 (Claude Code)"; exit 0 ;; --help) echo "  --cloud [description]"; exit 0 ;; esac
printf 'config=%s %s\n' "${CLAUDE_CONFIG_DIR-unset}" "$*" >> "$SEEN/claude"
case "${FAKE:-}" in
  busy) mkdir "$FLOW_HOME/cloud-sessions.tsv.lock" ;;
  slow) exec sleep 30 ;;
  slow-alive) git -C "$FLOW_HOME" push -q origin "HEAD:refs/heads/$(tail -1 "$FLOW_HOME/cloud-sessions.tsv" | cut -f10)-boot"; exec sleep 30 ;;
  slow-offline) git -C "$FLOW_HOME" remote set-url origin /nowhere.git; exec sleep 30 ;;
esac
[ -z "${FAKE_CLOUD_FAIL:-}" ] || { echo "no route to the service"; exit 1; }
printf 'View: https://claude.ai/code/session_01AbC?from=cli\nResume with: claude --teleport session_01AbC\n'
STUB
cat > "$scratch/old/claude" <<'STUB'
#!/usr/bin/env bash
case "$1" in --version) echo "2.1.85 (Claude Code)"; exit 0 ;; --help) echo "  --teleport"; exit 0 ;; esac
echo "error: unknown option '--cloud'"
exit 1
STUB
cat > "$scratch/stub/curl" <<'STUB'
#!/usr/bin/env bash
cat >/dev/null
echo "$*" >> "$SEEN/curl"
[ -z "${FAKE_ANSWER:-}" ] || echo "$FAKE_ANSWER"
exit "${FAKE_RC:-0}"
STUB
printf '#!/usr/bin/env bash\nexit 1\n' > "$scratch/stub/gh"
printf '#!/usr/bin/env bash\necho "$*" >> "$SEEN/tmux"\n' > "$scratch/stub/tmux"
chmod +x "$scratch/stub/"* "$scratch/old/"* "$plug/bin/"*
. "$root/tests/cloud-lib.sh"
no_real_claude "$scratch/tools"
export PATH="$scratch/old:$scratch/stub:$plug/bin:$PATH"

options() { jq -n --argjson o "$1" '{pluginConfigs: {"sin-flow@test": {options: $o}}}' > "$CLAUDE_CONFIG_DIR/settings.json"; }
profile() { printf -- '---\nkey: demo\nextends: family\nrepo.slug: o/demo\nrepo.path: %s\n%s---\n' "$scratch/product" "$1" > "$FLOW_HOME/profiles/demo/profile.md"; }
on=$'cloud.stages: exec\ncloud.route: cli\n'

printf -- '---\nkey: family\n---\n' > "$FLOW_HOME/profiles/family/profile.md"
printf -- '- The variable TEST_USER signs in to the test environment.\n' > "$FLOW_HOME/profiles/family/cloud.md"
git init -q --bare "$scratch/notes.git"
git init -q --bare "$scratch/product.git"
printf '/*\n!/.gitignore\n!/work/\n!/profiles/\n!/cloud/\n' > "$FLOW_HOME/.gitignore"
plan="$FLOW_HOME/work/demo/12-3/plan.md"
printf '# Plan 12-3\n\nWhy: x\n\n## Unit 1\nOpen the page with Playwright. Run psql on the test database.\n' > "$plan"
echo '# Rule one' > "$HOME/.claude/rules/a.md"
options '{"handoff":"tmux"}'
profile ""
git -C "$FLOW_HOME" init -q -b main
git -C "$FLOW_HOME" remote add origin "$scratch/notes.git"
git init -q -b main "$scratch/product"
product="$scratch/product"
mkdir -p "$product/.claude"
printf -- '---\nkey: demo\n---\n' > "$product/.claude/flow.md"
echo code > "$product/app.txt"
git -C "$product" add app.txt
git -C "$product" commit -q -m first
git -C "$product" remote add origin "$scratch/product.git"
git -C "$product" push -q origin main
git -C "$product" checkout -q -b feat/12-3

profile "$on"
options '{"handoff":"cloud","cloud_return_minutes":5}'
sin-flow-cloud home --key demo >/dev/null
git -C "$FLOW_HOME" add -A
git -C "$FLOW_HOME" commit -q -m first
git -C "$FLOW_HOME" push -q origin main
table="$FLOW_HOME/cloud-sessions.tsv"
work="$FLOW_HOME/work/demo/12-3"

start() { env FLOW_CWD="$product" FLOW_NAME=exec-12-3 FLOW_STAGE=sin-flow:exec FLOW_TARGET="$plan" FLOW_EXTRA="" FLOW_GOAL="" FLOW_TASK="" FLOW_CONFIG_DIR= SIN_FLOW_CLOUD_START_TIMEOUT=2 "$@" sin-flow-cloud start 2>&1; }
watch_once() { env SIN_FLOW_CLOUD_START_TIMEOUT=2 "$@" sin-flow-cloud watch --once 2>&1; }
last() { tail -1 "$table" | cut -f"$1"; }
cloud_starts() { cat "$SEEN/claude" 2>/dev/null | grep -c '^config=.* --cloud This session runs' || true; }
local_starts() { cat "$SEEN/handoff" 2>/dev/null | grep -c . || true; }
marks() { git -C "$scratch/notes.git" branch --list "$(last 10)-$1" | wc -l | tr -d ' '; }
fresh() {
  rm -rf "$SEEN" "$table.lock"
  mkdir -p "$SEEN"
  git -C "$FLOW_HOME" remote set-url origin "$scratch/notes.git"
  [ ! -f "$table" ] || { awk -F'\t' -v OFS='\t' 'NR > 1 { $13 = "closed"; $1 = "old" NR } { print }' "$table" > "$scratch/t" && mv "$scratch/t" "$table"; }
}
older() { local f; for f in "$work/cloud/sent-$(last 1)" "$work/cloud/started-$(last 1)"; do [ ! -f "$f" ] || echo 20260101T000000Z > "$f"; done; }

fresh
out=$(start env FAKE=busy)
has "a row that cannot be written after the start: the start is said" "$out" "started: cloud session session_01AbC"
has "a row that cannot be written: it is said" "$out" "its row is not complete"
eq "a row that cannot be written: one cloud start and no local one" "1 0" "$(cloud_starts) $(local_starts)"
eq "a row that cannot be written: it says starting" starting "$(last 13)"
rmdir "$table.lock"
out=$(start env)
has "the next call finds the row" "$out" "already: a cloud start of demo 12-3 was sent at"
eq "the next call starts nothing" "1 0" "$(cloud_starts) $(local_starts)"
git -C "$FLOW_HOME" push -q origin "HEAD:refs/heads/$(last 10)-boot"
watch_once env >/dev/null
eq "the watcher completes the row from the boot mark" "open unknown" "$(last 13) $(last 5)"
older
watch_once env >/dev/null
eq "a session with a boot mark stays in the cloud" "open 0" "$(last 13) $(local_starts)"

fresh
out=$(start env FAKE=slow)
has "no answer and no boot mark: the task comes back" "$out" "RETURNED demo 12-3: the cloud did not start it (claude --cloud did not finish in 2 s"
eq "no answer: one local start, and the off mark is there first" "1 1 failed" "$(local_starts) $(marks off) $(last 13)"

fresh
out=$(start env FAKE=slow-alive)
has "no answer and a boot mark: the cloud session keeps the task" "$out" "started: cloud session unknown"
eq "no answer and a boot mark: no local start and no off mark" "0 0 open" "$(local_starts) $(marks off) $(last 13)"

fresh
out=$(start env FAKE=slow-offline)
has "no answer and no notes remote: it is undecided" "$out" "unknown: the cloud gave no answer for"
eq "undecided: nothing starts here" "0 unknown" "$(local_starts) $(last 13)"
out=$(start env)
eq "undecided: the next call starts nothing" "1 0" "$(cloud_starts) $(local_starts)"
older
watch_once env >/dev/null
eq "undecided: the watcher waits while the remote is away" "0 unknown" "$(local_starts) $(last 13)"
git -C "$FLOW_HOME" remote set-url origin "$scratch/notes.git"
out=$(watch_once env)
eq "undecided: the watcher brings it back one time" "1 1 returned" "$(local_starts) $(marks off) $(last 13)"
watch_once env >/dev/null
eq "undecided: and not a second time" 1 "$(local_starts)"

fresh
printf '#!/bin/sh\nwhile read old new ref; do case "$new $ref" in 0000*) ;; *-off) git update-ref "${ref%%-off}-boot" "$new" ;; esac; done\n' > "$scratch/notes.git/hooks/post-receive"
chmod +x "$scratch/notes.git/hooks/post-receive"
out=$(start env)
older
out=$(watch_once env)
rm "$scratch/notes.git/hooks/post-receive"
eq "a boot mark that comes with the off mark: the session keeps the task" "0 0 open" "$(local_starts) $(marks off) $(last 13)"
git -C "$scratch/notes.git" branch -q -D "$(last 10)-boot"
watch_once env >/dev/null
eq "a session that saw the off mark took its boot mark away: the task comes back" "1 returned" "$(local_starts) $(last 13)"

fresh
start env FAKE=slow SIN_FLOW_CLOUD_START_TIMEOUT=25 FLOW_CLOUD_CHILD=1 > "$scratch/killed.out" 2>&1 &
for i in $(seq 1 300); do [ "$(cloud_starts)" != 1 ] || break; sleep 0.1; done
eq "a caller that dies: the row is there before the launch" starting "$(last 13)"
pkill -9 -f "$plug/bin/sin-flow-cloud start" || true
wait 2>/dev/null || true
out=$(start env)
has "a caller that dies: the next call finds it" "$out" "already: a cloud start of demo 12-3"
eq "a caller that dies: no second session" "1 0" "$(cloud_starts) $(local_starts)"
out=$(sin-flow-cloud drop demo 12-3)
eq "drop: the row is closed and the off mark is there" "dropped: demo 12-3  closed 1" "$out $(last 13) $(marks off)"
has "drop: nothing to drop" "$(sin-flow-cloud drop demo 12-3 2>&1 || true)" "no live cloud session for demo 12-3"
start env >/dev/null
eq "drop: the task can start again" "2 open" "$(cloud_starts) $(last 13)"

fresh
start env >/dev/null
awk -F'\t' -v OFS='\t' '{ if (NR > 1 && $13 == "open") { $13 = "queued"; $5 = "-"; $6 = "-" } print }' "$table" > "$scratch/t" && mv "$scratch/t" "$table"
rm -f "$work/cloud/"started-* "$work/cloud/"sent-*
rc=0
out=$(watch_once env FAKE=busy) || rc=$?
eq "a busy table does not end the watcher" "0 starting 2" "$rc $(last 13) $(cloud_starts)"
rmdir "$table.lock"
watch_once env >/dev/null
eq "the next pass starts no second session" 2 "$(cloud_starts)"

refuse_off() {
  printf '#!/bin/sh\nwhile read old new ref; do case "$ref" in %s) exit 1 ;; esac; done\n' "$1" > "$scratch/notes.git/hooks/pre-receive"
  chmod +x "$scratch/notes.git/hooks/pre-receive"
}
allow() { rm -f "$scratch/notes.git/hooks/pre-receive"; }
ago() { local e=$(( $(date -u +%s) - $1 * 60 )); date -u -r "$e" +%Y%m%dT%H%M%SZ 2>/dev/null || date -u -d "@$e" +%Y%m%dT%H%M%SZ; }
sent() { local f; for f in sent started; do [ ! -f "$work/cloud/$f-$(last 1)" ] || ago "$1" > "$work/cloud/$f-$(last 1)"; done; }

for back in 0 5; do
  options "{\"handoff\":\"cloud\",\"cloud_return_minutes\":$back,\"cloud_local\":\"tmux\"}"
  fresh
  : > "$work/progress.md"
  refuse_off '*-off'
  out=$(start env FAKE=slow)
  eq "refused mark, return $back: undecided" "unknown 0" "$(last 13) $(local_starts)"
  sent 12
  watch_once env >/dev/null
  watch_once env >/dev/null
  eq "refused mark, return $back: two refusals wait" unknown "$(last 13)"
  : > "$SEEN/tmux"
  out=$(watch_once env)
  eq "refused mark, return $back: the third one is the end, and nothing starts here" "blocked 0" "$(last 13) $(local_starts)"
  has "refused mark, return $back: the watcher says the cause" "$out" "refuses the mark that calls it off"
  has "refused mark, return $back: the ledger says it, so the coordinator reads it" "$(cat "$work/progress.md")" "Plan 12-3: blocked: it runs neither here nor surely in the cloud"
  eq "refused mark, return $back: the user gets one line in a tab" 1 "$(grep -c 'blocked-12-3' "$SEEN/tmux")"
  out=$(start env) && fail "refused mark, return $back: a new start must wait" || ok
  has "refused mark, return $back: a new start says why" "$out" "is not called off"
  eq "refused mark, return $back: no second session" "1 0" "$(cloud_starts) $(local_starts)"
  allow
  start env >/dev/null
  eq "refused mark, return $back: it starts when the mark is there" "2 open" "$(cloud_starts) $(last 13)"
done

fresh
start env FAKE=slow-offline >/dev/null
sent 16
watch_once env >/dev/null
watch_once env >/dev/null
eq "no remote: two passes wait" unknown "$(last 13)"
out=$(watch_once env)
eq "no remote: told after 15 minutes" blocked "$(last 13)"
has "no remote: the cause" "$out" "the notes repository is not reachable"
git -C "$FLOW_HOME" remote set-url origin "$scratch/notes.git"

requeue() {
  start env >/dev/null
  awk -F'\t' -v OFS='\t' '{ if (NR > 1 && $13 == "open") { $13 = "queued"; $5 = "-"; $6 = "-" } print }' "$table" > "$scratch/t" && mv "$scratch/t" "$table"
  rm -f "$work/cloud/"started-* "$work/cloud/"sent-*
  echo stale > "$FLOW_HOME/cloud/bootstrap.sh"
  git -C "$FLOW_HOME" commit -q -am stale
  git -C "$FLOW_HOME" push -q origin main
}
for how in slow none; do
  fresh
  requeue
  refuse_off 'refs/heads/main'
  watch_once env FAKE=$how >/dev/null
  case "$how" in slow) want=unknown ;; none) want=open ;; esac
  eq "notes not pushed, answer $how: the state" "$want 0" "$(last 13) $(local_starts)"
  sent 14
  watch_once env >/dev/null
  eq "notes not pushed, answer $how: 14 minutes wait" "$want" "$(last 13)"
  sent 16
  out=$(watch_once env)
  eq "notes not pushed, answer $how: told after 15 minutes" "blocked 0" "$(last 13) $(local_starts)"
  has "notes not pushed, answer $how: the cause" "$out" "the notes were not pushed before the start"
  allow
done

options '{"handoff":"cloud","cloud_return_minutes":5}'
watcher() { cat "$FLOW_HOME/cloud-watch.lock/pid" 2>/dev/null || true; }
wait_watcher() { local i; for i in $(seq 1 100); do [ -z "$(watcher)" ] || return 0; sleep 0.1; done; fail "$1: no watcher"; }
live() { env -u SIN_FLOW_CLOUD_NO_WATCH SIN_FLOW_CLOUD_INTERVAL=30 "$@"; }
fresh
(exec env -u SIN_FLOW_CLOUD_NO_WATCH SIN_FLOW_CLOUD_INTERVAL=30 perl -e 'setpgrp(0, 0); exec @ARGV' env FLOW_CLOUD_CHILD=1 FAKE=slow SIN_FLOW_CLOUD_START_TIMEOUT=25 FLOW_CWD="$product" FLOW_NAME=exec-12-3 FLOW_STAGE=sin-flow:exec FLOW_TARGET="$plan" FLOW_CONFIG_DIR= sin-flow-cloud start > "$scratch/group.out" 2>&1) &
group=$!
for i in $(seq 1 300); do [ "$(cloud_starts)" != 1 ] || break; sleep 0.1; done
wait_watcher "a start"
pid=$(watcher)
kill -9 -- "-$group" 2>/dev/null && ok || fail "the start has no process group of its own"
wait 2>/dev/null || true
kill -0 "$pid" 2>/dev/null && ok || fail "the end of the process group of the start ends the watcher"
eq "a killed start leaves its row" starting "$(last 13)"
[ "$(ps -p "$pid" -o pgid= | tr -d ' ')" != "$group" ] && ok || fail "the watcher is in the group of the start"
for call in "list" "check $product" "place demo exec"; do
  kill -9 "$(watcher)"
  echo $$ > "$FLOW_HOME/cloud-watch.lock/pid"
  began=$SECONDS
  out=$(live sin-flow-cloud $call)
  [ $((SECONDS - began)) -lt 20 ] && ok || fail "$call waits for the watcher"
  for i in $(seq 1 100); do [ "$(watcher)" = "$$" ] || break; sleep 0.1; done
  [ -n "$(watcher)" ] && [ "$(watcher)" != "$$" ] && kill -0 "$(watcher)" 2>/dev/null && ok || fail "$call does not start a dead watcher again"
done
pid=$(watcher)
live sin-flow-cloud list >/dev/null
sleep 1
eq "a watcher that runs stays the only one" "$pid" "$(watcher)"
kill -9 "$pid"
rm -r "$FLOW_HOME/cloud-watch.lock"

mkdir -p "$HOME/.config/sin-flow/cloud"
printf 'FLOW_FIRE_URL=https://fire.test/x\nFLOW_FIRE_TOKEN=t\n' > "$HOME/.config/sin-flow/cloud/demo.env"
profile $'cloud.stages: exec\ncloud.route: trigger\n'
fresh
out=$(start env FAKE_RC=28)
has "trigger: the call has a time limit" "$(cat "$SEEN/curl")" "--max-time 2"
has "trigger: no answer" "$out" "RETURNED demo 12-3: the cloud did not start it (the trigger gave no answer that names a session"
eq "trigger: no answer pushes the off mark" "1 1" "$(marks off) $(local_starts)"
fresh
out=$(start env FAKE_ANSWER='{"error":{"message":"no such trigger"}}')
has "trigger: an error is an answer" "$out" "the trigger did not start a session: no such trigger"
eq "trigger: an error comes back" "failed 1" "$(last 13) $(local_starts)"

profile "$on"
fresh
printf '# Rule three\n' > "$HOME/.claude/rules/c.md"
mkdir -p "$scratch/badcp"
printf '#!/bin/sh\ncase "$*" in */rules/c.md*) echo "cp: disk full" >&2; exit 1 ;; esac\nexec %s "$@"\n' "$(command -v cp)" > "$scratch/badcp/cp"
chmod +x "$scratch/badcp/cp"
out=$(start env PATH="$scratch/badcp:$PATH")
has "a refresh that fails says so" "$out" "the cloud copy of the rules is the old one, because the refresh failed: cp: disk full"
has "a refresh that fails does not stop the start" "$out" "started: cloud session"
[ -f "$FLOW_HOME/cloud/home/rules/a.md" ] && [ ! -f "$FLOW_HOME/cloud/home/rules/c.md" ] && ok || fail "a refresh that fails changed the copy"

echo "cloud-once: $cases cases ok"
