import { mkdir, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import websocket from '@fastify/websocket';
import { watch } from 'chokidar';
import Fastify, { type FastifyRequest } from 'fastify';
import { buildCore, type Bundle } from './bundler.ts';
import { deriveKeys, sha256, signBundle, verifyRequest } from './pairing.ts';

declare module 'fastify' {
  interface FastifyRequest {
    rawBody: Buffer | null;
  }
}

export interface ServerOptions {
  coreDir: string;
  dataDir: string;
  pairingCode: string;
  log?: (message: string) => void;
}

const MAX_UPLOAD = 10 * 1024 * 1024;

export async function createServer({ coreDir, dataDir, pairingCode, log = () => {} }: ServerOptions) {
  const keys = deriveKeys(pairingCode);
  let bundle: Bundle | null = null;
  let lastError: string | null = null;

  const manifest = () => {
    if (!bundle) return null;
    const { code: _, ...fields } = bundle;
    return { ...fields, signature: signBundle(keys, bundle) };
  };

  const app = Fastify({ bodyLimit: MAX_UPLOAD, ajv: { customOptions: { coerceTypes: false } } });
  await app.register(websocket, { options: { maxPayload: 1024 } });

  const broadcast = (message: object) => {
    for (const client of app.websocketServer.clients) client.send(JSON.stringify(message));
  };

  // La signature porte sur les octets reçus : on les garde avant d'analyser le JSON.
  app.decorateRequest('rawBody', null);
  app.removeAllContentTypeParsers();
  app.addContentTypeParser('application/json', { parseAs: 'buffer' }, (request, body, done) => {
    request.rawBody = body as Buffer;
    try {
      done(null, JSON.parse(body.toString()));
    } catch {
      done(Object.assign(new Error('JSON invalide'), { statusCode: 400 }));
    }
  });

  const timestampOf = (request: FastifyRequest) => Number(request.headers['x-ledcore-timestamp']);
  const paired = {
    preValidation: async (request: FastifyRequest) => {
      const signed = {
        method: request.method,
        url: request.url,
        timestamp: timestampOf(request),
        body: request.rawBody ?? Buffer.alloc(0),
      };
      if (!verifyRequest(keys, signed, String(request.headers['x-ledcore-signature'] ?? ''))) {
        throw Object.assign(new Error("Appareil non appairé, ou horloge décalée de plus de 5 minutes"), { statusCode: 401 });
      }
    },
  };

  // Public : l'iPhone vérifie la signature du manifeste pour savoir si son code est le bon.
  app.get('/api/core/status', async () => ({
    service: 'ledcore',
    core: manifest(),
    lastError,
    clients: app.websocketServer.clients.size,
    uptimeSeconds: Math.round(process.uptime()),
  }));

  app.get('/api/core/bundle', paired, async (_request, reply) => {
    if (!bundle) return reply.code(503).send({ error: lastError ?? 'Aucun bundle valide' });
    return reply
      .header('content-type', 'text/javascript; charset=utf-8')
      .header('cache-control', 'no-store')
      // Manifeste joint : il décrit toujours ce corps-ci, même si une compilation vient de finir.
      .header('x-ledcore-manifest', JSON.stringify(manifest()))
      .send(bundle.code);
  });

  app.get('/api/ws', { ...paired, websocket: true }, (socket) => {
    socket.on('error', () => socket.terminate());
    socket.send(JSON.stringify({ type: 'core', core: manifest(), lastError }));
  });

  const upload = (path: string, folder: string, listField: string) =>
    app.post(
      path,
      {
        ...paired,
        schema: {
          body: { type: 'object', required: [listField], properties: { [listField]: { type: 'array' } } },
        },
      },
      async (request, reply) => {
        const body = request.rawBody!;
        // Nom issu de données signées : une requête rejouée réécrit le même fichier.
        const date = new Date(timestampOf(request)).toISOString().replace(/[:.]/g, '-');
        const file = `${date}-${sha256(body).slice(0, 12)}.json`;
        await mkdir(join(dataDir, folder), { recursive: true });
        await writeFile(join(dataDir, folder, file), body);
        log(`Reçu ${folder}/${file} (${body.length} octets)`);
        return reply.code(201).send({ file: `${folder}/${file}` });
      },
    );
  upload('/api/re/export', 're', 'reactions');
  upload('/api/logs/upload', 'logs', 'entries');

  // ── Compilation à chaud ──
  async function rebuild() {
    try {
      const next = await buildCore(coreDir);
      const changed = next.sha256 !== bundle?.sha256;
      const recovered = lastError !== null;
      lastError = null;
      if (changed) bundle = next;
      if (changed || recovered) {
        log(`Cœur prêt : ${next.sha256.slice(0, 12)} (${next.size} octets)`);
        broadcast({ type: 'core', core: manifest(), lastError });
      }
    } catch (error) {
      // Le dernier bundle valide reste servi.
      lastError = error instanceof Error ? error.message : String(error);
      log(`Cœur refusé, version précédente conservée :\n${lastError}`);
      broadcast({ type: 'core', core: manifest(), lastError });
    }
  }

  // Compilations en série : une plus ancienne ne peut pas écraser une plus récente.
  let queue = Promise.resolve();
  let timer: NodeJS.Timeout | undefined;
  const watcher = watch(coreDir, { ignoreInitial: true }).on('all', () => {
    clearTimeout(timer);
    timer = setTimeout(() => (queue = queue.then(rebuild)), 100);
  });
  watcher.on('error', (error) => log(`Surveillance des fichiers : ${String(error)}`));
  await new Promise<void>((resolve) => watcher.once('ready', resolve));
  app.addHook('onClose', async () => {
    clearTimeout(timer);
    await watcher.close();
    await queue;
  });

  await rebuild();
  return app;
}
