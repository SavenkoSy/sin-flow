#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { cases=$((cases + 1)); }

hook() { CLAUDE_PLUGIN_ROOT="$1" CLAUDE_ENV_FILE="${2-}" bash "$root/hooks/scripts/bin-path.sh" </dev/null; }

out=$(hook "$root" "")
[ -z "$out" ] || fail "no env file: want no output, got [$out]"
ok

env_file="$scratch/env.sh"
hook "$root" "$env_file"
[ "$(grep -c '' "$env_file")" = 1 ] || fail "first start: want one line, got [$(cat "$env_file")]"
ok
found=$(env -i HOME="$scratch" PATH=/usr/bin:/bin bash -c ". '$env_file'; command -v sin-flow-profile")
[ "$found" = "$root/bin/sin-flow-profile" ] || fail "bash: want $root/bin/sin-flow-profile, got [$found]"
ok
if command -v zsh >/dev/null 2>&1; then
  found=$(env -i HOME="$scratch" PATH=/usr/bin:/bin zsh -f -c ". '$env_file'; command -v sin-flow-profile")
  [ "$found" = "$root/bin/sin-flow-profile" ] || fail "zsh: want $root/bin/sin-flow-profile, got [$found]"
  ok
fi

hook "$root" "$env_file"
[ "$(grep -c '' "$env_file")" = 1 ] || fail "second start: want still one line, got [$(cat "$env_file")]"
ok

odd="$scratch/plugin root's \$dir"
mkdir -p "$odd/bin"
printf '#!/bin/sh\necho odd-ok\n' > "$odd/bin/sin-flow-profile"
chmod +x "$odd/bin/sin-flow-profile"
hook "$odd" "$scratch/odd.sh"
found=$(env -i HOME="$scratch" PATH=/usr/bin:/bin bash -c ". '$scratch/odd.sh'; sin-flow-profile")
[ "$found" = odd-ok ] || fail "quoted root: want odd-ok, got [$found]"
ok

echo "bin-path: $cases cases ok"
