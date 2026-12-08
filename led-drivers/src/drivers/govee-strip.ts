/**
 * Rubans Govee à commande de couleur `02` et à scènes : H6113, H6127, H6159.
 * Écrit d'après BeauJBurroughs/Govee-H6127-Reverse-Engineering, jurassic-marc/govee-h6159-light-strip-reverse-engineer
 * et egold555/Govee-Reverse-Engineering. Pas encore essayé ici sur un vrai appareil. Les scènes ont été relevées sur le H6127.
 * 
 *   33 | commande | données, complétées par des zéros jusqu'à 19 octets | XOR des 19 octets
 */
import { clamp, simple } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'govee-strip',
  name: 'Govee Rubans (H6127, H6159…)',
  brand: 'Govee',
  author: 'LEDCore',
  version: '1.0',
  icon: 'light.strip.2.fill',
  keywords: ['H6113', 'H6127', 'H6159'],
  serviceUUIDs: [],
  ble: { service: '00010203-0405-0607-0809-0A0B0C0D1910', write: '00010203-0405-0607-0809-0A0B0C0D2B11', notify: '', writeMode: 'withoutResponse', intervalMs: 40 },
};

/** Complétée par des zéros jusqu'à 19 octets, puis XOR. */
function frame(...data: number[]): number[] {
  const body = [0x33, ...data, ...Array<number>(18 - data.length).fill(0)];
  return [...body, body.reduce((acc, b) => acc ^ b, 0)];
}

export const driver: Driver = simple({
  power: (on) => frame(0x01, on ? 1 : 0),
  color: ({ r, g, b }) => frame(0x05, 0x02, r, g, b),
  // 0x14 = 1 %, 0xfe = 100 %. En dessous, le ruban s'éteint.
  brightness: (level) => frame(0x04, clamp(0x14 + ((level - 1) / 99) * (0xfe - 0x14), 0x14, 0xfe)),
  // Pas de vitesse.
  effect: (id) => [frame(0x05, 0x04, id)],
  effects: [
    { id: 0x00, name: 'Lever de soleil' }, { id: 0x01, name: 'Coucher de soleil' }, { id: 0x04, name: 'Film' },
    { id: 0x05, name: 'Rendez-vous' }, { id: 0x07, name: 'Romantique' }, { id: 0x08, name: 'Scintillement' },
    { id: 0x09, name: 'Bougie' }, { id: 0x0a, name: 'Respiration' }, { id: 0x0f, name: 'Flocons' },
    { id: 0x10, name: 'Énergique' }, { id: 0x14, name: 'Croisement' }, { id: 0x15, name: 'Arc-en-ciel' },
  ],
});
