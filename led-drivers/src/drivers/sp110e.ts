/**
 * Contrôleur SP110E pour rubans adressables WS2811, SK6812 et autres (app LED Hue).
 * Écrit d'après le projet roslovets/SP110E (MIT). Pas encore essayé ici sur un vrai appareil.
 * Trames de 4 octets : 3 de données, puis la commande. Le type de puce et le nombre de LED se règlent dans l'app d'origine.
 */
import { byte, simple } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'sp110e',
  name: 'SP110E (Rubans adressables)',
  brand: 'SP110E',
  author: 'LEDCore',
  version: '1.0',
  icon: 'light.strip.2.fill',
  keywords: ['SP110E'],
  serviceUUIDs: [],
  ble: { service: 'FFE0', write: 'FFE1', notify: '', writeMode: 'auto', intervalMs: 40 },
};

export const driver: Driver = simple({
  power: (on) => [0x00, 0x00, 0x00, on ? 0xaa : 0xab],
  color: ({ r, g, b }) => [r, g, b, 0x1e],
  brightness: (level) => [byte((level * 255) / 100), 0x00, 0x00, 0x2a],
  effect: (id, speed) => [[id, 0x00, 0x00, 0x2c], [byte((speed * 255) / 100), 0x00, 0x00, 0x03]],
  // Les 121 effets n'ont pas de nom connu.
  effects: [{ id: 1, name: 'Effet 1' }],
  effectIdRange: [1, 121],
});
