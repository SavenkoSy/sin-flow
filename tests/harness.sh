#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
src="$root/skills/exec/reference/playwright"
template="$root/skills/plan/reference/harness-template.mjs"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

expect_has() {
  cases=$((cases + 1))
  case "$3" in *"$2"*) ;; *) fail "$1: want substring [$2], got [$3]" ;; esac
}

expect_not() {
  cases=$((cases + 1))
  case "$3" in *"$2"*) fail "$1: did not want [$2], got [$3]" ;; esac
}

command -v node >/dev/null || fail "node is not installed"
cp "$src/harness.js" "$src/same-view.js" "$src/signin.js" "$scratch/"
mkdir -p "$scratch/node_modules/playwright"
cat > "$scratch/node_modules/playwright/index.js" <<'JS'
const fs = require('fs');
const zlib = require('zlib');
const png = (size, filter = '0', ...dots) => {
  const [width, height] = size.split('x').map(Number);
  const plain = Buffer.alloc(width * height * 3, 200);
  for (const dot of dots) plain[Number(dot.split('=')[0]) * 3] = Number(dot.split('=')[1]);
  const lines = [];
  for (let y = 0; y < height; y += 1) {
    const line = Buffer.alloc(width * 3 + 1);
    line[0] = Number(filter);
    for (let x = 0; x < width * 3; x += 1) {
      const at = y * width * 3 + x;
      const left = x >= 3 ? plain[at - 3] : 0;
      const up = y ? plain[at - width * 3] : 0;
      const corner = y && x >= 3 ? plain[at - width * 3 - 3] : 0;
      const near = [left, up, corner].map((one) => Math.abs(left + up - corner - one));
      const paeth = near[0] <= near[1] && near[0] <= near[2] ? left : near[1] <= near[2] ? up : corner;
      line[x + 1] = plain[at] - [0, left, up, (left + up) >> 1, paeth][line[0]];
    }
    lines.push(line);
  }
  const chunk = (type, body) => {
    const head = Buffer.alloc(8);
    head.writeUInt32BE(body.length);
    head.write(type, 4, 'latin1');
    return Buffer.concat([head, body, Buffer.alloc(4)]);
  };
  const top = Buffer.alloc(13);
  top.writeUInt32BE(width);
  top.writeUInt32BE(height, 4);
  top.set([8, 2, 0, 0, 0], 8);
  return Buffer.concat([Buffer.alloc(8), chunk('IHDR', top), chunk('IDAT', zlib.deflateSync(Buffer.concat(lines))), chunk('IEND', Buffer.alloc(0))]);
};
const note = (line) => fs.appendFileSync(process.env.STUB_LOG, line + '\n');
let flaked = false;
let signinFlakes = Number(process.env.STUB_SIGNIN_FLAKE || 0);
let emitted = 0;
const newContext = async (options = {}, name = '') => {
  note(`context as=${'as' in options} state=${Boolean(options.storageState)}`);
  let url = 'about:blank';
  let closed = false;
  const handlers = {};
  const emit = (event, value) => (handlers[event] || []).forEach((handler) => handler(value));
  const page = {
    on: (event, handler) => { (handlers[event] = handlers[event] || []).push(handler); },
    goto: async (target) => {
      note(`goto ${target}`);
      if (target.endsWith('/sign-in') && signinFlakes > 0) { signinFlakes -= 1; throw new Error('net::ERR_TIMED_OUT'); }
      if (target.includes('/flaky') && !flaked) { flaked = true; throw new Error('net::ERR_TIMED_OUT'); }
      if (target.includes('/dead')) throw new Error('net::ERR_CONNECTION_REFUSED');
      url = target.includes('/away') ? 'https://app.test/sign-in' : target.includes('/offsite') ? 'https://other.test/offsite' : target.includes('/slash') ? target + '/' : target;
      if (process.env.STUB_CONSOLE && !(process.env.STUB_CONSOLE_ONCE && emitted)) {
        emitted += 1;
        const text = process.env.STUB_CONSOLE.replaceAll('{n}', String(emitted));
        emit('console', { type: () => 'error', text: () => text, location: () => ({ url: process.env.STUB_CONSOLE_SOURCE || 'https://cdn.test/x.jpg' }) });
      }
      if (process.env.STUB_PAGEERROR) emit('pageerror', new Error(process.env.STUB_PAGEERROR));
      if (process.env.STUB_PAGEERROR_WEBKIT && name === 'webkit') emit('pageerror', new Error(process.env.STUB_PAGEERROR_WEBKIT));
      if (process.env.STUB_LATE_SCRIPT) emit('request', { resourceType: () => 'script' });
      if (process.env.STUB_RESPONSE) emit('response', { status: () => Number(process.env.STUB_RESPONSE.split(' ')[0]), url: () => process.env.STUB_RESPONSE.split(' ')[1] });
      return { status: () => Number(process.env.STUB_STATUS || 200) };
    },
    getByLabel: (label) => ({
      fill: async () => note(`fill ${label}`),
      press: async () => { if (!process.env.STUB_SIGNIN_STAY) url = 'https://app.test/home'; },
    }),
    waitForFunction: async (expr) => note(`ready ${expr}`),
    waitForURL: async (done) => { if (!done(new URL(url))) throw new Error('still on sign-in'); },
    waitForLoadState: async () => {},
    url: () => url,
    locator: () => ({ innerText: async () => process.env.STUB_BODY || 'fine' }),
    viewportSize: () => options.viewport || { width: 390, height: 664 },
    screenshot: async ({ path: file, fullPage }) => {
      if (process.env.STUB_NO_SHOT) throw new Error('page.screenshot: Timeout 30000ms exceeded.');
      note(`shot full=${Boolean(fullPage)} ${file.split('/').pop()}`);
      if (!process.env.STUB_PNG) return Buffer.alloc(0);
      const image = png(...process.env.STUB_PNG.split(' '));
      fs.writeFileSync(file, image);
      return image;
    },
    evaluate: async (fn) => (String(fn).includes('outerHTML') ? process.env.STUB_HTML : String(fn).includes('getClientRects') ? { small: 0, tail: 0, vh: 800, locked: false } : true),
    context: () => context,
  };
  const context = {
    addInitScript: async () => note('init script'),
    newPage: async () => page,
    storageState: async () => {
      if (closed) throw new Error('context is closed');
      note('state read');
      return { cookies: [{ name: 'session' }] };
    },
    close: async () => { closed = true; },
  };
  return context;
};
const engine = (name) => ({ launch: async () => ({ newContext: (options) => newContext(options, name), close: async () => {}, version: () => process.env.STUB_VERSION || '1.0' }) });
module.exports = { chromium: engine('chromium'), webkit: engine('webkit'), devices: { 'iPhone 13': {} } };
JS

check() {
  local script="$1"
  shift
  : > "$scratch/stub.log"
  printf '%s\n' "const { run, sweep } = require('./harness.js');" "$script" > "$scratch/check.js"
  (cd "$scratch" && env STUB_LOG="$scratch/stub.log" FLOW_UI_SERVER=https://app.test FLOW_UI_SHOTS="$scratch/shots" \
    FLOW_UI_SIGNIN=https://app.test/sign-in FLOW_UI_ROLES='{"pro":["PRO_EMAIL","PRO_PASSWORD"]}' \
    PRO_EMAIL=pro@test PRO_PASSWORD=secret "$@" node check.js 2>&1; echo "exit=$?")
}

out=$(check "run('none', async (t) => { await t.newPage(); });")
expect_has "zero checks fail" "chromium FAIL no checks" "$out"
expect_has "zero checks fail on webkit" "webkit FAIL no checks" "$out"
expect_has "zero checks exit 1" "exit=1" "$out"

out=$(check "run('one', async (t) => { t.check(true, 'fine'); });")
expect_not "one check passes" "no checks" "$out"
expect_has "one check passes without a crash" "PASS fine" "$out"
expect_has "one check exit 0" "exit=0" "$out"

page="run('cancel', async (t) => { const p = await t.newPage(); await p.goto('/a'); t.check(true, 'a'); });"
out=$(check "$page" STUB_PAGEERROR_WEBKIT='Fetch API cannot load https://app.test/a?_rsc=1 due to access control checks.')
expect_not "a WebKit fetch that a navigation cancelled does not fail" "FAIL" "$out"
expect_has "a WebKit fetch that a navigation cancelled exit 0" "exit=0" "$out"
out=$(check "$page" STUB_PAGEERROR_WEBKIT='TypeError: Load failed')
expect_not "a WebKit Load failed page error does not fail" "FAIL" "$out"
out=$(check "$page" STUB_PAGEERROR='Fetch API cannot load https://app.test/a due to access control checks.')
expect_has "the same line on Chromium still fails" "chromium FAIL /a: pageerror Fetch API cannot load" "$out"

out=$(check "run('console', async (t) => { const p = await t.newPage(); await p.goto('/a'); t.check(true, 'a'); });" STUB_CONSOLE='boom happened')
expect_has "console error fails" "FAIL /a: console.error boom happened @ https://cdn.test/x.jpg" "$out"

out=$(check "run('source', async (t) => { const p = await t.newPage(); await p.goto('/a'); t.check(true, 'a'); });" STUB_CONSOLE='boom happened' FLOW_UI_CONSOLE_ALLOW='@ https://cdn\.test/')
expect_not "allow entry can name the source" "FAIL" "$out"
expect_has "allow entry can name the source exit 0" "exit=0" "$out"

long="boom $(printf 'x%.0s' $(seq 1 400)) tail-marker"
out=$(check "run('long', async (t) => { const p = await t.newPage(); await p.goto('/a'); t.check(true, 'a'); });" STUB_CONSOLE="$long" FLOW_UI_CONSOLE_ALLOW='tail-marker')
expect_not "allow entry matches past the printed length" "FAIL" "$out"
expect_has "allow entry matches past the printed length exit 0" "exit=0" "$out"

out=$(check "run('allowed', async (t) => { const p = await t.newPage(); await p.goto('/a'); t.check(true, 'a'); });" STUB_CONSOLE='boom happened' FLOW_UI_CONSOLE_ALLOW='^console.error boom')
expect_not "allowed console error passes" "FAIL" "$out"
expect_has "allowed console error passes exit 0" "exit=0" "$out"

out=$(check "run('pageerror', async (t) => { const p = await t.newPage(); await p.goto('/a'); t.check(true, 'a'); });" STUB_PAGEERROR='undefined is not a function')
expect_has "page error fails" "FAIL /a: pageerror undefined is not a function" "$out"

http="run('http', async (t) => { const p = await t.newPage(); await p.goto('/a'); t.check(true, 'a'); });"
out=$(check "$http" STUB_RESPONSE='500 https://app.test/api/orders?page=2' FLOW_UI_HTTP_FAIL=1)
expect_has "a 5xx response fails with the variable set" "chromium FAIL /a: http 500 /api/orders" "$out"
expect_has "a 5xx response exit 1" "exit=1" "$out"

out=$(check "$http" STUB_RESPONSE='500 https://app.test/api/orders')
expect_not "a 5xx response does not fail without the variable" "FAIL" "$out"
expect_has "a 5xx response without the variable exit 0" "exit=0" "$out"

out=$(check "$http" STUB_RESPONSE='404 https://app.test/api/orders' FLOW_UI_HTTP_FAIL=1 FLOW_UI_HTTP_ALLOW='^404 /api/')
expect_not "an allowed response does not fail" "FAIL" "$out"
expect_has "an allowed response exit 0" "exit=0" "$out"

out=$(check "$http" STUB_RESPONSE='500 https://cdn.test/x.jpg' FLOW_UI_HTTP_FAIL=1)
expect_not "a response from another origin does not fail" "FAIL" "$out"

out=$(check "$http" STUB_RESPONSE='200 https://app.test/api/orders' FLOW_UI_HTTP_FAIL=1)
expect_not "a 2xx response does not fail" "FAIL" "$out"

late="run('late', async (t) => { const p = await t.newPage(); await p.goto('/a'); await new Promise((r) => setTimeout(r, 30)); t.check(false, 'reacts', 'dead'); });"
out=$(check "$late" STUB_LATE_SCRIPT=1 FLOW_UI_LATE_MS=1)
expect_has "a failed check names the scripts that still wait" "FAIL reacts — dead · 1 scripts still wait" "$out"
out=$(check "$late" STUB_LATE_SCRIPT=1)
expect_not "a young request is not late" "still wait" "$out"

out=$(check "run('roles', async (t) => { await t.newPage({ as: 'pro' }); await t.newPage({ as: 'pro' }); t.check(true, 'x'); });")
log=$(cat "$scratch/stub.log")
expect_has "role signs in" "goto https://app.test/sign-in" "$log"
cases=$((cases + 1))
[ "$(grep -c 'goto https://app.test/sign-in' "$scratch/stub.log")" = 2 ] || fail "one sign-in for each engine: $log"
expect_not "as is not a context option" "as=true" "$log"
expect_has "contexts are opened with as absent" "as=false" "$log"
expect_has "role page gets the session" "state=true" "$log"
cases=$((cases + 1))
[ "$(grep -c 'state read' "$scratch/stub.log")" = 4 ] || fail "each role page reads a fresh session: $log"
expect_not "the sign-in context stays open for the reads" "context is closed" "$out"

mkdir -p "$scratch/home"
printf 'PRO_EMAIL=pro@test\nPRO_PASSWORD=secret\n' > "$scratch/home/creds.env"
out=$(cd "$scratch" && env STUB_LOG="$scratch/stub.log" HOME="$scratch/home" FLOW_ENV_FILE='~/creds.env' FLOW_UI_SERVER=https://app.test \
  FLOW_UI_SHOTS="$scratch/shots" FLOW_UI_SIGNIN=https://app.test/sign-in FLOW_UI_ROLES='{"pro":["PRO_EMAIL","PRO_PASSWORD"]}' \
  node -e "require('./harness.js').run('envfile', async (t) => { await t.newPage({ as: 'pro' }); t.check(true, 'x'); });" 2>&1; echo "exit=$?")
expect_has "env file with ~ loads" "exit=0" "$out"
expect_not "env file gives the credentials" "not set" "$out"

out=$(check "run('unknown', async (t) => { await t.newPage({ as: 'ghost' }); });")
expect_has "unknown role fails" "role ghost is not in FLOW_UI_ROLES" "$out"

out=$(check "run('signin-console', async (t) => { await t.newPage({ as: 'pro' }); t.check(true, 'x'); });" STUB_CONSOLE='signin boom')
expect_not "sign-in page console error does not fail" "FAIL /sign-in: console.error" "$out"

out=$(check "run('signin-pageerror', async (t) => { await t.newPage({ as: 'pro' }); t.check(true, 'x'); });" STUB_PAGEERROR='signin crash')
expect_not "sign-in page error does not fail" "FAIL /sign-in: pageerror" "$out"

out=$(check "run('signin-init', async (t) => { await t.newPage({ as: 'pro' }); t.check(true, 'x'); });")
cases=$((cases + 1))
[ "$(grep -E 'init script|goto https://app.test/sign-in' "$scratch/stub.log" | head -n 1)" = "init script" ] || fail "the sign-in context gets the media mute before its page opens: $(cat "$scratch/stub.log")"

out=$(check "run('ready', async (t) => { await t.newPage({ as: 'pro' }); t.check(true, 'x'); });")
expect_has "sign-in waits for the default ready expression" "ready true" "$(cat "$scratch/stub.log")"

out=$(check "run('ready', async (t) => { await t.newPage({ as: 'pro' }); t.check(true, 'x'); });" FLOW_UI_SIGNIN_READY='window.app?.ready')
expect_has "sign-in waits for the ready expression of the profile" "ready window.app?.ready" "$(cat "$scratch/stub.log")"

out=$(check "sweep('sweep');" FLOW_UI_SWEEP='["/a pro", "/away pro", "/b -"]' FLOW_UI_ERROR_TEXT='went wrong' STUB_BODY='Something went wrong')
expect_has "sweep opens" "chromium PASS /a as pro: opens" "$out"
expect_has "sweep catches a redirect" "chromium FAIL /away as pro: stays on its path" "$out"
expect_has "sweep catches an error screen" "chromium FAIL /b as -: no error screen" "$out"
expect_has "sweep exit 1" "exit=1" "$out"

out=$(check "sweep('sweep');" FLOW_UI_SWEEP='["/flaky pro"]')
expect_has "sweep retries one network error" "chromium PASS /flaky as pro: opens" "$out"

out=$(check "sweep('sweep');" FLOW_UI_SWEEP='["/a pro"]' STUB_STATUS=500)
expect_has "sweep catches a 5xx" "chromium FAIL /a as pro: opens — HTTP 500" "$out"

out=$(check "sweep('sweep');" FLOW_UI_SWEEP='["/dead pro"]')
expect_has "sweep fails after a second goto error" "chromium FAIL /dead as pro: opens — net::ERR_CONNECTION_REFUSED" "$out"
cases=$((cases + 1))
[ "$(grep -c 'goto https://app.test/dead' "$scratch/stub.log")" = 4 ] || fail "each engine tries a dead page twice: $(cat "$scratch/stub.log")"
expect_has "sweep with a goto error exit 1" "exit=1" "$out"

out=$(check "sweep('sweep');" FLOW_UI_SWEEP='["/a pro"]' STUB_SIGNIN_STAY=1)
expect_has "sweep sign-in error fails" "chromium FAIL /a as pro: signs in — still on sign-in" "$out"
expect_has "sweep sign-in error exit 1" "exit=1" "$out"

out=$(check "sweep('sweep');" FLOW_UI_SWEEP='["/a pro"]' PRO_PASSWORD=)
expect_has "sweep names a variable that is not set" "chromium FAIL /a as pro: signs in — sign-in at https://app.test/sign-in: the email or the password variable is not set" "$out"

out=$(check "sweep('sweep');" FLOW_UI_SWEEP='["/a pro"]' STUB_SIGNIN_FLAKE=1)
expect_has "sign-in retries one network error" "chromium PASS /a as pro: opens" "$out"

out=$(check "sweep('sweep');" FLOW_UI_SWEEP='["/a pro", "/b pro"]' STUB_SIGNIN_FLAKE=2)
expect_has "a sign-in that fails twice fails its item" "chromium FAIL /a as pro: signs in — net::ERR_TIMED_OUT" "$out"
expect_has "the next item of that role signs in again" "chromium PASS /b as pro: opens" "$out"

out=$(check "sweep('sweep');" FLOW_UI_SWEEP='["/a -"]' STUB_CONSOLE='Component renderer did not mount within 10s' STUB_CONSOLE_ONCE=1)
expect_has "a console error of one load is a skip" "chromium SKIP /a: seen on one of two loads — console.error Component renderer did not mount within 10s" "$out"
expect_has "a console error of one load is not red" "exit=0" "$out"
out=$(check "sweep('sweep');" FLOW_UI_SWEEP='["/a -"]' STUB_CONSOLE='broken part')
expect_has "a console error of both loads fails" "chromium FAIL /a: console.error broken part" "$out"
expect_has "a console error of both loads is red" "exit=1" "$out"
out=$(check "sweep('sweep');" FLOW_UI_SWEEP='["/a -", "/b -"]' STUB_NO_SHOT=1)
expect_has "a screenshot timeout does not stop the sweep" "chromium PASS /b as -: opens" "$out"
expect_has "a screenshot timeout is a skip" "chromium SKIP /a as -: screenshot — page.screenshot: Timeout 30000ms exceeded." "$out"

out=$(check "sweep('sweep');" FLOW_UI_SWEEP='["/offsite -"]')
expect_has "a redirect to another origin is not the same path" "chromium FAIL /offsite as -: stays on its path — https://other.test/offsite" "$out"

out=$(check "run('dedupe', async (t) => { const p = await t.newPage(); await p.goto('/a'); await p.goto('/a'); t.check(true, 'a'); });" STUB_CONSOLE='boom happened')
cases=$((cases + 1))
[ "$(printf '%s\n' "$out" | grep -c 'chromium FAIL /a: console.error boom happened')" = 1 ] || fail "a repeated console error prints one line: $out"

twice="run('shape', async (t) => { const p = await t.newPage(); await p.goto('/orders/101'); await p.goto('/orders/202'); t.check(true, 'a'); });"
out=$(check "$twice" STUB_CONSOLE='Refused to connect to https://h{n}.bot.test:844{n}/ins_{n}/probe?v={n}')
cases=$((cases + 1))
[ "$(printf '%s\n' "$out" | grep -c 'chromium FAIL /orders/')" = 1 ] || fail "a line that differs in a host, a port, an id and a number prints one line: $out"
expect_has "the first line of a fault keeps its text" "chromium FAIL /orders/101: console.error Refused to connect to https://h1.bot.test:8441/ins_1/probe?v=1" "$out"
expect_has "one FAULT line counts each engine and each repeat" "FAULT 4x chromium+webkit /orders/101: console.error Refused to connect to https://h1.bot.test:8441/ins_1/probe?v=1" "$out"
cases=$((cases + 1))
[ "$(printf '%s\n' "$out" | grep -c '^FAULT ')" = 1 ] || fail "one fault prints one FAULT line: $out"

out=$(check "$twice" STUB_CONSOLE='boom {n} happened' FLOW_UI_CONSOLE_ALLOW='^console.error boom')
expect_not "an allowed line prints no FAULT line" "FAULT" "$out"

out=$(check "$http" STUB_CONSOLE='[Report Only] Refused to load https://cdn.test/a.js because it does not appear in the script-src directive of the Content Security Policy.')
expect_not "a Report Only line does not fail" "FAIL" "$out"
expect_not "a Report Only line prints no FAULT line" "FAULT" "$out"
expect_has "a Report Only line exit 0" "exit=0" "$out"

out=$(check "$http" STUB_CONSOLE="Framing 'https://live.test/' violates the following report-only Content Security Policy directive: \"frame-src 'self'\".")
expect_not "a report-only directive line does not fail" "FAIL" "$out"

wanted="run('wanted', async (t) => { const p = await t.newPage(); t.expectStatus(p, 404, '/api/orders/'); await p.goto('/a'); t.check(true, 'a'); });"
out=$(check "$wanted" STUB_RESPONSE='404 https://app.test/api/orders/7' FLOW_UI_HTTP_FAIL=1)
expect_not "an expected status does not fail" "FAIL" "$out"
expect_has "an expected status exit 0" "exit=0" "$out"

out=$(check "$wanted" STUB_RESPONSE='500 https://app.test/api/orders/7' FLOW_UI_HTTP_FAIL=1)
expect_has "another status on the expected path fails" "chromium FAIL /a: http 500 /api/orders/7" "$out"

out=$(check "$wanted" STUB_RESPONSE='404 https://app.test/api/users/7' FLOW_UI_HTTP_FAIL=1)
expect_has "the expected status on another path fails" "chromium FAIL /a: http 404 /api/users/7" "$out"

out=$(check "$wanted" STUB_CONSOLE='Failed to load resource: the server responded with a status of 404 ()' STUB_CONSOLE_SOURCE='https://app.test/api/orders/7')
expect_not "the console line of an expected status does not fail" "FAIL" "$out"

out=$(check "$http" STUB_CONSOLE='Failed to load resource: the server responded with a status of 404 ()' STUB_CONSOLE_SOURCE='https://app.test/api/orders/7')
expect_has "the console line of a status that is not expected fails" "chromium FAIL /a: console.error Failed to load resource" "$out"

out=$(check "run('phone', async (t) => { const p = await t.newPage(); await p.goto('/a'); await t.phone(p, 'p'); });")
expect_has "phone results count as checks" "chromium PASS p: no empty tail below the content" "$out"
expect_not "phone only script is not zero checks" "no checks" "$out"
expect_has "phone only script exit 0" "exit=0" "$out"

out=$(check "sweep('sweep');" FLOW_UI_SWEEP='["/slash -"]')
expect_has "trailing slash is the same path" "chromium PASS /slash as -: stays on its path" "$out"
expect_has "trailing slash sweep exit 0" "exit=0" "$out"

out=$(cd "$scratch" && env STUB_LOG="$scratch/stub.log" HOME="$scratch/home" FLOW_UI_SERVER=https://app.test FLOW_UI_SHOTS="$scratch/shots" \
  FLOW_UI_SIGNIN=https://app.test/sign-in FLOW_UI_ROLES='{"pro":["PRO_EMAIL","PRO_PASSWORD"]}' PRO_EMAIL=pro@test PRO_PASSWORD=secret \
  FLOW_UI_SWEEP='["/a pro"]' node harness.js sweep x 2>&1; echo "exit=$?")
expect_has "the sweep command prints a result" "RESULT chromium pass=" "$out"
expect_has "the sweep command takes its label from the argument" "SHOTS $scratch/shots/x" "$out"
expect_has "the sweep command exit 0" "exit=0" "$out"

cp "$template" "$scratch/verify.mjs"
: > "$scratch/stub.log"
printf 'FLOW_PASSWORD=secret\n' > "$scratch/home/probe.env"
out=$(cd "$scratch" && env STUB_LOG="$scratch/stub.log" HOME="$scratch/home" FLOW_ENV_FILE='~/probe.env' FLOW_HARNESS_DIR="$scratch" FLOW_BASE_URL=https://app.test FLOW_EMAIL=pro@test \
  FLOW_STATE_DIR="$scratch/sessions" FLOW_READY_EXPR='probe-ready' node verify.mjs login 2>&1; echo "exit=$?")
expect_has "the probe login signs in" "signed in as pro@test" "$out"
expect_not "the probe login does not throw" "threw" "$out"
expect_has "the probe login opens the sign-in page" "goto https://app.test/sign-in" "$(cat "$scratch/stub.log")"
expect_has "the probe login passes the ready expression" "ready probe-ready" "$(cat "$scratch/stub.log")"
cases=$((cases + 1))
[ -s "$scratch/sessions/pro-test.json" ] || fail "the probe login did not write the session file: $out"

printf 'FLOW_PASSWORD=secret\nPROBE_EMAIL=var@test\n' > "$scratch/home/probe.env"
out=$(cd "$scratch" && env STUB_LOG="$scratch/stub.log" HOME="$scratch/home" FLOW_ENV_FILE='~/probe.env' FLOW_HARNESS_DIR="$scratch" FLOW_BASE_URL=https://app.test FLOW_EMAIL_VAR=PROBE_EMAIL \
  FLOW_STATE_DIR="$scratch/sessions" FLOW_READY_EXPR='probe-ready' node verify.mjs login 2>&1; echo "exit=$?")
expect_has "the probe login reads the email from the env file through FLOW_EMAIL_VAR" "signed in as var@test" "$out"
expect_not "the probe login with FLOW_EMAIL_VAR does not throw" "threw" "$out"

cases=$((cases + 1))
grep -q "signin.js" "$template" || fail "the probe template does not use the shared sign-in"
cases=$((cases + 1))
! grep -q "getByLabel" "$template" || fail "the probe template keeps its own sign-in"

cases=$((cases + 1))
! grep -q "@playwright/test" "$template" || fail "the probe template keeps the @playwright/test import"
cases=$((cases + 1))
grep -q 'createRequire(join(env("FLOW_HARNESS_DIR"), "harness.js"))' "$template" || fail "the probe template does not load through FLOW_HARNESS_DIR"
cases=$((cases + 1))
grep -q 'writeFileSync(STATE_FILE, JSON.stringify(await context.storageState()' "$template" || fail "login does not write the storageState"
cases=$((cases + 1))
grep -q "STATE_FILE" "$template" || fail "the probe template has no STATE_FILE"
cases=$((cases + 1))
grep -q "LAUNCH" "$template" || fail "the probe template lost LAUNCH"
cases=$((cases + 1))
grep -q "mutating" "$template" || fail "the probe template lost its probes"

mkdir -p "$scratch/profile-bin"
cat > "$scratch/profile-bin/sin-flow-profile" <<'SH'
#!/usr/bin/env bash
case "$1 $2 $3" in
  "demo get ui.server") echo https://app.test ;;
  "demo get ui.sweep") echo '["/a -"]' ;;
  "demo get ui.screenshots") echo "~/shots-demo" ;;
  *) exit 1 ;;
esac
SH
chmod +x "$scratch/profile-bin/sin-flow-profile"
: > "$scratch/stub.log"
out=$(cd "$scratch" && env -u FLOW_UI_SERVER -u FLOW_UI_SWEEP HOME="$scratch" PATH="$scratch/profile-bin:$PATH" STUB_LOG="$scratch/stub.log" FLOW_PROFILE=demo node harness.js sweep demo-sweep 2>&1; echo "exit=$?")
expect_has "FLOW_PROFILE fills the sweep from the profile" "chromium PASS /a as -: opens" "$out"
expect_has "FLOW_PROFILE fills the server from the profile" "goto https://app.test/a" "$(cat "$scratch/stub.log")"
expect_has "FLOW_PROFILE expands ~ in a path" "SHOTS $scratch/shots-demo/demo-sweep" "$out"
out=$(cd "$scratch" && env -u FLOW_UI_SWEEP PATH="$scratch/profile-bin:$PATH" STUB_LOG="$scratch/stub.log" FLOW_PROFILE=demo FLOW_UI_SERVER=https://own.test FLOW_UI_SHOTS="$scratch/shots" node harness.js sweep own 2>&1; echo "exit=$?")
expect_has "a set variable wins over the profile" "goto https://own.test/a" "$(cat "$scratch/stub.log")"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
app="$scratch/app"
git init -q "$app"
echo old > "$app/page"
git -C "$app" add -A
git -C "$app" commit -qm old
old_sha=$(git -C "$app" rev-parse HEAD)
echo new > "$app/page"
git -C "$app" commit -qam new
new_sha=$(git -C "$app" rev-parse HEAD)
two_widths="run('view', async (t) => { for (const width of [390, 1280]) { const p = await t.newPage({ viewport: { width, height: 800 } }); await p.goto('/list'); await t.shot(p, 'list-' + width, process.env.STUB_SHOWS ? { shows: process.env.STUB_SHOWS.split(' ') } : undefined); } t.check(true, 'x'); }, ['chromium']);"
still='20x20 0'
html='<main><b>one</b><i>7</i></main>'

pass() {
  local name=$1 sha=$new_sha
  shift
  [ "$name" = after ] || sha=$old_sha
  git -C "$app" checkout -q "$sha"
  check "$two_widths" FLOW_UI_SERVER=http://127.0.0.1:1 FLOW_UI_PASS="$name" FLOW_UI_REPO="$app" STUB_PNG="$still" STUB_HTML="$html" "$@"
}

view() {
  local out
  rm -rf "$scratch/shots/view" "$scratch/same-view.tsv"
  out=$(pass before; pass again ${again:+"${again[@]}"}; pass after ${after:+"${after[@]}"})
  case "$out" in *FAIL*|*Error*) fail "a proof pass failed: $out" ;; esac
}

same() { (cd "$scratch" && env -u FLOW_UI_SERVER FLOW_UI_SHOTS="$scratch/shots" node harness.js same view 2>&1; echo "exit=$?"); }

again=() after=()
view
expect_has "a proof shot is the full page" "shot full=true chromium-list-1280.png" "$(cat "$scratch/stub.log")"
out=$(same)
expect_has "equal pairs" "SAME equal pairs=2 not-equal=0" "$out"
expect_has "equal pairs exit 0" "exit=0" "$out"
cases=$((cases + 1))
[ "$(sed -n 2p "$scratch/same-view.tsv")" = "equal	chromium-list-1280	/list	$scratch/shots/view/chromium-list-1280-before.png	$scratch/shots/view/chromium-list-1280.png	-	$old_sha	$new_sha	-	0	0" ] ||
  fail "the row of a pair: $(cat "$scratch/same-view.tsv")"

after=(STUB_SHOWS="page")
view
same > /dev/null || true
cases=$((cases + 1))
[ "$(sed -n 2p "$scratch/same-view.tsv" | cut -f9)" = page ] || fail "the row names the screen file of the shot: $(cat "$scratch/same-view.tsv")"

for filter in 1 2 3 4; do
  after=(STUB_PNG="20x20 $filter")
  view
  expect_has "the same picture with the PNG filter $filter" "SAME equal" "$(same)"
done

after=(STUB_PNG="20x20 4 25=201")
view
out=$(same)
expect_has "one pixel differs" "differs chromium-list-390: 1 pixels differ" "$out"
expect_has "one pixel differs exit 1" "exit=1" "$out"

again=(STUB_PNG="20x20 0 25=90") after=(STUB_PNG="20x20 0 25=60")
view
out=$(same)
expect_has "a pixel that moves on the old page does not count" "SAME equal" "$out"
expect_has "the row counts the pixels that move" "1 pixels and 0 HTML parts move on the old page and are left out" "$(cat "$scratch/same-view.tsv")"

after=(STUB_PNG="20x20 0 25=60 26=60")
view
expect_has "a pixel beside the one that moves counts" "1 pixels differ" "$(same)"

again=(STUB_PNG="20x20 0 1=1 2=1 3=1 4=1 5=1") after=(STUB_PNG="20x20 0 1=2")
view
expect_has "a page that moves too much proves nothing" "moving chromium-list-390: too many pixels move" "$(same)"

again=() after=(STUB_PNG="20x21 0")
view
expect_has "another height" "differs chromium-list-390: the size is 20x21 and was 20x20" "$(same)"

after=(STUB_HTML='<main><b>two</b><i>7</i></main>')
view
expect_has "the same pixels and another HTML" "differs chromium-list-390: the HTML differs" "$(same)"

html="$html$(printf '<p>x</p>%.0s' $(seq 1 60))"
again=(STUB_HTML="${html/7/8}") after=(STUB_HTML="${html/7/9}")
view
expect_has "HTML that moves on the old page does not count" "SAME equal" "$(same)"
expect_has "the row counts the HTML that moves" "0 pixels and 1 HTML parts move on the old page and are left out" "$(cat "$scratch/same-view.tsv")"

again=() after=(STUB_VERSION=2.0)
view
expect_has "another browser is another machine" "missing chromium-list-390: the shots come from two machines" "$(same)"

after=()
view
rm "$scratch/shots/view/chromium-list-390-again.png"
out=$(same)
expect_has "no second old shot" "missing chromium-list-390: no shot of the pass again" "$out"

view
rm "$scratch"/shots/view/chromium-list-390*
expect_has "one width only" "missing chromium-list-390: no shot at 390" "$(same)"

view
cp "$scratch/shots/view/chromium-list-1280.png" "$scratch/shots/view/copy.png"
echo x >> "$scratch/shots/view/chromium-list-1280.png"
expect_has "a picture that the harness did not take" "is not the one of its record" "$(same)"

rm -rf "$scratch/shots/view"
out=$(same)
expect_has "no pair" "SAME not equal pairs=0" "$out"
expect_has "no pair exit 1" "exit=1" "$out"

echo edit > "$app/page"
git -C "$app" stash -q
view
git -C "$app" checkout -q "$new_sha"
echo edit > "$app/page"
check "$two_widths" FLOW_UI_SERVER=http://127.0.0.1:1 FLOW_UI_PASS=after FLOW_UI_REPO="$app" STUB_PNG="$still" STUB_HTML="$html" > /dev/null || true
out=$(same)
expect_has "an edited checkout is not the commit" "$new_sha+edited" "$(cat "$scratch/same-view.tsv")"

git -C "$app" checkout -q -f "$new_sha"
out=$(check "$two_widths" FLOW_UI_SERVER=http://127.0.0.1:1 FLOW_UI_PASS=after FLOW_UI_REPO="$app" STUB_PNG="$still" STUB_HTML="$html" STUB_SHOWS="pages/none.tsx")
expect_has "a shot that names a file that is not there" "pages/none.tsx is not a file of the checkout" "$out"
out=$(check "$two_widths" FLOW_UI_SERVER=http://192.0.2.1 FLOW_UI_PASS=before FLOW_UI_REPO="$app")
expect_has "a proof pass on a deployed server" "192.0.2.1 is not a server of this machine" "$out"
out=$(check "$two_widths" FLOW_UI_SERVER=http://127.0.0.1:1 FLOW_UI_PASS=before)
expect_has "a proof pass needs the checkout" "FLOW_UI_REPO is not set" "$out"
out=$(check "$two_widths")
expect_has "a run with no pass takes the shot as before" "shot full=false chromium-list-390.png" "$(cat "$scratch/stub.log")"

echo "harness: $cases cases passed"
