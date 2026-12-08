/**
 * Premiers Govee, commande de couleur `02` : ampoule H6001 (aussi vendue par Minger), rubans H6113 et H6127.
 * Écrit d'après les captures de chvolkmann/govee_btled et d'egold555/Govee-Reverse-Engineering. Pas encore essayé ici sur un vrai appareil.
 *
 *   33 | commande | données, complétées par des zéros jusqu'à 19 octets | XOR des 19 octets
 */
import { byte, clamp, parseHex, simple } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'govee-h6001',
  name: 'Govee classique (H6001, H6127…)',
  brand: 'Govee / Minger',
  author: 'LEDCore',
  version: '1.0',
  icon: 'lightbulb.fill',
  keywords: ['H6001', 'H6113', 'H6127'],
  serviceUUIDs: [],
  ble: { service: '00010203-0405-0607-0809-0A0B0C0D1910', write: '00010203-0405-0607-0809-0A0B0C0D2B11', notify: '', writeMode: 'withoutResponse', intervalMs: 40 },
};

/** Complétée par des zéros jusqu'à 19 octets, puis XOR. */
function frame(...data: number[]): number[] {
  const body = [0x33, ...data, ...Array<number>(18 - data.length).fill(0)];
  return [...body, body.reduce((acc, b) => acc ^ b, 0)];
}

/** Les LED blanches n'acceptent que les teintes de l'app Govee : une tous les 100 K depuis 2000 K. */
const WHITES = parseHex(`
  ff8912 ff8e21 ff932c ff9836 ff9d3f ffa148 ffa54f ffa957 ffad5e ffb165 ffb46b ffb872 ffbb78
  ffbe7e ffc184 ffc489 ffc78f ffc994 ffcc99 ffce9f ffd1a3 ffd3a8 ffd5ad ffd7b1 ffd9b6 ffdbba
  ffddbe ffdfc2 ffe1c6 ffe3ca ffe4ce ffe6d2 ffe8d5 ffe9d9 ffebdc ffece0 ffeee3 ffefe6 fff0e9
  fff2ec fff3ef fff4f2 fff5f5 fff6f8 fff8fb fff9fd fef9ff fcf7ff f9f6ff f7f5ff f5f3ff`);
function shade(kelvin: number): number[] {
  const start = clamp((kelvin - 2000) / 100, 0, WHITES.length / 3 - 1) * 3;
  return WHITES.slice(start, start + 3);
}

// Mode manuel (02), couleur, LED blanches oui ou non, teinte de blanc.
export const driver: Driver = simple({
  power: (on) => frame(0x01, on ? 1 : 0),
  color: ({ r, g, b }) => frame(0x05, 0x02, r, g, b, 0x00, ...shade(2000)),
  brightness: (level) => frame(0x04, byte((level * 255) / 100)),
  white: (kelvin) => frame(0x05, 0x02, 0xff, 0xff, 0xff, 0x01, ...shade(kelvin)),
  // Modèle inconnu : à essayer, sans certitude.
  match: (ad) => (/^(govee|ihoment|minger)_h[67]/i.test(ad.name ?? '') ? { confidence: 'possible', mac: null, productId: null } : null),
});
