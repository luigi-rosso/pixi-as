// Finishes a tool port of a sample game: copies its hand-written files in and applies its hand edits.
import fs from 'node:fs';
import path from 'node:path';

export function finish(here, { ARTBOARD, EDITS, EVERYWHERE }) {
  const out = process.argv[2];
  if (!out) {
    console.error('usage: node finish.mjs <ported dir>');
    process.exit(2);
  }

  const filesUnder = (dir) => (fs.existsSync(dir) ? fs.readdirSync(dir, { recursive: true }).filter((name) => name.endsWith('.as')) : []);

  const hand = filesUnder(path.join(here, 'hand'));
  for (const name of hand) {
    fs.mkdirSync(path.dirname(path.join(out, name)), { recursive: true });
    fs.copyFileSync(path.join(here, 'hand', name), path.join(out, name));
  }

  const config = path.join(out, 'rive.yaml');
  fs.writeFileSync(config, fs.readFileSync(config, 'utf8')
    .replace(/width: \d+\n {2}height: \d+/, `width: ${ARTBOARD[0]}\n  height: ${ARTBOARD[1]}`));

  let edits = 0;
  let missed = 0;
  const apply = (name, old, replacement) => {
    const file = path.join(out, name);
    const text = fs.readFileSync(file, 'utf8');
    // A pattern stands for text too long to write out, such as a whole function.
    const changed = old instanceof RegExp ? text.replace(old, () => replacement) : text.replaceAll(old, replacement);
    if (changed === text) return false;
    fs.writeFileSync(file, changed);
    edits += 1;
    return true;
  };
  const miss = (where, old) => {
    console.log(`${where}: no longer matches: ${JSON.stringify(String(old).slice(0, 70))}`);
    missed += 1;
  };
  const ported = filesUnder(out).filter((name) => name.split(path.sep)[0] !== 'lib');
  for (const [old, replacement] of EVERYWHERE) {
    if (ported.filter((name) => apply(name, old, replacement)).length === 0) miss('everywhere', old);
  }
  for (const [name, pairs] of Object.entries(EDITS)) {
    for (const [old, replacement] of pairs) {
      if (!apply(name, old, replacement)) miss(name, old);
    }
  }
  console.log(`${hand.length} files written by hand, ${edits} edits applied, ${missed} missed`);
}
