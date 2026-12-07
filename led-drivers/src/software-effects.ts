/** Effets calculés par l'iPhone et envoyés comme de simples couleurs : identiques et synchrones sur tous les modèles. */
import { byte, scale } from './bytes.ts';
import type { RGB } from './types.ts';

export interface SoftwareEffect {
  id: string;
  name: string;
  /** Part de la couleur choisie, au lieu de ses propres teintes. */
  usesColor: boolean;
  /** Durée d'un cycle à la vitesse 1 et à la vitesse 100. */
  slowestMs: number;
  fastestMs: number;
}

export const softwareEffects: SoftwareEffect[] = [
  { id: 'breathe', name: 'Respiration', usesColor: true, slowestMs: 12_000, fastestMs: 1_500 },
  { id: 'rainbow', name: 'Arc-en-ciel', usesColor: false, slowestMs: 60_000, fastestMs: 3_000 },
  { id: 'wave', name: 'Vague', usesColor: false, slowestMs: 60_000, fastestMs: 3_000 },
  { id: 'fire', name: 'Feu', usesColor: false, slowestMs: 8_000, fastestMs: 1_500 },
];

export interface EffectFrame {
  /** Cycles écoulés, partie décimale comprise. */
  phase: number;
  rgb: RGB;
  /** Rang de l'appareil dans le groupe, pour les effets qui se propagent. */
  index: number;
  count: number;
}

const wave = (cycles: number) => Math.sin(cycles * 2 * Math.PI);

function hue(turns: number): RGB {
  const channel = (offset: number) => {
    const k = (((turns + offset) % 1) + 1) % 1;
    return byte(255 * Math.min(1, Math.max(0, Math.abs(k * 6 - 3) - 1)));
  };
  return { r: channel(0), g: channel(2 / 3), b: channel(1 / 3) };
}

export function renderEffect(id: string, { phase, rgb, index, count }: EffectFrame): RGB {
  switch (id) {
    case 'breathe':
      return scale(rgb, 52.5 - 47.5 * Math.cos(phase * 2 * Math.PI)); // 5 à 100 %, jamais éteint
    case 'rainbow':
      return hue(phase);
    case 'wave':
      return hue(phase + index / Math.max(1, count));
    case 'fire': {
      const level = 0.65 + 0.2 * wave(3 * phase + index * 0.37) + 0.15 * wave(4.1 * phase + index * 0.71);
      return { r: byte(255 * level), g: byte(95 * level * level), b: byte(8 * level) };
    }
    default:
      throw new Error(`Effet inconnu : ${id}`);
  }
}
