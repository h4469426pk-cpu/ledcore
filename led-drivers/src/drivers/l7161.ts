/**
 * Contrôleur de ruban L7161 (app Hi Lighting). Trames `55`, longueur variable, sans checksum.
 * Écrit d'après jukkas/L7161-rgb-led-strip-ble-controller. Pas encore essayé ici sur un vrai appareil.
 * Ses scènes et sa commande de luminosité ne sont pas connues : la luminosité est appliquée à la couleur.
 */
import { scale, simple } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'l7161',
  name: 'L7161 / Hi Lighting (Rubans LED)',
  brand: 'Hi Lighting',
  author: 'LEDCore',
  version: '1.0',
  icon: 'light.strip.2.fill',
  keywords: ['L7161'],
  serviceUUIDs: [],
  ble: { service: '6E400001-B5A3-F393-E0A9-E50E24DCCA9E', write: '6E400002-B5A3-F393-E0A9-E50E24DCCA9E', notify: '', writeMode: 'withResponse', intervalMs: 40 },
};

export const driver: Driver = simple({
  power: (on) => [0x55, 0x01, 0x02, on ? 1 : 0],
  color: (rgb, level) => {
    const { r, g, b } = scale(rgb, level);
    return [0x55, 0x07, 0x01, r, g, b];
  },
});
