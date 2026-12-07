import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';
import { check, describe, encode, install } from '../src/index.ts';
import { driver as bar } from '../src/drivers/magic-light-bar.ts';
import { driver as strip } from '../src/drivers/zengge-lednetwf.ts';
import type { Driver } from '../src/types.ts';

const minimal = (change: object) => install({ commands: ['power'], encode: (state: object) => ({ state, writes: [{ bytes: [1] }] }), ...change } as unknown as Driver);
beforeEach(() => minimal({}));

test('les pilotes intégrés passent le contrôle', () => {
  for (const driver of [bar, strip]) {
    install(driver);
    assert.equal(check()[0]?.command, 'connect');
  }
});

test('un pilote minimal suffit, les champs absents sont complétés', () => {
  assert.deepEqual(check(), [{ command: 'power', frames: ['01', '01'] }]);
  assert.deepEqual(describe(), { commands: ['power'], unverifiedCommands: [], effects: [], effectIdRange: [], schedules: null });
  assert.deepEqual(encode(null, { type: 'power', on: true }).writes, [{ bytes: [1], delayAfterMs: 0, coalesce: null, verified: true }]);
});

test('le contrôle refuse un pilote fautif', () => {
  assert.throws(() => install(undefined as unknown as Driver), /const driver/);
  assert.throws(() => minimal({ commands: [] }), /power/);
  for (const [change, reason] of [
    [{ commands: ['power', 'danse'] }, /danse/],
    [{ encode: () => undefined }, /state, writes/],
    [{ encode: (state: object) => ({ state, writes: [{ bytes: [256] }] }) }, /0 à 255/],
    [{ encode: () => { throw new Error('refus'); } }, /refus/],
    [{ decode: () => 3 }, /decode/],
    [{ match: (ad: { name: string }) => ad.name.length }, TypeError],
  ] as [object, RegExp][]) {
    minimal(change);
    assert.throws(() => check(), reason);
  }
});
