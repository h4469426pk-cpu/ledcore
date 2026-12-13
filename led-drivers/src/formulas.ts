/** Formules de trames composées dans le Laboratoire : des données, calculées ici pour l'essai comme pour le pilote. */
import { byte, calibrate, initialState, kelvinToRgb, KELVIN_MAX, KELVIN_MIN, clamp, MAX_FRAME, parseHex, percent, scale, write } from './bytes.ts';
import { checksum, type ChecksumAlgorithm } from './generic-fuzzer.ts';
import type { Command, DeviceState, Driver, RGB, Write } from './types.ts';

/** Un jeton = un octet. `brightness` et `speed` vont de 1 à 100, leurs versions `255` de 1 à 255. */
export type Token =
  | number
  | 'r' | 'g' | 'b' | 'brightness' | 'brightness255' | 'speed' | 'speed255' | 'effect' | 'seq'
  /** Porte sur les octets qui le précèdent, à partir de `from`. */
  | { algorithm: ChecksumAlgorithm; from?: number };

export interface Values extends RGB { brightness: number; speed: number; effect: number; seq: number }

export function build(tokens: Token[], values: Partial<Values>): number[] {
  if (!Array.isArray(tokens) || tokens.length === 0 || tokens.length > MAX_FRAME) throw new Error(`Une trame contient de 1 à ${MAX_FRAME} octets`);
  const bytes: number[] = [];
  const full = (value: number | undefined) => byte((percent(value!) * 255) / 100);
  for (const token of tokens) {
    if (typeof token === 'number') bytes.push(byte(token));
    else if (typeof token === 'object' && token) {
      if (token.algorithm.kind === 'none') throw new Error('Choisissez un type de checksum');
      const from = token.from ?? 0;
      if (from >= bytes.length) throw new Error('Le checksum doit suivre les octets qu’il couvre');
      bytes.push(checksum(bytes.slice(from), token.algorithm));
    } else {
      switch (token) {
        case 'r': case 'g': case 'b': case 'effect': bytes.push(byte(values[token]!)); break;
        case 'brightness': case 'speed': bytes.push(percent(values[token]!)); break;
        case 'brightness255': bytes.push(full(values.brightness)); break;
        case 'speed255': bytes.push(full(values.speed)); break;
        case 'seq': bytes.push((values.seq ?? 0) & 0xff); break;
        default: throw new Error(`Bloc inconnu : ${String(token)}`);
      }
    }
  }
  return bytes;
}

export interface Formulas {
  setPowerOn?: Token[];
  setPowerOff?: Token[];
  setColor?: Token[];
  setBrightness?: Token[];
  setEffect?: Token[];
  effects?: { id: number; name: string }[];
}

/**
 * Les formules remplacent les commandes correspondantes de `base` ; le reste lui est laissé.
 * Une couleur suffit : sans autre trame, les blancs, la luminosité et l'extinction s'en déduisent.
 */
export function withFormulas(base: Driver | undefined, formulas: Formulas): Driver {
  const { setPowerOn, setPowerOff, setColor, setBrightness, setEffect } = formulas;
  const native = (type: Command['type']) => base?.commands?.includes(type) ?? false;
  const added: Command['type'][] = [
    ...(setColor || (setPowerOn && setPowerOff) ? ['power' as const] : []),
    ...(setColor ? ['color' as const, 'white' as const, 'brightness' as const] : []),
    ...(setBrightness ? ['brightness' as const] : []), ...(setEffect ? ['effect' as const] : []), 'raw',
  ];
  // Pas de réglage de luminosité à part : elle est appliquée à la couleur.
  const dims = !setBrightness && !native('brightness') && !setColor?.some((t) => t === 'brightness' || t === 'brightness255');

  function encode(state: DeviceState, command: Command): { state: DeviceState; writes: (Partial<Write> & Pick<Write, 'bytes'>)[] } {
    const send = (next: DeviceState, tokens: Token[], coalesce: string | null, rgb = next.rgb) => {
      const look = next.look.kind === 'effect' ? next.look : { id: 0, speed: 50 };
      const bytes = build(tokens, { ...rgb, brightness: next.brightness, speed: look.speed, effect: look.id, seq: next.seq });
      const wake = state.power === false && command.type !== 'power' && (setPowerOn || native('power')) ? encode(state, { type: 'power', on: true }) : null;
      return {
        state: { ...next, seq: ((wake?.state.seq ?? next.seq) + (tokens.includes('seq') ? 1 : 0)) & 0xff },
        // Le compteur a pu avancer avec l'allumage.
        writes: wake
          ? [...wake.writes, write(build(tokens, { ...rgb, brightness: next.brightness, speed: look.speed, effect: look.id, seq: wake.state.seq }), { coalesce })]
          : [write(bytes, { coalesce })],
      };
    };
    const shown = (state: DeviceState) => {
      const { look, rgb, brightness } = state;
      const color = calibrate(look.kind === 'white' ? kelvinToRgb(look.kelvin) : rgb, state);
      return dims ? scale(color, brightness) : color;
    };
    const paint = (next: DeviceState) => send(next, setColor!, 'color', shown(next));

    switch (command.type) {
      case 'power': {
        const tokens = command.on ? setPowerOn : setPowerOff;
        const next = { ...state, power: command.on };
        if (tokens) return send(next, tokens, null);
        if (native('power') || !setColor) break;
        return send(next, setColor, null, command.on ? shown(state) : { r: 0, g: 0, b: 0 });
      }
      case 'color':
        if (!setColor) break;
        return paint({ ...state, power: true, rgb: { r: byte(command.r), g: byte(command.g), b: byte(command.b) }, look: { kind: 'color' } });
      case 'white':
        if (!setColor || native('white')) break;
        return paint({ ...state, power: true, look: { kind: 'white', kelvin: clamp(command.kelvin, KELVIN_MIN, KELVIN_MAX) } });
      case 'brightness': {
        const next = { ...state, power: true, brightness: percent(command.value) };
        if (setBrightness) return send(next, setBrightness, 'brightness');
        if (native('brightness') || !setColor) break;
        // Repeindre arrêterait l'effet en cours : il reprendra la luminosité s'il sait la recevoir.
        if (state.look.kind === 'effect') return setEffect ? send(next, setEffect, 'effect') : { state: next, writes: [] };
        return paint(next);
      }
      case 'effect': {
        if (!setEffect) break;
        const speed = percent(command.speed ?? (state.look.kind === 'effect' ? state.look.speed : 50));
        const brightness = percent(command.brightness ?? state.brightness);
        return send({ ...state, power: true, brightness, look: { kind: 'effect', id: byte(command.id), speed } }, setEffect, 'effect');
      }
      case 'raw':
        if (native('raw')) break;
        return { state, writes: [write(parseHex(command.hex), { verified: false })] };
    }
    if (!base || !native(command.type)) throw new Error(`Commande « ${command.type} » non prise en charge`);
    return base.encode(state, command);
  }

  const known = base?.effects ?? [];
  const named = formulas.effects ?? [];
  return {
    ...base,
    commands: [...new Set([...(base?.commands ?? []), ...added])],
    effects: [...known.filter((effect) => !named.some(({ id }) => id === effect.id)), ...named].sort((a, b) => a.id - b.id),
    ...(setEffect ? { effectIdRange: [0, 255] as [number, number] } : {}),
    encode,
  };
}

/** Pour l'essai au Laboratoire. */
export const buildFrame = (tokens: Token[], values: Partial<Values>) => build(tokens, { ...initialState().rgb, brightness: 100, speed: 50, effect: 0, seq: 0, ...values });
