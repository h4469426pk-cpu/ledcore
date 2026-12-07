/** Outils du Laboratoire : checksums configurables et plan de fuzzing, indépendants de tout appareil. */
import { byte, clamp, MAX_FRAME, parseHex, sum8 } from './bytes.ts';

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

export type FuzzValues =
  /** Valeurs isolées et plages, ex. `[1, [0x10, 0x1f]]`. */
  | { kind: 'list'; values: (number | [number, number])[] }
  | { kind: 'sweep'; from?: number; to?: number }
  /** Inverse chaque bit de l'octet de base, un par un. */
  | { kind: 'bits' };

export interface FuzzConfig {
  /** Trames hexadécimales envoyées avant les essais. */
  init?: { hex: string; delayMs: number }[];
  base: string;
  /** Positions à faire varier, une à la fois, ou toutes les combinaisons des deux si `second` est donné. */
  indices: number[];
  mode: FuzzValues;
  /** Valeurs de la seconde position. */
  second?: FuzzValues;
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
  index2?: number;
  value2?: number;
}

const MAX_PAIRS = 20_000;

/** Liste complète des envois. La trame de base est rétablie après chaque position, donc aussi à la fin. */
export function planFuzz(config: FuzzConfig): FuzzStep[] {
  const delay = (ms: number) => clamp(ms, 20, 60_000);
  const base = parseHex(config.base);
  const seal = (bytes: number[]) => (config.checksum ? applyChecksum(bytes, config.checksum) : bytes);
  if (seal(base).length > MAX_FRAME) throw new Error(`Trame trop longue (${MAX_FRAME} octets maximum)`);
  if (config.indices.length === 0) throw new Error('Aucun octet sélectionné');

  const range = (first: number, last: number): number[] => {
    const [from, to] = [byte(first), byte(last)];
    if (from > to) throw new RangeError('Balayage : début supérieur à la fin');
    return Array.from({ length: to - from + 1 }, (_, i) => from + i);
  };
  const valuesFor = (original: number, mode = config.mode): number[] => {
    if (mode.kind === 'list') return [...new Set(mode.values.flatMap((v) => (Array.isArray(v) ? range(...v) : byte(v))))];
    if (mode.kind === 'bits') return Array.from({ length: 8 }, (_, bit) => original ^ (1 << bit));
    return range(mode.from ?? 0x00, mode.to ?? 0xff);
  };

  const steps: FuzzStep[] = (config.init ?? []).map(({ hex, delayMs }) => ({
    kind: 'init',
    bytes: parseHex(hex),
    delayAfterMs: delay(delayMs),
  }));
  const positions = [...new Set(config.indices)];
  for (const position of positions) {
    index(position, base.length - 1, 'Octet');
    if (config.checksum && config.checksum.algorithm.kind !== 'none' && config.checksum.at === position) {
      throw new Error(`L'octet ${position} contient le checksum : il serait recalculé à chaque essai`);
    }
  }
  const restore: FuzzStep = { kind: 'restore', bytes: seal(base), delayAfterMs: delay(config.restoreDelayMs ?? config.delayMs) };
  if (config.second) {
    if (positions.length !== 2) throw new Error('Choisissez exactement 2 octets à combiner');
    const [a, b] = positions as [number, number];
    const [first, second] = [valuesFor(base[a]!), valuesFor(base[b]!, config.second)];
    if (first.length * second.length > MAX_PAIRS) {
      throw new Error(`${first.length * second.length} combinaisons, ${MAX_PAIRS} au maximum : réduisez les plages`);
    }
    for (const value of first) {
      for (const value2 of second) {
        const probe = [...base];
        probe[a] = value;
        probe[b] = value2;
        steps.push({ kind: 'probe', bytes: seal(probe), delayAfterMs: delay(config.delayMs), index: a, value, index2: b, value2 });
      }
    }
    return [...steps, restore];
  }
  for (const position of positions) {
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
    steps.push(restore);
  }
  return steps;
}
