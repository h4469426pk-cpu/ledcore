/** `npm run build` : écrit dist/core.js, le bundle de secours embarqué dans l'app iOS. */
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { buildCore } from './bundler.ts';

const root = join(import.meta.dirname, '../..');
const bundle = await buildCore(join(root, 'src/core'));
mkdirSync(join(root, 'dist'), { recursive: true });
writeFileSync(join(root, 'dist/core.js'), bundle.code);
console.log(`dist/core.js  ${bundle.size} octets  sha256 ${bundle.sha256}`);
