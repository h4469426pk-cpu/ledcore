/**
 * Panneaux vidéo Neewer à deux blancs (app Neewer). `78`, commande, longueur, données, somme.
 * Écrit d'après le projet NeewerLite-Python (MIT). Pas encore essayé ici sur un vrai appareil.
 */
import { clamp, simple, sum8 } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'neewer-cct',
  name: 'Neewer Bicolore (Panneaux vidéo)',
  brand: 'Neewer',
  author: 'LEDCore',
  version: '1.0',
  icon: 'light.panel.fill',
  keywords: ['SNL480', 'SNL530', 'SNL660', 'SNL960', 'SNL1320', 'SNL1920', 'SRP16', 'SRP18', 'WRP18', 'ZRP16', 'NL140'],
  serviceUUIDs: [],
  ble: { service: '69400001-B5A3-F393-E0A9-E50E24DCCA99', write: '69400002-B5A3-F393-E0A9-E50E24DCCA99', notify: '', writeMode: 'withoutResponse', intervalMs: 50 },
};

const seal = (bytes: number[]) => [...bytes, sum8(bytes)];

export const driver: Driver = simple({
  power: (on) => seal([0x78, 0x81, 0x01, on ? 1 : 2]),
  brightness: (level) => seal([0x78, 0x82, 0x01, level]),
  white: (kelvin) => seal([0x78, 0x83, 0x01, clamp(kelvin / 100, 32, 56)]),
});
