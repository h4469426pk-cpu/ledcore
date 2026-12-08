/**
 * Lampes Philips Hue Bluetooth, sans pont. Écrit d'après le projet flip-dots/HueBLE (MIT). Pas encore essayé ici sur un vrai appareil.
 * Suite de champs : numéro, longueur, valeur (petit-boutiste).
 * La lampe doit d'abord être en mode association (app Hue, réglage pour assistant vocal) ; iOS demande alors de jumeler.
 */
import { clamp, simple } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'philips-hue',
  name: 'Philips Hue (Bluetooth)',
  brand: 'Philips Hue',
  author: 'LEDCore',
  version: '1.0',
  icon: 'lightbulb.fill',
  keywords: ['Hue'],
  serviceUUIDs: ['FE0F'],
  ble: { service: '932C32BD-0000-47A2-835A-A8D455B859DD', write: '932C32BD-0007-47A2-835A-A8D455B859DD', notify: '932C32BD-0007-47A2-835A-A8D455B859DD', writeMode: 'withResponse', intervalMs: 100 },
};

const word = (value: number) => [value & 0xff, value >> 8];

/** sRGB → coordonnées CIE xy. Le noir n'a pas de teinte : blanc D65. */
function xy({ r, g, b }: { r: number; g: number; b: number }): number[] {
  const [R, G, B] = [r, g, b].map((v) => (v / 255 > 0.04045 ? ((v / 255 + 0.055) / 1.055) ** 2.4 : v / 255 / 12.92)) as [number, number, number];
  const X = 0.4124 * R + 0.3576 * G + 0.1805 * B;
  const Y = 0.2126 * R + 0.7152 * G + 0.0722 * B;
  const sum = X + Y + 0.0193 * R + 0.1192 * G + 0.9505 * B;
  const [x, y] = sum === 0 ? [0.3127, 0.329] : [X / sum, Y / sum];
  return [0x04, 0x04, ...word(Math.floor(x * 0xffff)), ...word(Math.floor(y * 0xffff))];
}

const level254 = (level: number) => [0x02, 0x01, clamp((level * 254) / 100, 1, 254)];
/** Une couleur n'arrête pas un effet : il faut le dire. Pas envoyé sinon, les anciennes lampes n'ont pas ce champ. */
const stop = (kind: string) => (kind === 'effect' ? [0x06, 0x01, 0x00] : []);

export const driver: Driver = simple({
  power: (on) => [0x01, 0x01, on ? 1 : 0],
  color: (rgb, _level, state) => [...xy(rgb), ...stop(state.look.kind)],
  brightness: level254,
  // En mireds, 153 à 500.
  white: (kelvin, _level, state) => [0x03, 0x02, ...word(clamp(1_000_000 / kelvin, 153, 500)), ...stop(state.look.kind)],
  effect: (id, speed, level, state) => [[
    0x01, 0x01, 0x01, ...level254(level), ...xy(state.rgb), 0x06, 0x01, id, 0x08, 0x01, clamp((speed * 254) / 100, 0, 254),
  ]],
  effects: [
    { id: 1, name: 'Bougie' }, { id: 2, name: 'Cheminée' }, { id: 3, name: 'Prisme' }, { id: 9, name: 'Lever de soleil' },
    { id: 10, name: 'Étincelles' }, { id: 11, name: 'Opale' }, { id: 12, name: 'Scintillement' }, { id: 13, name: 'Coucher de soleil' },
    { id: 14, name: 'Sous l’eau' }, { id: 15, name: 'Cosmos' }, { id: 16, name: 'Rayon de soleil' }, { id: 17, name: 'Enchantement' },
  ],
  /** Seul l'allumage est repris : l'écho de la luminosité ferait reculer le curseur. */
  decode(state, bytes) {
    for (let i = 0; i + 2 < bytes.length; i += 2 + bytes[i + 1]!) {
      if (bytes[i] === 0x01 && bytes[i + 1] === 1) return { ...state, power: bytes[i + 2] === 1 };
    }
    return null;
  },
});
