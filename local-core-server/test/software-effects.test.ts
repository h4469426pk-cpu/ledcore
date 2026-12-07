import assert from 'node:assert/strict';
import { test } from 'node:test';
import { renderEffect, softwareEffects } from '../src/core/software-effects.ts';

const red = { r: 255, g: 0, b: 0 };
const at = (id: string, phase: number, index = 0, count = 1) => renderEffect(id, { phase, rgb: red, index, count });

test('chaque effet donne des octets valides sur tout le cycle', () => {
  for (const { id } of softwareEffects) {
    for (let phase = 0; phase < 3; phase += 0.01) {
      const values = Object.values(at(id, phase, 2, 3));
      assert.ok(values.every((v) => Number.isInteger(v) && v >= 0 && v <= 255), `${id} ${phase} ${values}`);
      assert.ok(Math.max(...values) > 0, `${id} ne s'éteint jamais`);
    }
  }
});

test('respiration autour de la couleur choisie', () => {
  assert.deepEqual(at('breathe', 0), { r: 13, g: 0, b: 0 });
  assert.deepEqual(at('breathe', 0.5), red);
});

test("l'arc-en-ciel est synchrone, la vague est décalée", () => {
  assert.deepEqual(at('rainbow', 0), red);
  assert.deepEqual(at('rainbow', 1 / 3), { r: 0, g: 255, b: 0 });
  assert.deepEqual(at('rainbow', 2 / 3), { r: 0, g: 0, b: 255 });
  assert.deepEqual(at('rainbow', 0.2, 0, 3), at('rainbow', 0.2, 2, 3));
  assert.deepEqual(at('wave', 0, 1, 3), { r: 0, g: 255, b: 0 });
});

test('effet inconnu refusé', () => assert.throws(() => at('x', 0), /Effet inconnu/));
