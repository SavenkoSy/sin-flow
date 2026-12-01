#!/usr/bin/env bash
set -euo pipefail
dir="${1:-$("$(dirname "$0")/learning-dir.sh")}"
inbox="$dir/inbox.md"
[ -f "$inbox" ] || exit 0
top=$(cat "$inbox" "$dir/inbox-archive.md" 2>/dev/null | grep -oE '^\| *[0-9]{3,6} *\|' | tr -dc '0-9\n' | sort -n | tail -1 || true)
awk -v n="${top:-0}" -v out="$inbox.tmp" '
  /^\| *[0-9]{4}-[0-9]{2}-[0-9]{2} *\|/ { n++; print n "\tinbox.md:" NR > "/dev/stderr"; print "| " n " " $0 > out; next }
  { print > out }' "$inbox" 2>&1
mv "$inbox.tmp" "$inbox"
