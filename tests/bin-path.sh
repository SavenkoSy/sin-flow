#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { cases=$((cases + 1)); }

unset NODE_OPTIONS RUBYOPT FLOW_GATE_TURN CLAUDE_PLUGIN_OPTION_HEAVY_SLOTS
export FLOW_HOME="$scratch/home"

hook() { HOME="${rvm_home:-$scratch}" CLAUDE_PLUGIN_ROOT="$1" CLAUDE_ENV_FILE="${2-}" bash "$root/hooks/scripts/bin-path.sh" </dev/null; }

out=$(hook "$root" "")
[ -z "$out" ] || fail "no env file: want no output, got [$out]"
ok

env_file="$scratch/env.sh"
hook "$root" "$env_file"
[ "$(grep -c '^export PATH=' "$env_file")" = 1 ] || fail "first start: want one line, got [$(cat "$env_file")]"
ok
found=$(env -i HOME="$scratch" PATH=/usr/bin:/bin bash -c ". '$env_file'; command -v sin-flow-profile")
[ "$found" = "$root/bin/sin-flow-profile" ] || fail "bash: want $root/bin/sin-flow-profile, got [$found]"
ok
if command -v zsh >/dev/null 2>&1; then
  found=$(env -i HOME="$scratch" PATH=/usr/bin:/bin zsh -f -c ". '$env_file'; command -v sin-flow-profile")
  [ "$found" = "$root/bin/sin-flow-profile" ] || fail "zsh: want $root/bin/sin-flow-profile, got [$found]"
  ok
fi

before=$(cat "$env_file")
hook "$root" "$env_file"
[ "$(cat "$env_file")" = "$before" ] || fail "second start: want the same lines, got [$(cat "$env_file")]"
ok

odd="$scratch/plugin root's \$dir"
mkdir -p "$odd/bin"
printf '#!/bin/sh\necho odd-ok\n' > "$odd/bin/sin-flow-profile"
chmod +x "$odd/bin/sin-flow-profile"
hook "$odd" "$scratch/odd.sh"
found=$(env -i HOME="$scratch" PATH=/usr/bin:/bin bash -c ". '$scratch/odd.sh'; sin-flow-profile")
[ "$found" = odd-ok ] || fail "quoted root: want odd-ok, got [$found]"
ok

bin="$(cd "$FLOW_HOME/turn" && pwd -P)"
cmp -s "$root/bin/turn.pl" "$bin/turn.pl" || fail "the turn files are in the flow home"
ok
shells="bash"
! command -v zsh >/dev/null 2>&1 || shells="bash zsh"
for shell in $shells; do
  seen=$(env -i HOME="$scratch" PATH=/usr/bin:/bin "$shell" -c ". '$env_file'; . '$env_file'; echo \"\$NODE_OPTIONS|\$RUBYOPT|\$FLOW_TURN_SLOTS\"")
  [ "$seen" = "--require $bin/turn.cjs|-r$bin/turn.rb|2" ] || fail "$shell: the turn options, got [$seen]"
  ok
  seen=$(env -i HOME="$scratch" PATH=/usr/bin:/bin NODE_OPTIONS=--trace-warnings RUBYOPT=-W0 "$shell" -c ". '$env_file'; echo \"\$NODE_OPTIONS|\$RUBYOPT\"")
  [ "$seen" = "--trace-warnings --require $bin/turn.cjs|-W0 -r$bin/turn.rb" ] || fail "$shell: options of the user stay, got [$seen]"
  ok
  seen=$(env -i HOME="$scratch" PATH=/usr/bin:/bin NODE_OPTIONS="--trace-warnings --require /gone/bin/turn.cjs --no-warnings" RUBYOPT="-r/gone/bin/turn.rb -W0" "$shell" -c ". '$env_file'; echo \"\$NODE_OPTIONS|\$RUBYOPT\"")
  [ "$seen" = "--trace-warnings --no-warnings --require $bin/turn.cjs| -W0 -r$bin/turn.rb" ] || fail "$shell: an inherited path of another folder is replaced, got [$seen]"
  ok
done
if command -v node >/dev/null 2>&1; then
  [ "$(bash -c ". '$env_file'; node -p 1")" = 1 ] || fail "node starts with the turn options"
  ok
fi

CLAUDE_PLUGIN_OPTION_HEAVY_SLOTS=0 hook "$root" "$scratch/off.sh"
seen=$(env -i HOME="$scratch" PATH=/usr/bin:/bin NODE_OPTIONS="--require /gone/bin/turn.cjs" bash -c ". '$scratch/off.sh'; echo \"[\$NODE_OPTIONS\${RUBYOPT-}\${FLOW_TURN_SLOTS-}]\"")
[ "$seen" = "[]" ] || fail "0 slots: no option, and an inherited one goes, got [$seen]"
ok
CLAUDE_PLUGIN_OPTION_HEAVY_SLOTS=3 hook "$root" "$scratch/three.sh"
grep -qx 'export FLOW_TURN_SLOTS=3' "$scratch/three.sh" || fail "3 slots: got [$(cat "$scratch/three.sh")]"
ok

copy="$scratch/copy"
mkdir -p "$copy"
cp -R "$root/bin" "$copy/bin"
hook "$copy" "$scratch/gone.sh"
rm -rf "$copy/bin"
seen=$(env -i HOME="$scratch" PATH=/usr/bin:/bin bash -c ". '$scratch/gone.sh'; echo \"[\${NODE_OPTIONS-}\${RUBYOPT-}]\"")
[ "$seen" = "[--require $bin/turn.cjs-r$bin/turn.rb]" ] || fail "a plugin folder that went away: the copy in the flow home stays, got [$seen]"
ok
echo old > "$FLOW_HOME/turn/turn.rb"
hook "$root" "$scratch/again.sh"
cmp -s "$root/bin/turn.rb" "$FLOW_HOME/turn/turn.rb" || fail "the hook refreshes an old copy"
ok
rm -rf "$FLOW_HOME/turn"
seen=$(env -i HOME="$scratch" PATH=/usr/bin:/bin bash -c ". '$scratch/again.sh'; echo \"[\${NODE_OPTIONS-}\${RUBYOPT-}]\"")
[ "$seen" = "[]" ] || fail "a copy that is gone sets no option, got [$seen]"
ok

mkdir -p "$scratch/rvm/.rvm/environments" "$scratch/app"
echo 'export FLOW_RUBY=4.0.10' > "$scratch/rvm/.rvm/environments/ruby-4.0.10"
echo ruby-4.0.10 > "$scratch/app/.ruby-version"
CLAUDE_PLUGIN_OPTION_HEAVY_SLOTS=0 rvm_home="$scratch/rvm" hook "$root" "$scratch/ruby.sh"
CLAUDE_PLUGIN_OPTION_HEAVY_SLOTS=0 rvm_home="$scratch/rvm" hook "$root" "$scratch/ruby.sh"
[ "$(grep -c 'ruby-version' "$scratch/ruby.sh")" = 1 ] || fail "ruby: want one line, got [$(cat "$scratch/ruby.sh")]"
ok
found=$(cd "$scratch/app" && env -i HOME="$scratch/rvm" PATH=/usr/bin:/bin bash -c ". '$scratch/ruby.sh'; echo \$FLOW_RUBY")
[ "$found" = 4.0.10 ] || fail "ruby of .ruby-version: want 4.0.10, got [$found]"
ok
echo shop > "$scratch/app/.ruby-gemset"
found=$(cd "$scratch/app" && env -i HOME="$scratch/rvm" PATH=/usr/bin:/bin bash -c ". '$scratch/ruby.sh'; echo \$FLOW_RUBY")
[ "$found" = 4.0.10 ] || fail "a gemset that is not installed: want 4.0.10, got [$found]"
ok
echo 'export FLOW_RUBY=4.0.10@shop' > "$scratch/rvm/.rvm/environments/ruby-4.0.10@shop"
for shell in $shells; do
  found=$(cd "$scratch/app" && env -i HOME="$scratch/rvm" PATH=/usr/bin:/bin "$shell" -c ". '$scratch/ruby.sh'; echo \$FLOW_RUBY")
  [ "$found" = 4.0.10@shop ] || fail "$shell: .ruby-gemset: want 4.0.10@shop, got [$found]"
  ok
done
found=$(cd "$scratch" && env -i HOME="$scratch/rvm" PATH=/usr/bin:/bin bash -c "set -e; . '$scratch/ruby.sh'; echo ok\$FLOW_RUBY")
[ "$found" = ok ] || fail "no .ruby-version: want ok, got [$found]"
ok

echo "bin-path: $cases cases ok"
