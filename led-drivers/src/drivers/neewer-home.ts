/**
 * Lumières d'ambiance Neewer Home NH-PD… : néons, panneaux, appliques. `7a`, commande, longueur, données, somme.
 * Écrit d'après la documentation du projet NeewerLite (MIT). Pas encore essayé ici sur un vrai appareil.
 */
import { clamp, simple, sum8, toHsv } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'neewer-home',
  name: 'Neewer Home (Néons et panneaux)',
  brand: 'Neewer',
  author: 'LEDCore',
  version: '1.0',
  icon: 'light.strip.2.fill',
  keywords: ['NH-PD'],
  serviceUUIDs: [],
  ble: { service: '69400001-B5A3-F393-E0A9-E50E24DCCA99', write: '69400002-B5A3-F393-E0A9-E50E24DCCA99', notify: '', writeMode: 'withoutResponse', intervalMs: 50 },
};

const seal = (bytes: number[]) => [...bytes, sum8(bytes)];

// Luminosité sur 1000, coupée en dizaines et unités : le pourcentage, puis 0.
export const driver: Driver = simple({
  power: (on) => seal([0x7a, 0x0a, 0x01, on ? 1 : 2]),
  color: (rgb, level) => {
    const { h, s, v } = toHsv(rgb);
    return seal([0x7a, 0x0d, 0x00, 0x0a, level, 0x00, 0x01, v, h >> 8, h & 0xff, s, 0x00, 0x01, 0x00]);
  },
  brightness: (level) => seal([0x7a, 0x0b, 0x03, 0x00, level, 0x00]),
  white: (kelvin, level) => seal([0x7a, 0x0c, 0x06, level, 0x00, clamp(kelvin / 100, 25, 85), 0x00, 0x01, 0x00]),
});
