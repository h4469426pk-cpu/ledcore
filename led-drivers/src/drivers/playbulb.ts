/**
 * MiPow Playbulb séries BTL2xx à BTL5xx : Rainbow, Smart, Spot, Candle, String…
 * Écrit d'après le projet Heckie75/Mipow-Playbulb-BTL201 (MIT). Pas encore essayé ici sur un vrai appareil.
 * 4 octets : blanc, rouge, vert, bleu. Tout à zéro éteint l'ampoule. Les effets passent par un autre canal (FFFB) : pas repris.
 */
import { scale, simple } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'playbulb',
  name: 'MiPow Playbulb',
  brand: 'MiPow',
  author: 'LEDCore',
  version: '1.0',
  icon: 'lightbulb.fill',
  keywords: ['PLAYBULB'],
  serviceUUIDs: [],
  ble: { service: '', write: 'FFFC', notify: '', writeMode: 'auto', intervalMs: 40 },
};

export const driver: Driver = simple({
  color: (rgb, level) => {
    const { r, g, b } = scale(rgb, level);
    return [0x00, r, g, b];
  },
});
