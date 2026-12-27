'use strict';

const TOOLS = {
  tsc: 'typecheck', _tsc: 'typecheck', tsgo: 'typecheck', 'vue-tsc': 'typecheck', 'svelte-check': 'typecheck',
  vitest: 'test', jest: 'test', mocha: 'test', _mocha: 'test', ava: 'test', playwright: 'test', cli: 'test',
  next: 'build', vite: 'build', webpack: 'build', 'webpack-cli': 'build', rollup: 'build', ng: 'build', nuxt: 'build', nuxi: 'build',
  astro: 'build', storybook: 'build', 'build-storybook': 'build', 'react-scripts': 'build', 'react-router': 'build', remix: 'build',
  gatsby: 'build', parcel: 'build', 'vue-cli-service': 'build',
};
const NO_COMMAND = ['webpack', 'webpack-cli', 'rollup', 'build-storybook'];
const LIGHT = ['--help', '-h', '--version', '-v', '--watch', '-w', '--watchall', '--ui', '--init', '--lsp', '--api', '--stdio', '--showconfig',
  '--clean', '--listtests', '--list', '--clearcache', '--debug', '--inspect', '--inspect-brk'];
const VALUED = ['-c', '--config', '-t', '--testNamePattern', '-g', '--grep', '--grep-invert', '--reporter', '--reporters', '--outputFile', '--project',
  '--pool', '--environment', '--env', '--exclude', '--shard', '--maxWorkers', '--minWorkers', '--workers', '-j', '--mode', '--testTimeout', '--timeout',
  '--hookTimeout', '--retry', '--retries', '-w', '--bail', '--seed', '--root', '-r', '--rootDir', '--dir', '--selectProjects', '--ignoreProjects',
  '--coverageDirectory', '--coverageReporters', '--require', '--import', '--ignore', '--output', '--trace', '--max-failures', '--repeat-each'];
const MANY = 10;

function testsIn(top) {
  const fs = require('fs');
  const folders = [top];
  let found = 0;
  let read = 0;
  while (folders.length) {
    const folder = folders.pop();
    for (const entry of fs.readdirSync(folder, { withFileTypes: true })) {
      const name = entry.name;
      if (++read > 3000) return Infinity;
      if (name === 'node_modules' || name[0] === '.') continue;
      if (/[._-](test|spec)\.[cm]?[jt]sx?$/.test(name)) found++;
      else if (entry.isDirectory()) folders.push(folder + '/' + name);
      if (found > MANY) return Infinity;
    }
  }
  return found;
}

function sizeOf(filter) {
  if (/[*{]/.test(filter) || /^\.[^./]/.test(filter)) return Infinity;
  try {
    if (require('fs').statSync(filter).isDirectory()) return testsIn(filter);
  } catch (e) {}
  return 1;
}

function sizeOfPattern(pattern) {
  return /\.(test|spec)\b/.test(pattern) || require('fs').existsSync(pattern) ? sizeOf(pattern) : Infinity;
}

function manyTests(args) {
  let named = false;
  let count = 0;
  for (let i = 0; i < args.length; i++) {
    const arg = args[i];
    if (/^--testPathPatterns?$/.test(arg)) { named = true; count += sizeOfPattern(args[++i] || ''); }
    else if (/^--testPathPatterns?=/.test(arg)) { named = true; count += sizeOfPattern(arg.slice(arg.indexOf('=') + 1)); }
    else if (arg[0] === '-') { if (VALUED.indexOf(arg) >= 0) i++; }
    else { named = true; count += sizeOf(arg); }
  }
  return !named || count > MANY;
}

function heavyKind() {
  const nodeArgs = process.execArgv;
  if (nodeArgs.length && nodeArgs.some((arg) => /^--inspect/.test(arg))) return '';
  if (nodeArgs.indexOf('--test') >= 0) {
    return !process.env.NODE_TEST_CONTEXT && nodeArgs.indexOf('--watch') < 0 && manyTests(process.argv.slice(1)) ? 'test' : '';
  }
  const script = process.argv[1];
  if (!script) return '';
  const tool = script.slice(Math.max(script.lastIndexOf('/'), script.lastIndexOf('\\')) + 1).replace(/\.[cm]?js$/, '');
  if (!Object.prototype.hasOwnProperty.call(TOOLS, tool)) return '';
  if (tool === 'cli' && !/[\\/]@?playwright[^\\/]*[\\/](test[\\/])?cli\.js$/.test(script)) return '';

  const args = process.argv.slice(2);
  if (args.some((arg) => LIGHT.indexOf(arg.toLowerCase()) >= 0 && !(tool === 'jest' && arg === '-w'))) return '';
  const kind = TOOLS[tool];
  if (kind === 'typecheck') {
    const files = args.filter((arg) => arg[0] !== '-' && /\.[cm]?tsx?$/.test(arg)).length;
    return files && files <= MANY ? '' : kind;
  }
  const command = args.find((arg) => arg[0] !== '-');
  if (kind === 'build') {
    if (NO_COMMAND.indexOf(tool) >= 0) return command === 'serve' || command === 'watch' ? '' : kind;
    if (command === 'check' && tool === 'astro') return 'typecheck';
    if (command === 'test' && tool === 'ng') return 'test';
    return command === 'build' || command === 'generate' || command === 'vite:build' ? kind : '';
  }
  if (tool === 'playwright' || tool === 'cli') {
    return command === 'test' && manyTests(args.slice(args.indexOf('test') + 1)) ? kind : '';
  }
  if (tool === 'vitest') {
    if (/^(watch|dev|init|list)$/.test(command)) return '';
    if (/^(run|related|bench)$/.test(command)) args.splice(args.indexOf(command), 1);
    else if (args.indexOf('--run') < 0 && require('tty').isatty(0)) return '';
  }
  return manyTests(args) ? kind : '';
}

if (!process.env.FLOW_GATE_TURN && !process.versions.electron) {
  try {
    const kind = heavyKind();
    if (kind && require('worker_threads').isMainThread) {
      require('child_process').spawnSync('perl', [__dirname + '/turn.pl', String(process.pid), kind, process.cwd()], { stdio: ['ignore', 'ignore', 'inherit'] });
      process.env.FLOW_GATE_TURN = kind;
    }
  } catch (e) {}
}
