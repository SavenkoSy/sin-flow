#!/usr/bin/env bash
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/front-sweep-lib.sh"

far="$scratch/far"
mkdir -p "$far"
stays_put() { has "$1" "$(cat "$sweep_home/kept--")" "$2"; [ -d "$wt" ] || fail "$1: the folder is gone"; eq "$1: no second exec" "$(count 'handoff ')" 0; case_done; }
quit_of() { jq --arg t "$1" '.result.terminals[0].title = $t' "$FAKE/terminal-list.json" > "$FAKE/t" && mv "$FAKE/t" "$FAKE/terminal-list.json"; }
fresh; pr MERGED; tabs "$(tab term_e "$far" claude 0)"; agents "$(agent term_e working)"; sweep
stays_put "a tab that Orca shows under another workspace" "kept: exec-gh-1 · it works"
fresh; pr OPEN "$(said -1)"; tabs "$(tab term_e "$far" claude 0)"; agents "$(agent term_e working)"; sweep
stays_put "news for a tab that Orca shows under another workspace" "kept: exec-gh-1 · it works"
fresh; pr MERGED; rows; tabrow term_x "$wt" exec gh-1 - exec-gh-1; tabrow term_e "$APP" exec gh-1 - exec-two; tabs "$(tab term_e "$far" claude 0)"; agents "$(agent term_e working)"; sweep
stays_put "a tab in another folder whose plan names the branch" "kept: exec-two · it works"
fresh; pr MERGED; tabs "$(tab term_new "$far" claude 0)"; quit_of exec-gh-1; agents "$(agent term_new working)"; runs "$wt" "/x/bin/claude -n exec-gh-1 --model opus"; sweep
stays_put "a tab with a new handle whose agent runs in the folder" "kept: exec-gh-1 · an agent runs in it"
fresh; pr MERGED; tabs "$(tab term_new "$far" claude 0)"; quit_of exec-gh-1; agents "$(agent term_new working)"; runs "$far" "/x/bin/claude -n exec-gh-1 --model opus"; sweep
merged "a tab with the same name in another folder"
fresh; pr MERGED; tabs; runs "$wt/sub" "claude --resume x"; sweep
stays_put "an agent process that Orca does not list" "kept: exec-gh-1 · an agent runs in it"
fresh; pr MERGED; tabs; : > "$FAKE/lsof.out"; sweep
stays_put "no process list" "kept: exec-gh-1 · no list of the running processes"
fresh; pr MERGED; runs "$wt" "claude -n exec-gh-1"; sweep --dry
has "dry: the agent of a tab that would close" "$out" "would be removed: exec-gh-1 · $wt"
case_done
fresh; pr MERGED; mk front-z; ORCA_TERMINAL_HANDLE=term_coord f add front-z v demo gh-1 sin-flow:exec "$wt" local - - x; sets front-z v state closed handle term_z title exec-old; tabs "$(tab term_z "$far" claude 0)"; agents "$(agent term_z working)"; sweep
stays_put "a live tab of a closed unit" "kept: exec-gh-1 · an agent runs in it"
fresh; pr MERGED; rows; tabrow term_x "$wt" exec gh-1 - exec-gh-1; tabs "$(tab term_o "$far" claude 0)"; agents "$(agent term_o working)"; sweep
merged "an agent in another folder"

no_time() { jq 'del(.result.terminals[0].lastOutputAt)' "$FAKE/terminal-list.json" > "$FAKE/$1"; }
fresh; no_time t; mv "$FAKE/t" "$FAKE/terminal-list.json"; stays "no time of the last output" "Orca gives no time of its last output"
fresh; no_time late.json; SHOW=late stays "no time in the second look" "it works again"
fresh; pr MERGED; tabs "$(tab term_s "$wt" '' 300)"; no_time t; mv "$FAKE/t" "$FAKE/terminal-list.json"; sweep
merged "a shell with no time and no process"
fresh; pr MERGED; tabs "$(tab term_s "$wt" '' 300)"; no_time t; mv "$FAKE/t" "$FAKE/terminal-list.json"; runs "$wt" "-/bin/zsh -l"; sweep
merged "a shell with no time that waits for input"
fresh; pr MERGED; tabs "$(tab term_s "$wt" '' 300)"; no_time t; mv "$FAKE/t" "$FAKE/terminal-list.json"; runs "$wt" "node server.js"; sweep
stays_put "a shell with no time that runs a program" "a shell in it runs node"
fresh; agents "$(jq -cn '{address: "term_e", state: "done"}')"; stays "no time of the last turn" "Orca gives no time of its last turn"
fresh; pr MERGED; tabs; echo '{"ok":true,"result":{"truncated":false,"worktrees":[{"agents":[]}]}}' > "$FAKE/worktree-ps.1.json"; echo '{"ok":true,"result":{"truncated":true,"worktrees":[]}}' > "$FAKE/worktree-ps.json"; sweep
stays_put "a second read that fails" "no full tab list from Orca"
fresh; printf '%s\n' '{"type":"user","origin":{"kind":"human"},"message":{"content":"look"}}' > "$HOME/.claude/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$wt")/s.jsonl"
stays "a prompt with no time" "the owner typed in the last 30 min"

fresh; pr MERGED; git clone -q "$origin" "$scratch/mate$n" 2>/dev/null; git -C "$scratch/mate$n" checkout -q "$br"; git -C "$scratch/mate$n" commit -q --allow-empty -m mate; git -C "$scratch/mate$n" push -q origin "$br"; sweep
has "the remote branch with a commit of a colleague stays" "$(git -C "$origin" branch --list "$br")" "$br"
case_done
fresh; pr MERGED; echo '[{"number":3}]' > "$FAKE/based.json"; sweep
has "a branch that was the base of a PR stays" "$(git -C "$origin" branch --list "$br")" "$br"
case_done

env_case() { fresh; profile 'repo.local_files: [".env","conf"]'; pr MERGED; printf '.env\nconf/\n' >> "$APP/.git/info/exclude"; echo one > "$APP/.env"; touch -t 202601010000 "$APP/.env"; cp -p "$APP/.env" "$wt/.env"; mkdir -p "$APP/conf" "$wt/conf"; }
env_case; sweep; merged "a local file that equals the main checkout"
env_case; echo two > "$wt/.env"; sweep; stays_put "a local file that changed" "a local file that changed in it: .env"
env_case; echo two > "$APP/.env"; sweep; merged "a local file that changed in the main checkout only"
env_case; rm "$APP/.env"; sweep; merged "a local file that went away in the main checkout"
env_case; echo x > "$wt/conf/k"; sweep; stays_put "a local folder that changed" "a local file that changed in it: conf"

made() {
  env_case
  options '{"coordinator":"on","close_finished":"on"}'
  wt=$(sin-flow-worktree --repo "$APP" --name "made$n" --branch "m$n" --base main | sed -n 's/^path: //p')
  br="m$n"
  rows
  tabrow term_e "$wt" exec gh-1 - exec-gh-1
  tabs
  printf 'branch: %s\n' "$br" > "$work/plan.md"
  git -C "$wt" push -q origin "$br"
  pr MERGED
}
made; eq "the copy" "$(cat "$wt/.env")" one; echo two > "$APP/.env"; sweep; merged "a copy that nobody touched"
made; echo old > "$scratch/older"; touch -t 202501010000 "$scratch/older"; mv "$scratch/older" "$wt/.env"; sweep; stays_put "an older file moved over the copy" "a local file that changed in it: .env"

fresh; tabs; sweep --dry; has "dry: a folder with an open PR has its line" "$out" "kept: exec-gh-1 · its folder waits for the merge of $url"; case_done

fresh; tabs; agents; pr OPEN "$(said 1)"
for i in 2 3 4; do
  git -C "$APP" worktree add -q "$wt-$i" -b "$br-$i" main
  mkdir -p "$FLOW_HOME/work/demo/gh-$i"; printf '# x\nbranch: %s\n' "$br-$i" > "$FLOW_HOME/work/demo/gh-$i/plan.md"
  tabrow "term_$i" "$wt-$i" exec "gh-$i" - "exec-gh-$i"
done
sed -i.bak "s#jq -c '\[.\]'#jq -c --arg b \"\$4\" '[.url += \$b]'#" "$scratch/stub/gh"
sweep; eq "one sweep opens two exec tabs" "$(count 'handoff ')" 2
has "the third waits" "$out" "the next sweep opens a tab"
clear; sweep; eq "the next sweep opens the rest" "$(count 'handoff ')" 1
clear; sweep; eq "then nothing is left" "$(count 'handoff ')" 0
mv "$scratch/stub/gh.bak" "$scratch/stub/gh"; chmod +x "$scratch/stub/gh"
case_done

qa_tab() { fresh; rows; tabrow term_e "$APP" qa "$1" - qa-demo; tabs "$(tab term_e "$APP" claude "$2")"; dir="$HOME/.claude/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$APP")"; mkdir -p "$dir"; }
qa_tab gh-1 40; sweep; has "a QA tab that ended closes" "$out" "closed: qa-demo · the QA check ended"; case_done
qa_tab gh-1,gh-2 40; printf 'gh-2\tabc\t%s\t2026-01-01\n' "$url" > "$FAKE/qa.tsv"; sweep; eq "a QA row that waits" "$(closed)" 0; has "a QA row that waits: the cause" "$(cat "$sweep_home/kept--")" "a QA row waits"; case_done
qa_tab gh-1 20; sweep; eq "a QA tab needs 30 quiet minutes" "$(closed)" 0; case_done

fresh; rows; mkdir -p "$scratch/here"; for row in "2026-01-01T00:00:00Z term_gone /no/folder" "2026-01-01T00:00:00Z term_e /no/folder" "2026-01-01T00:00:00Z term_old $scratch/here" "$(ago 60) term_young /no/folder"; do
  read -r t h c <<<"$row"; printf '%s\t%s\t%s\tplan\t-\t-\t-\tn\n' "$t" "$h" "$c" >> "$FLOW_HOME/tabs.tsv"
done; sweep
eq "the registry forgets a row with no tab and no folder after a day" "$(cut -f2 "$FLOW_HOME/tabs.tsv" | tr '\n' ' ')" "handle term_e term_old term_young "
case_done

echo "front-sweep-keep: $cases cases ok"
