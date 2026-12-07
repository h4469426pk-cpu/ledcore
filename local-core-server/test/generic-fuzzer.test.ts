import assert from 'node:assert/strict';
import { test } from 'node:test';
import { parseHex } from '../src/core/bytes.ts';
import { applyChecksum, checksum, planFuzz } from '../src/core/drivers/generic-fuzzer.ts';

// « 123456789 » : entrée de référence du catalogue des CRC.
const check = Array.from('123456789', (c) => c.charCodeAt(0));

test('checksums', () => {
  assert.equal(checksum(check, { kind: 'sum' }), 0xdd);
  assert.equal(checksum(check, { kind: 'xor' }), 0x31);
  assert.equal(checksum(check, { kind: 'crc8' }), 0xf4); // CRC-8/SMBUS
  assert.equal(checksum(check, { kind: 'crc8', poly: 0x31, reflected: true }), 0xa1); // CRC-8/MAXIM-DOW
  assert.equal(checksum(check, { kind: 'crc8', xorOut: 0x55 }), 0xa1); // CRC-8/I-432-1
  assert.equal(checksum([1, 2], { kind: 'custom', source: 'return bytes[0] + bytes[1] + 256' }), 3);
  assert.throws(() => checksum([1], { kind: 'custom', source: 'return "x"' }), /nombre/);
});

test('position et plage du checksum', () => {
  assert.deepEqual(applyChecksum([1, 2, 3], { algorithm: { kind: 'sum' } }), [1, 2, 3, 6]);
  assert.deepEqual(applyChecksum([1, 2, 9, 0xef], { algorithm: { kind: 'sum' }, from: 1, at: 2 }), [1, 2, 2, 0xef]);
  assert.deepEqual(applyChecksum([1, 2], { algorithm: { kind: 'none' } }), [1, 2]);
  assert.throws(() => applyChecksum([1, 2], { algorithm: { kind: 'sum' }, at: 5 }), RangeError);
});

test('balayage complet et bit à bit', () => {
  const sweep = planFuzz({ base: '7e 00 ef', indices: [1], mode: { kind: 'sweep' }, delayMs: 100 });
  assert.equal(sweep.length, 257);
  assert.deepEqual(sweep.slice(0, 256).map((s) => s.value), Array.from({ length: 256 }, (_, i) => i));
  assert.equal(sweep.at(-1)!.kind, 'restore');

  const bits = planFuzz({ base: '7e 81 ef', indices: [1], mode: { kind: 'bits' }, delayMs: 100 });
  assert.deepEqual(bits.slice(0, 8).map((s) => s.value), [0x80, 0x83, 0x85, 0x89, 0x91, 0xa1, 0xc1, 0x01]);
});

test('le checksum est recalculé à chaque essai', () => {
  const steps = planFuzz({
    base: '10 00', indices: [1], mode: { kind: 'list', values: [5] }, delayMs: 100, checksum: { algorithm: { kind: 'sum' } },
  });
  assert.deepEqual(steps.map((s) => s.bytes), [[0x10, 5, 0x15], [0x10, 0, 0x10]]);
});

test('configurations refusées', () => {
  const base = { base: '10 00', mode: { kind: 'bits' }, delayMs: 100 } as const;
  assert.throws(() => planFuzz({ ...base, indices: [] }), /Aucun octet/);
  assert.throws(() => planFuzz({ ...base, indices: [2] }), RangeError);
  assert.throws(() => planFuzz({ ...base, indices: [1], checksum: { algorithm: { kind: 'sum' }, at: 1 } }), /checksum/);
  assert.throws(() => planFuzz({ ...base, base: '10 0', indices: [0] }), /invalide/);
});

test('un délai nul est ramené à 20 ms pour ne pas saturer la file BLE', () => {
  assert.equal(planFuzz({ base: '00', indices: [0], mode: { kind: 'bits' }, delayMs: 0 })[0]!.delayAfterMs, 20);
});

test('formats hexadécimaux acceptés', () => {
  for (const text of ['7e04ef', '7E 04 EF', '7e:04:ef', '0x7e, 0x04, 0xef']) assert.deepEqual(parseHex(text), [0x7e, 4, 0xef]);
  for (const text of ['', '7', 'zz', '7e 4']) assert.throws(() => parseHex(text));
});
