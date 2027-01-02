#!/usr/bin/env bash

source "$(dirname "${BASH_SOURCE[0]}")/size-guard-lib.sh"

marks="$scratch/home/.claude/state/sessions/s1.size-note"

note() {
  local path=$1 agent=${2:-} sid=${3:-s1} tool=${4:-Write}
  jq -cn --arg c "$repo" --arg p "$path" --arg a "$agent" --arg s "$sid" --arg t "$tool" \
    '{session_id: $s, agent_id: $a, tool_name: $t, cwd: $c, tool_input: {file_path: $p}}' \
    | (cd "$elsewhere" && HOME="$scratch/home" FLOW_HOME="$scratch/flow" CLAUDE_PLUGIN_ROOT="$plugin" bash "$plugin/hooks/scripts/size-note.sh")
}

fresh_note() { rm -f "$marks"; fresh; }

text_of() { jq -r '.hookSpecificOutput | select(.hookEventName == "PostToolUse") | .additionalContext' <<<"$1"; }

fresh_note; mkfile spec/big.rb 20001
allowed "no size.limit" "$(SIZE_LIMIT= note "$repo/spec/big.rb")"
allowed "a limit that is no number" "$(SIZE_LIMIT=20k note "$repo/spec/big.rb")"
out=$(note "$repo/spec/big.rb")
eq "a new file over the limit" "spec/big.rb is 20001 bytes. The commit refuses a file over 20000. Move one group of cases or functions to a new file now, and name it in FILES." "$(text_of "$out")"
lacks "the note denies nothing" "permissionDecision" "$out"
allowed "the second write of one file by one agent" "$(note "$repo/spec/big.rb" "" s1 Edit)"
names "another agent gets its own note" "spec/big.rb is 20001 bytes" "$(text_of "$(note "$repo/spec/big.rb" a1)")"
allowed "the second write of that agent" "$(note "$repo/spec/big.rb" a1)"
names "another session gets its own note" "spec/big.rb is 20001 bytes" "$(text_of "$(note "$repo/spec/big.rb" "" s2)")"
mkfile spec/two.rb 20001
names "another file gets its own note" "spec/two.rb is 20001 bytes" "$(text_of "$(note spec/two.rb)")"

fresh_note; mkfile edge.md 20000
allowed "a file of exactly the limit" "$(note "$repo/edge.md")"
mkfile edge.md 20001
names "a file with no note yet" "edge.md is 20001 bytes" "$(text_of "$(note "$repo/edge.md")")"

fresh_note; mkfile big.md 20005; mkfile small.md 100; stage; git -C "$repo" commit -q -m tracked
mkfile big.md 21000; mkfile small.md 21000
allowed "a file that was over the limit in HEAD" "$(note "$repo/big.md")"
names "a tracked file that grew over the limit" "small.md is 21000 bytes" "$(text_of "$(note "$repo/small.md")")"
git -C "$repo" mv big.md moved.md
allowed "a rename of a file that was over the limit" "$(note "$repo/moved.md")"

fresh_note; mkfile vendor/a.js 25000; mkfile fixtures/b.data.json 25000; mkfile tmp/c.log 25000
echo tmp/ > "$repo/.gitignore"
allowed "a default skip" "$(note "$repo/vendor/a.js")"
allowed "size.skip" "$(SIZE_SKIP='"fixtures/*.data.json"' note "$repo/fixtures/b.data.json")"
allowed "a file that git ignores" "$(note "$repo/tmp/c.log")"
head -c 25000 /dev/zero > "$repo/blob.dat"
allowed "a binary file" "$(note "$repo/blob.dat")"
head -c 25000 /dev/zero | tr '\0' a > "$elsewhere/x.md"
allowed "a file outside a checkout" "$(note "$elsewhere/x.md")"
allowed "a file that is gone" "$(note "$repo/none.md")"
allowed "no path" "$(note "")"
mkdir -p "$scratch/sp ace"; rm -rf "$scratch/sp ace/repo"; cp -R "$repo" "$scratch/sp ace/repo"; repo="$scratch/sp ace/repo"
mkfile "a b.md" 25000
names "a path with a space" "a b.md is 25000 bytes" "$(text_of "$(note "$repo/a b.md")")"

cases=$((cases + 1))
jq -e '[.hooks.PostToolUse[] | select(.matcher == "Edit|Write|MultiEdit") | .hooks[].command | select(contains("size-note.sh"))] | length == 1' "$root/hooks/hooks.json" >/dev/null || fail "hooks.json does not register size-note.sh"

echo "ok: $cases cases"
