import type { DeviceState, RGB, Write } from './types.ts';

/** Arrondit et borne. Refuse NaN/Infinity, qui deviendraient silencieusement 0x00. */
export function clamp(value: number, min: number, max: number): number {
  if (typeof value !== 'number' || !Number.isFinite(value)) {
    throw new RangeError(`Nombre attendu, reçu : ${String(value)}`);
  }
  return Math.min(max, Math.max(min, Math.round(value)));
}

export const byte = (value: number) => clamp(value, 0, 255);
export const percent = (value: number) => clamp(value, 1, 100);

export const sum8 = (bytes: number[]) => bytes.reduce((acc, b) => (acc + b) & 0xff, 0);

export const toHex = (bytes: number[]) => bytes.map((b) => b.toString(16).padStart(2, '0')).join(' ');

/** Longueur maximale d'un attribut GATT. */
export const MAX_FRAME = 512;

/** Accepte « 7e0704 », « 7e 07 04 », « 7e:07:04 », « 0x7e, 0x07 ». */
export function parseHex(text: string): number[] {
  const digits = text.replace(/0x/gi, '').replace(/[\s:,-]/g, '');
  if (!/^([0-9a-f]{2})+$/i.test(digits)) throw new Error(`Trame hexadécimale invalide : « ${text} »`);
  if (digits.length / 2 > MAX_FRAME) throw new Error(`Trame trop longue (${MAX_FRAME} octets maximum)`);
  return digits.match(/../g)!.map((pair) => parseInt(pair, 16));
}

export function write(bytes: number[], options: Partial<Omit<Write, 'bytes'>> = {}): Write {
  return { bytes, delayAfterMs: 0, coalesce: null, verified: true, ...options };
}

export const scale = (rgb: RGB, brightness: number): RGB => ({
  r: byte((rgb.r * brightness) / 100),
  g: byte((rgb.g * brightness) / 100),
  b: byte((rgb.b * brightness) / 100),
});

export const KELVIN_MIN = 1800;
export const KELVIN_MAX = 7000;

/** Approximation de Tanner Helland : un ruban RGB sans LED blanche doit mélanger ses trois canaux. */
export function kelvinToRgb(kelvin: number): RGB {
  const t = kelvin / 100;
  return {
    r: byte(t <= 66 ? 255 : 329.7 * (t - 60) ** -0.1332),
    g: byte(t <= 66 ? 99.47 * Math.log(t) - 161.12 : 288.12 * (t - 60) ** -0.0755),
    b: byte(t >= 66 ? 255 : t <= 19 ? 0 : 138.52 * Math.log(t - 10) - 305.04),
  };
}

export const initialState = (): DeviceState => ({
  seq: 0,
  power: null,
  brightness: 100,
  rgb: { r: 255, g: 255, b: 255 },
  look: { kind: 'color' },
});

/** Date locale découpée, jour ISO (lundi = 1 … dimanche = 7), comme l'attendent les deux protocoles. */
export function clockFields(now: number) {
  const d = new Date(clamp(now, 0, Number.MAX_SAFE_INTEGER));
  return {
    year: d.getFullYear() - 2000,
    month: d.getMonth() + 1,
    day: d.getDate(),
    hour: d.getHours(),
    minute: d.getMinutes(),
    second: d.getSeconds(),
    weekday: d.getDay() || 7,
  };
}
