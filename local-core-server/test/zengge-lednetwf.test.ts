import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';
import { initialState, parseHex, toHex } from '../src/core/bytes.ts';
import { frame, zenggeLednetwf as driver } from '../src/core/drivers/zengge-lednetwf.ts';
import type { Command, DeviceState } from '../src/core/types.ts';

const file = join(import.meta.dirname, '../../reference/bouvens-lednetwf-46cc/raw-packets.json');
const captures = new Map<string, number[]>();
for (const { name, packet } of JSON.parse(readFileSync(file, 'utf8')).steps as { name: string; packet: string }[]) {
  if (!/^[0-9a-f:]+$/i.test(packet)) continue; // « TODO », « (see ref) »
  const bytes = parseHex(packet);
  // Écarte les captures tronquées : la longueur annoncée doit correspondre.
  if (bytes.length === 8 + ((bytes[4]! << 8) | bytes[5]!)) captures.set(name, bytes);
}

const send = (command: Command, state: Partial<DeviceState> = {}) => driver.encode({ ...initialState(), ...state }, command);
const hex = (command: Command, state?: Partial<DeviceState>) => send(command, state).writes.map((w) => toHex(w.bytes));

test('les 22 captures complètes sont présentes', () => assert.equal(captures.size, 22));

for (const [name, bytes] of captures) {
  test(`enveloppe et checksum : ${name}`, () => {
    assert.equal(toHex(frame(bytes[1]!, bytes.slice(8, -1), bytes[7] === 0x0a)), toHex(bytes));
  });
}

const at = (...args: [number, number, number, number, number, number]) => new Date(...args).getTime();
const commands: Record<string, Command> = {
  static_color_red_23: { type: 'color', r: 255, g: 0, b: 0 },
  static_color_custom: { type: 'color', r: 255, g: 76, b: 0 }, // l'annotation (49,255,76) du fichier est décalée d'un octet
  static_color_pink: { type: 'color', r: 255, g: 0, b: 255 },
  power_on_38: { type: 'power', on: true },
  power_off_39: { type: 'power', on: false },
  set_effect_seven_color_cross_fade_b16_s37: { type: 'effect', id: 0x25, speed: 56, brightness: 50 },
  set_effect_seven_color_cross_fade_b73_s37: { type: 'effect', id: 0x25, speed: 56, brightness: 73 },
  device_info_query_seq01: { type: 'query' },
  'rtc_set_2025-07-04_15-28-05': { type: 'syncClock', now: at(2025, 6, 4, 15, 28, 5) },
  'rtc_set_2025-07-04_15-28-07': { type: 'syncClock', now: at(2025, 6, 4, 15, 28, 7) },
  'rtc_set_2025-10-04_16-55-33_seq02': { type: 'syncClock', now: at(2025, 9, 4, 16, 55, 33) },
  'rtc_set_2025-10-04_16-55-34_seq03': { type: 'syncClock', now: at(2025, 9, 4, 16, 55, 34) },
};
for (const [name, command] of Object.entries(commands)) {
  test(`commande = capture : ${name}`, () => {
    const expected = captures.get(name)!;
    assert.deepEqual(hex(command, { seq: expected[1]! }), [toHex(expected)]);
  });
}

for (const [name, rgb, speed, brightness, amplitude] of [
  ['candle_yellow_orange', { r: 196, g: 255, b: 0 }, 70, 72, 3],
  ['candle_purple', { r: 221, g: 0, b: 255 }, 90, 26, 1],
  ['candle_orange', { r: 255, g: 123, b: 0 }, 70, 75, 3],
] as const) {
  test(`commande = capture : ${name}`, () => {
    const expected = captures.get(name)!;
    assert.deepEqual(hex({ type: 'candle', speed, brightness, amplitude }, { seq: expected[1]!, rgb }), [toHex(expected)]);
  });
}

test('la vitesse reste dans 0x01..0x23, inversée', () => {
  const speedByte = (speed: number) => send({ type: 'effect', id: 0x25, speed }).writes[0]!.bytes[10];
  assert.equal(speedByte(1), 0x23);
  assert.equal(speedByte(100), 0x01);
  assert.equal(speedByte(0), 0x23);
  assert.equal(speedByte(999), 0x01);
});

test('la luminosité atténue la couleur sans la perdre', () => {
  const orange = send({ type: 'color', r: 200, g: 100, b: 0 }).state;
  const dim = driver.encode(orange, { type: 'brightness', value: 50 });
  assert.deepEqual(dim.writes[0]!.bytes.slice(8, 15), [0x31, 100, 50, 0, 0, 0, 0x0f]);
  const full = driver.encode(dim.state, { type: 'brightness', value: 100 });
  assert.deepEqual(full.writes[0]!.bytes.slice(8, 15), [0x31, 200, 100, 0, 0, 0, 0x0f]);
});

test('la luminosité pendant un effet garde l’effet et sa vitesse', () => {
  const { state } = send({ type: 'effect', id: 0x30, speed: 100 });
  assert.deepEqual(driver.encode(state, { type: 'brightness', value: 40 }).writes[0]!.bytes.slice(8, 12), [0x38, 0x30, 0x01, 40]);
});

test('le compteur de séquence reboucle après 255', () => {
  const { state, writes } = send({ type: 'power', on: true }, { seq: 255 });
  assert.equal(writes[0]!.bytes[1], 255);
  assert.equal(state.seq, 0);
});

test('blanc : mélange RGB, plus bleu quand la température monte', () => {
  const rgb = (kelvin: number) => send({ type: 'white', kelvin }).writes[0]!.bytes.slice(9, 12);
  const [warm, cold] = [rgb(2000), rgb(6500)];
  assert.equal(warm[0], 255);
  assert.ok(warm[2]! < 40 && cold[2]! > 240, `${warm} / ${cold}`);
});

const notification = (payload: string) => [
  ...[0x04, 0x01, 0x80, 0x00, 0x00, 0x2a, 0x2b, 0x0a],
  ...Array.from(`{"code":0,"payload":"${payload}"}`, (c) => c.charCodeAt(0)),
];

test('décode la notification d’état documentée', () => {
  const state = driver.decode(initialState(), notification('811D24610F313232FF640200305C'))!;
  assert.equal(state.power, false);
  assert.deepEqual(state.rgb, { r: 50, g: 50, b: 255 });
  assert.deepEqual(state.look, { kind: 'color' });
});

test('l’écho de notre propre couleur atténuée ne change ni couleur ni luminosité', () => {
  const { state } = driver.encode({ ...initialState(), rgb: { r: 100, g: 100, b: 510 / 2 } }, { type: 'brightness', value: 50 });
  // 100, 100, 255 à 50 % = 32 32 80
  const payload = [0x81, 0x1d, 0x23, 0x61, 0xf0, 0x00, 0x32, 0x32, 0x80, 0, 0, 0, 0];
  const sum = payload.reduce((a, b) => a + b, 0) & 0xff;
  const decoded = driver.decode(state, notification(toHex([...payload, sum]).replaceAll(' ', '')))!;
  assert.deepEqual(decoded, { ...state, power: true, pendingEchoes: [] });
});

// Réponses réelles d'un ruban, rapport du 2026-12-07.
const COLD_WHITE = '8133236123' + '19F3F2FF000A00F052';
const FADE7_FAST = '8133232523' + '03FF0000000A00F01B';
const MAGENTA_OFF = '8133246123' + '01FE00FF000A000F73';

test('un écho en retard n’écrase pas une commande plus récente', () => {
  let { state } = send({ type: 'color', r: 0, g: 0, b: 255 });
  state = driver.encode(state, { type: 'white', kelvin: 7000 }).state;
  state = driver.encode(state, { type: 'effect', id: 0x25, speed: 95 }).state;
  state = driver.decode(state, notification(COLD_WHITE))!;
  assert.deepEqual(state.look, { kind: 'effect', id: 0x25, speed: 95 });
  assert.deepEqual(state.rgb, { r: 0, g: 0, b: 255 });

  // Même chose dans l'autre sens : effet, puis couleur.
  state = driver.encode(state, { type: 'color', r: 255, g: 0, b: 0 }).state;
  state = driver.decode(state, notification(FADE7_FAST))!;
  assert.deepEqual(state.look, { kind: 'color' });
  assert.deepEqual(state.rgb, { r: 255, g: 0, b: 0 });
});

test('un changement fait ailleurs (télécommande, app ZENGGE) est bien repris', () => {
  let { state } = send({ type: 'white', kelvin: 7000 });
  state = driver.decode(state, notification(COLD_WHITE))!;
  assert.deepEqual(state.pendingEchoes, []);
  state = driver.decode(state, notification(MAGENTA_OFF))!;
  assert.equal(state.power, false);
  assert.deepEqual(state.look, { kind: 'color' });
  assert.deepEqual(state.rgb, { r: 254, g: 0, b: 255 });
  state = driver.decode(state, notification(FADE7_FAST))!;
  assert.equal(state.look.kind, 'effect');
});

test('un curseur ne fait pas grossir la liste des échos attendus', () => {
  let state = initialState();
  for (let value = 1; value <= 100; value++) state = driver.encode(state, { type: 'brightness', value }).state;
  assert.equal(state.pendingEchoes!.length, 8);
  assert.deepEqual(driver.encode(state, { type: 'connect', now: 0 }).state.pendingEchoes, []);
});

test('ignore une notification corrompue ou inconnue', () => {
  assert.equal(driver.decode(initialState(), notification('811D24610F313232FF640200305D')), null);
  assert.equal(driver.decode(initialState(), [1, 2, 3]), null);
});

test('retrouve la MAC dans l’annonce', () => {
  const manufacturerData = [0x02, 0x5a, 0x53, 0x05, 0x02, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x33, ...Array(17).fill(0)];
  assert.deepEqual(driver.match({ name: null, manufacturerData }), {
    driverId: 'zengge-lednetwf', confidence: 'certain', mac: '02:00:00:00:00:01', productId: 0x33,
  });
  assert.equal(driver.match({ name: 'LEDnetWF0200084346CC' })?.mac, null);
  assert.equal(driver.match({ name: 'IOTBT123', manufacturerData }), null);
  assert.equal(driver.match({ name: 'Casque' }), null);
});

test('refuse une valeur non numérique au lieu d’envoyer 0x00', () => {
  assert.throws(() => send({ type: 'color', r: NaN, g: 0, b: 0 }), RangeError);
});
