/**
 * Fauteuils de jeu X Rocker. Trames fixes `7b … bf`, sans checksum.
 * Écrit d'après les modèles du projet dave-code-ruiz/elkbledom (MIT). Pas encore essayé ici sur un vrai appareil.
 */
import { effectList, simple } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'x-rocker',
  name: 'X Rocker (Fauteuils de jeu)',
  brand: 'X Rocker',
  author: 'LEDCore',
  version: '1.0',
  icon: 'chair.lounge.fill',
  keywords: ['XROCKER'],
  serviceUUIDs: [],
  ble: { service: 'FFE0', write: 'FFE1', notify: '', writeMode: 'withoutResponse', intervalMs: 40 },
};

const EFFECTS = effectList(135, [
  'Saut 3 couleurs', 'Saut 7 couleurs', 'Fondu 3 couleurs', 'Fondu 7 couleurs', 'Rouge graduel', 'Vert graduel',
  'Bleu graduel', 'Jaune graduel', 'Cyan graduel', 'Violet graduel', 'Blanc graduel', 'Fondu rouge/vert',
  'Fondu rouge/bleu', 'Fondu vert/bleu', 'Strobe 7 couleurs', 'Strobe rouge', 'Strobe vert', 'Strobe bleu',
  'Strobe jaune', 'Strobe cyan', 'Strobe violet', 'Strobe blanc',
]);

export const driver: Driver = simple({
  power: (on) => (on ? [0x7b, 0xff, 0x04, 0x01, 0xff, 0xff, 0xff, 0xff, 0xbf] : [0x7b, 0xff, 0x04, 0x00, 0xff, 0xff, 0xff, 0xff, 0xbf]),
  color: ({ r, g, b }) => [0x7b, 0xff, 0x05, 0x03, r, g, b, 0xff, 0xbf],
  brightness: (level) => [0x7b, 0x04, 0x01, level, 0xff, 0xff, 0xff, 0xff, 0xbf],
  effect: (id, speed) => [[0x7b, 0xff, 0x03, id, 0x03, 0xff, 0xff, 0xff, 0xbf], [0x7b, 0xff, 0x02, speed, 0xff, 0xff, 0xff, 0xff, 0xbf]],
  effects: EFFECTS,
});
