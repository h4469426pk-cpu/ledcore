/**
 * Ampoules Magic Blue, LEDBlue et LEDBLE. Même protocole que Triones, sur un autre canal.
 * Écrit d'après les projets Betree/magicblue (MIT) et led-ble (Apache 2.0). Pas encore essayé ici sur un vrai appareil.
 */
import { clamp, effectList, scale, simple } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'magic-blue',
  name: 'Magic Blue / LEDBlue (Ampoules)',
  brand: 'Magic Blue',
  author: 'LEDCore',
  version: '1.0',
  icon: 'lightbulb.fill',
  keywords: ['LEDBlue', 'LEDBLE'],
  serviceUUIDs: [],
  ble: { service: 'FFE5', write: 'FFE9', notify: 'FFE4', writeMode: 'auto', intervalMs: 40 },
};

const EFFECTS = effectList(0x25, [
  'Fondu 7 couleurs', 'Rouge graduel', 'Vert graduel', 'Bleu graduel', 'Jaune graduel', 'Cyan graduel', 'Violet graduel',
  'Blanc graduel', 'Fondu rouge/vert', 'Fondu rouge/bleu', 'Fondu vert/bleu', 'Strobe 7 couleurs', 'Strobe rouge',
  'Strobe vert', 'Strobe bleu', 'Strobe jaune', 'Strobe cyan', 'Strobe violet', 'Strobe blanc', 'Saut 7 couleurs',
]);

export const driver: Driver = simple({
  power: (on) => [0xcc, on ? 0x23 : 0x24, 0x33],
  // Pas de trame de luminosité : elle est appliquée à la couleur.
  color: (rgb, level) => {
    const { r, g, b } = scale(rgb, level);
    return [0x56, r, g, b, 0x00, 0xf0, 0xaa];
  },
  // Échelle inversée : 0x01 est le plus rapide, 0x1f déjà très lent.
  effect: (id, speed) => [[0xbb, id, clamp(0x1f - ((speed - 1) / 99) * 0x1e, 0x01, 0x1f), 0x44]],
  effects: EFFECTS,
  query: [0xef, 0x01, 0x77],
  // `66 ?? 23|24 … 99` : seul l'allumage est repris, la couleur reçue est déjà atténuée.
  decode: (state, bytes) =>
    bytes.length === 12 && bytes[0] === 0x66 && bytes[11] === 0x99 && (bytes[2] === 0x23 || bytes[2] === 0x24)
      ? { ...state, power: bytes[2] === 0x23 }
      : null,
});
