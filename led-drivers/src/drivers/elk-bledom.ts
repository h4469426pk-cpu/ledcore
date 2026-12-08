/**
 * Rubans ELK-BLEDOM et proches (apps duoCo Strip, Lotus Lantern). Trames fixes `7e … ef`, sans checksum.
 * Écrit d'après les modèles du projet dave-code-ruiz/elkbledom (MIT). Pas encore essayé ici sur un vrai appareil.
 * Même famille que la barre Magic Light, mais les effets sont numérotés autrement.
 */
import { effectList, simple } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'elk-bledom',
  name: 'ELK-BLEDOM (Rubans LED)',
  brand: 'ELK / Lotus Lantern / duoCo',
  author: 'LEDCore',
  version: '1.0',
  icon: 'light.strip.2.fill',
  keywords: ['ELK-BLE', 'ELK-BTC'],
  serviceUUIDs: [],
  ble: { service: 'FFF0', write: 'FFF3', notify: 'FFF4', writeMode: 'withoutResponse', intervalMs: 40 },
};

const EFFECTS = effectList(135, [
  'Saut 3 couleurs', 'Saut 7 couleurs', 'Fondu 3 couleurs', 'Fondu 7 couleurs', 'Rouge graduel', 'Vert graduel',
  'Bleu graduel', 'Jaune graduel', 'Cyan graduel', 'Violet graduel', 'Blanc graduel', 'Fondu rouge/vert',
  'Fondu rouge/bleu', 'Fondu vert/bleu', 'Strobe 7 couleurs', 'Strobe rouge', 'Strobe vert', 'Strobe bleu',
  'Strobe jaune', 'Strobe cyan', 'Strobe violet', 'Strobe blanc',
]);

export const driver: Driver = simple({
  power: (on) => (on ? [0x7e, 0x04, 0x04, 0xf0, 0x00, 0x01, 0xff, 0x00, 0xef] : [0x7e, 0x04, 0x04, 0x00, 0x00, 0x00, 0xff, 0x00, 0xef]),
  color: ({ r, g, b }) => [0x7e, 0x07, 0x05, 0x03, r, g, b, 0x0a, 0xef],
  brightness: (level) => [0x7e, 0x04, 0x01, level, 0x01, 0xff, 0x02, 0x01, 0xef],
  effect: (id, speed) => [[0x7e, 0x07, 0x03, id, 0x03, 0xff, 0xff, 0x00, 0xef], [0x7e, 0x07, 0x02, speed, 0x00, 0x00, 0x00, 0x00, 0xef]],
  effects: EFFECTS,
});
