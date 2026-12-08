/**
 * Govee RGBIC à segments, luminosité sur 255 : H6053, H6072, H6199, H617A. Toute la lampe prend la même couleur.
 * Écrit d'après homebridge-govee (MIT) et les notes d'egold555/Govee-Reverse-Engineering. Pas encore essayé ici sur un vrai appareil.
 * Les modèles récents chiffrent leurs échanges et ignorent ces trames.
 */
import { byte, kelvinToRgb, simple } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'govee-rgbic',
  name: 'Govee RGBIC (H6199, H617A…)',
  brand: 'Govee',
  author: 'LEDCore',
  version: '1.0',
  icon: 'light.strip.2.fill',
  keywords: ['H6053', 'H6072', 'H6199', 'H617A'],
  serviceUUIDs: [],
  ble: { service: '00010203-0405-0607-0809-0A0B0C0D1910', write: '00010203-0405-0607-0809-0A0B0C0D2B11', notify: '', writeMode: 'withoutResponse', intervalMs: 40 },
};

/** Complétée par des zéros jusqu'à 19 octets, puis XOR. */
function frame(...data: number[]): number[] {
  const body = [0x33, ...data, ...Array<number>(18 - data.length).fill(0)];
  return [...body, body.reduce((acc, b) => acc ^ b, 0)];
}

// `ff 7f` : tous les segments.
export const driver: Driver = simple({
  power: (on) => frame(0x01, on ? 1 : 0),
  color: ({ r, g, b }) => frame(0x05, 0x15, 0x01, r, g, b, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0x7f),
  brightness: (level) => frame(0x04, byte((level * 255) / 100)),
  white: (kelvin) => {
    const { r, g, b } = kelvinToRgb(kelvin);
    return frame(0x05, 0x15, 0x01, 0xff, 0xff, 0xff, kelvin >> 8, kelvin & 0xff, r, g, b, 0xff, 0x7f);
  },
});
