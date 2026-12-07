/** Point d'entrée du bundle : exposé à JavaScriptCore sous le nom global `LEDCore`. Tout y est pur et sérialisable. */
import { initialState } from './bytes.ts';
import { applyChecksum, planFuzz } from './drivers/generic-fuzzer.ts';
import { magicLightBar } from './drivers/magic-light-bar.ts';
import { zenggeLednetwf } from './drivers/zengge-lednetwf.ts';
import type { Advertisement, Command, DeviceState, Driver, Encoded, Match } from './types.ts';

/** À incrémenter si l'app native doit changer pour comprendre le bundle. */
export const apiVersion = 1;

const registry: Driver[] = [zenggeLednetwf, magicLightBar];
export const drivers = registry.map((driver) => driver.info);

function driver(id: string): Driver {
  const found = registry.find((d) => d.info.id === id);
  if (!found) throw new Error(`Pilote inconnu : ${id}`);
  return found;
}

export function match(ad: Advertisement): Match | null {
  for (const candidate of registry) {
    const result = candidate.match(ad);
    if (result) return result;
  }
  return null;
}

export const encode = (driverId: string, state: DeviceState | null, command: Command): Encoded =>
  driver(driverId).encode(state ?? initialState(), command);

export const decode = (driverId: string, state: DeviceState | null, bytes: number[]): DeviceState | null =>
  driver(driverId).decode(state ?? initialState(), bytes);

export const lab = { applyChecksum, planFuzz };
export { initialState };
export { selfTest } from './self-test.ts';
export { renderEffect, softwareEffects } from './software-effects.ts';
