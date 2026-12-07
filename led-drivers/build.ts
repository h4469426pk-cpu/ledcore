/** `npm run build` : écrit le noyau et les pilotes intégrés embarqués dans l'app iOS. */
import { readFileSync, writeFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { join } from 'node:path';
import { createContext, runInContext } from 'node:vm';
import { build } from 'esbuild';
import { manifest as bar } from './src/drivers/magic-light-bar.ts';
import { manifest as strip } from './src/drivers/zengge-lednetwf.ts';

const source = join(import.meta.dirname, 'src');
const bundle = await build({
  entryPoints: ['index.ts'], bundle: true, write: false, format: 'iife', globalName: 'LEDCore', platform: 'neutral',
  target: 'es2022', charset: 'utf8', absWorkingDir: source, tsconfigRaw: {},
});
const core = bundle.outputFiles[0]!.text;

/** Les types seulement sont retirés : ce code se lit et se modifie sur l'iPhone, avec ses commentaires et son hexadécimal. */
function readable(id: string): string {
  return stripTypeScriptTypes(readFileSync(join(source, `drivers/${id}.ts`), 'utf8'))
    .replace(/^import (\{[^}]*\}) from '\.\.\/bytes\.ts';$/m, 'const $1 = kit;')
    // Déjà dans les champs de la fiche.
    .replace(/^export const manifest[^]*?^\};\n/m, '')
    .replace(/^export /gm, '')
    .replace(/(?<=\S) {2,}(?=\S)/g, ' ')
    .replace(/(?<=\S) +([,;)])/g, '$1')
    .replace(/[ \t]+$/gm, '')
    .replace(/\n{3,}/g, '\n\n');
}

const drivers = [strip, bar].map((manifest) => {
  const code = readable(manifest.id);
  // Contexte vide, comme JavaScriptCore : ni require, ni process, ni console.
  runInContext(`${core}\nLEDCore.install((function (kit) {\n${code}\nreturn driver;\n})(LEDCore.kit)); LEDCore.check();`, createContext({}), { timeout: 2000 });
  return { format: 1, ...manifest, code };
});

const output = join(import.meta.dirname, '../ios-app/LEDCore/Resources');
writeFileSync(join(output, 'core.js'), core);
writeFileSync(join(output, 'drivers.json'), `${JSON.stringify(drivers, null, 2)}\n`);
console.log(`core.js ${core.length} caractères, drivers.json : ${drivers.map((d) => d.id).join(', ')}`);
