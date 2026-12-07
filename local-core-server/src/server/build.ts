/** `npm run build` : écrit le bundle de secours embarqué dans l'app iOS, qui marche ainsi sans le Mac. */
import { writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { buildCore } from './bundler.ts';

const root = join(import.meta.dirname, '../../..');
const bundle = await buildCore(join(root, 'local-core-server/src/core'));
const output = 'ios-app/LEDCore/Resources/core.js';
writeFileSync(join(root, output), bundle.code);
console.log(`${output}  ${bundle.size} octets  sha256 ${bundle.sha256}`);
