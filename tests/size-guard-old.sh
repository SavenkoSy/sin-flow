#!/usr/bin/env bash

source "$(dirname "${BASH_SOURCE[0]}")/size-guard-lib.sh"

g() { git -C "$repo" "$@"; }

mk() {
  mkdir -p "$(dirname "$repo/$1")"
  head -c "$2" < <(seq -f "$1 line %g" 1 9999) > "$repo/$1"
}

tracked() { fresh; mk "$1" "$2"; stage; g commit -q -m tracked; }

fresh; mkfile big.md 20001; stage; git -C "$repo" commit -q -m old
mkfile big.md 20002; stage
allowed "a changed file that was large in HEAD" "$(run "$repo" 'git commit -m x')"

tracked old.md 25000; mk old.md 26000
allowed "an old large file grows: commit -am" "$(run "$repo" 'git commit -am x')"
allowed "an old large file grows: commit with a path" "$(run "$repo" 'git commit -m x old.md')"
allowed "an old large file grows: add -A" "$(run "$repo" 'git add -A && git commit -m x')"
stage
allowed "an old large file grows: staged" "$(run "$repo" 'git commit -m x')"

mk new.md 25000; stage
out=$(run "$repo" 'git commit -m x')
denied "a new large file next to a grown old file" "$out"
reason=$(reason_of "$out")
names "the reason counts only the new file" "File size check: 1 staged file is above" "$reason"
names "the reason names the new file" "- new.md: 25000 bytes" "$reason"
lacks "the reason does not name the old file" "old.md" "$reason"

tracked edge.md 19000; mk edge.md 25000; stage
denied "a file that crosses the limit" "$(run "$repo" 'git commit -m x')"

tracked edge.md 20000; mk edge.md 20001
denied "a file at the limit that goes above it" "$(run "$repo" 'git commit -am x')"

tracked edge.md 19000; g mv edge.md e2.md; seq 1 900 >> "$repo/e2.md"
denied "a renamed file that crosses the limit: add -A" "$(run "$repo" 'git add -A && git commit -m x')"
stage
denied "a renamed file that crosses the limit: staged" "$(run "$repo" 'git commit -m x')"

tracked old.md 25000; g mv old.md moved.md
allowed "git mv of an old large file" "$(run "$repo" 'git commit -m x')"
echo z >> "$repo/moved.md"
allowed "git mv with an edit and commit -am" "$(run "$repo" 'git commit -am x')"
stage
allowed "git mv with a staged edit" "$(run "$repo" 'git commit -m x')"

tracked old.md 25000; mkdir "$repo/d"; mv "$repo/old.md" "$repo/d/m v.md"
before=$(g ls-files --stage)
allowed "a plain mv of an old large file" "$(run "$repo" 'git add -A && git commit -m x')"
eq "the index is the same after the hook" "$before" "$(g ls-files --stage)"

tracked old.md 25000; cp "$repo/old.md" "$repo/copy.md"
denied "a copy of an old large file: add -A" "$(run "$repo" 'git add -A && git commit -m x')"
stage
denied "a copy of an old large file: staged" "$(run "$repo" 'git commit -m x')"

fresh; echo l1 > "$repo/c"; stage; g commit -q -m c
g checkout -q -b f; echo f > "$repo/c"; g commit -q -a -m f
g checkout -q main; echo m > "$repo/c"; mk bn.md 25000; stage; g commit -q -m m
g checkout -q f; g merge -q main >/dev/null 2>&1 || true
echo r > "$repo/c"
allowed "a base merge that brings a large file: add -A" "$(run "$repo" 'git add -A && git commit --no-edit')"
stage
allowed "a base merge that brings a large file: staged" "$(run "$repo" 'git commit --no-edit')"
mk own.md 25000; stage
out=$(run "$repo" 'git commit --no-edit')
denied "an own new large file in a base merge" "$out"
reason=$(reason_of "$out")
names "the merge reason names the own file" "- own.md: 25000 bytes" "$reason"
lacks "the merge reason does not name the base file" "bn.md" "$reason"

tracked old.md 19000; g checkout -q -b f; g mv old.md new.md; g commit -q -m mv
g checkout -q main; mk old.md 25000; g commit -q -a -m grow
g checkout -q f; g merge -q --no-commit main >/dev/null 2>&1
allowed "a base merge that grows a file that the branch renamed" "$(run "$repo" 'git commit --no-edit')"
mk own.md 25000; stage
out=$(run "$repo" 'git commit --no-edit')
denied "an own new large file next to a renamed file that the base grew" "$out"
reason=$(reason_of "$out")
names "the reason of that merge names the own file" "- own.md: 25000 bytes" "$reason"
lacks "the reason of that merge does not name the renamed file" "new.md" "$reason"

tracked w.md 25000; g checkout -q -b f; g rm -q w.md; g commit -q -m rm
g checkout -q main; echo m > "$repo/other"; stage; g commit -q -m m
g checkout -q f; g merge -q --no-commit main >/dev/null 2>&1
head -c 21893 < <(g show main:w.md) > "$repo/own.md"; stage
allowed "a new large file of a base merge, similar to a file that the branch removed earlier" "$(run "$repo" 'git commit --no-edit')"

tracked c 10; g checkout -q -b f; echo f > "$repo/other"; stage; g commit -q -m f
g checkout -q main; mk docs/big.md 25000; stage; g commit -q -m big
g checkout -q f; g merge -q --no-commit main >/dev/null 2>&1
mkdir "$repo/guide"; g mv docs/big.md guide/big.md
allowed "a merge commit that moves a new large file of the base" "$(run "$repo" 'git commit --no-edit')"

tracked old.md 25000; g checkout -q -b f; g rm -q old.md; mk own.md 1000; stage; g commit -q -m own
g checkout -q main; echo m > "$repo/other"; stage; g commit -q -m m
g checkout -q f; g merge -q --no-commit main >/dev/null 2>&1
head -c 21893 < <(g show main:old.md) > "$repo/own.md"; stage
allowed "a small own file that a merge commit makes large, similar to a base file that the branch removed" "$(run "$repo" 'git commit --no-edit')"

tracked c 10; g checkout -q -b f; mk own.md 1000; stage; g commit -q -m own
g checkout -q main; mk old.md 25000; stage; g commit -q -m old
g checkout -q f; g merge -q --no-commit main >/dev/null 2>&1
g mv -f old.md own.md
allowed "a small own file that a merge commit makes large, similar to a new base file" "$(run "$repo" 'git commit --no-edit')"

tracked a.md 19000; g checkout -q -b f; g mv a.md b.md; g commit -q -m mv
g checkout -q main; mk a.md 25000; g mv -f a.md c.md; g commit -q -a -m grow
g checkout -q f; g merge -q --no-commit main >/dev/null 2>&1 || true
g show main:c.md > "$repo/b.md"; g rm -q -f --ignore-unmatch a.md c.md >/dev/null; g add b.md
allowed "a base merge where the two sides rename one file to two names" "$(run "$repo" 'git commit --no-edit')"

tracked old.md 19000; g checkout -q -b f; echo f > "$repo/other"; stage; g commit -q -m f
g checkout -q main; mk old.md 25000; g commit -q -a -m grow
g checkout -q f; g merge -q --no-commit main >/dev/null 2>&1
g mv old.md new.md
allowed "a merge commit that moves a file that only the base made large" "$(run "$repo" 'git commit --no-edit')"

tracked old.md 19000; g checkout -q -b f; echo f > "$repo/other"; stage; g commit -q -m f
g checkout -q main; mk old.md 25000; g commit -q -a -m grow
g checkout -q f; g merge -q --no-commit main >/dev/null 2>&1
mv "$repo/old.md" "$repo/new.md"
allowed "a merge commit with a plain mv of a file that only the base made large" "$(run "$repo" 'git add -A && git commit --no-edit')"

tracked a.md 1000; g checkout -q -b f; g mv a.md b.md; mk own.md 1000; stage; g commit -q -m own
g checkout -q main; mk big.md 25000; stage; g commit -q -m big
g checkout -q f; g merge -q --no-commit main >/dev/null 2>&1
mk own.md 25000; stage
denied "a small own file that a merge commit makes large, next to an unrelated rename" "$(run "$repo" 'git commit --no-edit')"

tracked old.md 19000; g checkout -q -b f; g mv old.md new.md
{ echo f; tail -n +2 < <(g show main:old.md); } > "$repo/new.md"; g commit -q -a -m mv
g checkout -q main; mk old.md 25000; grown=$(tail -n +2 "$repo/old.md")
printf 'm\n%s\n' "$grown" > "$repo/old.md"; g commit -q -a -m grow
g checkout -q f; g merge -q main >/dev/null 2>&1 || true
eq "the renamed file has a conflict" new.md "$(g diff --name-only --diff-filter=U)"
printf 'r\n%s\n' "$grown" > "$repo/new.md"
allowed "a resolved conflict in a renamed file that the base grew: add -A" "$(run "$repo" 'git add -A && git commit --no-edit')"

tracked old.md 25000; echo z >> "$repo/old.md"; g commit -q -a -m e; echo z >> "$repo/old.md"; stage
allowed "an amend of an old large file" "$(run "$repo" 'git commit --amend --no-edit')"

rm -rf "$repo"; mkdir -p "$repo"; g init -q -b main; mk old.md 25000
denied "a repo with no commit: add -A" "$(run "$repo" 'git add -A && git commit -m x')"
stage
denied "a repo with no commit: staged" "$(run "$repo" 'git commit -m x')"

tracked old.md 25000; mv "$repo/old.md" "$repo/n.md"; g add n.md
allowed "a plain mv with the new path staged earlier" "$(run "$repo" 'git commit -am x')"

tracked old.md 25000; wt="$scratch/wt/repo"; g worktree add -q "$wt" -b w
mv "$wt/old.md" "$wt/n.md"
allowed "a plain mv in a linked worktree" "$(run "$wt" 'git add -A && git commit -m x')"

tracked old.md 25000; mkdir "$repo/s"; mv "$repo/old.md" "$repo/s/x.md"; echo z >> "$repo/s/x.md"
allowed "a rename into a folder, commit in that folder" "$(run "$repo" 'cd s && git add -A && git commit -m x')"
stage
allowed "a staged rename into a folder, commit in that folder" "$(run "$repo" 'cd s && git commit -m x')"

tracked old.md 25000; g mv old.md n.md; mk n.md 100
allowed "a staged rename that the work tree shrinks" "$(run "$repo" 'git commit -m x')"

tracked old.md 25000; g mv old.md moved.md; mk new.md 25000; stage
out=$(run "$repo" 'git commit -m x')
denied "a new large file next to a large rename" "$out"
reason=$(reason_of "$out")
names "the rename reason names the new file" "- new.md: 25000 bytes" "$reason"
lacks "the rename reason does not name the renamed file" "moved.md" "$reason"

tracked old.md 25000; head -c 24000 "$repo/old.md" > "$repo/part.md"; mk old.md 100
denied "a split of an old large file with a large new part: add -A" "$(run "$repo" 'git add -A && git commit -m x')"
stage
denied "a split of an old large file with a large new part: staged" "$(run "$repo" 'git commit -m x')"

tracked old.md 25000; mv "$repo/old.md" "$repo/:moved.md"
allowed "a plain mv to a path that starts with a colon" "$(run "$repo" 'git add -A && git commit -m x')"

mkdir -p "$scratch/shim" "$scratch/index-tmp"
cat > "$scratch/shim/mktemp" <<STUB
#!/bin/sh
echo call >> "$scratch/mktemp.log"
exec "$(command -v mktemp)" "$scratch/index-tmp/XXXXXX"
STUB
chmod +x "$scratch/shim/mktemp"
tracked old.md 25000; mv "$repo/old.md" "$repo/n.md"
allowed "a plain mv with a temporary index" "$(PATH="$scratch/shim:$PATH" run "$repo" 'git add -A && git commit -m x')"
eq "the hook made one temporary index" call "$(cat "$scratch/mktemp.log")"
eq "no temporary index stays" "" "$(ls -A "$scratch/index-tmp")"

fresh; mk spec/receiver_spec.rb 58000; mk lib/contract.rb 31000; mk app/small.rb 100; stage; g commit -q -m old
wt="$scratch/wt2/repo"; g worktree add -q "$wt" -b w2
head -c 59000 < <(seq -f "spec line %g" 1 9999) > "$wt/spec/receiver_spec.rb"
head -c 31500 < <(seq -f "lib line %g" 1 9999) > "$wt/lib/contract.rb"
echo edit >> "$wt/app/small.rb"
allowed "old large files from a printf list in a linked worktree" "$(run "$wt" $'cd '"$wt"$'\nprintf \'%s\\n\' app/small.rb spec/receiver_spec.rb lib/contract.rb | git add -A --pathspec-from-file=-\ngit diff --cached --name-only\ngit commit -q -F /dev/null > /dev/null 2>&1; echo "commit exit $?"')"

echo "ok: $cases cases"
