/** Pilotes bâtis sur `simple` : nos trames face à celles de leurs sources (captures ou tables des projets cités dans chaque pilote). */
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { builtins } from '../builtins.ts';
import { initialState, parseHex, toHex, toHsv } from '../src/bytes.ts';
import type { Command, DeviceState } from '../src/types.ts';

const driver = (id: string) => builtins.find(({ manifest }) => manifest.id === id)!.driver;
const run = (id: string, command: Command, state: Partial<DeviceState> = {}) => driver(id).encode({ ...initialState(), ...state }, command);
const hex = (id: string, command: Command, state?: Partial<DeviceState>) => run(id, command, state).writes.map((w) => toHex(w.bytes));

const on: Command = { type: 'power', on: true };
const off: Command = { type: 'power', on: false };
const color = (r: number, g: number, b: number): Command => ({ type: 'color', r, g, b });
const level = (value: number): Command => ({ type: 'brightness', value });
const white = (kelvin: number): Command => ({ type: 'white', kelvin });
const effect = (id: number, speed: number): Command => ({ type: 'effect', id, speed });
const half = { brightness: 50 };

for (const [id, command, expected, state] of [
  ['elk-bledom', on, ['7e0404f00001ff00ef']],
  ['elk-bledom', off, ['7e0404000000ff00ef']],
  ['elk-bledom', color(1, 2, 3), ['7e0705030102030aef']],
  ['elk-bledom', level(50), ['7e04013201ff0201ef']],
  ['elk-bledom', effect(138, 80), ['7e07038a03ffff00ef', '7e07025000000000ef']],
  ['elk-bulb', on, ['7e00040100000000ef']],
  ['elk-bulb', level(50), ['7e040132ff00ff00ef']],
  ['led-lamp', off, ['7eff0400ffffffffef']],
  ['led-lamp', color(1, 2, 3), ['7eff0503010203ffef']],
  ['x-rocker', on, ['7bff0401ffffffffbf']],
  ['x-rocker', color(1, 2, 3), ['7bff0503010203ffbf']],
  ['jackyled', on, ['7e040401ffffff00ef']],
  ['jackyled', color(1, 2, 3), ['7e07050301030200ef']],
  ['jackyled', level(63), ['7e04013fffffff00ef']],
  ['jackyled', effect(156, 80), ['7e05039c03ffff00ef', '7e040250ffffff00ef']],
  ['triones', on, ['cc2333']],
  ['triones', color(0x5a, 0, 0x9d), ['565a009d00f0aa']],
  ['triones', color(200, 100, 0), ['5664320000f0aa'], half],
  ['triones', effect(0x27, 1), ['bb271f44']],
  ['triones', effect(0x27, 100), ['bb270144']],
  ['magic-blue', off, ['cc2433']],
  ['bj-led', on, ['6996020101']],
  ['bj-led', color(0x7f, 0, 0), ['699605027f0000']],
  ['bj-led', effect(2, 100), ['699603030201']],
  ['bj-led', effect(2, 1), ['69960303020a']],
  ['sp110e', on, ['000000aa']],
  ['sp110e', color(1, 2, 3), ['0102031e']],
  ['sp110e', level(100), ['ff00002a']],
  ['dmrrba', color(1, 2, 3), ['5a0701010203']],
  ['playbulb', color(255, 0, 0), ['00ff0000']],
  ['playbulb', off, ['00000000']],
  ['playbulb', on, ['00643200'], { ...half, power: false, rgb: { r: 200, g: 100, b: 0 } }],
  ['philips-hue', on, ['010101']],
  ['philips-hue', level(100), ['0201fe']],
  ['philips-hue', white(3333), ['03022c01']],
  ['philips-hue', white(3333), ['03022c01060100'], { look: { kind: 'effect', id: 1, speed: 50 } }],
  ['neewer-rgb', on, ['78810101fb']],
  ['neewer-rgb', off, ['78810102fc']],
  ['neewer-rgb', color(187, 128, 255), ['7886040c01323273'], half],
  ['neewer-cct', on, ['78810101fb']],
  ['neewer-home', on, ['7a0a010186']],
  ['neewer-home', off, ['7a0a010287']],
  ['neewer-home', white(3200), ['7a0c06320020000100df'], half],
  ['govee-h6001', on, ['3301010000000000000000000000000000000033']],
  ['govee-h6001', color(0x8b, 0, 255), ['3305028b00ff00ff891200000000000000000024']],
  ['govee-h6001', level(18), ['33042e0000000000000000000000000000000019']],
  ['govee-h6001', white(2200), ['330502ffffff01ff932c0000000000000000008a']],
  ['govee-strip', on, ['3301010000000000000000000000000000000033']],
  ['govee-strip', color(0, 0, 255), ['3305020000ff00000000000000000000000000cb']],
  ['govee-strip', effect(0x0f, 50), ['3305040f0000000000000000000000000000003d']],
  ['govee-strip', level(1), ['3304140000000000000000000000000000000023']],
  ['l7161', on, ['55010201']],
  ['l7161', off, ['55010200']],
  ['l7161', color(0, 255, 0), ['55070100ff00']],
  ['dream', color(255, 0, 0), ['56ff000000f0aa']],
  ['dream', effect(4, 100), ['9e0004ff8000e9'], half],
  ['govee-bulb', color(255, 0, 0), ['33050dff000000000000000000000000000000c4']],
  ['govee-bulb', level(100), ['3304640000000000000000000000000000000053']],
  ['govee-h6005', level(100), ['3304ff00000000000000000000000000000000c8']],
  ['govee-rgbic-100', level(50), ['3304320000000000000000000000000000000005']],
] as [string, Command, string[], Partial<DeviceState>?][]) {
  test(`${id} : ${JSON.stringify(command)}`, () => assert.deepEqual(hex(id, command, state), expected.map((frame) => toHex(parseHex(frame)))));
}

test('Govee RGBIC : couleur sur tous les segments, XOR final', () => {
  const frame = run('govee-rgbic', color(1, 2, 3)).writes[0]!.bytes;
  assert.equal(toHex(frame.slice(0, 14)), '33 05 15 01 01 02 03 00 00 00 00 00 ff 7f');
  assert.equal(frame.length, 20);
  assert.equal(frame.reduce((a, b) => a ^ b, 0), 0);
});

test('Govee 0d : 2700 K = 0a 8c, teinte répétée', () => {
  const frame = run('govee-bulb', white(2700)).writes[0]!.bytes;
  assert.deepEqual(frame.slice(6, 8), [0x0a, 0x8c]);
  assert.deepEqual(frame.slice(3, 6), frame.slice(8, 11));
});

test('Neewer Home : bleu à 100 %', () => {
  const frame = run('neewer-home', color(0, 0, 255)).writes[0]!.bytes;
  assert.equal(toHex(frame.slice(0, -1)), '7a 0d 00 0a 64 00 01 64 00 f0 64 00 01 00');
  assert.equal(frame.at(-1), frame.slice(0, -1).reduce((a, b) => a + b, 0) & 0xff);
});

test('Hue : le rouge sRGB est en x 0,64 y 0,33', () => {
  const [tag, size, x0, x1, y0, y1] = run('philips-hue', color(255, 0, 0)).writes[0]!.bytes as [number, number, number, number, number, number];
  assert.deepEqual([tag, size], [4, 4]);
  assert.ok(Math.abs((x0 + x1 * 256) / 0xffff - 0.64) < 0.001 && Math.abs((y0 + y1 * 256) / 0xffff - 0.33) < 0.001);
});

test('l’allumage reçu est repris, le reste ignoré', () => {
  const power = (id: string, frame: string) => driver(id).decode!(initialState(), parseHex(frame))?.power;
  assert.equal(power('triones', '66 15 23 41 20 00 ff 00 00 00 06 99'), true);
  assert.equal(power('triones', '66 15 24 34 20 10 ff 00 00 00 06 99'), false);
  assert.equal(power('triones', '66 15 23'), undefined);
  assert.equal(power('philips-hue', '01 01 01 02 01 50 04 04 9b c5 4f 36 06 01 01 08 01 5e'), true);
  assert.equal(power('philips-hue', '02 01 50 01 01 00'), false);
  assert.equal(power('philips-hue', '02 00 00'), undefined);
});

test('une lampe éteinte est rallumée avant une couleur', () => {
  assert.deepEqual(hex('triones', color(1, 2, 3), { power: false }), ['cc 23 33', '56 01 02 03 00 f0 aa']);
  assert.deepEqual(hex('playbulb', color(1, 2, 3), { power: false }), ['00 01 02 03'], 'sans trame d’allumage, la couleur suffit');
});

test('commande absente du protocole : erreur explicite', () => {
  assert.throws(() => run('neewer-cct', color(1, 2, 3)), /non prise en charge/);
  assert.throws(() => run('playbulb', effect(1, 50)), /non prise en charge/);
});

test('teinte, saturation, intensité', () => {
  assert.deepEqual([[255, 0, 0], [0, 255, 0], [0, 0, 255], [255, 0, 1], [0, 0, 0], [128, 128, 128]].map(([r, g, b]) => Object.values(toHsv({ r: r!, g: g!, b: b! }))),
    [[0, 100, 100], [120, 100, 100], [240, 100, 100], [0, 100, 100], [0, 0, 0], [0, 0, 50]]);
});

test('fiches : identifiants uniques, UUID comme l’app les écrit', () => {
  const ids = builtins.map(({ manifest }) => manifest.id);
  assert.equal(new Set(ids).size, ids.length);
  for (const { manifest } of builtins) {
    for (const uuid of [manifest.ble.service, manifest.ble.write, manifest.ble.notify, ...manifest.serviceUUIDs]) {
      assert.match(uuid, /^$|^[0-9A-F]{4}$|^[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}$/, manifest.id);
    }
  }
});

test('l’étalonnage corrige la trame, pas la couleur retenue', () => {
  const neutral = { white: { r: 100, g: 100, b: 100 }, red: { r: 100, g: 0, b: 0 }, green: { r: 0, g: 100, b: 0 }, blue: { r: 0, g: 0, b: 100 } };
  const frame = (command: Command, calibration: typeof neutral) => run('led-lamp', command, { calibration }).writes[0]!.bytes.slice(4, 7);
  assert.deepEqual(frame(color(200, 100, 50), neutral), [200, 100, 50]);
  // Le blanc dose chaque canal, couleurs et blancs mélangés compris.
  const warm = { ...neutral, white: { r: 50, g: 100, b: 0 } };
  assert.deepEqual(frame(color(200, 100, 50), warm), [100, 100, 0]);
  const [r, , b] = frame(white(6500), warm);
  assert.ok(r! <= 128 && b === 0);
  // Un vert qui tire vers le jaune : on retire du rouge au vert seulement.
  const green = { ...neutral, green: { r: 0, g: 80, b: 10 } };
  assert.deepEqual(frame(color(0, 200, 0), green), [0, 160, 20]);
  assert.deepEqual(frame(color(200, 0, 0), green), [200, 0, 0]);
  assert.deepEqual(run('led-lamp', color(200, 100, 50), { calibration: warm }).state.rgb, { r: 200, g: 100, b: 50 });
});
