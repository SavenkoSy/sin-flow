#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
tally="$scratch/tally.txt"
: > "$tally"

fail() { echo "FAIL: $*" >&2; exit 1; }

plugin="$scratch/plugin"
home="$scratch/home"
flow="$scratch/flow"
mkdir -p "$plugin/hooks/scripts" "$plugin/bin" "$home/.claude/sin-flow/work/shop/1/qa" "$flow" "$scratch/plain" "$scratch/q" "$scratch/w/board" "$scratch/board" "$scratch/fresh"
cp "$root/hooks/scripts/agent-guard.sh" "$root/hooks/scripts/segments.sh" "$plugin/hooks/scripts/"
cp -R "$root/agents" "$plugin/agents"
cat > "$plugin/bin/sin-flow-profile" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  key) [ -z "${STUB_NOKEY:-}" ] && echo shop || true ;;
  *) case "${3:-}" in repo.base) echo develop ;; repo.fork) echo "${STUB_FORK:-}" ;; esac ;;
esac
STUB
chmod +x "$plugin/bin/sin-flow-profile"
guard="$plugin/hooks/scripts/agent-guard.sh"
git init -q "$home/.claude/inner"

mk_repo() {
  local dir=$scratch/$1 branch=$2 staged=${3:-}
  git init -q -b "$branch" "$dir"
  echo a > "$dir/a.txt"
  git -C "$dir" add a.txt
  git -C "$dir" commit -q -m init
  [ -z "$staged" ] || { mkdir -p "$dir/$(dirname "$staged")"; echo s > "$dir/$staged"; git -C "$dir" add "$staged"; }
}
mk_repo repo feat
mk_repo repo-main main
mk_repo ok feat a2.txt
mk_repo picking feat
echo t >> "$scratch/picking/a.txt"
git -C "$scratch/picking" rev-parse HEAD > "$scratch/picking/.git/CHERRY_PICK_HEAD"
mk_repo sec1 feat .env
mk_repo sec2 feat k/id_rsa
mk_repo sec3 feat tls/site.pem
mk_repo sec4 feat config/credentials.json
mk_repo sec5 feat a.key
mk_repo add feat
mk_repo modsec feat .env
git -C "$scratch/modsec" commit -q -m secret
echo t >> "$scratch/modsec/.env"
mk_repo modsafe feat
echo t >> "$scratch/modsafe/a.txt"
mkdir -p "$scratch/add/src" "$scratch/add/config" "$scratch/repo/src"
echo s > "$scratch/add/.env"
echo s > "$scratch/add/src/s.txt"
echo s > "$scratch/add/config/credentials.json"
echo '{"artifactUrl":"https://x/y"}' > "$scratch/board/state.json"
echo '{}' > "$scratch/fresh/state.json"
echo x > "$scratch/w/board/board-triage.rules.html"
echo 'Fixes #3' > "$scratch/body-bad.md"
echo 'Fixes org/repo#8' > "$scratch/body-bad2.md"
echo 'Ref #3' > "$scratch/body-ok.md"
printf '.env\n' > "$scratch/list-bad.txt"
printf 'src/s.txt\na.txt\n' > "$scratch/list-ok.txt"
printf '.env' > "$scratch/list-nonl.txt"
printf 'src/s.txt' > "$scratch/list-ok-nonl.txt"
printf '.env\0' > "$scratch/list-nul.txt"
repo=$scratch/repo
q=$scratch/q

run_hook() {
  jq -cn --arg a "$1" --arg t "$2" --argjson i "$3" --arg c "$4" '{session_id: "s1", agent_type: $a, tool_name: $t, cwd: $c, tool_input: $i}' \
    | HOME="$home" FLOW_HOME="$flow" CLAUDE_PLUGIN_ROOT="$plugin" bash "$guard"
}

count_of() { grep -c "^$1 $2 " "$tally" || true; }

record() {
  local id=$1 kind=$2 n
  n=$(( $(count_of "$id" "$kind") + 1 ))
  echo "$id $kind $n: $3" | tee -a "$tally"
}

bad() {
  local id=$1 out rows reason
  out=$(run_hook "$2" "$3" "$4" "${5:-$repo}")
  jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$out" >/dev/null 2>&1 || fail "$id bad: no deny for $4 ($out)"
  reason=$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$out")
  [ "$(grep -o '[.!?]\( \|$\)' <<<"$reason" | wc -l)" -ge 2 ] || fail "$id bad: the deny text has fewer than two sentences ($reason)"
  ! grep -Eiq '\b(stop|report|wait)\b|owner' <<<"$reason" || fail "$id bad: the deny text says stop, report, wait or owner ($reason)"
  rows=$(tail -n 1 "$flow/hook-log.tsv")
  [ "$(awk -F'\t' '{print NF}' <<<"$rows")" = 8 ] || fail "$id bad: log row has no 8 columns ($rows)"
  [ "$(cut -f4 <<<"$rows")" = "agent:$id" ] || fail "$id bad: log rule is not agent:$id ($rows)"
  [ "$(cut -f5 <<<"$rows")" = block ] || fail "$id bad: log mode is not block ($rows)"
  record "$id" bad deny
}

good() {
  local id=$1 out
  out=$(run_hook "$2" "$3" "$4" "${5:-$repo}")
  [ -z "$out" ] || fail "$id good: want no output for $4, got $out"
  record "$id" good pass
}

bash_in() { jq -cn --arg c "$1" '{command: $c}'; }
file_in() { jq -cn --arg p "$1" '{file_path: $p, content: "x"}'; }
path_in() { jq -cn --arg p "$1" '{path: $p, pattern: "x"}'; }
pat_in() { jq -cn --arg p "$1" '{pattern: $p}'; }
art_in() { jq -cn --arg f "$1" --arg u "$2" --arg a "$3" --argjson force "$4" '{file_path: $f, url: $u, action: $a, force: $force}'; }

verify_ids() {
  local id
  for id in "$@"; do
    [ "$(count_of "$id" bad)" -ge 5 ] || fail "$id: want 5 bad runs"
    [ "$(count_of "$id" good)" -ge 5 ] || fail "$id: want 5 good runs"
  done
  echo "ok: $*"
}

[ "${BASH_SOURCE[0]}" != "$0" ] || echo "ok: helpers only"
