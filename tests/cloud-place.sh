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
third="$HOME/.claude-third"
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
  list) printf 'main\t%s\t10\t1\t70\t1\t0\t1\nsecond\t%s\t95\t1\t5\t1\t0\t1\nthird\t%s\t20\t1\t40\t1\t0\t1\n' "$HOME/.claude" "$HOME/.claude-second" "$HOME/.claude-third" ;;
esac
STUB
cat > "$scratch/stub/claude" <<'STUB'
#!/usr/bin/env bash
case "$1" in --version) echo "2.1.358 (Claude Code)"; exit 0 ;; --help) echo "  --cloud [description]"; exit 0 ;; esac
printf 'config=%s %s\n' "${CLAUDE_CONFIG_DIR-unset}" "$*" >> "$SEEN/claude"
[ -z "${FAKE_CLOUD_FAIL:-}" ] || { echo "no route to the service"; exit 1; }
printf 'View: https://claude.ai/code/session_01AbC?from=cli\nResume with: claude --teleport session_01AbC\n'
STUB
cat > "$scratch/old/claude" <<'STUB'
#!/usr/bin/env bash
case "$1" in --version) echo "2.1.85 (Claude Code)"; exit 0 ;; --help) echo "  --teleport"; exit 0 ;; esac
echo "error: unknown option '--cloud'"
exit 1
STUB
printf '#!/usr/bin/env bash\nexit 1\n' > "$scratch/stub/gh"
chmod +x "$scratch/stub/"* "$scratch/old/"* "$plug/bin/"*
. "$root/tests/cloud-lib.sh"
no_real_claude "$scratch/tools"
export PATH="$scratch/old:$scratch/stub:$plug/bin:$PATH"

options() { jq -n --argjson o "$1" '{pluginConfigs: {"sin-flow@test": {options: $o}}}' > "$CLAUDE_CONFIG_DIR/settings.json"; }
profile() { printf -- '---\nkey: demo\nextends: family\nrepo.slug: o/demo\nrepo.path: %s\n%s---\n' "$scratch/product" "$1" > "$FLOW_HOME/profiles/demo/profile.md"; }
place() { sin-flow-cloud place "$@"; }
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

has "place: a profile with no cloud.stages is local" "$(place demo exec)" "local	the option handoff is tmux, and the profile demo names no cloud.stages"
has "check: off in one line" "$(sin-flow-cloud check "$product")" "off: the option handoff is tmux"
eq "check: off is one line" 1 "$(sin-flow-cloud check "$product" | wc -l | tr -d ' ')"
profile "$on"
has "place: a cloud that lacks the generated home is local" "$(place demo exec)" "local	the cloud is not ready: the cloud home is not generated"
sin-flow-cloud home --key demo >/dev/null
git -C "$FLOW_HOME" add -A
git -C "$FLOW_HOME" commit -q -m first
eq "place: a stage of cloud.stages goes to the cloud, whatever the hand-off is" "cloud	exec is a cloud stage of demo" "$(place demo sin-flow:exec)"
eq "place: a step with a key moves, and the unit stays in the cloud" "cloud	exec is a cloud stage of demo. A step that needs a key goes to After the merge (browser, database)" "$(place demo exec "$plan")"
eq "place: plan stays local" "local	plan measures with keys and asks you" "$(place demo plan)"
eq "place: ingest stays local" "local	ingest measures with keys and asks you" "$(place demo ingest)"
eq "place: another stage names the list" "local	the cloud stages of demo are: exec" "$(place demo review)"
has "place: an unknown key" "$(place nokey exec)" "local	no profile nokey"
eq "place: one line" 1 "$(place demo exec "$plan" | wc -l | tr -d ' ')"
has "place: no claude with --cloud is local" "$(PATH="$scratch/old:$plug/bin:$scratch/tools:/usr/bin:/bin" place demo exec)" "local	the cloud is not ready: no claude on PATH has the flag --cloud"
options '{"handoff":"cloud","cloud_stages":"none"}'
profile ""
has "check: the option none is off for a repo that names no stage" "$(sin-flow-cloud check "$product")" "off: the profile demo names no cloud.stages, and the option cloud_stages is none"
profile "$on"

start() { env FLOW_CWD="$product" FLOW_NAME=exec-12-3 FLOW_STAGE=sin-flow:exec FLOW_TARGET="$plan" FLOW_EXTRA="${extra:-}" FLOW_GOAL="" FLOW_TASK="" "$@" sin-flow-cloud start 2>&1; }
settle() { awk -F'\t' -v OFS='\t' 'NR > 1 { $13 = "closed" } { print }' "$FLOW_HOME/cloud-sessions.tsv" > "$scratch/t" && mv "$scratch/t" "$FLOW_HOME/cloud-sessions.tsv"; }
last() { tail -1 "$FLOW_HOME/cloud-sessions.tsv" | cut -f"$1"; }

echo '# Rule two' > "$HOME/.claude/rules/b.md"
out=$(start env)
has "start: the newest claude that knows --cloud runs, and not the first on PATH" "$out" "started: cloud session session_01AbC"
has "start: the account comes from sin-flow-account" "$out" "account: $second (the week has the most room)"
has "start: the pick names the stage" "$(cat "$SEEN/account")" "pick --stage exec --key demo"
has "start: the picked account" "$(grep '^config=' "$SEEN/claude" | tail -1)" "config=$second -n exec-12-3"
has "start: a new rule is in the cloud copy" "$out" "the cloud copy of the rules, the hooks and the options is new"
has "start: the pushed notes hold the new rule" "$(git -C "$scratch/notes.git" show main:cloud/home/rules/b.md)" "# Rule two"
has "start: the pushed plan has the block" "$(git -C "$scratch/notes.git" show main:work/demo/12-3/plan.md)" "## Cloud session"
has "start: the block names the list for the checks with a key" "$(cat "$plan")" "## After the merge"
has "start: the block has the lines of the parent profile" "$(cat "$plan")" "- The variable TEST_USER signs in"
eq "start: the block is before the first section" "## Cloud session" "$(grep -m1 '^## ' "$plan")"
has "start: the plan keeps its text" "$(cat "$plan")" "Run psql on the test database."
has "start: exec gets a goal" "$(cat "$FLOW_HOME/$(last 12)")" 'Work until this condition holds: work/demo/12-3/progress.md has "Plan 12-3: shipped <PR-URL>"'
out=$(start env)
eq "start: a second start adds no second block" 1 "$(grep -c '^## Cloud session' "$plan")"
lacks "start: an equal copy prints nothing" "$out" "the cloud copy of the rules"
settle

start env FLOW_CONFIG_DIR="$HOME/.claude" CLAUDE_CONFIG_DIR="$HOME/.claude" >/dev/null
has "start: the default account runs with no CLAUDE_CONFIG_DIR" "$(grep '^config=' "$SEEN/claude" | tail -1)" "config=unset -n exec-12-3"
eq "start: the default account is a dash in the table" - "$(last 7)"
start env FLOW_CONFIG_DIR= CLAUDE_CONFIG_DIR="$HOME/.claude/" >/dev/null
has "start: an empty FLOW_CONFIG_DIR is the default account" "$(grep '^config=' "$SEEN/claude" | tail -1)" "config=unset"
settle
options "{\"handoff\":\"cloud\",\"cloud_accounts\":\"~/.claude ~/.claude-third\"}"
out=$(start env)
has "start: an account with no cloud environment gives way to the one with the most room" "$out" "account: $third (.claude-second is not in cloud_accounts)"
has "start: that account runs" "$(grep '^config=' "$SEEN/claude" | tail -1)" "config=$third"
settle

echo "look at the page" > "$scratch/task.txt"
out=$(sin-flow-cloud task "$product" page-look "$scratch/task.txt" 2>&1)
has "task: a free task starts" "$out" 'for "page-look" (demo page-look)'
has "task: the prompt has the task" "$(cat "$FLOW_HOME/$(last 12)")" "4. look at the page"
eq "task: a free task has no stage" - "$(last 4)"
settle

out=$(start env FAKE_CLOUD_FAIL=1) && fail "return off: a failed start must fail" || ok
[ ! -f "$SEEN/handoff" ] && ok || fail "return off: nothing starts on this machine"
options '{"handoff":"cloud","cloud_return_minutes":5}'
out=$(start env FAKE_CLOUD_FAIL=1)
has "return: one line says so" "$out" "RETURNED demo 12-3: the cloud did not start it (claude --cloud exited 1"
has "return: the stage starts on this machine" "$(cat "$SEEN/handoff")" "FLOW_CLOUD=off --cwd $product --name exec-12-3 sin-flow:exec $plan"
eq "return: the row" failed "$(last 13)"
has "place: a start that failed a moment ago keeps the next one local" "$(place demo exec)" "local	the cloud is not ready: the last cloud start of demo failed less than 60 min ago"
has "place: after that time the cloud is tried again" "$(SIN_FLOW_CLOUD_RETRY_MINUTES=0 place demo exec)" "cloud	"
has "check: names the failed start" "$(sin-flow-cloud check "$product")" "✗	project	cloud-start"
: > "$SEEN/handoff"
rc=0
out=$(extra=" front: front-a unit: u1" start env FAKE_CLOUD_FAIL=1) || rc=$?
eq "return: a unit of a front exits 6" 6 "$rc"
has "return: a unit of a front gets the place local" "$(cat "$SEEN/front")" "set front-a u1 place local"
has "return: the coordinator reads what to do" "$out" "The place of u1 is local now. Open it again."
[ ! -s "$SEEN/handoff" ] && ok || fail "return: the coordinator opens a unit, not the start"
rc=0
out=$(start env FAKE_CLOUD_FAIL=1 FAKE_HANDOFF_RC=3) || rc=$?
[ "$rc" -ne 0 ] && ok || fail "return: a failed local start must fail"
has "return: a failed local start shows the first error" "$out" "claude --cloud exited 1"
out=$(start env)
has "return on: a good start is as before" "$out" "started: cloud session session_01AbC"

echo "cloud-place: $cases cases ok"
