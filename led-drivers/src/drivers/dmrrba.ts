/**
 * Lampes DMRRBA-007. Trames `5a`, longueur variable, sans checksum.
 * Écrit d'après les modèles du projet dave-code-ruiz/elkbledom (MIT). Pas encore essayé ici sur un vrai appareil.
 */
import { effectList, simple } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'dmrrba',
  name: 'DMRRBA (Lampes LED)',
  brand: 'DMRRBA',
  author: 'LEDCore',
  version: '1.0',
  icon: 'lightbulb.fill',
  keywords: ['DMRRBA'],
  serviceUUIDs: [],
  ble: { service: '6E400001-B5A3-F393-E0A9-E50E24DCCA9E', write: '6E400002-B5A3-F393-E0A9-E50E24DCCA9E', notify: '', writeMode: 'auto', intervalMs: 40 },
};

export const driver: Driver = simple({
  power: (on) => [0x5a, 0x01, 0x02, on ? 1 : 0],
  color: ({ r, g, b }) => [0x5a, 0x07, 0x01, r, g, b],
  brightness: (level) => [0x5a, 0x03, 0x01, level, 0x00],
  effect: (id, speed) => [[0x5a, 0x04, 0x01, id], [0x5a, 0x04, 0x04, speed]],
  effects: effectList(1, ['Flash', 'Fondu 3 couleurs', 'Fondu arc-en-ciel', 'Saut 3 couleurs', 'Saut arc-en-ciel', 'Respiration', 'Colt', 'Bougie', 'Ambulance']),
});
