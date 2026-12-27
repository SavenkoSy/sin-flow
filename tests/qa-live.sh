#!/usr/bin/env bash
set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/qa-lib.sh"

keys "qa.live_cmd=echo $later"
run live demo "$merged" "$repo"
expect_eq "live with a descendant SHA rc" 0 "$rc"
expect_eq "live with a descendant SHA" "LIVE $later via qa.live_cmd" "$out"

keys "qa.live_cmd=echo build 1234567 $later"
run live demo "$merged" "$repo"
expect_eq "live takes the last SHA token of the output" "LIVE $later via qa.live_cmd" "$out"

keys "qa.live_cmd=echo $merged" "qa.live_wait=1"
run live demo "$later" "$repo"
expect_eq "live with an older SHA rc" 4 "$rc"
expect_has "live with an older SHA" "NOT DEPLOYED: live commit $merged does not hold" "$out"

keys
run live demo "$merged" "$repo"
expect_eq "live with no route rc" 4 "$rc"
expect_eq "live with no route" "NOT DEPLOYED: no live route in the profile" "$out"

new_qa
keys
run ready demo "$repo"
expect_eq "ready with no key" "READY: no measure.preflight in the profile" "$out"
keys "measure.preflight=true"
run ready demo "$repo"
expect_eq "ready rc" 0 "$rc"
expect_eq "ready" "READY" "$out"
keys "measure.preflight=echo vpn is off; exit 1"
run ready demo "$repo"
expect_eq "not ready rc" 4 "$rc"
expect_eq "not ready" "NOT READY: vpn is off" "$out"
keys "sources.db.preflight=true" "sources.api.preflight=echo tunnel is closed; exit 1"
run ready demo "$repo"
expect_eq "a source that is off rc" 0 "$rc"
expect_eq "a source that is off" $'READY\noff: api: tunnel is closed' "$out"
keys "sources.api.preflight=exit 1" "sources.db.preflight=echo no sign-in; false"
run ready demo "$repo"
expect_eq "each source runs on its own" $'READY\noff: api: the command exit 1 failed\noff: db: no sign-in' "$out"
keys "measure.preflight=echo vpn is off; exit 1" "sources.db.preflight=true"
run ready demo "$repo"
expect_eq "measure.preflight stays a hard stop rc" 4 "$rc"
expect_eq "measure.preflight stays a hard stop" "NOT READY: vpn is off" "$out"
keys "sources.db.preflight=true"
run ready demo "$repo"
expect_eq "ready by a source" "READY" "$out"
keys "measure.preflight=test -d .git"
run ready demo "$repo"
expect_eq "ready runs in the checkout" "READY" "$out"
keys

printf 'one\n' > "$repo/one.rb"
git -C "$repo" add one.rb
git -C "$repo" commit -q -m one
one=$(git -C "$repo" rev-parse HEAD)
printf '#!/usr/bin/env bash\nexit 1\n' > "$scratch/bin/sin-flow-gh"
chmod +x "$scratch/bin/sin-flow-gh"
run diff "$qa/d1" "$one" https://github.com/o/r/pull/7 "$repo"
expect_eq "diff from git when GitHub refuses" "DIFF git: 1 files of $one" "$out"
expect_eq "diff from git names the file" "one.rb" "$(cat "$qa/d1/files.txt")"
expect_has "diff from git holds the patch" "+one" "$(cat "$qa/d1/diff.patch")"
printf 'cipher\n' > "$repo/keys.enc"
printf '*.enc diff=secret\n' > "$repo/.gitattributes"
git -C "$repo" config diff.secret.textconv 'echo decrypted; cat'
git -C "$repo" add keys.enc .gitattributes
git -C "$repo" commit -q -m enc
enc=$(git -C "$repo" rev-parse HEAD)
expect_has "the textconv driver works" "+decrypted" "$(git -C "$repo" diff "$enc^" "$enc")"
run diff "$qa/d4" "$enc" https://github.com/o/r/pull/7 "$repo"
expect_has "diff from git keeps the stored text" "+cipher" "$(cat "$qa/d4/diff.patch")"
expect_not "diff from git runs no textconv driver" "decrypted" "$(cat "$qa/d4/diff.patch")"
run diff "$qa/d2" 0123456789 https://github.com/o/r/pull/7 "$repo"
expect_eq "diff with no source rc" 2 "$rc"
printf '#!/usr/bin/env bash\ncase "$*" in *--name-only*) echo gh.rb ;; *) echo patch ;; esac\n' > "$scratch/bin/sin-flow-gh"
run diff "$qa/d3" "$one" https://github.com/o/r/pull/7 "$repo"
expect_eq "diff from GitHub" "DIFF gh: 1 files" "$out"
printf 'two\n' > "$repo/two.rb"
git -C "$repo" add two.rb
git -C "$repo" commit -q -m "two (#7)"
two=$(git -C "$repo" rev-parse HEAD)
run diff "$qa/d5" "$two" https://github.com/o/r/pull/7 "$repo"
expect_eq "a squash commit is the first source" "DIFF git: 1 files of $two" "$out"
run diff "$qa/d6" "$two" https://github.com/o/r/pull/77 "$repo"
expect_eq "a commit of another PR is no source" "DIFF gh: 1 files" "$out"
rm -f "$scratch/bin/sin-flow-gh"

cat > "$scratch/bin/gh" <<'EOF'
#!/usr/bin/env bash
filter=""
prev=""
for a in "$@"; do
  [ "$prev" = --jq ] && filter=$a
  prev=$a
done
case "$2" in
  repos/o/r/commits/*) f="$GH_FIX/commit.json" ;;
  "repos/o/r/commits?"*) f="$GH_FIX/page-${2##*page=}.json" ;;
  repos/o/r/deployments/*/statuses) f="$GH_FIX/statuses.json" ;;
  "repos/o/r/deployments?"*) f="$GH_FIX/deployments.json" ;;
  repos/o/r/compare/*) f="$GH_FIX/compare.json" ;;
  *) exit 1 ;;
esac
[ -f "$f" ] || exit 1
jq -r "$filter" "$f"
EOF
export GH_FIX="$scratch/gh"
mkdir -p "$GH_FIX"
subjects() { jq -n '[$ARGS.positional[] | {commit: {message: (. + "\n\nbody")}}]' --args "$@"; }
jq -n '{commit: {message: "later (#7)\n\nthe body of the merge commit"}}' > "$GH_FIX/commit.json"
subjects "release 12" "later (#7)" merge > "$GH_FIX/page-1.json"

keys "qa.live_cmd=echo $merged" "qa.live_wait=1" "repo.slug=o/r"
run live demo "$later" "$repo"
expect_eq "live by subject rc" 0 "$rc"
expect_eq "live by subject" "LIVE $merged via subject" "$out"

keys "qa.live_cmd=echo $later" "qa.live_wait=1" "repo.slug=o/r"
run live demo "$merged" "$repo"
expect_eq "an ancestor stays live by the SHA" "LIVE $later via qa.live_cmd" "$out"

jq -n '{commit: {message: "later"}}' > "$GH_FIX/commit.json"
keys "qa.live_cmd=echo $merged" "qa.live_wait=1" "repo.slug=o/r"
subjects "release 12" later merge > "$GH_FIX/page-1.json"
run live demo "$later" "$repo"
expect_eq "a subject with no PR number rc" 4 "$rc"
expect_has "a subject with no PR number" "NOT DEPLOYED: live commit $merged does not hold" "$out"
jq -n '{commit: {message: "later (#7)"}}' > "$GH_FIX/commit.json"

subjects "release 12" "later on (#7)" merge > "$GH_FIX/page-1.json"
keys "qa.live_cmd=echo $merged" "qa.live_wait=1" "repo.slug=o/r"
run live demo "$later" "$repo"
expect_eq "no commit with the subject rc" 4 "$rc"
expect_has "no commit with the subject" "NOT DEPLOYED: live commit $merged does not hold" "$out"

subjects $(seq 1 100) > "$GH_FIX/page-1.json"
subjects other "later (#7)" > "$GH_FIX/page-2.json"
run live demo "$later" "$repo"
expect_eq "the subject on the second page" "LIVE $merged via subject" "$out"

subjects $(seq 1 100) > "$GH_FIX/page-2.json"
subjects $(seq 1 100) > "$GH_FIX/page-3.json"
subjects "later (#7)" > "$GH_FIX/page-4.json"
run live demo "$later" "$repo"
expect_eq "the subject after 300 commits rc" 4 "$rc"

subjects "later (#7)" > "$GH_FIX/page-1.json"
echo '[{"id": 1, "sha": "fedcba9"}]' > "$GH_FIX/deployments.json"
echo '[{"state": "success"}]' > "$GH_FIX/statuses.json"
echo '{"status": "diverged"}' > "$GH_FIX/compare.json"
keys "qa.environment=test" "qa.live_wait=1" "repo.slug=o/r"
run live demo "$later" "$repo"
expect_eq "an environment deployment by subject" "LIVE fedcba9 via subject" "$out"

echo "qa-live: $cases cases passed"
