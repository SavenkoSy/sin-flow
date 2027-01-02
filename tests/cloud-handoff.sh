#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { cases=$((cases + 1)); }
has() { case "$2" in *"$3"*) ok ;; *) fail "$1: want [$3] in [$2]" ;; esac; }
lacks() { case "$2" in *"$3"*) fail "$1: [$3] must not be in [$2]" ;; *) ok ;; esac; }

unset FLOW_FRONT FLOW_UNIT FLOW_FRONT_STAGE FLOW_FRONT_OPEN FLOW_CONFIG_DIR CLAUDE_CODE_ENTRYPOINT CLAUDE_CODE_REMOTE FLOW_CLOUD TMUX CMUX_WORKSPACE_ID ORCA_TERMINAL_HANDLE XDG_CONFIG_HOME $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
export __CFBundleIdentifier=none TERM_PROGRAM=none
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export HOME="$scratch/home" SIN_FLOW_CLOUD_NO_WATCH=1 SIN_FLOW_CLOUD_LOCK_TRIES=2
export CLAUDE_CONFIG_DIR="$HOME/.claude" FLOW_HOME="$HOME/.claude/sin-flow" FLOW_CONFIG_DIR="$HOME/.claude"
mkdir -p "$scratch/stub" "$FLOW_HOME/profiles/demo" "$FLOW_HOME/work/demo/12-3" "$FLOW_HOME/cloud/home" "$HOME/.config/sin-flow/cloud"
export CALLS="$scratch/calls"
: > "$CALLS"

cat > "$scratch/stub/curl" <<'EOF'
#!/usr/bin/env bash
{ printf 'curl %s\n' "$*"; printf 'stdin %s\n' "$(cat)"; } >> "$CALLS"
n=$(grep -c '^curl ' "$CALLS")
printf '{"claude_code_session_id":"session_%s","claude_code_session_url":"https://claude.ai/code/session_%s"}\n' "$n" "$n"
EOF
cat > "$scratch/stub/claude" <<'EOF'
#!/usr/bin/env bash
case "$1" in --version) echo "9.9.9 (Claude Code)"; exit 0 ;; --help) echo "  --cloud [description]"; exit 0 ;; esac
printf 'claude %s\n' "$*" >> "$CALLS"
case " $* " in *" --cloud "*) ;; *) exit 1 ;; esac
[ -t 0 ] && [ -t 1 ] || { echo "Error: --cloud requires an interactive terminal"; exit 1; }
echo $$ > "$CALLS.pid"
case "${FAKE_CLOUD:-ok}" in
  trust) printf '\033[1mTrust this folder?\033[0m\n'; exec sleep 30 ;;
  large) printf 'This repository is too large to upload (176.8 MB, limit 100 MB). Connect it on the web at https://claude.ai/connect-github\n'; exit 1 ;;
esac
printf '\033[32mCreated cloud session: Demo task\033[0m\nView: https://claude.ai/code/session_01AbC?from=cli&m=0\nResume with: claude --teleport session_01AbC\n'
[ "${FAKE_CLOUD:-ok}" != linger ] || exec sleep 30
EOF
printf '#!/usr/bin/env bash\nexit 1\n' > "$scratch/stub/memory_pressure"
printf '#!/bin/sh\ncat >/dev/null\n' > "$scratch/stub/pbcopy"
chmod +x "$scratch/stub/"*
. "$root/tests/cloud-lib.sh"
no_real_claude "$scratch/tools"
export PATH="$scratch/stub:$root/bin:$PATH"

options() { jq -n --argjson o "$1" '{pluginConfigs: {"sin-flow@test": {options: $o}}}' > "$CLAUDE_CONFIG_DIR/settings.json"; }
profile() { printf -- '---\nkey: demo\nrepo.slug: o/demo\n%s---\n' "$1" > "$FLOW_HOME/profiles/demo/profile.md"; }

git init -q --bare "$scratch/notes.git"
git init -q --bare "$scratch/product.git"
printf '/*\n!/.gitignore\n!/work/\n!/profiles/\n!/cloud/\n' > "$FLOW_HOME/.gitignore"
profile ""
echo plan > "$FLOW_HOME/work/demo/12-3/plan.md"
echo boot > "$FLOW_HOME/cloud/bootstrap.sh"
echo '{}' > "$FLOW_HOME/cloud/home/settings.json"
git -C "$FLOW_HOME" init -q -b main
git -C "$FLOW_HOME" remote add origin "$scratch/notes.git"
git -C "$FLOW_HOME" add -A
git -C "$FLOW_HOME" commit -q -m first

product="$scratch/product"
git init -q -b main "$product"
mkdir -p "$product/.claude"
printf -- '---\nkey: demo\n---\n' > "$product/.claude/flow.md"
echo code > "$product/app.txt"
git -C "$product" add app.txt
git -C "$product" commit -q -m first
git -C "$product" remote add origin "$scratch/product.git"
git -C "$product" push -q origin main
git -C "$product" checkout -q -b feat/12-3
echo more >> "$product/app.txt"
git -C "$product" commit -q -am second
product=$(cd "$product" && pwd -P)
plan="$FLOW_HOME/work/demo/12-3/plan.md"
printf 'FLOW_FIRE_URL=https://fire.test/v1/fire\nFLOW_FIRE_TOKEN=tok-secret-1\n' > "$HOME/.config/sin-flow/cloud/demo.env"
chmod 600 "$HOME/.config/sin-flow/cloud/demo.env"
settle() { awk -F'\t' -v OFS='\t' 'NR > 1 { $13 = "closed" } { print }' "$FLOW_HOME/cloud-sessions.tsv" > "$scratch/t" && mv "$scratch/t" "$FLOW_HOME/cloud-sessions.tsv"; }
again() { [ ! -f "$FLOW_HOME/cloud-sessions.tsv" ] || settle; run "$@"; }
run() { sin-flow-handoff --cwd "$product" "$@" 2>&1; }

options '{"handoff":"print"}'
out=$(run --name exec-12-3 exec "$plan")
has "no cloud option: the line is printed as before" "$out" "paste into a new terminal tab"
[ ! -s "$CALLS" ] && [ ! -f "$FLOW_HOME/cloud-sessions.tsv" ] || fail "no cloud option: nothing may start"
ok

options '{"handoff":"cloud"}'
out=$(run --name plan-12-3 plan "$plan")
has "a stage outside cloud_stages stays local" "$out" "paste into a new terminal tab"
[ ! -s "$CALLS" ] || fail "a local stage called a start command"
ok

out=$(run --probe --name exec-12-3 exec "$plan")
has "probe names the route" "$out" "route: trigger"
has "probe shows the request" "$out" '-d '"'"'{"text":"cloud/prompts/demo-12-3-exec-'
has "probe shows the stage line" "$out" "Invoke the skill sin-flow:exec with the Skill tool, argument: $plan"
has "probe shows the stage file for a session without the plugin" "$out" 'read skills/exec/SKILL.md in the plugin folder that the bootstrap prints'

has "probe shows the bootstrap line" "$out" "bash cloud/bootstrap.sh --key demo --id 12-3 --stage exec --notes-branch cloud/demo/12-3/"
lacks "probe never prints the token" "$out" "tok-secret-1"
[ ! -s "$CALLS" ] && [ ! -f "$FLOW_HOME/cloud-sessions.tsv" ] && [ ! -d "$FLOW_HOME/cloud/prompts" ] || fail "probe started or wrote something"
ok

mkdir -p "$FLOW_HOME/work/demo/12-3/cloud"
date > "$FLOW_HOME/work/demo/12-3/cloud/done"
printf 'sin-flow:exec\t%s\tcontinue: old\t\n' "$plan" > "$FLOW_HOME/work/demo/12-3/cloud/next"
out=$(run --name exec-12-3 --goal 'progress.md has "shipped"' exec "$plan")
has "the start line" "$out" "started: cloud session session_1 https://claude.ai/code/session_1"
cmp -s "$root/examples/cloud-bootstrap.sh" "$FLOW_HOME/cloud/bootstrap.sh" && ok || fail "a start copies the current bootstrap.sh into the notes"
[ ! -e "$FLOW_HOME/work/demo/12-3/cloud/done" ] && [ ! -e "$FLOW_HOME/work/demo/12-3/cloud/next" ] && ok || fail "a start keeps the done or next marker of an earlier session"
lacks "no local tab line after a cloud start" "$out" "opened:"
row=$(tail -1 "$FLOW_HOME/cloud-sessions.tsv")
has "the session id is in the run table" "$row" "	demo	12-3	exec	session_1	https://claude.ai/code/session_1	"
has "the row is open" "$row" "	open"
[ -f "$FLOW_HOME/work/demo/12-3/cloud/started-$(cut -f1 <<<"$row")" ] && ok || fail "a start writes the start time of the row it adds"
prompt=$(cut -f12 <<<"$row")
has "the request carries only the prompt path" "$(grep '^curl ' "$CALLS")" "{\"text\":\"$prompt\"}"
lacks "the token is not an argument" "$(grep '^curl ' "$CALLS")" "tok-secret-1"
has "the token goes through stdin" "$(grep '^stdin ' "$CALLS")" 'header = "Authorization: Bearer tok-secret-1"'
has "the notes repository holds the prompt" "$(git -C "$scratch/notes.git" show "main:$prompt")" 'Work until this condition holds: progress.md has "shipped"'
has "the notes repository holds the plan" "$(git -C "$scratch/notes.git" show main:work/demo/12-3/plan.md)" plan
[ "$(git -C "$scratch/product.git" rev-parse feat/12-3)" = "$(git -C "$product" rev-parse HEAD)" ] || fail "the work branch was not pushed"
ok

printf 'Plan 12-3: blocked: the cloud session ran no bootstrap in 20 min. Probable causes: x\nPlan 12-3: blocked: the gate needs a local file\n' > "$FLOW_HOME/work/demo/12-3/progress.md"
options '{"handoff":"cloud","cloud_max_live":1}'
: > "$CALLS"
has "a second start of a live task starts nothing" "$(run --name exec-12-3 exec "$plan")" "already: a cloud session works on demo 12-3"
[ ! -s "$CALLS" ] && ok || fail "a second start of a live task called the trigger"
awk -F'\t' -v OFS='\t' '$3 == "12-3" { $3 = "12-9" } { print }' "$FLOW_HOME/cloud-sessions.tsv" > "$scratch/t" && mv "$scratch/t" "$FLOW_HOME/cloud-sessions.tsv"
out=$(run --name exec-12-3 exec "$plan")
has "the cap queues the start" "$out" "queued: 1 cloud sessions are live, the cap is 1"
pushed=$(git -C "$scratch/notes.git" show main:work/demo/12-3/progress.md)
lacks "a start drops the no-bootstrap block line from the pushed notes" "$pushed" "ran no bootstrap"
has "a start keeps the other block lines in the pushed notes" "$pushed" "the gate needs a local file"
lacks "a start drops the no-bootstrap block line from the local notes" "$(cat "$FLOW_HOME/work/demo/12-3/progress.md")" "ran no bootstrap"
[ ! -s "$CALLS" ] || fail "a queued start called the trigger"
has "the queued row" "$(tail -1 "$FLOW_HOME/cloud-sessions.tsv")" "	queued"

options '{"handoff":"cloud","cloud_max_live":0}'
profile $'cloud.stages: none\n'
out=$(again --name exec-12-3 exec "$plan")
has "cloud.stages: none keeps the repo local" "$out" "paste into a new terminal tab"
profile ""
out=$(FLOW_CLOUD=off again --name exec-12-3 exec "$plan")
has "FLOW_CLOUD=off keeps one hand-off local" "$out" "paste into a new terminal tab"
[ ! -s "$CALLS" ] || fail "a local hand-off called the trigger"
ok

options '{"handoff":"print"}'
out=$(sin-flow-cloud check "$product")
[ "$out" = "$(printf '✓\tuser\tcloud\toff: the option handoff is print, and the profile demo names no cloud.stages\t')" ] && ok || fail "check: the cloud is off, want one line: [$out]"
options '{"handoff":"cloud","cloud_max_live":0}'
rows=$(sin-flow-cloud check "$product")
has "check: the trigger file is ok" "$rows" "✓	project	cloud-trigger	trigger file ok"
has "check: the notes remote is ok" "$rows" "✓	user	cloud-notes"
has "check: the account plugin is an owner step" "$rows" "?	user	cloud-plugin	no cloud session reported the plugin yet	owner: at claude.ai/customize/plugins"
has "check: the GitHub access is an owner step" "$rows" "?	project	cloud-github	no cloud session ran for demo yet	owner: at claude.ai/code connect GitHub"
has "setup check prints the cloud rows" "$(sin-flow-check "$product" 2>&1 || true)" "✓ project cloud-trigger  trigger file ok"
: > "$CALLS"
out=$(sin-flow-cloud probe "$product")
has "the probe prompt asks for the report" "$out" "probe-report.md"
has "the probe prompt runs the bootstrap" "$out" "bash cloud/bootstrap.sh --key demo --id cloud-probe"
[ ! -s "$CALLS" ] || fail "a probe print started a session"
ok
git init -q "$scratch/vmclone"
git -C "$scratch/vmclone" remote add origin "http://proxy@127.0.0.1:9/git/o/demo"
[ "$(CLAUDE_CODE_REMOTE=true sin-flow-profile key "$scratch/vmclone")" = demo ] && ok || fail "the profile key resolves from a proxy remote in the cloud"

mv "$HOME/.config/sin-flow/cloud/demo.env" "$scratch/demo.env"
has "check: a missing trigger file is an owner step" "$(sin-flow-cloud check "$product")" "✗	project	cloud-trigger	no trigger file for demo	owner: at claude.ai/code make a scheduled task"
: > "$CALLS"
out=$(again --name exec-12-3 exec "$plan")
has "no trigger file: the stage starts on this machine" "$out" "paste into a new terminal tab"
[ ! -s "$CALLS" ] && ok || fail "no trigger file: a start command ran"
rc=0
out=$(FLOW_CWD="$product" FLOW_NAME=exec-12-3 FLOW_STAGE=sin-flow:exec FLOW_TARGET="$plan" sin-flow-cloud start 2>&1) || rc=$?
[ "$rc" -ne 0 ] && ok || fail "no trigger file: want a failed start"
has "no trigger file: the owner step" "$out" "owner: make a scheduled task with an API trigger"
mv "$scratch/demo.env" "$HOME/.config/sin-flow/cloud/demo.env"

echo dirty >> "$product/app.txt"
rc=0
out=$(again --name exec-12-3 exec "$plan") || rc=$?
has "uncommitted changes stop the cloud start" "$out" "has changes that are not committed"
git -C "$product" checkout -q -- app.txt

profile $'cloud.route: cli\n'
: > "$CALLS"
out=$(again --name exec-12-3 exec "$plan")
has "the cli route starts claude --cloud" "$(cat "$CALLS")" "claude -n exec-12-3 --permission-mode auto --cloud This session runs one sin-flow task"
lacks "the cli route passes no model by default" "$(cat "$CALLS")" "--model"
has "the cli route asks for the notes clone" "$(cat "$CALLS")" 'git clone -q --depth 1 --filter=blob:none --sparse "$FLOW_NOTES_URL"'
has "the cli route runs claude in a terminal" "$out" "started: cloud session session_01AbC https://claude.ai/code/session_01AbC for"
row=$(tail -1 "$FLOW_HOME/cloud-sessions.tsv")
has "the cli session id and the URL without its query" "$row" "	session_01AbC	https://claude.ai/code/session_01AbC	"
lacks "no carriage return in the row" "$row" $'\r'
out=$(FAKE_CLOUD=linger SIN_FLOW_CLOUD_START_TIMEOUT=2 again --name exec-12-3 exec "$plan")
has "a claude that stays open after the session line still starts" "$out" "started: cloud session session_01AbC"
kill -0 "$(cat "$CALLS.pid")" 2>/dev/null && fail "the lingering claude still runs" || ok
rows_before=$(wc -l < "$FLOW_HOME/cloud-sessions.tsv")
rc=0
out=$(FAKE_CLOUD=trust SIN_FLOW_CLOUD_START_TIMEOUT=2 again --name exec-12-3 exec "$plan") || rc=$?
[ "$rc" -ne 0 ] || fail "time-out: want a failed start"
has "time-out: the GitHub connection is the first probable cause" "$out" "Probable causes: GitHub is not connected for the organization of this repository"
has "time-out: the connect page" "$out" "connect it at https://claude.ai/code and install the Claude GitHub App on it"
has "time-out: the hand-off hint" "$out" "Then hand off again"
has "time-out: the user step" "$out" "start claude one time in $product"
has "time-out: the local line is printed" "$out" "paste into a new terminal tab"
kill -0 "$(cat "$CALLS.pid")" 2>/dev/null && fail "time-out: the claude process still runs" || ok
[ "$(wc -l < "$FLOW_HOME/cloud-sessions.tsv")" -eq "$((rows_before + 1))" ] && ok || fail "time-out: want one row"
has "time-out: the row says that nothing runs" "$(tail -1 "$FLOW_HOME/cloud-sessions.tsv")" "	failed"
has "time-out: a session that comes late finds the off mark" "$(git -C "$scratch/notes.git" branch --list 'cloud/demo/12-3/*-off')" "-off"
rows=$(sin-flow-cloud check "$product")
has "check cli: the notes URL is an owner step" "$rows" "?	project	cloud-notes-url	FLOW_NOTES_URL of the cloud environment is not readable here"
has "check cli: no default environment is a warning" "$rows" "!	project	cloud-env	no default cloud environment is set	owner: run /remote-env in Claude Code and pick the environment of this repository"
lacks "check cli: the environment fix no longer names the notes URL" "$(grep 'cloud-env' <<< "$rows")" "Set FLOW_NOTES_URL"
has "check cli: the GitHub row names the organization" "$rows" "on the organization o, on this repository"
mkdir -p "$FLOW_HOME/work/demo/x/cloud"
: > "$FLOW_HOME/work/demo/x/cloud/bootstrap.report"
rows=$(sin-flow-cloud check "$product")
has "check cli: a report turns the notes URL row ok" "$rows" "✓	project	cloud-notes-url	a cloud session cloned the notes"
has "check cli: a report turns the GitHub row ok" "$rows" "✓	project	cloud-github	a cloud session reached this repository and the notes"
rm -r "$FLOW_HOME/work/demo/x"
rc=0
out=$(FAKE_CLOUD=large again --name exec-12-3 exec "$plan") || rc=$?
[ "$rc" -ne 0 ] || fail "too large: want a failed start"
has "too large: the error names the GitHub connect page" "$out" "too large to upload and GitHub is not connected to this account. Connect it at https://claude.ai/connect-github"
has "too large: the local line is printed" "$out" "paste into a new terminal tab"
options '{"handoff":"cloud","cloud_max_live":0,"cloud_model":"flag"}'
: > "$CALLS"
has "probe shows the terminal and the time limit" "$(run --probe --name exec-12-3 exec "$plan")" "(in a pseudo-terminal, at most 120 s)"
has "probe request names the permission mode" "$(run --probe --name exec-12-3 exec "$plan")" "claude -n exec-12-3 --permission-mode auto"
again --name exec-12-3 exec "$plan" >/dev/null
has "cloud_model: flag passes the model" "$(cat "$CALLS")" "--model $(sin-flow-profile model exec "$product" | cut -d' ' -f1)"
profile ""

options '{"handoff":"cloud","cloud_stages":"exec qa","cloud_max_live":0}'
: > "$CALLS"
out=$(run --name qa-12-3 --prompt "/sin-flow:qa demo 12-3")
has "a prompt hand-off of a cloud stage starts in the cloud" "$out" "started: cloud session"
has "its prompt names the skill" "$(git -C "$scratch/notes.git" show "main:$(tail -1 "$FLOW_HOME/cloud-sessions.tsv" | cut -f12)")" "Invoke the skill sin-flow:qa with the Skill tool, argument: demo 12-3"

profile $'repo.base: main\n'
git clone -q "$scratch/product.git" "$scratch/other" -b main
echo next > "$scratch/other/next.txt"
git -C "$scratch/other" add next.txt
git -C "$scratch/other" commit -q -m next
git -C "$scratch/other" push -q origin main
git -C "$product" checkout -q main
: > "$CALLS"
has "a base branch that is only behind starts from GitHub" "$(again --name exec-12-3 exec "$plan")" "started: cloud session"
echo own > "$product/own.txt"
git -C "$product" add own.txt
git -C "$product" commit -q -m own
: > "$CALLS"
has "a base branch with its own commit starts nothing" "$(again --name exec-12-3 exec "$plan" || true)" "the base branch main has commits that are not on GitHub. Start from a work branch"
[ ! -s "$CALLS" ] && ok || fail "a base branch with its own commit started a session"
git -C "$product" checkout -q feat/12-3
profile ""

options '{"handoff":"cloud"}'
: > "$CALLS"
out=$(CLAUDE_CODE_REMOTE=true again --name exec-12-3 exec "$plan")
has "inside a cloud session the hand-off continues in the session" "$out" "continue in this session: /sin-flow:exec $plan"
out=$(CLAUDE_CODE_REMOTE=true again --name exec-12-3 --level hard exec "$plan" "continue: wave 3 PR: none")
has "a continue hand-off is recorded" "$out" "recorded: the local machine starts the next cloud session"
expect=$(printf 'sin-flow:exec\t%s\tcontinue: wave 3 PR: none\thard' "$plan")
[ "$(cat "$FLOW_HOME/work/demo/12-3/cloud/next")" = "$expect" ] || fail "the next file: $(cat "$FLOW_HOME/work/demo/12-3/cloud/next")"
ok
[ ! -s "$CALLS" ] || fail "a cloud session started a cloud session"
ok

echo "cloud-handoff: $cases cases ok"
