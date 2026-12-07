/**
 * Appairage : un code de 80 bits, affiché dans le terminal et saisi une fois sur l'iPhone.
 * Il ne circule jamais sur le réseau. Chaque côté en dérive deux clés (HKDF-SHA256) :
 *   - « bundle » : le Mac signe ses bundles, l'iPhone refuse ceux d'un autre serveur ;
 *   - « client » : l'iPhone signe ses requêtes, le Mac refuse les inconnus.
 */
import { createHash, createHmac, hkdfSync, randomBytes, timingSafeEqual } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname } from 'node:path';

// Base32 de Crockford : sans I, L, O ni U, qui se confondent à la lecture.
const ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
const CODE = new RegExp(`^[${ALPHABET}]{16}$`);
const MAX_CLOCK_SKEW_MS = 5 * 60_000;

export const normalizeCode = (code: string) =>
  code.toUpperCase().replace(/[\s-]/g, '').replace(/O/g, '0').replace(/[IL]/g, '1');

export const formatCode = (code: string) => normalizeCode(code).match(/.{4}/g)!.join('-');

export const sha256 = (data: string | Uint8Array) => createHash('sha256').update(data).digest('hex');

export function loadPairingCode(file: string, reset = false): { code: string; created: boolean } {
  if (!reset) {
    let text: string | null = null;
    try {
      text = readFileSync(file, 'utf8');
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error;
    }
    if (text !== null) {
      const code = normalizeCode(text.trim());
      if (!CODE.test(code)) throw new Error(`${file} est illisible. Relancez avec --reset-pairing.`);
      return { code, created: false };
    }
  }
  const code = Array.from(randomBytes(16), (b) => ALPHABET[b & 31]).join('');
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, `${formatCode(code)}\n`, { mode: 0o600 });
  return { code, created: true };
}

export interface Keys {
  bundle: Buffer;
  client: Buffer;
}

export function deriveKeys(code: string): Keys {
  const derive = (info: string) => Buffer.from(hkdfSync('sha256', normalizeCode(code), 'ledcore-pairing-v1', info, 32));
  return { bundle: derive('bundle'), client: derive('client') };
}

const hmac = (key: Buffer, message: string) => createHmac('sha256', key).update(message).digest('hex');

export const signBundle = (keys: Keys, m: { sha256: string; builtAt: number; size: number }) =>
  hmac(keys.bundle, `ledcore-bundle-v1\n${m.sha256}\n${m.builtAt}\n${m.size}`);

export interface SignedRequest {
  method: string;
  /** Chemin avec la requête, ex. `/api/core/bundle`. */
  url: string;
  timestamp: number;
  body: Uint8Array;
}

export const signRequest = (keys: Keys, r: SignedRequest) =>
  hmac(keys.client, `ledcore-request-v1\n${r.method}\n${r.url}\n${r.timestamp}\n${sha256(r.body)}`);

export function verifyRequest(keys: Keys, request: SignedRequest, signature: string, now = Date.now()): boolean {
  if (!Number.isSafeInteger(request.timestamp) || Math.abs(now - request.timestamp) > MAX_CLOCK_SKEW_MS) return false;
  const expected = Buffer.from(signRequest(keys, request));
  const given = Buffer.from(signature);
  return given.length === expected.length && timingSafeEqual(given, expected);
}
