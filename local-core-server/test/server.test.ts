import assert from 'node:assert/strict';
import { cpSync, existsSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import type { AddressInfo } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, before, test } from 'node:test';
import { createServer } from '../src/server/app.ts';
import { deriveKeys, formatCode, loadPairingCode, sha256, signBundle, signRequest } from '../src/server/pairing.ts';

const CODE = '0123456789ABCDEF';
const keys = deriveKeys(CODE);
const dir = mkdtempSync(join(tmpdir(), 'ledcore-'));
const coreDir = join(dir, 'core');
const barFile = join(coreDir, 'drivers/magic-light-bar.ts');
let app: Awaited<ReturnType<typeof createServer>>;
let base: string;

before(async () => {
  cpSync(join(import.meta.dirname, '../src/core'), coreDir, { recursive: true });
  app = await createServer({ coreDir, dataDir: join(dir, 'data'), pairingCode: CODE });
  await app.listen({ port: 0, host: '127.0.0.1' });
  base = `http://127.0.0.1:${(app.server.address() as AddressInfo).port}`;
});
after(async () => {
  await app.close();
  rmSync(dir, { recursive: true });
});

function auth(method: string, url: string, body = '', { timestamp = Date.now(), with: k = keys } = {}) {
  const signature = signRequest(k, { method, url, timestamp, body: Buffer.from(body) });
  return { 'x-ledcore-timestamp': String(timestamp), 'x-ledcore-signature': signature };
}
const get = (url: string, options?: Parameters<typeof auth>[3]) => fetch(base + url, { headers: auth('GET', url, '', options) });
const post = (url: string, body: string, signedBody = body) =>
  fetch(base + url, { method: 'POST', body, headers: { 'content-type': 'application/json', ...auth('POST', url, signedBody) } });
const status = async () => (await fetch(`${base}/api/core/status`)).json() as Promise<any>;

test('status : public, manifeste signé, sans le code ni le bundle', async () => {
  const body = await status();
  assert.equal(body.lastError, null);
  assert.equal(body.core.signature, signBundle(keys, body.core));
  assert.notEqual(body.core.signature, signBundle(deriveKeys('FFFFFFFFFFFFFFFF'), body.core));
  assert.ok(!JSON.stringify(body).includes(CODE));
  assert.equal(body.core.code, undefined);
});

test('bundle : le SHA-256 du manifeste est celui des octets reçus', async () => {
  const response = await get('/api/core/bundle');
  assert.equal(response.status, 200);
  const code = Buffer.from(await response.arrayBuffer());
  const manifest = JSON.parse(response.headers.get('x-ledcore-manifest')!);
  assert.equal(sha256(code), manifest.sha256);
  assert.equal(code.length, manifest.size);
});

test('refuse : sans signature, mauvais code, requête trop ancienne, corps modifié', async () => {
  assert.equal((await fetch(`${base}/api/core/bundle`)).status, 401);
  assert.equal((await get('/api/core/bundle', { with: deriveKeys('FFFFFFFFFFFFFFFF') })).status, 401);
  assert.equal((await get('/api/core/bundle', { timestamp: Date.now() - 6 * 60_000 })).status, 401);
  assert.equal((await post('/api/re/export', '{"reactions":[1]}', '{"reactions":[]}')).status, 401);
  assert.equal(existsSync(join(dir, 'data')), false);
});

test('exports : enregistrés à l’octet près, formats invalides refusés', async () => {
  for (const [url, body] of [
    ['/api/re/export', '{"reactions": [{"hex":"7e","note":"flash é"}]}'],
    ['/api/logs/upload', '{"entries": [{"t":1,"dir":"TX"}]}'],
  ] as const) {
    const response = await post(url, body);
    assert.equal(response.status, 201);
    const { file } = (await response.json()) as { file: string };
    assert.equal(readFileSync(join(dir, 'data', file), 'utf8'), body);
    for (const bad of ['{}', '[]', '{"reactions":"x","entries":"x"}', '{']) assert.equal((await post(url, bad)).status, 400, bad);
  }
});

test('WebSocket : refusé sans appairage', async () => {
  const socket = new WebSocket(`${base.replace('http', 'ws')}/api/ws`);
  const outcome = await new Promise((resolve) => {
    socket.onopen = () => resolve('ouvert');
    socket.onerror = () => resolve('refusé');
  });
  assert.equal(outcome, 'refusé');
});

test('rechargement à chaud : mise à jour, erreur de syntaxe, trame fausse, puis réparation', { timeout: 20_000 }, async () => {
  const socket = new WebSocket(`${base.replace('http', 'ws')}/api/ws`, { headers: auth('GET', '/api/ws') } as any);
  const inbox: any[] = [];
  let wake = () => {};
  socket.onmessage = (event) => {
    inbox.push(JSON.parse(String(event.data)));
    wake();
  };
  const next = async () => {
    while (inbox.length === 0) await new Promise<void>((resolve) => (wake = resolve));
    return inbox.shift();
  };
  const source = readFileSync(barFile, 'utf8');
  const first = await next();

  writeFileSync(barFile, source.replace("name: 'Barre Magic Light'", "name: 'Barre modifiée'"));
  const updated = await next();
  assert.notEqual(updated.core.sha256, first.core.sha256);
  assert.equal(updated.core.signature, signBundle(keys, updated.core));
  assert.match(await (await get('/api/core/bundle')).text(), /Barre modifiée/);

  writeFileSync(barFile, 'const = ;');
  const broken = await next();
  assert.ok(broken.lastError);
  assert.equal(broken.core.sha256, updated.core.sha256);

  writeFileSync(barFile, source.replace('[0x7e, 0x04, 0x04, 0xf0,', '[0x7e, 0x04, 0x04, 0xf1,'));
  const wrong = await next();
  assert.match(wrong.lastError, /barre ON/);
  assert.equal(wrong.core.sha256, updated.core.sha256);
  assert.match(await (await get('/api/core/bundle')).text(), /Barre modifiée/);

  writeFileSync(barFile, source);
  const repaired = await next();
  assert.equal(repaired.lastError, null);
  assert.equal(repaired.core.sha256, first.core.sha256);
  socket.close();
});

test('code d’appairage : conservé, réinitialisable, privé, tolérant à la saisie', () => {
  const file = join(dir, 'pairing/code');
  const created = loadPairingCode(file);
  assert.equal(created.created, true);
  assert.match(formatCode(created.code), /^([0-9A-HJKMNP-TV-Z]{4}-){3}[0-9A-HJKMNP-TV-Z]{4}$/);
  assert.equal(statSync(file).mode & 0o777, 0o600);
  assert.deepEqual(loadPairingCode(file), { code: created.code, created: false });
  assert.notEqual(loadPairingCode(file, true).code, created.code);

  assert.deepEqual(deriveKeys('0123-4567-89ab-cdef'), keys);
  assert.deepEqual(deriveKeys('oi23 4567 89AB CDEF'), keys);

  writeFileSync(file, 'abîmé');
  assert.throws(() => loadPairingCode(file), /--reset-pairing/);
});
