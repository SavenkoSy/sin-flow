#!/usr/bin/env bash
set -uo pipefail

tests="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ "${1:-}" = --one ]; then
  name=$(basename "$2")
  mkdir -p "$scratch/$name/home"
  if HOME="$scratch/$name/home" bash "$2" >"$scratch/$name/out" 2>&1 </dev/null; then
    printf 'ok    %-24s %s\n' "$name" "$(tail -1 "$scratch/$name/out")"
  else
    : > "$scratch/$name/failed"
    printf 'FAIL  %-24s\n%s\n' "$name" "$(tail -20 "$scratch/$name/out" | sed 's/^/      /')"
  fi
  exit 0
fi

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export scratch GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset CLAUDE_CONFIG_DIR FLOW_HOME FLOW_FRONT FLOW_UNIT FLOW_FRONT_STAGE FLOW_FRONT_OPEN
mkdir -p "$scratch/stub"
printf '#!/bin/sh\nprintf "orca %%s\\n" "$*" >> "%s/orca-calls"\nexit 1\n' "$scratch" > "$scratch/stub/orca"
chmod +x "$scratch/stub/orca"
export PATH="$scratch/stub:$PATH"

list() {
  for suite in "$tests"/*.sh; do
    case "$(basename "$suite")" in run-all.sh|*-lib.sh) ;; *) printf '%s\0' "$suite" ;; esac
  done
}

cores=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)
list | xargs -0 -n 1 -P "${SUITE_JOBS:-$((cores > 8 ? 7 : cores))}" bash "$tests/run-all.sh" --one

suites=$(list | tr -cd '\0' | wc -c | tr -d ' ')
ran=$(find "$scratch" -maxdepth 2 -name out | wc -l | tr -d ' ')
failed=$(find "$scratch" -maxdepth 2 -name failed | wc -l | tr -d ' ')
echo "suites: $suites, failed: $((failed + suites - ran))"
[ "$failed" -eq 0 ] && [ "$ran" -eq "$suites" ]
