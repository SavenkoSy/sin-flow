#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { cases=$((cases + 1)); }
has() { grep -qF -- "$2" "$1" && ok || fail "$1 misses [$2]"; }

line='**Under a coordinator.** The brief of this session names a front and a unit → read `${CLAUDE_PLUGIN_ROOT}/skills/coordinator/reference/worker.md` first and follow it. In each other session, skip this line.'
for s in ingest plan exec review qa; do
  f="$root/skills/$s/SKILL.md"
  n=$(grep -cxF -- "$line" "$f" || true)
  [ "$n" = 1 ] && ok || fail "$s holds the worker line $n times"
  cloud=$(grep -n '^\*\*Cloud session\.\*\*' "$f" | cut -d: -f1)
  at=$(grep -nxF -- "$line" "$f" | cut -d: -f1)
  [ "$at" = "$((cloud + 3))" ] && [ -z "$(sed -n "$((cloud + 2))p" "$f")" ] && ok || fail "$s: the worker line is not after the cloud line and one empty line"
done

skill="$root/skills/coordinator/SKILL.md"
worker="$root/skills/coordinator/reference/worker.md"

grep -qx 'name: coordinator' "$skill" && ok || fail "the skill name"
grep -q '^description: ' "$skill" && ok || fail "the skill description"
grep -qxF 'argument-hint: "<front> [adopt | continue:]"' "$skill" && ok || fail "the skill argument-hint"
has "$skill" 'The grid role of this session is `coordinator`'
has "$skill" '`qa`'

[ -f "$worker" ] && ok || fail "no worker.md"
has "$worker" 'sin-flow-front ask'
has "$worker" 'sin-flow-front report'
has "$worker" 'Never use `AskUserQuestion`.'
has "$skill" 'A question with no such line is always the owner'"'"'s.'
has "$skill" 'Never answer it with a yes from your own judgement.'
has "$skill" 'quote that line in the answer'
has "$worker" 'only when it quotes a line of `## Decisions`'
has "$worker" 'An answer with no quoted line is no yes for such a change.'

front="$root/bin/sin-flow-front"
coord_subs=" start add open adopt set seen log status inbox answer steer close successor codex take whois "
worker_subs=" ask report want whoami "
for sub in $(grep -ohE 'sin-flow-front [a-z]+' "$skill" | awk '{print $2}' | sort -u); do
  case "$coord_subs" in *" $sub "*) ok ;; *) fail "SKILL.md names sin-flow-front $sub, not a coordinator subcommand" ;; esac
  grep -qE "^  $sub\) |^  $sub \| |\| $sub[ )|]" "$front" && ok || fail "$sub is not in the dispatch of bin/sin-flow-front"
done
for sub in $(grep -ohE 'sin-flow-front [a-z]+' "$worker" | awk '{print $2}' | sort -u); do
  case "$worker_subs" in *" $sub "*) ok ;; *) fail "worker.md names sin-flow-front $sub, not a worker subcommand" ;; esac
  grep -qE "^  $sub\) |\| $sub[ )|]" "$front" && ok || fail "$sub is not in the dispatch of bin/sin-flow-front"
done
for flag in $(grep -ohE 'sin-flow-front [a-z]+( <[a-z-]+>)* --[a-z]+' "$skill" "$worker" | grep -oE -- '--[a-z]+$' | sort -u); do
  grep -qF -- "$flag" "$front" && ok || fail "bin/sin-flow-front has no $flag"
done
for flag in $(grep -ohE 'sin-flow-handoff( [^ `]+)* --[a-z]+' "$skill" "$worker" | grep -oE -- '--[a-z]+$' | sort -u); do
  grep -qF -- "$flag" "$root/bin/sin-flow-handoff" && ok || fail "bin/sin-flow-handoff has no $flag"
done

has "$root/CLAUDE.md" 'sin-flow-front'
grep -E '^- `skills/<stage>/`' "$root/CLAUDE.md" | grep -qF 'coordinator' && ok || fail "CLAUDE.md stage list misses coordinator"
grep -qE '^\| `/sin-flow:coordinator` \|' "$root/README.md" && ok || fail "README.md misses the coordinator row"
grep -E '"description": "Ticket-to-PR' "$root/.claude-plugin/plugin.json" | grep -qF 'coordinator' && ok || fail "plugin.json description misses coordinator"
grep -E '"description": "Ticket-to-PR' "$root/.claude-plugin/marketplace.json" | grep -qF 'coordinator' && ok || fail "marketplace.json description misses coordinator"
grep -E '^- `stage`:' "$root/skills/learning/SKILL.md" | grep -qF '`coordinator`' && ok || fail "learning stage list misses coordinator"

echo "front-skill: $cases cases ok"
