#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$root/bin:$PATH"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

mkdir -p "$scratch/gh-1"
printf '%s\n' \
  'source: triage brief /private/tmp/claude-501/s/9334/scratchpad/m/brief.md' \
  'Output: `/tmp/x/out.txt`.' \
  'Code: https://github.com/o/r/blob/abc/src/x.ts and ~/dev/r/src/a.ts' \
  'worktree: /Users/someone/orca/workspaces/r/gh-1' > "$scratch/gh-1/plan.md"
out=$(sin-flow-mirror "$scratch/gh-1/plan.md")
want=$(printf '%s\n' 'source: triage brief brief.md' 'Output: `out.txt`.' 'Code: https://github.com/o/r/blob/abc/src/x.ts and a.ts')
[ "$out" = "$want" ] || fail "case 1: got [$out]"

echo "ok: 1 case"
