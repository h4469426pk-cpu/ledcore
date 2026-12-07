import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';
import { initialState, parseHex, toHex } from '../src/core/bytes.ts';
import { magicLightBar as driver } from '../src/core/drivers/magic-light-bar.ts';
import { planFuzz } from '../src/core/drivers/generic-fuzzer.ts';
import type { Command, DeviceState, ScheduleInput } from '../src/core/types.ts';

const script = readFileSync(join(import.meta.dirname, '../../reference/magiclight/test-barre.js'), 'utf8');
/** Lit la trame dans le script d'origine : le test ne dépend pas d'une recopie. */
const original = (name: string) =>
  toHex(parseHex(new RegExp(`const ${name} = (?:Buffer\\.from\\()?\\[([^\\]]+)\\]`).exec(script)![1]!));

const send = (command: Command, state: Partial<DeviceState> = {}) => driver.encode({ ...initialState(), ...state }, command);
const hex = (command: Command, state?: Partial<DeviceState>) => send(command, state).writes.map((w) => toHex(w.bytes));

test('init = cmdInit du script, à la même heure (mardi 22:05:30), suivi de 500 ms', () => {
  const { writes } = send({ type: 'connect', now: new Date(2026, 7, 11, 22, 5, 30).getTime() });
  assert.deepEqual(writes.map((w) => toHex(w.bytes)), [original('cmdInit')]);
  assert.equal(writes[0]!.delayAfterMs, 500);
});

test('dimanche = jour 7', () => {
  assert.equal(send({ type: 'syncClock', now: new Date(2026, 7, 16, 0, 0, 0).getTime() }).writes[0]!.bytes[6], 7);
});

test('ON = cmdOn du script', () => assert.deepEqual(hex({ type: 'power', on: true }), [original('cmdOn')]));
test('effet 1 = trameDeBase du script', () => assert.deepEqual(hex({ type: 'effect', id: 1 }), [original('trameDeBase')]));

for (const [name, command, expected] of [
  ['OFF', { type: 'power', on: false }, ['7e 04 04 00 00 00 ff 00 ef']],
  ['couleur', { type: 'color', r: 255, g: 128, b: 1 }, ['7e 00 05 03 ff 80 01 00 ef']],
  ['luminosité', { type: 'brightness', value: 50 }, ['7e 04 01 32 01 ff ff 00 ef']],
  ['effet, vitesse et luminosité', { type: 'effect', id: 0x10, speed: 80, brightness: 20 },
    ['7e 05 03 10 06 ff ff 00 ef', '7e 04 02 50 ff ff ff 00 ef', '7e 04 01 14 01 ff ff 00 ef']],
] as [string, Command, string[]][]) {
  test(`${name} (confirmé sur la barre)`, () => {
    assert.deepEqual(hex(command), expected);
    assert.ok(send(command).writes.every((w) => w.verified));
  });
}

test('blancs mélangés en RGB, teintes réglées sur la barre', () => {
  assert.deepEqual(hex({ type: 'white', kelvin: 2000 }), ['7e 00 05 03 ff 89 0e 00 ef']);
  assert.deepEqual(hex({ type: 'white', kelvin: 7000 }), ['7e 00 05 03 c3 e1 ff 00 ef']);
  assert.equal(send({ type: 'white', kelvin: 2000 }).writes[0]!.verified, true);
  assert.ok(!driver.info.unverifiedCommands.includes('white'));
  const reds = [2000, 3000, 4000, 5000, 6000, 7000].map((kelvin) => send({ type: 'white', kelvin }).writes[0]!.bytes[4]!);
  assert.deepEqual(reds, reds.toSorted((a, b) => b - a), 'le rouge ne remonte jamais en allant vers le froid');
});

test('rallume la barre avant une couleur si on la sait éteinte', () => {
  assert.deepEqual(hex({ type: 'color', r: 1, g: 2, b: 3 }, { power: false }), [original('cmdOn'), '7e 00 05 03 01 02 03 00 ef']);
});

test('commande non prise en charge : erreur explicite', () => {
  assert.throws(() => send({ type: 'candle' }), /non prise en charge/);
});

test('reconnaissance : nom = certain, service FFF0 seul = à confirmer', () => {
  assert.equal(driver.match({ name: 'MELK-OC21   F2' })?.confidence, 'certain');
  assert.equal(driver.match({ serviceUUIDs: ['FFF0'] })?.confidence, 'possible');
  assert.equal(driver.match({ name: 'Casque', serviceUUIDs: ['180F'] }), null);
});

test('le fuzzer reproduit exactement les envois de test-barre.js', () => {
  const steps = planFuzz({
    init: [{ hex: original('cmdInit'), delayMs: 500 }, { hex: original('cmdOn'), delayMs: 2000 }],
    base: original('trameDeBase'),
    indices: [4, 5, 6, 7],
    mode: { kind: 'list', values: [0x01, 0x80] },
    delayMs: 5000,
    restoreDelayMs: 2000,
  });
  const expected: [string, number][] = [[original('cmdInit'), 500], [original('cmdOn'), 2000]];
  for (const index of [4, 5, 6, 7]) {
    for (const value of ['01', '80']) {
      const frame = original('trameDeBase').split(' ');
      frame[index] = value;
      expected.push([frame.join(' '), 5000]);
    }
    expected.push([original('trameDeBase'), 2000]);
  }
  assert.deepEqual(steps.map((s) => [toHex(s.bytes), s.delayAfterMs]), expected);
});

test('horaires elkbledom : un allumage, une extinction, à confirmer sur la barre', () => {
  const now = new Date(2026, 11, 7, 12, 0, 0).getTime();
  const set = (state: DeviceState, schedule: Partial<ScheduleInput>) => driver.encode(state, {
    type: 'setSchedule', now, schedule: { enabled: true, hour: 7, minute: 30, days: 0x1f, action: { kind: 'on' }, ...schedule },
  });
  const on = set(initialState(), {});
  assert.deepEqual(on.writes.map((w) => toHex(w.bytes)), ['7e 07 83 0c 00 00 01 ff ef', '7e 00 82 07 1e 00 00 9f ef']);
  assert.equal(on.writes[1]!.verified, false);
  assert.throws(() => set(on.state, {}), /qu’un horaire d’allumage/);
  assert.throws(() => set(on.state, { action: { kind: 'effect', id: 1, speed: 50 } }), /ne sait programmer/);
  assert.throws(() => set(initialState(), { days: 0 }), /au moins un jour/);

  const both = set(on.state, { hour: 23, minute: 0, days: 0x60, action: { kind: 'off' } });
  assert.equal(toHex(both.writes[1]!.bytes), '7e 00 82 17 00 00 01 e0 ef');
  assert.equal(both.state.schedules!.length, 2);
  assert.equal(toHex(set(both.state, { slot: 0, enabled: false }).writes[1]!.bytes), '7e 00 82 07 1e 00 00 1f ef');

  const moved = set(on.state, { slot: 0, action: { kind: 'off' } });
  assert.deepEqual(moved.writes.slice(1).map((w) => toHex(w.bytes)), ['7e 00 82 00 00 00 00 00 ef', '7e 00 82 07 1e 00 01 9f ef']);
  assert.deepEqual(moved.state.schedules!.map((s) => s.slot), [1]);

  const removed = driver.encode(both.state, { type: 'deleteSchedule', slot: 0 });
  assert.deepEqual(removed.writes.map((w) => toHex(w.bytes)), ['7e 00 82 00 00 00 00 00 ef']);
  assert.deepEqual(removed.state.schedules!.map((s) => s.slot), [1]);
});
