// Ports every PixiJS example with port.mjs into a scratch project, compiles
// them with the rive CLI and writes a scoreboard of what came through.
//
// usage: node examples.mjs <pixijs checkout> [--rive=<rive binary>] [--only=<substring>] [--full] [--shots]
// --shots also renders each example that compiles to build/ported/shots.

import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { portFile } from './port.mjs';

const TOOLS_DIR = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.join(TOOLS_DIR, '..');

const args = process.argv.slice(2);
const flags = Object.fromEntries(args.filter((a) => a.startsWith('--')).map((a) => {
  const [key, value] = a.slice(2).split('=');
  return [key, value ?? true];
}));
const [pixiDir] = args.filter((a) => !a.startsWith('--'));
if (!pixiDir) {
  console.error('usage: node examples.mjs <pixijs checkout> [--rive=<rive binary>] [--only=<substring>]');
  process.exit(2);
}
const rive = flags.rive || process.env.RIVE || 'rive';
const sourceDir = path.join(pixiDir, 'examples');
const outDir = path.join(ROOT, 'build/ported');
const examplesOut = path.join(outDir, 'examples');

fs.rmSync(examplesOut, { recursive: true, force: true });
fs.mkdirSync(examplesOut, { recursive: true });
fs.writeFileSync(path.join(outDir, 'rive.yaml'), [
  'name: ported',
  'scripting: wasm',
  'artboard:',
  '  width: 800',
  '  height: 600',
  'logs:',
  '  file: build/rive.log',
  '  problems: build/problems.log',
  '',
].join('\n'));
// The CLI resolves imports only inside the project, so the library is copied in.
fs.cpSync(path.join(ROOT, 'lib'), path.join(outDir, 'lib'), { recursive: true });
fs.cpSync(path.join(ROOT, 'fonts'), path.join(outDir, 'fonts'), { recursive: true });
const assetsOut = path.join(outDir, 'assets');
fs.mkdirSync(assetsOut, { recursive: true });
// Assets are found by base name, so the folders flatten into one.
const copyAssets = (dir) => {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) copyAssets(full);
    else if (/\.(png|jpe?g|json|svg|ttf|otf)$/i.test(entry.name)) fs.copyFileSync(full, path.join(assetsOut, entry.name));
  }
};
copyAssets(path.join(sourceDir, 'assets'));

const results = [];
for (const file of fs.readdirSync(sourceDir).sort()) {
  if (!file.endsWith('.ts') || (flags.only && !file.includes(flags.only))) continue;
  const name = file.replace(/\.ts$/, '');
  const result = { name, port: [], compile: [] };
  try {
    const { code, diagnostics } = portFile(path.join(sourceDir, file), { libPath: '../lib/pixi' });
    fs.writeFileSync(path.join(examplesOut, `${name}.as`), code);
    result.port = diagnostics;
  } catch (error) {
    result.port = [{ line: 0, column: 0, message: `port crashed: ${error.message}`, fatal: true }];
  }
  results.push(result);
}

const run = spawnSync(rive, ['.', '--verify'], { cwd: outDir, encoding: 'utf8' });
const output = `${run.stdout}\n${run.stderr}`;
const byName = new Map(results.map((r) => [r.name, r]));
for (const line of output.split('\n')) {
  const m = line.match(/error\s+examples\/([^:]+):(\d+):(\d+)\s+(.*)$/);
  if (m && byName.has(m[1])) byName.get(m[1]).compile.push({ line: +m[2], column: +m[3], message: m[4] });
}
const libErrors = output.split('\n').filter((l) => /error\s+lib\//.test(l));
if (libErrors.length) {
  for (const r of results) r.compile.push({ line: 0, column: 0, message: 'the library does not compile' });
}

function writeReport() {
  const ran = (r) => r.compile.length === 0 && !r.runtime;
  const compiles = results.filter(ran);
  const clean = compiles.filter((r) => !r.port.some((d) => d.fatal));
  const lines = [
    `ported ${results.length} examples`,
    `${compiles.length} ${flags.shots ? 'compile and run' : 'compile'}, ${clean.length} of them with nothing left to finish by hand`,
    '',
  ];
  for (const r of results) {
    const fatal = r.port.filter((d) => d.fatal).length;
    const status = r.compile.length > 0 ? 'fails' : r.runtime ? 'traps' : fatal === 0 ? 'ok   ' : 'built';
    const why = r.compile[0]?.message ?? r.runtime ?? r.port.find((d) => d.fatal)?.message ?? '';
    lines.push(`${status}  ${r.name.padEnd(46)} port ${String(fatal).padStart(2)}  compile ${String(r.compile.length).padStart(3)}  ${why}`);
  }
  if (libErrors.length) lines.push('', 'library errors:', ...libErrors);
  const report = `${lines.join('\n')}\n`;
  fs.writeFileSync(path.join(outDir, 'scoreboard.txt'), report);
  fs.writeFileSync(path.join(outDir, 'scoreboard.json'), JSON.stringify(results, null, 2));
  if (flags.full) process.stdout.write(report); else console.log([...lines.slice(0, 2), ...libErrors].join('\n'));
}

if (flags.shots) {
  // One file that fails takes the whole build with it, so those step aside.
  const failedOut = path.join(outDir, 'failed');
  fs.rmSync(failedOut, { recursive: true, force: true });
  fs.mkdirSync(failedOut, { recursive: true });
  for (const r of results) {
    if (r.compile.length > 0) fs.renameSync(path.join(examplesOut, `${r.name}.as`), path.join(failedOut, `${r.name}.as.txt`));
  }
  const shotsOut = path.join(outDir, 'shots');
  fs.rmSync(shotsOut, { recursive: true, force: true });
  fs.mkdirSync(shotsOut, { recursive: true });
  for (const r of results.filter((x) => x.compile.length === 0)) {
    const shot = spawnSync(rive, ['.', `--artboard=examples/${r.name}`, `--screenshot=shots/${r.name}.png`, '--advance=60'],
      { cwd: outDir, encoding: 'utf8' });
    const trapped = `${shot.stdout}${shot.stderr}`.split('\n').find((l) => /script error|trapped/.test(l));
    if (trapped) r.runtime = trapped.replace(/^.*?error\s+:0\s+/, '');
    else if (!fs.existsSync(path.join(shotsOut, `${r.name}.png`))) r.runtime = 'no screenshot was written';
  }
}

writeReport();
