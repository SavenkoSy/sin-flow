const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');
const zlib = require('zlib');
const dns = require('dns/promises');
const { execFileSync } = require('child_process');

const PASS = process.env.FLOW_UI_PASS || '';
const PASS_END = { before: '-before', again: '-again', after: '' };
if (PASS && !(PASS in PASS_END)) throw new Error('FLOW_UI_PASS is before, again or after');
const WIDTHS = [390, 1280];
const MOVING_LIMIT = 0.01;

const digest = (data) => crypto.createHash('sha256').update(data).digest('hex');

async function servedCommit(servers) {
  for (const server of servers) {
    const { hostname } = new URL(server);
    const { address } = await dns.lookup(hostname.replace(/^\[|\]$/g, '')).catch(() => ({ address: '' }));
    if (!/^(127\.|::1$)/.test(address)) throw new Error(`${hostname} is not a server of this machine: a proof pass needs the app of the checkout`);
  }
  const repo = process.env.FLOW_UI_REPO;
  if (!repo) throw new Error('FLOW_UI_REPO is not set: pass the checkout that the server runs');
  const git = (...args) => execFileSync('git', ['-C', repo, ...args], { encoding: 'utf8' }).trim();
  const edited = git('status', '--porcelain', '--untracked-files=no', '--', ':/', ':(exclude,top)*.d.ts');
  return git('rev-parse', 'HEAD') + (edited ? '+edited' : '');
}

const machineOf = (engine, browser) => [os.hostname(), os.platform(), os.arch(), engine, browser.version()].join(' ');

function pageHtml() {
  const copy = document.documentElement.cloneNode(true);
  copy.querySelectorAll('script, style, link, noscript, template').forEach((node) => node.remove());
  return copy.outerHTML;
}

async function proofShot(page, { dir, engine, name, machine, commit, shows }) {
  const absent = PASS === 'after' ? shows.find((file) => !fs.existsSync(path.join(process.env.FLOW_UI_REPO, file))) : null;
  if (absent) throw new Error(`${absent} is not a file of the checkout`);
  const base = path.join(dir, `${engine}-${name.replace(/-(before|again)$/, '')}${PASS_END[PASS]}`);
  await page.waitForLoadState('networkidle', { timeout: 15_000 }).catch(() => {});
  const image = await page.screenshot({ path: `${base}.png`, fullPage: true, animations: 'disabled' });
  const html = await page.evaluate(pageHtml);
  const view = { page: new URL(page.url()).pathname, width: page.viewportSize().width, machine, commit, shows, image: digest(image), html };
  fs.writeFileSync(`${base}.view.json`, JSON.stringify(view));
}

function decodePng(buffer) {
  const parts = [];
  let head = null;
  for (let at = 8; at < buffer.length;) {
    const size = buffer.readUInt32BE(at);
    const type = buffer.toString('latin1', at + 4, at + 8);
    const body = buffer.subarray(at + 8, at + 8 + size);
    if (type === 'IHDR') head = body;
    if (type === 'IDAT') parts.push(body);
    at += size + 12;
  }
  const width = head.readUInt32BE(0);
  const height = head.readUInt32BE(4);
  const channels = { 2: 3, 6: 4 }[head[9]];
  if (head[8] !== 8 || !channels || head[12]) throw new Error('unknown PNG format');
  const raw = zlib.inflateSync(Buffer.concat(parts));
  const stride = width * channels;
  const rows = Buffer.alloc(stride * height);
  const pixels = new Uint32Array(width * height);
  for (let y = 0; y < height; y += 1) {
    const filter = raw[y * (stride + 1)];
    const from = y * (stride + 1) + 1;
    const to = y * stride;
    for (let x = 0; x < stride; x += 1) {
      const left = x >= channels ? rows[to + x - channels] : 0;
      const up = y ? rows[to + x - stride] : 0;
      const corner = y && x >= channels ? rows[to + x - stride - channels] : 0;
      let guess = 0;
      if (filter === 1) guess = left;
      if (filter === 2) guess = up;
      if (filter === 3) guess = (left + up) >> 1;
      if (filter === 4) {
        const [a, b, c] = [Math.abs(up - corner), Math.abs(left - corner), Math.abs(left + up - 2 * corner)];
        guess = a <= b && a <= c ? left : b <= c ? up : corner;
      }
      rows[to + x] = raw[from + x] + guess;
    }
    for (let x = 0; x < width; x += 1) {
      const at = to + x * channels;
      const alpha = channels === 4 ? rows[at + 3] : 255;
      pixels[y * width + x] = ((rows[at] << 24) | (rows[at + 1] << 16) | (rows[at + 2] << 8) | alpha) >>> 0;
    }
  }
  return { width, height, cells: pixels };
}

function compareCells(before, again, after) {
  if (before.length === after.length && before.every((cell, i) => cell === after[i])) return { moved: 0, changed: 0 };
  if (before.length !== again.length) return { moved: Infinity, changed: 0 };
  if (before.length !== after.length) return { moved: 0, changed: Infinity };
  let moved = 0;
  let changed = 0;
  before.forEach((cell, i) => {
    if (cell !== again[i]) moved += 1;
    else if (cell !== after[i]) changed += 1;
  });
  return { moved, changed };
}

function comparePair(dir, pair) {
  const files = Object.fromEntries(Object.entries(PASS_END).map(([pass, end]) => [pass, path.join(dir, `${pair}${end}`)]));
  const row = { pair, page: '-', before: `${files.before}.png`, after: `${files.after}.png`, base: '-', head: '-', shows: '-', pixels_left_out: 0, html_left_out: 0 };
  const views = {};
  for (const [pass, file] of Object.entries(files)) {
    if (!fs.existsSync(`${file}.view.json`) || !fs.existsSync(`${file}.png`)) return { ...row, result: 'missing', why: `no shot of the pass ${pass}` };
    const image = fs.readFileSync(`${file}.png`);
    views[pass] = { ...JSON.parse(fs.readFileSync(`${file}.view.json`, 'utf8')), file: image };
    if (digest(image) !== views[pass].image) return { ...row, result: 'missing', why: `the shot of the pass ${pass} is not the one of its record` };
  }
  const { before, again, after } = views;
  Object.assign(row, { page: after.page, base: before.commit, head: after.commit, width: after.width, shows: (after.shows || []).join(';') || '-' });
  const all = [before, again, after];
  if (all.some((view) => view.machine !== before.machine)) return { ...row, result: 'missing', why: 'the shots come from two machines' };
  if (all.some((view) => view.width !== before.width)) return { ...row, result: 'missing', why: 'the shots have two widths' };
  if (again.commit !== before.commit) return { ...row, result: 'missing', why: 'the two old shots have two commits' };
  if (after.page !== before.page) return { ...row, result: 'differs', why: `the page was ${before.page}` };
  const [one, two, three] = before.image === after.image ? [] : all.map((view) => decodePng(view.file));
  if (one && (one.width !== three.width || one.height !== three.height)) return { ...row, result: 'differs', why: `the size is ${three.width}x${three.height} and was ${one.width}x${one.height}` };
  const sight = one ? compareCells(one.cells, two.width === one.width ? two.cells : [], three.cells) : { moved: 0, changed: 0 };
  if (sight.changed) return { ...row, result: 'differs', why: `${sight.changed} pixels differ` };
  if (one && sight.moved > one.cells.length * MOVING_LIMIT) return { ...row, result: 'moving', why: 'too many pixels move on the old page' };
  const [first, second, last] = all.map((view) => view.html.split(/(?=<)|(?<=>)/));
  const text = compareCells(first, second, last);
  if (text.changed) return { ...row, result: 'differs', why: 'the HTML differs' };
  if (text.moved > first.length * MOVING_LIMIT) return { ...row, result: 'moving', why: 'too much HTML moves on the old page' };
  const left = sight.moved + text.moved;
  const why = left ? `${sight.moved} pixels and ${text.moved} HTML parts move on the old page and are left out` : '-';
  return { ...row, result: 'equal', why, pixels_left_out: sight.moved, html_left_out: text.moved };
}

function same(dir, out = process.cwd()) {
  const pairs = [...new Set(fs.readdirSync(dir).filter((file) => file.endsWith('.view.json')).map((file) => file.replace(/(-before|-again)?\.view\.json$/, '')))].sort();
  const rows = pairs.map((pair) => comparePair(dir, pair));
  const surface = (pair) => pair.replace(/-(390|1280)$/, '');
  for (const name of new Set(pairs.map(surface))) {
    const shot = rows.filter((row) => surface(row.pair) === name);
    if (shot.some((row) => row.result === 'missing')) continue;
    for (const width of WIDTHS.filter((wanted) => !shot.some((row) => row.width === wanted))) {
      rows.push({ result: 'missing', pair: `${name}-${width}`, page: shot[0].page, before: '-', after: '-', why: `no shot at ${width}`, base: '-', head: '-', shows: '-', pixels_left_out: 0, html_left_out: 0 });
    }
  }
  const columns = ['result', 'pair', 'page', 'before', 'after', 'why', 'base', 'head', 'shows', 'pixels_left_out', 'html_left_out'];
  const file = path.join(out, 'same-view.tsv');
  fs.writeFileSync(file, [columns, ...rows.map((row) => columns.map((column) => row[column]))].map((cells) => `${cells.join('\t')}\n`).join(''));
  const odd = rows.filter((row) => row.result !== 'equal');
  for (const row of odd) console.log(`${row.result} ${row.pair}: ${row.why}`);
  console.log(`SAME ${rows.length && !odd.length ? 'equal' : 'not equal'} pairs=${rows.length} not-equal=${odd.length} ${file}`);
  process.exitCode = rows.length && !odd.length ? 0 : 1;
}

module.exports = { PASS, servedCommit, machineOf, proofShot, same };
