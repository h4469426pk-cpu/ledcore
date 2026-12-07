/** Outils du Labo : checksums configurables et plan de fuzzing, indépendants de tout appareil. */
import { byte, clamp, MAX_FRAME, parseHex, sum8 } from '../bytes.ts';

export type ChecksumAlgorithm =
  | { kind: 'none' }
  | { kind: 'sum' }
  | { kind: 'xor' }
  | { kind: 'crc8'; poly?: number; init?: number; xorOut?: number; reflected?: boolean }
  /** Corps de fonction JS recevant `bytes`, ex. `return bytes[1] ^ 0x55`. */
  | { kind: 'custom'; source: string };

export interface ChecksumConfig {
  algorithm: ChecksumAlgorithm;
  /** Premier octet couvert (0 par défaut). */
  from?: number;
  /** Fin exclue. Par défaut : la position du checksum. */
  to?: number;
  /** Octet à remplacer. Sans valeur : ajouté en fin de trame. */
  at?: number;
}

export function checksum(bytes: number[], algorithm: Exclude<ChecksumAlgorithm, { kind: 'none' }>): number {
  switch (algorithm.kind) {
    case 'sum':
      return sum8(bytes);
    case 'xor':
      return bytes.reduce((acc, b) => acc ^ b, 0);
    case 'crc8': {
      const { poly = 0x07, init = 0x00, xorOut = 0x00, reflected = false } = algorithm;
      const mirror = (v: number) => parseInt(v.toString(2).padStart(8, '0').split('').reverse().join(''), 2);
      let crc = byte(init);
      for (const b of bytes) {
        crc ^= reflected ? mirror(b) : b;
        for (let i = 0; i < 8; i++) crc = ((crc << 1) ^ (crc & 0x80 ? byte(poly) : 0)) & 0xff;
      }
      return (reflected ? mirror(crc) : crc) ^ byte(xorOut);
    }
    case 'custom': {
      const result: unknown = new Function('bytes', algorithm.source)([...bytes]);
      if (typeof result !== 'number' || !Number.isFinite(result)) {
        throw new Error('Le checksum JS doit renvoyer un nombre');
      }
      return result & 0xff;
    }
  }
}

function index(value: number, max: number, label: string): number {
  if (!Number.isInteger(value) || value < 0 || value > max) throw new RangeError(`${label} hors trame : ${value}`);
  return value;
}

export function applyChecksum(bytes: number[], config: ChecksumConfig): number[] {
  if (config.algorithm.kind === 'none') return [...bytes];
  const at = config.at === undefined ? bytes.length : index(config.at, bytes.length - 1, 'Position du checksum');
  const to = index(config.to ?? at, bytes.length, 'Fin de plage');
  const from = index(config.from ?? 0, to, 'Début de plage');
  const out = [...bytes];
  out[at] = checksum(bytes.slice(from, to), config.algorithm);
  return out;
}

export interface FuzzConfig {
  /** Trames hexadécimales envoyées avant les essais. */
  init?: { hex: string; delayMs: number }[];
  base: string;
  /** Positions à faire varier, une à la fois. */
  indices: number[];
  mode:
    | { kind: 'list'; values: number[] }
    | { kind: 'sweep'; from?: number; to?: number }
    /** Inverse chaque bit de l'octet de base, un par un. */
    | { kind: 'bits' };
  delayMs: number;
  /** Pause après chaque retour à la trame de base. */
  restoreDelayMs?: number;
  checksum?: ChecksumConfig;
}

export interface FuzzStep {
  kind: 'init' | 'probe' | 'restore';
  bytes: number[];
  delayAfterMs: number;
  index?: number;
  value?: number;
}

/** Liste complète des envois. La trame de base est rétablie après chaque position, donc aussi à la fin. */
export function planFuzz(config: FuzzConfig): FuzzStep[] {
  const delay = (ms: number) => clamp(ms, 20, 60_000);
  const base = parseHex(config.base);
  const seal = (bytes: number[]) => (config.checksum ? applyChecksum(bytes, config.checksum) : bytes);
  if (seal(base).length > MAX_FRAME) throw new Error(`Trame trop longue (${MAX_FRAME} octets maximum)`);
  if (config.indices.length === 0) throw new Error('Aucun octet sélectionné');

  const valuesFor = (original: number): number[] => {
    const { mode } = config;
    if (mode.kind === 'list') return mode.values.map(byte);
    if (mode.kind === 'bits') return Array.from({ length: 8 }, (_, bit) => original ^ (1 << bit));
    const from = byte(mode.from ?? 0x00);
    const to = byte(mode.to ?? 0xff);
    if (from > to) throw new RangeError('Balayage : début supérieur à la fin');
    return Array.from({ length: to - from + 1 }, (_, i) => from + i);
  };

  const steps: FuzzStep[] = (config.init ?? []).map(({ hex, delayMs }) => ({
    kind: 'init',
    bytes: parseHex(hex),
    delayAfterMs: delay(delayMs),
  }));
  for (const position of new Set(config.indices)) {
    index(position, base.length - 1, 'Octet');
    if (config.checksum && config.checksum.algorithm.kind !== 'none' && config.checksum.at === position) {
      throw new Error(`L'octet ${position} contient le checksum : il serait recalculé à chaque essai`);
    }
    for (const value of valuesFor(base[position]!)) {
      const probe = [...base];
      probe[position] = value;
      steps.push({
        kind: 'probe',
        bytes: seal(probe),
        delayAfterMs: delay(config.delayMs),
        index: position,
        value,
      });
    }
    steps.push({ kind: 'restore', bytes: seal(base), delayAfterMs: delay(config.restoreDelayMs ?? config.delayMs) });
  }
  return steps;
}
