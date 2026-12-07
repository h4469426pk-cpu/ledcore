import { spawn } from 'node:child_process';
import { networkInterfaces } from 'node:os';
import { join } from 'node:path';
import { parseArgs } from 'node:util';
import { createServer } from './app.ts';
import { formatCode, loadPairingCode } from './pairing.ts';

const USAGE = `Usage : npm start -- [options]

  --port <n>         Port d'écoute (47800 par défaut)
  --reset-pairing    Crée un nouveau code d'appairage. Les iPhone déjà appairés devront le saisir.
  --help             Affiche cette aide`;

function options() {
  try {
    const { values } = parseArgs({
      options: {
        port: { type: 'string', default: '47800' },
        'reset-pairing': { type: 'boolean', default: false },
        help: { type: 'boolean', default: false },
      },
    });
    const port = Number(values.port);
    if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error(`Port invalide : ${values.port}`);
    return { port, reset: values['reset-pairing'], help: values.help };
  } catch (error) {
    console.error(`${(error as Error).message}\n\n${USAGE}`);
    process.exit(2);
  }
}

const { port, reset, help } = options();
if (help) {
  console.log(USAGE);
  process.exit(0);
}

const root = join(import.meta.dirname, '../..');
const log = (message: string) => console.log(`[${new Date().toLocaleTimeString('fr-FR')}] ${message}`);

try {
  const pairing = loadPairingCode(join(root, '.ledcore/pairing-code'), reset);
  const app = await createServer({
    coreDir: join(root, 'src/core'),
    dataDir: join(root, 'data'),
    pairingCode: pairing.code,
    log,
  });
  await app.listen({ port, host: '::' }); // IPv6 et IPv4

  const addresses = Object.values(networkInterfaces())
    .flatMap((list) => list ?? [])
    .filter((a) => a.family === 'IPv4' && !a.internal)
    .map((a) => `${a.address}:${port}`);
  console.log(`
  ┌──────────────────────────────────────┐
  │  CODE D'APPAIRAGE                    │
  │                                      │
  │        ${formatCode(pairing.code)}           │
  │                                      │
  └──────────────────────────────────────┘
  ${pairing.created ? 'Nouveau code : saisissez-le dans Paramètres sur l’iPhone.' : 'Code inchangé. Pour en changer : npm start -- --reset-pairing'}
  Adresse manuelle : ${addresses.join(', ') || 'aucun réseau détecté'}
`);

  // L'outil Bonjour de macOS suit les changements de réseau et la mise en veille.
  // shortcut: macOS uniquement, passer à une bibliothèque mDNS si le serveur doit tourner ailleurs.
  const bonjour = spawn('/usr/bin/dns-sd', ['-R', 'LEDCore', '_ledcore._tcp', 'local', String(port)], { stdio: 'ignore' });
  bonjour.on('error', (error) => log(`Bonjour indisponible, utilisez l'adresse manuelle : ${error.message}`));
  bonjour.on('exit', (code) => code && log(`Bonjour arrêté (code ${code}), utilisez l'adresse manuelle`));
  process.on('exit', () => bonjour.kill());

  for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP'] as const) {
    process.once(signal, () => void app.close().finally(() => process.exit(0)));
  }
} catch (error) {
  const { code, message } = error as NodeJS.ErrnoException;
  console.error(code === 'EADDRINUSE' ? `Le port ${port} est déjà utilisé : un autre serveur tourne peut-être déjà.` : message);
  if (code === 'EADDRINUSE' && reset) console.error("Le code a bien été changé : redémarrez l'autre serveur pour l'appliquer.");
  process.exit(1);
}
