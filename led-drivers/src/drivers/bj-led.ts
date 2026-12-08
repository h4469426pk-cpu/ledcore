/**
 * Rubans BJ_LED (app MohuanLED).
 * Écrit d'après le projet 8none1/bj_led (MIT). Pas encore essayé ici sur un vrai appareil.
 */
import { clamp, effectList, scale, simple } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'bj-led',
  name: 'BJ_LED / MohuanLED (Rubans LED)',
  brand: 'MohuanLED',
  author: 'LEDCore',
  version: '1.0',
  icon: 'light.strip.2.fill',
  keywords: ['BJ_LED'],
  serviceUUIDs: [],
  ble: { service: '', write: 'EE01', notify: '', writeMode: 'withoutResponse', intervalMs: 40 },
};

const EFFECTS = effectList(0, [
  'Boucle de couleurs', 'Rouge graduel', 'Vert graduel', 'Bleu graduel', 'Jaune graduel', 'Cyan graduel', 'Violet graduel',
  'Blanc graduel', 'Fondu rouge/vert', 'Fondu rouge/bleu', 'Fondu vert/bleu', 'Fondu arc-en-ciel', 'Strobe couleurs',
  'Strobe rouge', 'Strobe vert', 'Strobe bleu', 'Strobe jaune', 'Strobe cyan', 'Strobe violet', 'Strobe blanc',
  'Saut de couleurs', 'Saut 3 couleurs',
]);

export const driver: Driver = simple({
  power: (on) => [0x69, 0x96, 0x02, 0x01, on ? 1 : 0],
  color: (rgb, level) => {
    const { r, g, b } = scale(rgb, level);
    return [0x69, 0x96, 0x05, 0x02, r, g, b];
  },
  // 1 = rapide, 10 = lent. Au-delà, le ruban réagit bizarrement.
  effect: (id, speed) => [[0x69, 0x96, 0x03, 0x03, id, clamp(10 - ((speed - 1) / 99) * 9, 1, 10)]],
  effects: EFFECTS,
});
