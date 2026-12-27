#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$scratch"' EXIT
unset FLOW_GATE_TURN FLOW_TURN_SLOTS FLOW_TURN_WAIT FLOW_TURN_IDLE NODE_OPTIONS RUBYOPT NODE_TEST_CONTEXT CLAUDE_CODE_DISABLE_BACKGROUND_TASKS
export FLOW_HOME="$scratch/home"
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
eq() { cases=$((cases + 1)); [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"; }
until_true() { local _; for _ in $(seq 1 100); do "$@" && return 0; sleep 0.1; done; return 1; }
rows() { [ -f "$FLOW_HOME/turn.log" ] && tail -n +2 "$FLOW_HOME/turn.log" | wc -l | tr -d ' ' || echo 0; }
rows_are() { [ "$(rows)" = "$1" ]; }
last_row() { tail -1 "$FLOW_HOME/turn.log" | cut -f"$1"; }

command -v perl >/dev/null || { echo "turn: skipped, no perl"; exit 0; }

mkdir -p "$scratch/bin" "$scratch/repo/.git" "$scratch/repo/tools" "$FLOW_HOME"
printf '#!/bin/sh\necho "${FAKE_LEVEL:-1}"\n' > "$scratch/bin/sysctl"
chmod +x "$scratch/bin/sysctl"
export PATH="$scratch/bin:$PATH"
cd "$scratch/repo"
order="$scratch/order"

if command -v node >/dev/null; then
  node_with() { NODE_OPTIONS="--require $root/bin/turn.cjs" node "$@"; }
  echo 'console.log(process.env.FLOW_GATE_TURN || "light")' > tools/say.js
  for tool in tsc vitest.mjs jest next vite.js ng astro webpack.js vue-tsc npm-cli.js mcp-server.js; do
    case "$tool" in
      *.mjs) echo 'console.log(process.env.FLOW_GATE_TURN || "light")' > "tools/$tool" ;;
      *) cp tools/say.js "tools/$tool" ;;
    esac
  done
  mkdir -p playwright @playwright/test small large dotted/api.v2
  cp tools/say.js playwright/cli.js
  cp tools/say.js @playwright/test/cli.js
  cp tools/say.js cli.js
  touch small/a.test.ts small/b.test.ts
  for n in $(seq 1 12); do touch "large/$n.test.ts"; done
  cp large/*.ts dotted/api.v2
  many=$(ls large/*.ts | tr '\n' ' ')
  heavy=0
  kind() { [ "$1" = light ] || heavy=$((heavy + 1)); eq "node: $2" "$1" "$(FLOW_TURN_SLOTS=50 node_with $2 </dev/null 2>/dev/null)"; }
  kind typecheck "tools/tsc --noEmit"
  kind typecheck "tools/tsc -b"
  kind typecheck "tools/tsc -p tsconfig.json"
  kind typecheck "tools/vue-tsc --noEmit"
  kind typecheck "tools/astro check"
  kind light "tools/tsc --noEmit --watch"
  kind light "tools/tsc --version"
  kind light "tools/tsc --lsp --stdio"
  kind light "tools/tsc --noEmit a.ts"
  kind "test" "tools/vitest.mjs run"
  kind "test" "tools/vitest.mjs"
  kind "test" "tools/vitest.mjs run --maxWorkers 4 --project unit"
  kind "test" "tools/vitest.mjs run large"
  kind "test" "tools/vitest.mjs run $many"
  kind "test" "tools/vitest.mjs run .db.test.ts"
  kind light "tools/vitest.mjs run small"
  kind light "tools/vitest.mjs run small/a.test.ts"
  kind light "tools/vitest.mjs watch"
  kind light "tools/vitest.mjs list"
  kind "test" "tools/jest -w 2"
  kind light "tools/jest --watch"
  kind light "tools/jest --testPathPattern=small"
  kind light "tools/jest --testPathPattern=Button.test"
  kind "test" "tools/jest --testPathPattern=large"
  kind "test" "tools/jest --testPathPatterns large"
  kind "test" "tools/jest --testPathPattern=components"
  kind "test" "tools/vitest.mjs run dotted"
  kind "test" "@playwright/test/cli.js test"
  kind "test" "playwright/cli.js test"
  kind light "playwright/cli.js test small/a.test.ts"
  kind light "playwright/cli.js install"
  kind light "cli.js test"
  kind build "tools/next build"
  kind light "tools/next dev"
  kind build "tools/vite.js build"
  kind light "tools/vite.js"
  kind light "tools/vite.js build --watch"
  kind build "tools/ng build"
  kind "test" "tools/ng test"
  kind build "tools/webpack.js"
  kind light "tools/webpack.js serve"
  kind light "tools/npm-cli.js run build"
  kind light "tools/mcp-server.js"
  kind light "--inspect=0 tools/tsc --noEmit"
  eq "a process inside a turn takes no second one" "gate" "$(FLOW_GATE_TURN=gate node_with tools/tsc)"
  eq "a worker thread takes no turn" "light" "$(node_with -e 'new (require("worker_threads").Worker)(process.cwd() + "/tools/tsc", { argv: ["--noEmit"], env: { ...process.env } })')"

  until_true rows_are "$heavy" || fail "$heavy heavy processes write one row each, got $(rows)"
  : > "$FLOW_HOME/turn.log"
  cat > tools/tsc <<'JS'
const fs = require('fs');
const name = process.argv[2];
fs.appendFileSync(process.env.ORDER, name + '-in\n');
if (process.env.EAT) global.kept = Buffer.alloc(process.env.EAT * 1048576, 1);
setTimeout(() => { fs.appendFileSync(process.env.ORDER, name + '-out\n'); process.exit(process.env.CODE | 0); }, process.env.MS || 1500);
JS
  export ORDER="$order"
  tsc() { node_with tools/tsc "$@"; }
  started() { grep -qx "$1-in" "$order" 2>/dev/null; }

  FLOW_TURN_SLOTS=1 NODE_OPTIONS="--require $root/bin/turn.cjs" bash -c 'for d in a b; do (node tools/tsc $d) & done; wait' 2>"$scratch/err"
  eq "one slot: two checks of one shell run one after the other" "in out in out" "$(sed 's/.*-//' "$order" | paste -sd ' ' -)"
  eq "the wait prints one line" "1" "$(grep -c '' "$scratch/err")"
  eq "the line names what runs" "1" "$(grep -c '^sin-flow: this typecheck waits for a slot (typecheck of repo since [0-9][0-9]:[0-9][0-9], pid [0-9]*). In a Bash call, use run_in_background. It starts after 900 s at the latest.$' "$scratch/err")"
  MS=4000 FLOW_TURN_SLOTS=1 tsc long 2>/dev/null &
  until_true started long
  CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1 MS=10 FLOW_TURN_SLOTS=1 tsc short 2>"$scratch/err"
  wait
  eq "a call that can be killed after two minutes waits one" "1" "$(grep -c 'after 60 s at the latest' "$scratch/err" || true)"
  until_true rows_are 4 || fail "each check gives a row, got $(rows)"
  eq "the row names the repo and the kind" "repo typecheck" "$(last_row 4,5 | tr '\t' ' ')"
  eq "the row has the seconds of the wait" "1" "$(sed -n 3p "$FLOW_HOME/turn.log" | cut -f3 | awk '$1 >= 1 && $1 <= 5 {n++} END {print n + 0}')"

  rm -f "$order"
  bash -c "for d in a b; do (NODE_OPTIONS='--require $root/bin/turn.cjs' node tools/tsc \$d) & done; wait"
  eq "two slots: two checks run at the same time" "in in out out" "$(sed 's/.*-//' "$order" | paste -sd ' ' -)"
  if [ ! -r /proc/meminfo ]; then
    rm -f "$order"
    FAKE_LEVEL=2 bash -c "for d in a b; do (NODE_OPTIONS='--require $root/bin/turn.cjs' node tools/tsc \$d) & done; wait" 2>/dev/null
    eq "two slots under memory pressure: one at a time" "in out in out" "$(sed 's/.*-//' "$order" | paste -sd ' ' -)"
  fi
  until_true rows_are $([ -r /proc/meminfo ] && echo 6 || echo 8) || fail "rows after the pairs: $(rows)"

  rm -f "$order"
  before=$(rows)
  MS=6000 FLOW_TURN_SLOTS=1 tsc first 2>/dev/null &
  until_true started first
  place=0
  waiting() { [ "$(grep -c '' "$FLOW_HOME/gate.turn.queue")" = "$1" ]; }
  for d in second third fourth; do
    place=$((place + 1))
    MS=300 FLOW_TURN_SLOTS=1 tsc "$d" 2>/dev/null &
    until_true waiting "$place"
  done
  wait
  eq "the one that came first goes first" "first second third fourth" "$(sed -n 's/-in$//p' "$order" | paste -sd ' ' -)"
  until_true rows_are "$(($(grep -c -- '-in$' "$order") + before))" || fail "each of the four writes a row, got $(rows)"
  : > "$FLOW_HOME/turn.log"
  printf '999999\t%s\n' "$(date +%s)" > "$FLOW_HOME/gate.turn.queue"
  MS=10 FLOW_TURN_SLOTS=1 FLOW_TURN_WAIT=20 tsc alive 2>/dev/null
  until_true test -s "$FLOW_HOME/turn.log"
  eq "a dead waiter holds nobody back" "0" "$(last_row 3)"
  : > "$FLOW_HOME/turn.log"
  sleep 4 &
  printf '%s\t%s\n' "$!" "$(date +%s)" > "$FLOW_HOME/gate.turn.queue"
  MS=10 FLOW_TURN_SLOTS=1 FLOW_TURN_WAIT=20 tsc younger 2>/dev/null
  until_true test -s "$FLOW_HOME/turn.log"
  eq "a free slot goes to the older waiter" "1" "$(last_row 3 | awk '{print ($1 >= 2)}')"
  : > "$FLOW_HOME/turn.log"
  sleep 4 &
  printf '%s\t%s\n' "$!" "$(($(date +%s) - 600))" > "$FLOW_HOME/gate.turn.queue"
  CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1 MS=10 FLOW_TURN_SLOTS=1 tsc hurried 2>/dev/null
  until_true test -s "$FLOW_HOME/turn.log"
  eq "a waiter with a short limit does not pass one that waits for long" "1" "$(last_row 3 | awk '{print ($1 >= 2)}')"
  : > "$FLOW_HOME/turn.log"
  sleep 60 &
  stopped=$!
  kill -STOP "$stopped"
  printf '%s\t%s\n' "$stopped" "$(date +%s)" > "$FLOW_HOME/gate.turn.queue"
  MS=10 FLOW_TURN_SLOTS=1 FLOW_TURN_WAIT=30 tsc behind 2>/dev/null
  until_true test -s "$FLOW_HOME/turn.log"
  eq "a stopped head loses its place after some seconds" "1 1" "$(last_row 3,7 | awk '{print ($1 >= 4 && $1 <= 15), $2}')"
  kill -KILL "$stopped"
  wait "$stopped" 2>/dev/null || true

  eq "the exit code of the command stays" "7" "$(CODE=7 MS=10 tsc c || echo $?)"
  EAT=150 MS=2500 tsc eats
  until_true eval '[ "$(last_row 6)" -ge 100 ]' || fail "peak memory: want 100 or more, got $(last_row 6)"
  cases=$((cases + 1))

  rm -f "$order"
  MS=60000 FLOW_TURN_SLOTS=1 NODE_OPTIONS="--require $root/bin/turn.cjs" node tools/tsc killed 2>/dev/null &
  holder=$!
  until_true started killed
  kill -9 "$holder"
  wait "$holder" 2>/dev/null || true
  eq "a killed holder frees its slot" "0" "$(MS=10 FLOW_TURN_SLOTS=1 FLOW_TURN_WAIT=20 tsc after 2>/dev/null; until_true eval '[ "$(last_row 7)" = 1 ]' >/dev/null; echo $?)"

  rm -f "$order"
  before=$(rows)
  MS=6000 FLOW_TURN_SLOTS=1 NODE_OPTIONS="--require $root/bin/turn.cjs" node tools/tsc holds 2>/dev/null &
  until_true started holds
  MS=10 FLOW_TURN_SLOTS=1 FLOW_TURN_WAIT=1 tsc impatient 2>"$scratch/err"
  eq "the wait has a maximum, then the command runs" "holds-in impatient-in impatient-out" "$(paste -sd ' ' - <"$order")"
  until_true eval '[ "$(last_row 7)" = 0 ]' || fail "a command that did not get a slot has slot 0 in its row"
  cases=$((cases + 1))
  FLOW_TURN_SLOTS=1 NODE_OPTIONS="--require $root/bin/turn.cjs" node tools/tsc gone 2>/dev/null &
  waiter=$!
  sleep 1
  kill "$waiter"
  wait "$waiter" 2>/dev/null || true
  wait
  sleep 1
  eq "a killed waiter leaves no queue place" "0" "$(ps -axo command= | grep -c "[t]urn.pl $waiter " || true)"

  cat > tools/outer.js <<'JS'
const env = { PATH: process.env.PATH, HOME: process.env.HOME, FLOW_HOME: process.env.FLOW_HOME, ORDER: process.env.ORDER, MS: '10', FLOW_TURN_SLOTS: process.env.FLOW_TURN_SLOTS, FLOW_TURN_WAIT: '20', NODE_OPTIONS: process.env.NODE_OPTIONS };
const at = Date.now();
require('child_process').spawnSync(process.execPath, ['tools/tsc', 'inner'], { env, stdio: 'inherit' });
console.log(Date.now() - at < 5000 ? 'at once' : 'waited');
JS
  cp tools/outer.js tools/next
  eq "a child that lost the mark shares the slot of its parent" "at once" "$(FLOW_TURN_SLOTS=1 node_with tools/next build)"

  until_true eval '[ "$(last_row 5)" = build ]'
  mkdir -p "$scratch/second"
  FLOW_HOME="$scratch/second" FLOW_TURN_SLOTS=2 node_with tools/next build >/dev/null
  until_true test -s "$scratch/second/turn.log"
  eq "with a free slot too, it takes no second one" "build" "$(sleep 1; tail -n +2 "$scratch/second/turn.log" | cut -f5 | paste -sd ' ' -)"

  rm -f "$order"
  MS=9000 FLOW_TURN_SLOTS=1 FLOW_TURN_IDLE=2 NODE_OPTIONS="--require $root/bin/turn.cjs" node tools/tsc sleeps 2>/dev/null &
  until_true started sleeps
  MS=10 FLOW_TURN_SLOTS=1 tsc next 2>/dev/null
  eq "a holder that does nothing gives its slot back" "sleeps-in next-in next-out" "$(paste -sd ' ' - <"$order")"
  wait

  : > "$scratch/file"
  eq "a home that is not a folder stops nothing" "typecheck" "$(FLOW_HOME="$scratch/file/home" node_with playwright/../tools/vue-tsc 2>&1)"
  mkdir -p "$scratch/locked" && chmod 500 "$scratch/locked"
  eq "a home with no write access stops nothing" "typecheck" "$(FLOW_HOME="$scratch/locked" node_with tools/vue-tsc 2>&1)"
  mkdir -p "$scratch/only-node"
  ln -sf "$(node -p process.execPath)" "$scratch/only-node/node"
  eq "a machine with no perl stops nothing" "typecheck" "$(PATH="$scratch/only-node" NODE_OPTIONS="--require $root/bin/turn.cjs" "$scratch/only-node/node" tools/vue-tsc 2>&1)"
fi

if command -v ruby >/dev/null; then
  ruby_with() { RUBYOPT="-r$root/bin/turn.rb" ruby "$@"; }
  mkdir -p spec/few spec/lots
  touch spec/few/a_spec.rb
  for n in $(seq 1 12); do touch "spec/lots/${n}_spec.rb"; done
  for tool in rspec rails rake bundle parallel_rspec; do echo 'puts ENV["FLOW_GATE_TURN"] || "light"' > "tools/$tool"; done
  ruby_kind() { eq "ruby: $2" "$1" "$(FLOW_TURN_SLOTS=50 ruby_with $2 </dev/null)"; }
  ruby_kind "test" "tools/rspec"
  ruby_kind "test" "tools/rspec --format progress"
  ruby_kind "test" "tools/rspec spec/lots"
  ruby_kind light "tools/rspec spec/few"
  ruby_kind light "tools/rspec spec/few/a_spec.rb:12"
  ruby_kind light "tools/rspec --version"
  ruby_kind "test" "tools/bundle exec rspec"
  ruby_kind light "tools/bundle exec rspec spec/few/a_spec.rb"
  ruby_kind light "tools/bundle install"
  ruby_kind "test" "tools/rails test"
  ruby_kind build "tools/rails assets:precompile"
  ruby_kind light "tools/rails server"
  ruby_kind light "tools/rake db:migrate"
  ruby_kind "test" "tools/parallel_rspec spec"
  eq "ruby: a process inside a turn takes no second one" "gate" "$(FLOW_GATE_TURN=gate ruby_with tools/rspec)"
  eq "ruby: a home that is not a folder stops nothing" "test" "$(FLOW_HOME="$scratch/order/home" ruby_with tools/rspec 2>&1)"

  rm -f "$order"
  printf 'n = ARGV[1]\nFile.write(ENV["ORDER"], "#{n}-in\\n", mode: "a")\nsleep 1.5\nFile.write(ENV["ORDER"], "#{n}-out\\n", mode: "a")\n' > tools/rspec
  ORDER="$order" FLOW_TURN_SLOTS=1 RUBYOPT="-r$root/bin/turn.rb" bash -c 'for d in a b; do (ruby tools/rspec --seed $d) & done; wait' 2>/dev/null
  eq "ruby: one slot, two full runs go one after the other" "in out in out" "$(sed 's/.*-//' "$order" | paste -sd ' ' -)"
fi

echo "turn: $cases cases ok"
