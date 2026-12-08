/** Noyau commun, exposé à JavaScriptCore sous le nom global `LEDCore`. Chaque pilote tourne dans sa propre copie. */
import * as bytes from './bytes.ts';
import { build, buildFrame, withFormulas, type Formulas } from './formulas.ts';
import { applyChecksum, planFuzz } from './generic-fuzzer.ts';
import type { Advertisement, Command, DeviceState, Driver, Encoded, Match } from './types.ts';

/** Outils prêtés au code des pilotes. */
export const kit = { ...bytes, build };

let driver: Driver | undefined;

function current(): Driver {
  if (!driver) throw new TypeError('Aucun pilote chargé');
  return driver;
}

/** Reçoit l'objet `driver` défini par le code du pilote, et les formules de sa fiche. Les secondes suffisent. */
export function install(candidate?: Driver, formulas?: Formulas | null): void {
  if (formulas) candidate = withFormulas(candidate, formulas);
  if (typeof candidate?.encode !== 'function') throw new TypeError('Le code doit définir « const driver = { commands, encode, … } »');
  if (!Array.isArray(candidate.commands) || !candidate.commands.includes('power')) {
    throw new TypeError(formulas ? 'Il manque les trames ON et OFF, ou une formule de couleur' : '« commands » doit être une liste contenant au moins « power »');
  }
  driver = candidate;
}

export function describe() {
  const { commands, unverifiedCommands = [], effects = [], effectIdRange, schedules = null, match } = current();
  const ids = effects.map((effect) => effect.id);
  return {
    commands, unverifiedCommands, effects, effectIdRange: effectIdRange ?? (ids.length ? [Math.min(...ids), Math.max(...ids)] : []), schedules,
    matches: typeof match === 'function',
  };
}

export function encode(state: DeviceState | null, command: Command): Encoded {
  const result = current().encode(state ?? bytes.initialState(), command);
  if (!result?.state || typeof result.state !== 'object' || !Array.isArray(result.writes)) {
    throw new TypeError(`« ${command.type} » : encode doit renvoyer { state, writes }`);
  }
  return {
    state: result.state,
    writes: result.writes.map((write) => {
      const frame = write?.bytes;
      if (!Array.isArray(frame) || frame.length === 0 || frame.length > bytes.MAX_FRAME
        || !frame.every((b) => Number.isInteger(b) && b >= 0 && b <= 255)) {
        throw new TypeError(`« ${command.type} » : une trame doit contenir des octets de 0 à 255`);
      }
      return bytes.write(frame, write);
    }),
  };
}

export function decode(state: DeviceState | null, data: number[]): DeviceState | null {
  const next = current().decode?.(state ?? bytes.initialState(), data) ?? null;
  if (next !== null && typeof next !== 'object') throw new TypeError('decode doit renvoyer un état ou null');
  return next;
}

export const match = (ad: Advertisement): Match | null => current().match?.(ad) ?? null;

/** Exécute une fois tout ce que le pilote déclare. Lève une erreur à la première faute, sinon renvoie les trames produites. */
export function check(): { command: string; frames: string[] }[] {
  const { commands, effectIdRange, schedules } = describe();
  const now = Date.now();
  const action = { kind: schedules?.actions[0] ?? 'on', r: 255, g: 0, b: 0, brightness: 50, id: effectIdRange[0] ?? 0, speed: 50 };
  const samples: Record<Command['type'], object[]> = {
    connect: [{ now }],
    syncClock: [{ now }],
    query: [{}],
    power: [{ on: true }, { on: false }],
    color: [{ r: 255, g: 0, b: 0 }, { r: 12, g: 34, b: 56 }],
    brightness: [{ value: 1 }, { value: 100 }],
    white: [{ kelvin: 2000 }, { kelvin: 7000 }],
    effect: [{ id: effectIdRange[0] ?? 0 }, { id: effectIdRange.at(-1) ?? 0, speed: 100, brightness: 50 }],
    candle: [{}, { speed: 50, brightness: 50, amplitude: 2 }],
    readSchedules: [{}],
    setSchedule: [{ now, schedule: { enabled: true, hour: 7, minute: 30, days: 0x7f, action } }],
    deleteSchedule: [{ slot: 0 }],
    purgeSchedules: [{}],
    resetSchedules: [{}],
    raw: [{ hex: '01 02' }],
  };
  let state = bytes.initialState();
  const report = commands.map((type) => {
    if (!Object.hasOwn(samples, type)) throw new TypeError(`Commande inconnue dans « commands » : ${String(type)}`);
    const frames = samples[type].flatMap((fields) => {
      try {
        const result = encode(state, { type, ...fields } as Command);
        state = result.state;
        return result.writes.map((write) => bytes.toHex(write.bytes));
      } catch (error) {
        // Un horaire peut être refusé tant que la mémoire de l'appareil n'a pas été lue.
        if (/Schedule/.test(type) && error instanceof Error && error.name === 'Error') return [];
        throw error;
      }
    });
    return { command: type, frames };
  });
  for (const data of [[], [0], Array<number>(20).fill(0xff)]) decode(state, data);
  for (const ad of [{}, { name: 'LED', serviceUUIDs: ['FFF0'], manufacturerData: [0, 1, 2, 3] }]) match(ad);
  return report;
}

export const lab = { applyChecksum, buildFrame, planFuzz };
export { renderEffect, softwareEffects } from './software-effects.ts';
