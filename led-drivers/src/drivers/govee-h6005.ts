/**
 * Ampoule Govee H6005 : comme la H6004, mais luminosité sur 255.
 * Écrit d'après homebridge-govee (MIT) et les notes d'egold555/Govee-Reverse-Engineering. Pas encore essayé ici sur un vrai appareil.
 */
import { byte, kelvinToRgb, simple } from '../bytes.ts';
import type { Driver, Manifest } from '../types.ts';

export const manifest: Manifest = {
  id: 'govee-h6005',
  name: 'Govee H6005 (Ampoule LED)',
  brand: 'Govee',
  author: 'LEDCore',
  version: '1.0',
  icon: 'lightbulb.fill',
  keywords: ['H6005'],
  serviceUUIDs: [],
  ble: { service: '00010203-0405-0607-0809-0A0B0C0D1910', write: '00010203-0405-0607-0809-0A0B0C0D2B11', notify: '', writeMode: 'withoutResponse', intervalMs: 40 },
};

/** Complétée par des zéros jusqu'à 19 octets, puis XOR. */
function frame(...data: number[]): number[] {
  const body = [0x33, ...data, ...Array<number>(18 - data.length).fill(0)];
  return [...body, body.reduce((acc, b) => acc ^ b, 0)];
}

export const driver: Driver = simple({
  power: (on) => frame(0x01, on ? 1 : 0),
  color: ({ r, g, b }) => frame(0x05, 0x0d, r, g, b),
  brightness: (level) => frame(0x04, byte((level * 255) / 100)),
  // Teinte approchée, température exacte en kelvins, teinte répétée.
  white: (kelvin) => {
    const { r, g, b } = kelvinToRgb(kelvin);
    return frame(0x05, 0x0d, r, g, b, kelvin >> 8, kelvin & 0xff, r, g, b);
  },
});
