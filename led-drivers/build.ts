/** `npm run build` : écrit le noyau et les pilotes intégrés embarqués dans l'app iOS. */
import { readFileSync, writeFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { join } from 'node:path';
import { createContext, runInContext } from 'node:vm';
import { build } from 'esbuild';
import { builtins } from './builtins.ts';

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

const drivers = builtins.map(({ manifest }) => {
  const code = readable(manifest.id);
  // Contexte vide, comme JavaScriptCore : ni require, ni process, ni console.
  const features = runInContext(`${core}\nLEDCore.install((function (kit) {\n${code}\nreturn driver;\n})(LEDCore.kit)); LEDCore.check(); LEDCore.describe();`, createContext({}), { timeout: 2000 });
  // `features` : l'app connaît le pilote sans exécuter son code, chargé au premier usage.
  return { format: 1, ...manifest, code, features };
});

const output = join(import.meta.dirname, '../ios-app/Common/Resources');
writeFileSync(join(output, 'core.js'), core);
writeFileSync(join(output, 'drivers.json'), `${JSON.stringify(drivers, null, 2)}\n`);
console.log(`core.js ${core.length} caractères, drivers.json : ${drivers.map((d) => d.id).join(', ')}`);
