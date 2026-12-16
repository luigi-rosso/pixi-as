/******************************************************************************
 * Spine Runtimes License Agreement
 * Last updated April 5, 2025. Replaces all prior versions.
 *
 * Copyright (c) 2013-2025, Esoteric Software LLC
 *
 * Integration of the Spine Runtimes into software or otherwise creating
 * derivative works of the Spine Runtimes is permitted under the terms and
 * conditions of Section 2 of the Spine Editor License Agreement:
 * http://esotericsoftware.com/spine-editor-license
 *
 * Otherwise, it is permitted to integrate the Spine Runtimes into software
 * or otherwise create derivative works of the Spine Runtimes (collectively,
 * "Products"), provided that each user of the Products must obtain their own
 * Spine Editor license and redistribution of the Products in any form must
 * include this license and copyright notice.
 *
 * THE SPINE RUNTIMES ARE PROVIDED BY ESOTERIC SOFTWARE LLC "AS IS" AND ANY
 * EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
 * WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
 * DISCLAIMED. IN NO EVENT SHALL ESOTERIC SOFTWARE LLC BE LIABLE FOR ANY
 * DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
 * (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES,
 * BUSINESS INTERRUPTION, OR LOSS OF USE, DATA, OR PROFITS) HOWEVER CAUSED AND
 * ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
 * (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF
 * THE SPINE RUNTIMES, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
 *****************************************************************************/
// Regenerates spine/core from Esoteric Software's spine-core with the porting tool and the recorded edits,
// and spine/port/types/core, the declarations the tool reads a game's use of Spine against.
// usage: node spine/port/regen.mjs [spine-runtimes checkout] [--out=<dir to write instead of spine/core>] [--diagnostics]
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createProgram, portFile } from '../../tools/port.mjs';
import { EDITS, EVERYWHERE, HAND, SKIP, TYPE_EDITS } from './edits.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
const checkout = path.resolve(args.find((a) => !a.startsWith('--')) ?? path.join(HERE, '../../vendor/spine-runtimes'));
const out = path.resolve(args.find((a) => a.startsWith('--out='))?.slice(6) ?? path.join(HERE, '../core'));
const source = path.join(checkout, 'spine-ts/spine-core/src');
// Where lib/pixi is from a file in the core, which sits two folders under the project.
const libFrom = (name) => `${'../'.repeat(name.split('/').length + 1)}lib/pixi`;

// An edit is [old, new], replaced wherever it stands, old a text or a pattern, or { from, to, with }: the first stretch from one text through the other.
function apply(code, edit) {
  if (Array.isArray(edit)) {
    const found = typeof edit[0] === 'string' ? code.includes(edit[0]) : code.search(edit[0]) >= 0;
    return found ? code.replaceAll(edit[0], edit[1]) : null;
  }
  const start = code.indexOf(edit.from);
  const end = start < 0 ? -1 : code.indexOf(edit.to, start + edit.from.length);
  return end < 0 ? null : code.slice(0, start) + edit.with + code.slice(end + edit.to.length);
}

const names = fs.readdirSync(source, { recursive: true }).filter((name) => name.endsWith('.ts')).map((name) => name.replace(/\.ts$/, '')).sort();
const program = createProgram(names.map((name) => path.join(source, `${name}.ts`)));
const header = fs.readFileSync(path.join(source, 'Skeleton.ts'), 'utf8').match(/^\/\*[\s\S]*?\*\//)[0];
let needsWork = 0;
let edits = 0;
let missed = 0;

// A file with its edits made and the licence header upstream's index files lack.
function edited(name, text, list) {
  let code = text;
  for (const edit of list) {
    const applied = apply(code, edit);
    if (applied !== null) {
      code = applied;
      edits += 1;
    } else if (!EVERYWHERE.includes(edit)) {
      console.log(`${name}: no longer matches: ${String(edit.from ?? edit[0]).slice(0, 70)}`);
      missed += 1;
    }
  }
  return code.startsWith('/*') ? code : `${header}\n${code}`;
}

for (const name of names) {
  if (SKIP.includes(name) || HAND.includes(name)) continue;
  const result = portFile(path.join(source, `${name}.ts`), { libPath: libFrom(name), entry: false, program });
  const code = edited(name, result.code, [...EVERYWHERE, ...(EDITS[name] ?? [])]);
  needsWork += result.diagnostics.filter((d) => d.fatal).length;
  if (args.includes('--diagnostics')) {
    for (const d of result.diagnostics) console.log(`${name}.ts:${d.line}:${d.column}  ${d.fatal ? 'needs work' : 'check'}  ${d.message}`);
  }
  fs.mkdirSync(path.dirname(path.join(out, `${name}.as`)), { recursive: true });
  fs.writeFileSync(path.join(out, `${name}.as`), code);
}

if (out === path.join(HERE, '../core')) {
  const ts = createRequire(path.join(HERE, '../../tools/'))('typescript');
  const kept = names.filter((name) => !SKIP.includes(name));
  const types = path.join(HERE, 'types/core');
  ts.createProgram(kept.map((name) => path.join(source, `${name}.ts`)), {
    target: ts.ScriptTarget.ESNext, module: ts.ModuleKind.ESNext, moduleResolution: ts.ModuleResolutionKind.Bundler,
    strict: true, declaration: true, emitDeclarationOnly: true, skipLibCheck: true, rootDir: source, outDir: types,
  }).emit(undefined, (file, text) => {
    const name = path.relative(types, file).replace(/\.d\.ts$/, '');
    if (SKIP.includes(name)) return;
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, edited(`${name}.d.ts`, text, TYPE_EDITS[name] ?? []));
  });
}
console.log(`${names.length - SKIP.length - HAND.length} files ported to ${out}, ${edits} edits applied, ${missed} missed; `
  + `the tool marked ${needsWork} places, which the edits answer`);
