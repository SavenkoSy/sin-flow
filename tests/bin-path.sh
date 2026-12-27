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

bin="$(cd "$root/bin" && pwd -P)"
shells="bash"
! command -v zsh >/dev/null 2>&1 || shells="bash zsh"
for shell in $shells; do
  seen=$(env -i HOME="$scratch" PATH=/usr/bin:/bin "$shell" -c ". '$env_file'; . '$env_file'; echo \"\$NODE_OPTIONS|\$RUBYOPT|\$FLOW_TURN_SLOTS\"")
  [ "$seen" = "--require $bin/turn.cjs|-r$bin/turn.rb|2" ] || fail "$shell: the turn options, got [$seen]"
  ok
  seen=$(env -i HOME="$scratch" PATH=/usr/bin:/bin NODE_OPTIONS=--trace-warnings RUBYOPT=-W0 "$shell" -c ". '$env_file'; echo \"\$NODE_OPTIONS|\$RUBYOPT\"")
  [ "$seen" = "--trace-warnings --require $bin/turn.cjs|-W0 -r$bin/turn.rb" ] || fail "$shell: options of the user stay, got [$seen]"
  ok
done
if command -v node >/dev/null 2>&1; then
  [ "$(bash -c ". '$env_file'; node -p 1")" = 1 ] || fail "node starts with the turn options"
  ok
fi

CLAUDE_PLUGIN_OPTION_HEAVY_SLOTS=0 hook "$root" "$scratch/off.sh"
[ "$(grep -c '' "$scratch/off.sh")" = 1 ] || fail "0 slots: want only the PATH line, got [$(cat "$scratch/off.sh")]"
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
[ "$seen" = "[]" ] || fail "a plugin folder that went away sets no option, got [$seen]"

mkdir -p "$scratch/rvm/.rvm/environments" "$scratch/app"
echo 'export FLOW_RUBY=4.0.10' > "$scratch/rvm/.rvm/environments/ruby-4.0.10"
echo ruby-4.0.10 > "$scratch/app/.ruby-version"
CLAUDE_PLUGIN_OPTION_HEAVY_SLOTS=0 rvm_home="$scratch/rvm" hook "$root" "$scratch/ruby.sh"
CLAUDE_PLUGIN_OPTION_HEAVY_SLOTS=0 rvm_home="$scratch/rvm" hook "$root" "$scratch/ruby.sh"
[ "$(grep -c '' "$scratch/ruby.sh")" = 2 ] || fail "ruby: want two lines, got [$(cat "$scratch/ruby.sh")]"
ok
found=$(cd "$scratch/app" && env -i HOME="$scratch/rvm" PATH=/usr/bin:/bin bash -c ". '$scratch/ruby.sh'; echo \$FLOW_RUBY")
[ "$found" = 4.0.10 ] || fail "ruby of .ruby-version: want 4.0.10, got [$found]"
ok
found=$(cd "$scratch" && env -i HOME="$scratch/rvm" PATH=/usr/bin:/bin bash -c "set -e; . '$scratch/ruby.sh'; echo ok\$FLOW_RUBY")
[ "$found" = ok ] || fail "no .ruby-version: want ok, got [$found]"
ok

echo "bin-path: $cases cases ok"
