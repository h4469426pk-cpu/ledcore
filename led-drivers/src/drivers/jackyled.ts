/**
 * Contrôleur USB de ruban RGB JACKYLED (app LEDBLE). Trames fixes `7e … ef` de 9 octets, sans checksum.
 * Écrit d'après les notes du projet kquinsland01/JACKYLED-BLE-RGB-LED-Strip-controller. Pas encore essayé ici sur un vrai appareil.
 *
 * Couleur : ordre R, B, V, celui des deux programmes connus (l'app d'essai de ce projet et elkbledom). Ses notes disent R, V, B.
 * L'ordre des fils (`7e 04 08 ORDRE ff ff ff 00 ef`, 1 = RVB) n'est jamais envoyé : il remplacerait le réglage du contrôleur.
 */
import { effectList, simple } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'jackyled',
  name: 'JACKYLED (Ruban LED USB)',
  brand: 'JACKYLED',
  author: 'LEDCore',
  version: '1.0',
  icon: 'light.strip.2.fill',
  keywords: ['LED-', 'JACKYLED'],
  serviceUUIDs: [],
  ble: { service: 'FFE0', write: 'FFE1', notify: '', writeMode: 'withResponse', intervalMs: 40 },
};

const EFFECTS = effectList(135, [
  'Saut 3 couleurs', 'Saut 7 couleurs', 'Fondu 3 couleurs', 'Fondu 7 couleurs', 'Rouge graduel', 'Vert graduel',
  'Bleu graduel', 'Jaune graduel', 'Cyan graduel', 'Violet graduel', 'Blanc graduel', 'Fondu rouge/vert',
  'Fondu rouge/bleu', 'Fondu vert/bleu', 'Strobe 7 couleurs', 'Strobe rouge', 'Strobe vert', 'Strobe bleu',
  'Strobe jaune', 'Strobe cyan', 'Strobe violet', 'Strobe blanc',
]);

export const driver: Driver = simple({
  power: (on) => (on ? [0x7e, 0x04, 0x04, 0x01, 0xff, 0xff, 0xff, 0x00, 0xef] : [0x7e, 0x04, 0x04, 0x00, 0xff, 0xff, 0xff, 0x00, 0xef]),
  color: ({ r, g, b }) => [0x7e, 0x07, 0x05, 0x03, r, b, g, 0x00, 0xef],
  brightness: (level) => [0x7e, 0x04, 0x01, level, 0xff, 0xff, 0xff, 0x00, 0xef],
  effect: (id, speed) => [[0x7e, 0x05, 0x03, id, 0x03, 0xff, 0xff, 0x00, 0xef], [0x7e, 0x04, 0x02, speed, 0xff, 0xff, 0xff, 0x00, 0xef]],
  effects: EFFECTS,
});
