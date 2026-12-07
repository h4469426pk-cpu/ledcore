import assert from 'node:assert/strict';
import { test } from 'node:test';
import { driver as bar } from '../src/drivers/magic-light-bar.ts';
import { driver as strip } from '../src/drivers/zengge-lednetwf.ts';
import { initialState, toHex } from '../src/bytes.ts';
import { buildFrame, withFormulas, type Formulas, type Token } from '../src/formulas.ts';
import { check, install } from '../src/index.ts';
import type { Command, DeviceState, Driver } from '../src/types.ts';

const COLOR: Token[] = [0x7e, 0x00, 0x05, 0x03, 'r', 'g', 'b', 0x00, 0xef];

function play(formulas: Formulas, commands: Command[], base?: Driver, start: Partial<DeviceState> = {}) {
  const driver = withFormulas(base, formulas);
  let state = { ...initialState(), ...start };
  const frames = commands.map((command) => {
    const result = driver.encode(state, command);
    state = result.state;
    return result.writes.map((w) => toHex(w.bytes)).join(' | ');
  });
  return { frames, state, driver };
}

test('chaque bloc donne un octet', () => {
  const values = { r: 1, g: 2, b: 3, brightness: 50, speed: 100, effect: 9, seq: 0x1ff };
  assert.equal(toHex(buildFrame(['r', 'g', 'b', 'brightness', 'brightness255', 'speed', 'speed255', 'effect', 'seq'], values)), '01 02 03 32 80 64 ff 09 ff');
});

test('le checksum couvre ce qui le précède, la fin reste après lui', () => {
  const sealed = (kind: 'sum' | 'xor' | 'crc8', from = 0) => toHex(buildFrame([1, 2, 3, { algorithm: { kind }, from }, 0xef], {}));
  assert.equal(sealed('sum'), '01 02 03 06 ef');
  assert.equal(sealed('sum', 1), '01 02 03 05 ef');
  assert.equal(sealed('xor'), '01 02 03 00 ef');
  assert.equal(sealed('crc8'), '01 02 03 48 ef');
  assert.throws(() => buildFrame([{ algorithm: { kind: 'sum' } }], {}), /suivre/);
  assert.throws(() => buildFrame([], {}), /1 à/);
  assert.throws(() => buildFrame(['x' as Token], {}), /inconnu/);
});

test('une formule redonne la trame du vrai ruban', () => {
  const tokens: Token[] = [0x00, 'seq', 0x80, 0x00, 0x00, 0x08, 0x09, 0x0b, 0x31, 'r', 'g', 'b', 0x00, 0x00, 0x0f, { algorithm: { kind: 'sum' }, from: 8 }];
  const command: Command = { type: 'color', r: 200, g: 10, b: 60 };
  assert.deepEqual(play({ setColor: tokens }, [command], undefined, { seq: 5 }).frames[0], toHex(strip.encode({ ...initialState(), seq: 5 }, command).writes[0]!.bytes));
});

test('une couleur suffit à un pilote complet', () => {
  const { frames, state } = play({ setColor: COLOR }, [
    { type: 'color', r: 200, g: 100, b: 0 }, { type: 'brightness', value: 50 }, { type: 'power', on: false }, { type: 'power', on: true },
  ]);
  assert.deepEqual(frames, ['7e 00 05 03 c8 64 00 00 ef', '7e 00 05 03 64 32 00 00 ef', '7e 00 05 03 00 00 00 00 ef', '7e 00 05 03 64 32 00 00 ef']);
  assert.deepEqual(state.rgb, { r: 200, g: 100, b: 0 });
  install(undefined, { setColor: COLOR });
  assert.deepEqual(check().map((c) => c.command), ['power', 'color', 'white', 'brightness', 'raw']);
});

test('avec une trame de luminosité, la couleur n’est pas atténuée deux fois', () => {
  const { frames } = play({ setColor: COLOR, setBrightness: [1, 'brightness'] }, [{ type: 'brightness', value: 50 }, { type: 'color', r: 200, g: 0, b: 0 }]);
  assert.deepEqual(frames, ['01 32', '7e 00 05 03 c8 00 00 00 ef']);
});

test('les formules remplacent une fonction d’un pilote existant, pas les autres', () => {
  const { frames, driver } = play({ setColor: [1, 'r', 'g', 'b'], effects: [{ id: 1, name: 'Arc' }, { id: 7, name: 'Pluie' }] },
    [{ type: 'color', r: 1, g: 2, b: 3 }, { type: 'power', on: true }, { type: 'brightness', value: 20 }, { type: 'effect', id: 1 }], bar);
  assert.deepEqual(frames, ['01 01 02 03', '7e 04 04 f0 00 01 ff 00 ef', '7e 04 01 14 01 ff ff 00 ef', '7e 05 03 01 06 ff ff 00 ef']);
  assert.deepEqual(driver.effects?.map((e) => e.name), ['Arc', 'Pluie']);
  assert.ok(driver.commands.includes('setSchedule'));
  for (const base of [bar, strip]) {
    install(base, { setPowerOn: [1], setPowerOff: [2], setColor: COLOR, setBrightness: ['brightness'], setEffect: ['effect', 'speed'] });
    check();
  }
});

test('un appareil éteint est rallumé, le compteur ne se répète pas', () => {
  const { frames, state } = play({ setPowerOn: [1, 'seq'], setPowerOff: [2, 'seq'], setEffect: [3, 'effect', 'speed', 'seq'] },
    [{ type: 'power', on: false }, { type: 'effect', id: 4, speed: 80 }, { type: 'effect', id: 5 }]);
  assert.deepEqual(frames, ['02 00', '01 01 | 03 04 50 02', '03 05 50 03']);
  assert.equal(state.seq, 4);
});

test('ON sans OFF ni couleur : refusé avec la raison', () => {
  assert.throws(() => install(undefined, { setPowerOn: [1] }), /ON et OFF/);
});
