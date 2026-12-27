#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(cd "$(mktemp -d)" && pwd -P)
tab_pid=""
trap '[ -z "$tab_pid" ] || kill "$tab_pid" 2>/dev/null || true; rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; [ ! -f "${log:-}" ] || sed 's/^/  log: /' "$log" >&2; exit 1; }
ok() { cases=$((cases + 1)); }
has() { case "$2" in *"$3"*) ok ;; *) fail "$1: want [$3] in [$2]" ;; esac; }
lacks() { case "$2" in *"$3"*) fail "$1: [$3] must not be in [$2]" ;; *) ok ;; esac; }
wait_for() {
  local i
  for i in $(seq 1 100); do
    grep -qF -- "$2" "$3" 2>/dev/null && { ok; return 0; }
    sleep 0.1
  done
  fail "$1: want [$2] in $3"
}

unset FLOW_FRONT FLOW_UNIT FLOW_FRONT_STAGE FLOW_FRONT_OPEN FLOW_CONFIG_DIR CLAUDE_CODE_REMOTE CLAUDE_CODE_ENTRYPOINT FLOW_CLOUD TMUX CMUX_WORKSPACE_ID ORCA_TERMINAL_HANDLE XDG_CONFIG_HOME $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
export __CFBundleIdentifier=none TERM_PROGRAM=none
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export HOME="$scratch/home" SIN_FLOW_CLOUD_NO_WATCH=1 SIN_FLOW_CLOUD_LOCK_TRIES=2
export CLAUDE_CONFIG_DIR="$HOME/.claude" FLOW_HOME="$HOME/.claude/sin-flow" FLOW_CONFIG_DIR="$HOME/.claude"
export CALLS="$scratch/calls" FAKE="$scratch/fake"
mkdir -p "$scratch/stub" "$FAKE" "$FLOW_HOME/profiles/demo" "$FLOW_HOME/work/demo/12-3" "$FLOW_HOME/cloud/home" "$HOME/.config/sin-flow/cloud"
: > "$CALLS"

cat > "$scratch/stub/gh" <<'EOF'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >> "$CALLS"
[ "$1" = api ] || exit 1
path=$2
shift 2
query=.
[ "${1:-}" != --jq ] || query=$2
case "$path" in
  repos/o/demo/compare/*) file=compare.json ;;
  repos/o/demo/pulls\?*) file=pulls.json ;;
  repos/o/demo/commits/*/check-runs*) file=checks.json ;;
  *) exit 1 ;;
esac
[ -f "$FAKE/$file" ] || exit 1
jq -r "$query" "$FAKE/$file"
EOF
cat > "$scratch/stub/claude" <<'EOF'
#!/usr/bin/env bash
case "$1" in --version) echo "9.9.9 (Claude Code)"; exit 0 ;; --help) echo "  --cloud [description]"; exit 0 ;; esac
printf 'claude %s | cwd %s | branch %s\n' "$*" "$PWD" "$(git branch --show-current 2>/dev/null)" >> "$CALLS"
case " $* " in
  *" --teleport "*" -p "*) jq -cn --arg r "fake answer to: $4" '{type: "result", result: $r}' ;;
  *" -p "*" --cloud "*) jq -cn --arg s "$4" '{ok: true, session_id: $s, url: ("https://claude.ai/code/" + $s)}' ;;
  *" --cloud "*)
    printf 'Created cloud session: Demo\nView: https://claude.ai/code/session_01AbC?from=cli&m=0\nResume with: claude --teleport session_01AbC\n' ;;
  *) exit 1 ;;
esac
EOF
cat > "$scratch/stub/tmux" <<'EOF'
#!/usr/bin/env bash
printf 'tmux %s\n' "$*" >> "$CALLS"
EOF
chmod +x "$scratch/stub/"*
. "$root/tests/cloud-lib.sh"
no_real_claude "$scratch/tools"
export PATH="$scratch/stub:$root/bin:$PATH"

options() { jq -n --argjson o "$1" '{pluginConfigs: {"sin-flow@test": {options: $o}}}' > "$CLAUDE_CONFIG_DIR/settings.json"; }
printf -- '---\nkey: demo\nrepo.slug: o/demo\nrepo.base: main\ncloud.route: cli\n---\n' > "$FLOW_HOME/profiles/demo/profile.md"

git init -q --bare "$scratch/notes.git"
git init -q --bare "$scratch/product.git"
printf '/*\n!/.gitignore\n!/work/\n!/profiles/\n!/cloud/\n' > "$FLOW_HOME/.gitignore"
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
git -C "$product" push -q origin feat/12-3
plan="$FLOW_HOME/work/demo/12-3/plan.md"

options '{"handoff":"cloud","cloud_max_live":0,"cloud_local":"tmux"}'
out=$(sin-flow-handoff --cwd "$product" --name exec-12-3 exec "$plan" 2>&1)
has "the start line" "$out" "started: cloud session session_01AbC"
has "the tab is opened after the start" "$out" 'opened: tmux tab "exec-12-3" that shows the cloud session'
tmux_call=$(grep '^tmux ' "$CALLS")
has "the tab has the name of the local tab" "$tmux_call" "tmux new-window -c $product -n exec-12-3"
has "the tab runs the tab loop of the session" "$tmux_call" "sin-flow-cloud tab session_01AbC --cwd $product"

options '{"handoff":"cloud","cloud_max_live":0,"cloud_local":"tmux","cloud_tab":"off"}'
awk -F'\t' -v OFS='\t' 'NR > 1 { $13 = "closed" } { print }' "$FLOW_HOME/cloud-sessions.tsv" > "$scratch/t" && mv "$scratch/t" "$FLOW_HOME/cloud-sessions.tsv"
: > "$CALLS"
out=$(sin-flow-handoff --cwd "$product" --name exec-12-3 exec "$plan" 2>&1)
has "tab off: the start still runs" "$out" "started: cloud session session_01AbC"
lacks "tab off: no tab line" "$out" "opened: tmux"
has "tab off: the command of the tab is printed" "$out" "to see it in a terminal tab, run: cd $product && "
[ -z "$(grep '^tmux ' "$CALLS" || true)" ] && ok || fail "tab off: tmux was called"

options '{"handoff":"cloud","cloud_tab_interval":1}'
commit_json() { jq -n --argjson c "$1" '{commits: $c}' > "$FAKE/compare.json"; }
commit_json '[{"sha":"aaaa1111aaaa","commit":{"message":"feat: first step\n\nbody"}}]'
fifo="$scratch/input"
mkfifo "$fifo"
log="$scratch/tab.log"
: > "$CALLS"
sin-flow-cloud tab session_01AbC --cwd "$product" < "$fifo" > "$log" 2>&1 &
tab_pid=$!
exec 7>"$fifo"
wait_for "the first commit is printed" "commit aaaa1111 feat: first step" "$log"
has "the branch of the run table is read" "$(head -1 "$log")" "branch feat/12-3"
commit_json '[{"sha":"aaaa1111aaaa","commit":{"message":"feat: first step"}},{"sha":"bbbb2222bbbb","commit":{"message":"fix: second step"}}]'
wait_for "a new commit is printed" "commit bbbb2222 fix: second step" "$log"
sleep 1.5
[ "$(grep -c 'commit aaaa1111' "$log")" = 1 ] && ok || fail "the first commit is printed more than once"
lacks "no PR line before a PR exists" "$(cat "$log")" "PR #"

printf '%s\n' '[{"number":7,"state":"open","draft":false,"merged_at":null,"html_url":"https://github.com/o/demo/pull/7","head":{"sha":"bbbb2222bbbb"}}]' > "$FAKE/pulls.json"
printf '%s\n' '{"check_runs":[{"status":"in_progress","conclusion":null},{"status":"completed","conclusion":"success"}]}' > "$FAKE/checks.json"
wait_for "the PR state is printed" "PR #7 open https://github.com/o/demo/pull/7" "$log"
wait_for "the checks state is printed" "checks of PR #7: 1 passed, 1 pending" "$log"
has "the PR is looked up by its branch" "$(cat "$CALLS")" "repos/o/demo/pulls?head=o:feat/12-3&state=all"
printf '%s\n' '{"check_runs":[{"status":"completed","conclusion":"failure"},{"status":"completed","conclusion":"success"}]}' > "$FAKE/checks.json"
wait_for "a checks change is printed" "checks of PR #7: 1 failed, 1 passed" "$log"
sleep 1.5
[ "$(grep -c 'PR #7 open' "$log")" = 1 ] && ok || fail "the same PR state is printed more than once"

echo "please run the gate again" >&7
wait_for "a typed line is sent" "sent" "$log"
has "the line goes to the session with -p and --cloud" "$(cat "$CALLS")" "claude -p please run the gate again --cloud session_01AbC --output-format json"

before=$(git -C "$product" branch --show-current)
echo "?" >&7
wait_for "? prints the answer of the session" "fake answer to: Answer in five lines or fewer" "$log"
ask_call=$(grep -- '--teleport' "$CALLS" | tail -1)
has "? reads the session with teleport" "$ask_call" "claude --teleport session_01AbC -p Answer in five lines or fewer"
has "? uses the cheap model of the grid" "$ask_call" "--model $(sin-flow-profile model cheap "$product" | cut -d' ' -f1)"
lacks "? does not run in the checkout of the user" "$ask_call" "cwd $product |"
[ "$(git -C "$product" branch --show-current)" = "$before" ] && ok || fail "? changed the branch of the checkout"
[ -z "$(git -C "$product" status --porcelain --untracked-files=no)" ] && ok || fail "? changed the checkout: $(git -C "$product" status --porcelain)"
[ "$(grep -c -- '-p please run the gate again' "$CALLS")" = 1 ] && ok || fail "? sent something to the cloud session"

printf '%s\n' '[{"number":7,"state":"closed","draft":false,"merged_at":"2099-12-19T10:00:00Z","html_url":"https://github.com/o/demo/pull/7","head":{"sha":"bbbb2222bbbb"}}]' > "$FAKE/pulls.json"
rc=0
for i in $(seq 1 100); do kill -0 "$tab_pid" 2>/dev/null || break; sleep 0.1; done
wait "$tab_pid" || rc=$?
tab_pid=""
exec 7>&-
[ "$rc" -eq 0 ] && ok || fail "the tab loop ends with $rc after the merge"
has "the merge is printed" "$(cat "$log")" "PR #7 merged https://github.com/o/demo/pull/7"
expect_one() { [ "$2" = "$3" ] && ok || fail "$1: want [$2], got [$3]"; }
expect_one "the end runs no teleport call, only ? does" 1 "$(grep -c -- '--teleport' "$CALLS")"
has "the end prints the link of the session" "$(cat "$log")" "the session and its last message: https://claude.ai/code/session_01AbC"
has "the end prints the PR URL" "$(tail -1 "$log")" "PR merged: https://github.com/o/demo/pull/7"

sed -i.bak 's/2099-12-19/2020-12-19/' "$FAKE/pulls.json"
sin-flow-cloud tab session_01AbC --cwd "$product" < /dev/null > "$scratch/old.log" 2>&1 &
tab_pid=$!
wait_for "a PR that merged before the start is named" "PR #7 merged before this session started" "$scratch/old.log"
sleep 1.5
kill -0 "$tab_pid" 2>/dev/null && ok || fail "a PR that merged before the start ends the tab"
[ "$(grep -c 'before this session started' "$scratch/old.log")" = 1 ] && ok || fail "the old PR is named more than once"
table="$FLOW_HOME/cloud-sessions.tsv"
awk -F'\t' -v OFS='\t' 'NR > 1 { $13 = "returned" } { print }' "$table" > "$table.new" && mv "$table.new" "$table"
wait_for "a session that came back is said in its tab" "The work runs on this machine now, in its own tab." "$scratch/old.log"
wait "$tab_pid" || fail "the tab of a session that came back ends with an error"
tab_pid=""
ok

echo "cloud-tab: $cases cases ok"
