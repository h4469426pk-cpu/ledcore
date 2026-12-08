/** Pilotes intégrés, dans l'ordre affiché par l'app. Ajouter un pilote : son fichier dans `src/drivers`, puis son identifiant ici. */
import type { Driver, Manifest } from './src/types.ts';

const IDS = [
  'zengge-lednetwf', 'magic-light-bar', 'elk-bledom', 'elk-bulb', 'led-lamp', 'jackyled',
  'triones', 'magic-blue', 'dream', 'bj-led', 'l7161', 'sp110e', 'govee-h6001', 'govee-strip', 'govee-bulb',
  'govee-h6005', 'govee-rgbic', 'govee-rgbic-100', 'philips-hue', 'neewer-rgb', 'neewer-cct',
  'neewer-home', 'playbulb', 'x-rocker', 'dmrrba',
];

export const builtins: { manifest: Manifest; driver: Driver }[] = await Promise.all(IDS.map((id) => import(`./src/drivers/${id}.ts`)));
