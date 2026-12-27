#!/usr/bin/env bash
set -uo pipefail

tests="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset CLAUDE_CONFIG_DIR FLOW_HOME FLOW_FRONT FLOW_UNIT FLOW_FRONT_STAGE FLOW_FRONT_OPEN
mkdir -p "$scratch/stub"
printf '#!/bin/sh\nprintf "orca %%s\\n" "$*" >> "%s/orca-calls"\nexit 1\n' "$scratch" > "$scratch/stub/orca"
chmod +x "$scratch/stub/orca"
export PATH="$scratch/stub:$PATH"
failed=0
suites=0

for suite in "$tests"/*.sh; do
  name=$(basename "$suite")
  case "$name" in run-all.sh|*-lib.sh) continue ;; esac
  suites=$((suites + 1))
  mkdir -p "$scratch/$name/home"
  if HOME="$scratch/$name/home" bash "$suite" >"$scratch/$name/out" 2>&1; then
    printf 'ok    %-24s %s\n' "$name" "$(tail -1 "$scratch/$name/out")"
  else
    failed=$((failed + 1))
    printf 'FAIL  %-24s\n' "$name"
    tail -20 "$scratch/$name/out" | sed 's/^/      /'
  fi
done

echo "suites: $suites, failed: $failed"
[ "$failed" -eq 0 ]
