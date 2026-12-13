// Finishes a tool port of Puzzling Potions.
// usage: node finish.mjs <ported dir>
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { finish } from '../finish.mjs';
import * as edits from './edits.mjs';

finish(path.dirname(fileURLToPath(import.meta.url)), edits);
