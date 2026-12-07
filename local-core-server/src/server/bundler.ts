import { join } from 'node:path';
import { createContext, runInContext } from 'node:vm';
import { build } from 'esbuild';
import { sha256 } from './pairing.ts';

export interface Bundle {
  code: string;
  sha256: string;
  size: number;
  builtAt: number;
  apiVersion: number;
}

/** Compile le cœur puis exécute ses trames témoins. Lève une erreur si l'un des deux échoue. */
export async function buildCore(coreDir: string): Promise<Bundle> {
  const result = await build({
    entryPoints: [join(coreDir, 'index.ts')],
    bundle: true,
    write: false,
    format: 'iife',
    globalName: 'LEDCore',
    platform: 'neutral',
    target: 'es2022',
    charset: 'utf8',
    logLevel: 'silent',
    // Le bundle ne doit dépendre que du code, pas du dossier où il est compilé.
    absWorkingDir: coreDir,
    tsconfigRaw: {},
  });
  const code = result.outputFiles[0]!.text;

  // Contexte vide, comme JavaScriptCore : ni require, ni process, ni console.
  const context = createContext({});
  runInContext(code, context, { timeout: 2000 });
  const report = JSON.parse(
    runInContext('JSON.stringify({ apiVersion: LEDCore.apiVersion, ...LEDCore.selfTest() })', context, { timeout: 2000 }),
  ) as { apiVersion: number; ok: boolean; failures: string[] };
  if (!report.ok) throw new Error(`Trames témoins incorrectes :\n${report.failures.join('\n')}`);

  return {
    code,
    sha256: sha256(code),
    size: Buffer.byteLength(code),
    builtAt: Date.now(),
    apiVersion: report.apiVersion,
  };
}
