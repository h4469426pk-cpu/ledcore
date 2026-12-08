/**
 * Contrôleurs Dream pour rubans adressables. Couleurs du protocole Triones, effets à part.
 * Écrit d'après le projet Bluetooth-Devices/led-ble (Apache 2.0). Pas encore essayé ici sur un vrai appareil.
 * led-ble cherche le canal d'écriture parmi plusieurs : celui de Triones est supposé ici.
 */
import { byte, scale, simple } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'dream',
  name: 'Dream (Rubans adressables)',
  brand: 'Dream',
  author: 'LEDCore',
  version: '1.0',
  icon: 'light.strip.2.fill',
  keywords: ['Dream~', 'Dream-'],
  serviceUUIDs: [],
  ble: { service: 'FFD5', write: 'FFD9', notify: 'FFD4', writeMode: 'auto', intervalMs: 40 },
};

export const driver: Driver = simple({
  power: (on) => [0xcc, on ? 0x23 : 0x24, 0x33],
  color: (rgb, level) => {
    const { r, g, b } = scale(rgb, level);
    return [0x56, r, g, b, 0x00, 0xf0, 0xaa];
  },
  effect: (id, speed, level) => [[0x9e, 0x00, id, byte((speed * 255) / 100), byte((level * 255) / 100), 0x00, 0xe9]],
  // Les 255 effets n'ont pas de nom connu.
  effects: [{ id: 0, name: 'Effet 1' }],
  effectIdRange: [0, 254],
  query: [0xef, 0x01, 0x77],
  // `66 ?? 23|24 … 99` : seul l'allumage est repris, la couleur reçue est déjà atténuée.
  decode: (state, bytes) =>
    bytes.length === 12 && bytes[0] === 0x66 && bytes[11] === 0x99 && (bytes[2] === 0x23 || bytes[2] === 0x24)
      ? { ...state, power: bytes[2] === 0x23 }
      : null,
});
