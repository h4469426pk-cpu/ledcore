import type { Advertisement, Command, DeviceState, Driver, Encoded, Match, RGB, Write } from './types.ts';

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

/**
 * Étalonnage des couleurs réglé dans l'app pour cette lampe, appliqué juste avant la trame. Chaque primaire donne
 * ce que la lampe doit allumer pour elle (en %), puis le blanc dose chaque canal du résultat.
 */
export function calibrate(rgb: RGB, { calibration: c }: DeviceState): RGB {
  if (!c) return rgb;
  const out = (k: keyof RGB) => byte((c.white[k] * (rgb.r * c.red[k] + rgb.g * c.green[k] + rgb.b * c.blue[k])) / 10000);
  return { r: out('r'), g: out('g'), b: out('b') };
}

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

/** Teinte 0 à 360, saturation et intensité 0 à 100. */
export function toHsv({ r, g, b }: RGB): { h: number; s: number; v: number } {
  const max = Math.max(r, g, b);
  const range = max - Math.min(r, g, b);
  const sector = range === 0 ? 0 : max === r ? ((g - b) / range + 6) % 6 : max === g ? (b - r) / range + 2 : (r - g) / range + 4;
  return { h: Math.round(sector * 60) % 360, s: max === 0 ? 0 : Math.round((range / max) * 100), v: Math.round((max / 255) * 100) };
}

/** Ce qui change d'un protocole simple à l'autre : les trames. `level` et `speed` vont de 1 à 100. */
export interface SimpleProtocol {
  /** Absent : éteindre envoie du noir, allumer renvoie la dernière couleur. */
  power?(on: boolean): number[];
  /** Sans `brightness`, c'est à cette trame d'appliquer `level`. */
  color?(rgb: RGB, level: number, state: DeviceState): number[];
  brightness?(level: number): number[];
  /** Absent : blanc mélangé en RGB. */
  white?(kelvin: number, level: number, state: DeviceState): number[];
  effect?(id: number, speed: number, level: number, state: DeviceState): number[][];
  effects?: { id: number; name: string }[];
  effectIdRange?: [number, number];
  /** Demande d'état, envoyée aussi à la connexion. */
  query?: number[];
  match?(ad: Advertisement): Match | null;
  decode?(state: DeviceState, bytes: number[]): DeviceState | null;
}

/** Pilote complet à partir des seules trames. Tout y est « à tester » : à n'utiliser que pour un protocole pas encore confirmé ici. */
export function simple(protocol: SimpleProtocol): Driver {
  const { query, effects = [], match, decode } = protocol;
  const range = protocol.effectIdRange ?? [Math.min(...effects.map((e) => e.id)), Math.max(...effects.map((e) => e.id))];
  const tested: Command['type'][] = [
    'power', ...(protocol.color ? ['color' as const] : []), ...(protocol.color || protocol.white ? ['white' as const] : []), 'brightness',
    ...(protocol.effect ? ['effect' as const] : []),
  ];
  const send = (bytes: number[], coalesce: string | null = null) => write(bytes, { coalesce, verified: false });

  /** Trames de l'apparence de `next`. `state` est l'état d'avant. */
  function paint(next: DeviceState, state: DeviceState): Write[] {
    const { look, rgb, brightness: level } = next;
    if (look.kind === 'effect' && protocol.effect) return protocol.effect(look.id, look.speed, level, state).map((bytes, i) => send(bytes, `effect${i}`));
    if (look.kind === 'white' && protocol.white) return [send(protocol.white(look.kelvin, level, state), 'color')];
    if (!protocol.color) return [];
    return [send(protocol.color(calibrate(look.kind === 'white' ? kelvinToRgb(look.kelvin) : rgb, next), level, state), 'color')];
  }
  function power(on: boolean, state: DeviceState): Write[] {
    if (protocol.power) return [send(protocol.power(on))];
    return on ? paint(state, state) : [send(protocol.color!({ r: 0, g: 0, b: 0 }, 100, state))];
  }
  function show(state: DeviceState, change: Partial<DeviceState>, writes?: Write[]): Encoded {
    const next = { ...state, ...change, power: true };
    // Sans trame d'allumage, la couleur suffit à rallumer.
    const wake = state.power === false && protocol.power ? power(true, state) : [];
    return { state: next, writes: [...wake, ...(writes ?? paint(next, state))] };
  }

  function encode(state: DeviceState, command: Command): Encoded {
    if (command.type !== 'raw' && command.type !== 'connect' && command.type !== 'query' && !tested.includes(command.type)) {
      throw new Error(`Commande « ${command.type} » non prise en charge`);
    }
    switch (command.type) {
      case 'connect':
        return { state: { ...state, power: null, lastPower: state.power ?? state.lastPower ?? null }, writes: query ? [send(query)] : [] };
      case 'query':
        return { state, writes: query ? [send(query)] : [] };
      case 'power':
        return { state: { ...state, power: command.on }, writes: power(command.on, state) };
      case 'color':
        return show(state, { rgb: { r: byte(command.r), g: byte(command.g), b: byte(command.b) }, look: { kind: 'color' } });
      case 'white':
        return show(state, { look: { kind: 'white', kelvin: clamp(command.kelvin, KELVIN_MIN, KELVIN_MAX) } });
      case 'brightness': {
        const brightness = percent(command.value);
        return show(state, { brightness }, protocol.brightness && [send(protocol.brightness(brightness), 'brightness')]);
      }
      case 'effect': {
        const speed = percent(command.speed ?? (state.look.kind === 'effect' ? state.look.speed : 50));
        const brightness = percent(command.brightness ?? state.brightness);
        const next = show(state, { brightness, look: { kind: 'effect', id: clamp(command.id, ...(range as [number, number])), speed } });
        if (command.brightness !== undefined && protocol.brightness) next.writes.push(send(protocol.brightness(brightness), 'brightness'));
        return next;
      }
      case 'raw':
        return { state, writes: [send(parseHex(command.hex))] };
      default:
        throw new Error(`Commande « ${command.type} » non prise en charge`);
    }
  }

  return {
    commands: ['connect', ...(query ? ['query' as const] : []), ...tested, 'raw'],
    unverifiedCommands: tested,
    ...(protocol.effect ? { effects, effectIdRange: range as [number, number] } : {}),
    ...(match ? { match } : {}),
    ...(decode ? { decode } : {}),
    encode,
  };
}

/** Effets intégrés, dans l'ordre commun à beaucoup de contrôleurs. */
export const effectList = (first: number, names: string[]) => names.map((name, i) => ({ id: first + i, name }));
