/**
 * Panneaux vidéo Neewer RGB (app Neewer). `78`, commande, longueur, données, somme.
 * Écrit d'après les projets NeewerLite et NeewerLite-Python (MIT). Pas encore essayé ici sur un vrai appareil.
 * Les modèles « Infinity » (RGB1, RGB1200, SL90, CB60…) exigent l'adresse MAC dans chaque trame, qu'iOS ne donne pas : non pris en charge.
 */
import { clamp, effectList, simple, sum8, toHsv } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'neewer-rgb',
  name: 'Neewer RGB (Panneaux vidéo)',
  brand: 'Neewer',
  author: 'LEDCore',
  version: '1.0',
  icon: 'light.panel.fill',
  keywords: ['RGB176', 'RGB18', 'RGB190', 'RGB450', 'RGB480', 'RGB530', 'RGB650', 'RGB660', 'RGB960', 'RGB-P200', 'RGB-P280', 'SL70', 'SL-70', 'SL80', 'SL-80'],
  serviceUUIDs: [],
  ble: { service: '69400001-B5A3-F393-E0A9-E50E24DCCA99', write: '69400002-B5A3-F393-E0A9-E50E24DCCA99', notify: '', writeMode: 'withoutResponse', intervalMs: 50 },
};

const seal = (bytes: number[]) => [...bytes, sum8(bytes)];

export const driver: Driver = simple({
  power: (on) => seal([0x78, 0x81, 0x01, on ? 1 : 2]),
  color: (rgb, level) => {
    const { h, s, v } = toHsv(rgb);
    return seal([0x78, 0x86, 0x04, h & 0xff, h >> 8, s, Math.round((v * level) / 100)]);
  },
  // En centaines de kelvins. 3200 à 5600 K : la plage commune à tous ces modèles.
  white: (kelvin, level) => seal([0x78, 0x87, 0x02, level, clamp(kelvin / 100, 32, 56)]),
  // Pas de vitesse.
  effect: (id, _speed, level) => [seal([0x78, 0x88, 0x02, level, id])],
  effects: effectList(1, ['Police', 'Ambulance', 'Pompiers', 'Feu d’artifice', 'Fête', 'Bougie', 'Paparazzi', 'Écran de télé', 'Éclairs']),
});
